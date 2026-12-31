//! Touch Deck QUIC mTLS server (Milestone 2).
//!
//! Enforces strict TLS 1.3 client authentication on every connection:
//! - Unknown devices are rejected inside the TLS handshake unless the owner
//!   explicitly opened a 2-minute single-use QR pairing session.
//! - Pairing tokens are verified and burned *before* showing any approval popup.
//! - Paired devices reconnect with zero QR or token using their saved cert.
//! - Removing a device disconnects it immediately and calls `release_all()`.

use crate::auth::RateLimiter;
use crate::blender_bridge::BlenderBridge;
use crate::deck_store::{DeckStore, ImportDecksResult};
use crate::identity::{
    DeviceIdentity, compute_sas_code, compute_sha256_fp, format_sas_code, format_short_fp,
};
use crate::pairing::{PAIRING_TTL, PairingSession, TokenError};
use crate::tls::build_server_config;
use crate::transfer::{
    ClipboardReadHandler, ClipboardWriteHandler, OutgoingSource, STREAM_D_PRIORITY,
    STREAM_D_ROLE_BYTE, TransferManager, TransferSnapshot,
};
use crate::trust_store::{PairedDevice, TrustStore};
use quinn::{Connection, Endpoint, RecvStream, SendStream};
use rustls::pki_types::CertificateDer;
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::{Notify, broadcast, oneshot};
use touch_deck_input::{
    GamepadBackend, GamepadDriverStatus, GamepadState, InputBackend, InputKey, InputMediaKey,
    InputMouseButton, NoopGamepadBackend, NoopPenBackend, PenBackend, PenRegionMode, PenState,
    RumbleState, map_pen_to_pixels,
};
use touch_deck_protocol::{
    BlenderNavKind, BlenderStateInfo, CERT_FP_LEN, ControlFrame, DatagramFrame, DeckAction,
    DeckBundle, DeckTriggerMsg, DialStepMode, EventFrame, GamepadStateMsg, HEADER_LEN,
    LaunchTarget, MAX_CONTROL_FRAME_LEN, MAX_DATAGRAM_LEN, MediaAction, MouseBtn, PEN_BTN_BARREL,
    PEN_BTN_ERASER, PEN_BTN_IN_CONTACT, PEN_BTN_IN_RANGE, PROTOCOL_VERSION, PairReply, PairStatus,
    PenStateMsg, PhoneDeckSyncMsg, PointerMove, PointerTracker, PongMsg, QrPayload, ReconnectReply,
    ReconnectStatus, RollingWindow, SummaryStats, TrackerUpdate, TriggerPhase, VirtualKey,
    decode_control_frame, decode_datagram, decode_event_frame, encode_deck_sync_msg,
    encode_pair_reply, encode_pong, encode_reconnect_reply, hex_encode, parse_raw_version,
    to_phone_bundle,
};

pub type LaunchHandler = Arc<dyn Fn(&LaunchTarget) -> Result<(), String> + Send + Sync>;

pub const DEFAULT_PORT: u16 = 47830;
pub const HEARTBEAT_TIMEOUT: Duration = Duration::from_millis(1500);
const WATCHDOG_INTERVAL: Duration = Duration::from_millis(200);
const AUTH_READ_TIMEOUT: Duration = Duration::from_secs(5);
const APPROVAL_TIMEOUT: Duration = Duration::from_secs(90);

#[derive(Debug, Clone, Default)]
pub struct PendingApproval {
    pub phone_name: String,
    pub phone_fp_short: String,
    pub sas_code: String,
    pub peer_addr: String,
}

#[derive(Debug, Clone, Copy, Default)]
pub struct LiveGamepadSnapshot {
    pub buttons: u16,
    pub left_trigger: u8,
    pub right_trigger: u8,
    pub left_x: i16,
    pub left_y: i16,
    pub right_x: i16,
    pub right_y: i16,
    pub tilt_active: bool,
    pub seq: u32,
}

#[derive(Debug, Clone)]
pub struct PairingQrInfo {
    pub qr_svg: String,
    pub qr_json: String,
    pub expires_in_secs: u64,
}

#[derive(Debug, Clone, Default)]
pub struct ServerMetrics {
    pub running: bool,
    pub paused: bool,
    pub connected: bool,
    pub bind_addr: String,
    pub pc_name: String,
    pub pc_fp_short: String,
    pub client_name: Option<String>,
    pub client_addr: Option<String>,
    pub client_fp_short: Option<String>,
    pub pairing_active: bool,
    pub pairing_remaining_secs: u64,
    pub pending_approval: Option<PendingApproval>,
    pub packets_received: u64,
    pub gap_count: u64,
    pub ignored_stale: u64,
    pub malformed_dropped: u64,
    pub auth_failures: u64,
    pub rate_limited_count: u64,
    pub release_all_calls: u64,
    pub gamepad_driver_name: String,
    pub gamepad_driver_status: String,
    pub gamepad_active: bool,
    pub gamepad_error: Option<String>,
    pub pen_active: bool,
    pub pen_region_mode: String,
    pub pen_aspect_lock: bool,
    pub recv_to_input: SummaryStats,
}

struct ApprovalSlot {
    info: PendingApproval,
    tx: oneshot::Sender<bool>,
}

struct SharedState<B: InputBackend + Send + 'static> {
    pc_fp: [u8; CERT_FP_LEN],
    epoch_start: Instant,
    paused: AtomicBool,
    client_active: AtomicBool,
    pairing_open: Arc<AtomicBool>,
    shutdown: AtomicBool,
    active_session_gen: AtomicU64,
    disconnect_notify: Notify,
    stop_notify: Notify,
    trust_store: Arc<Mutex<TrustStore>>,
    deck_store: Arc<Mutex<DeckStore>>,
    active_deck_id: Mutex<String>,
    active_app: Mutex<Option<String>>,
    seq_cancel_gen: Arc<AtomicU64>,
    sync_tx: broadcast::Sender<Vec<u8>>,
    launch_handler: LaunchHandler,
    last_launch_error: Mutex<Option<String>>,
    pairing_session: Mutex<Option<PairingSession>>,
    pending_approval: Mutex<Option<ApprovalSlot>>,
    active_client_fp: Mutex<Option<String>>,
    rate_limiter: Mutex<RateLimiter>,
    backend: Mutex<B>,
    tracker: Mutex<PointerTracker>,
    scroll_tracker: Mutex<PointerTracker>,
    blender_orbit_tracker: Mutex<PointerTracker>,
    blender_pan_tracker: Mutex<PointerTracker>,
    blender_zoom_tracker: Mutex<PointerTracker>,
    blender_xform_tracker: Mutex<PointerTracker>,
    blender_bridge: Mutex<Option<Arc<BlenderBridge>>>,
    gamepad: Mutex<Box<dyn GamepadBackend>>,
    gamepad_seq: Mutex<Option<u32>>,
    gamepad_live: Mutex<LiveGamepadSnapshot>,
    pen: Mutex<Box<dyn PenBackend>>,
    pen_seq: Mutex<Option<u32>>,
    pen_active: AtomicBool,
    pen_region_mode: Mutex<PenRegionMode>,
    pen_aspect_lock: AtomicBool,
    last_input_us: Arc<AtomicU64>,
    transfer: Mutex<Arc<TransferManager>>,
    input_stats: Mutex<RollingWindow<256>>,
    telemetry: Mutex<ServerMetrics>,
}

impl<B: InputBackend + Send + 'static> SharedState<B> {
    fn now_us(&self) -> u64 {
        self.epoch_start.elapsed().as_micros() as u64
    }

    fn release_all_now(&self) {
        if let Ok(mut backend) = self.backend.lock() {
            backend.release_all();
        }
        if let Ok(mut gp) = self.gamepad.lock() {
            gp.reset();
        }
        if let Ok(mut seq) = self.gamepad_seq.lock() {
            *seq = None;
        }
        if let Ok(mut live) = self.gamepad_live.lock() {
            *live = LiveGamepadSnapshot::default();
        }
        if let Ok(mut pen) = self.pen.lock() {
            pen.reset();
        }
        if let Ok(mut seq) = self.pen_seq.lock() {
            *seq = None;
        }
        self.pen_active.store(false, Ordering::Relaxed);
        if let Ok(frame) = encode_deck_sync_msg(&PhoneDeckSyncMsg::GamepadRumble {
            large_motor: 0,
            small_motor: 0,
        }) {
            let _ = self.sync_tx.send(frame);
        }
        if let Ok(mut tel) = self.telemetry.lock() {
            tel.release_all_calls += 1;
        }
    }

    fn close_pairing_flag(&self) {
        self.pairing_open.store(false, Ordering::SeqCst);
    }

    fn snapshot_frame(&self) -> Option<Vec<u8>> {
        let phone_bundle = self
            .deck_store
            .lock()
            .ok()
            .map(|s| to_phone_bundle(s.bundle()))?;
        let active_deck_id = self
            .active_deck_id
            .lock()
            .ok()
            .map(|g| g.clone())
            .unwrap_or_else(|| phone_bundle.default_deck_id.clone());
        let active_app = self.active_app.lock().ok().and_then(|g| g.clone());
        encode_deck_sync_msg(&PhoneDeckSyncMsg::Snapshot {
            bundle: phone_bundle,
            active_deck_id,
            active_app,
        })
        .ok()
    }

    fn broadcast_snapshot(&self) {
        if let Some(frame) = self.snapshot_frame() {
            let _ = self.sync_tx.send(frame);
        }
    }
}

/// Handle to a running Touch Deck mTLS server.
pub struct TouchDeckServer<B: InputBackend + Send + 'static> {
    addr: SocketAddr,
    pc_name: String,
    pc_fp_hex: String,
    shared: Arc<SharedState<B>>,
    endpoint: Endpoint,
    accept_task: Option<tokio::task::JoinHandle<()>>,
}

impl<B: InputBackend + Send + 'static> TouchDeckServer<B> {
    /// Start listening on `bind_ip:port` using default in-memory starter decks.
    pub fn start(
        bind_ip: Ipv4Addr,
        port: u16,
        pc_name: String,
        identity: DeviceIdentity,
        trust_store: TrustStore,
        backend: B,
    ) -> Result<Self, String> {
        let noop: LaunchHandler = Arc::new(|_| Ok(()));
        Self::start_with_decks(
            bind_ip,
            port,
            pc_name,
            identity,
            trust_store,
            DeckStore::in_memory(),
            noop,
            backend,
        )
    }

    /// Start listening with a persistent `DeckStore` and safe `LaunchHandler`.
    #[allow(clippy::too_many_arguments)]
    pub fn start_with_decks(
        bind_ip: Ipv4Addr,
        port: u16,
        pc_name: String,
        identity: DeviceIdentity,
        trust_store: TrustStore,
        deck_store: DeckStore,
        launch_handler: LaunchHandler,
        backend: B,
    ) -> Result<Self, String> {
        let trust_arc = Arc::new(Mutex::new(trust_store));
        let default_deck = deck_store.bundle().default_deck_id.clone();
        let deck_arc = Arc::new(Mutex::new(deck_store));
        let (sync_tx, _sync_rx) = broadcast::channel(16);
        let pairing_open = Arc::new(AtomicBool::new(false));
        let server_config =
            build_server_config(&identity, Arc::clone(&trust_arc), Arc::clone(&pairing_open))?;

        let bind_addr = SocketAddr::new(IpAddr::V4(bind_ip), port);
        let endpoint = Endpoint::server(server_config, bind_addr)
            .map_err(|e| format!("failed to bind QUIC server on {bind_addr}: {e}"))?;
        let local_addr = endpoint
            .local_addr()
            .map_err(|e| format!("failed to read local address: {e}"))?;

        let pc_fp_short = format_short_fp(&identity.fp_hex);
        let metrics = ServerMetrics {
            running: true,
            bind_addr: local_addr.to_string(),
            pc_name: pc_name.clone(),
            pc_fp_short,
            ..ServerMetrics::default()
        };

        let epoch_start = Instant::now();
        let last_input_us = Arc::new(AtomicU64::new(0));
        let default_transfer = TransferManager::new(
            None,
            true,
            Arc::clone(&last_input_us),
            epoch_start,
            None,
            None,
        );

        let shared = Arc::new(SharedState {
            pc_fp: identity.fp_full,
            epoch_start,
            paused: AtomicBool::new(false),
            client_active: AtomicBool::new(false),
            pairing_open,
            shutdown: AtomicBool::new(false),
            active_session_gen: AtomicU64::new(0),
            disconnect_notify: Notify::new(),
            stop_notify: Notify::new(),
            trust_store: trust_arc,
            deck_store: deck_arc,
            active_deck_id: Mutex::new(default_deck),
            active_app: Mutex::new(None),
            seq_cancel_gen: Arc::new(AtomicU64::new(0)),
            sync_tx,
            launch_handler,
            last_launch_error: Mutex::new(None),
            pairing_session: Mutex::new(None),
            pending_approval: Mutex::new(None),
            active_client_fp: Mutex::new(None),
            rate_limiter: Mutex::new(RateLimiter::new(
                5,
                Duration::from_secs(60),
                Duration::from_secs(30),
            )),
            backend: Mutex::new(backend),
            tracker: Mutex::new(PointerTracker::new()),
            scroll_tracker: Mutex::new(PointerTracker::new()),
            blender_orbit_tracker: Mutex::new(PointerTracker::new()),
            blender_pan_tracker: Mutex::new(PointerTracker::new()),
            blender_zoom_tracker: Mutex::new(PointerTracker::new()),
            blender_xform_tracker: Mutex::new(PointerTracker::new()),
            blender_bridge: Mutex::new(None),
            gamepad: Mutex::new(Box::new(NoopGamepadBackend)),
            gamepad_seq: Mutex::new(None),
            gamepad_live: Mutex::new(LiveGamepadSnapshot::default()),
            pen: Mutex::new(Box::new(NoopPenBackend)),
            pen_seq: Mutex::new(None),
            pen_active: AtomicBool::new(false),
            pen_region_mode: Mutex::new(PenRegionMode::PrimaryMonitor),
            pen_aspect_lock: AtomicBool::new(true),
            last_input_us,
            transfer: Mutex::new(default_transfer),
            input_stats: Mutex::new(RollingWindow::new()),
            telemetry: Mutex::new(metrics),
        });

        let accept_task = tokio::spawn(accept_loop(endpoint.clone(), Arc::clone(&shared)));

        Ok(Self {
            addr: local_addr,
            pc_name,
            pc_fp_hex: identity.fp_hex,
            shared,
            endpoint,
            accept_task: Some(accept_task),
        })
    }

    pub fn local_addr(&self) -> SocketAddr {
        self.addr
    }

    pub fn pc_name(&self) -> &str {
        &self.pc_name
    }

    pub fn pc_fp_hex(&self) -> &str {
        &self.pc_fp_hex
    }

    /// Open a 2-minute single-use QR pairing session and return the QR payload.
    pub fn start_pairing(&self) -> Result<PairingQrInfo, String> {
        self.start_pairing_with_ttl(PAIRING_TTL)
    }

    /// Open a single-use pairing session with a custom TTL (used by tests).
    pub fn start_pairing_with_ttl(&self, ttl: Duration) -> Result<PairingQrInfo, String> {
        let session = PairingSession::start(Instant::now(), ttl)?;
        let tok_hex = session.token_hex();
        let expires_in = session.remaining_secs(Instant::now());
        let ips = if self.addr.ip().is_unspecified() {
            crate::net_info::list_local_ipv4s()
                .into_iter()
                .map(|ip| ip.to_string())
                .collect()
        } else {
            vec![self.addr.ip().to_string()]
        };

        let payload = QrPayload {
            v: PROTOCOL_VERSION,
            name: self.pc_name.clone(),
            ips,
            port: self.addr.port(),
            fp: self.pc_fp_hex.clone(),
            tok: tok_hex,
        };
        let qr_json = payload.to_json()?;
        #[cfg(not(target_os = "android"))]
        let qr_svg = crate::pairing::build_qr_svg(&payload)?;
        #[cfg(target_os = "android")]
        let qr_svg = String::new();

        if let Ok(mut pending) = self.shared.pending_approval.lock()
            && let Some(old) = pending.take()
        {
            let _ = old.tx.send(false);
        }
        if let Ok(mut slot) = self.shared.pairing_session.lock() {
            *slot = Some(session);
        }
        self.shared.pairing_open.store(true, Ordering::SeqCst);

        Ok(PairingQrInfo {
            qr_svg,
            qr_json,
            expires_in_secs: expires_in,
        })
    }

    pub fn cancel_pairing(&self) {
        self.shared.close_pairing_flag();
        if let Ok(mut slot) = self.shared.pairing_session.lock() {
            *slot = None;
        }
        if let Ok(mut pending) = self.shared.pending_approval.lock()
            && let Some(old) = pending.take()
        {
            let _ = old.tx.send(false);
        }
    }

    pub fn respond_approval(&self, allow: bool) -> bool {
        if let Ok(mut pending) = self.shared.pending_approval.lock()
            && let Some(slot) = pending.take()
        {
            let _ = slot.tx.send(allow);
            return true;
        }
        false
    }

    pub fn list_devices(&self) -> Vec<PairedDevice> {
        self.shared
            .trust_store
            .lock()
            .map(|s| s.list())
            .unwrap_or_default()
    }

    pub fn rename_device(&self, id: &str, new_name: &str) -> Result<bool, String> {
        let mut store = self
            .shared
            .trust_store
            .lock()
            .map_err(|_| "trust store lock poisoned".to_string())?;
        let ok = store.rename(id, new_name)?;
        if ok
            && let Ok(active_fp) = self.shared.active_client_fp.lock()
            && let Some(ref fp) = *active_fp
            && let Some(updated_name) = store.device_name_for_fp(fp)
            && let Ok(mut tel) = self.shared.telemetry.lock()
        {
            tel.client_name = Some(updated_name);
        }
        Ok(ok)
    }

    /// Remove a paired device and disconnect it immediately if currently active.
    pub fn revoke_device(&self, id: &str) -> Result<bool, String> {
        let removed_fp = self
            .shared
            .trust_store
            .lock()
            .map_err(|_| "trust store lock poisoned".to_string())?
            .remove(id)?;
        if let Some(fp) = removed_fp {
            let is_active = self
                .shared
                .active_client_fp
                .lock()
                .ok()
                .and_then(|g| g.clone())
                .map(|cur| cur.eq_ignore_ascii_case(&fp))
                .unwrap_or(false);
            if is_active {
                self.disconnect_client();
            }
            return Ok(true);
        }
        Ok(false)
    }

    pub fn set_paused(&self, paused: bool) {
        self.shared.paused.store(paused, Ordering::SeqCst);
        if paused {
            self.shared.seq_cancel_gen.fetch_add(1, Ordering::SeqCst);
            self.shared.release_all_now();
            if let Ok(g) = self.shared.blender_bridge.lock()
                && let Some(ref br) = *g
            {
                br.cancel_transform();
            }
        }
        if let Ok(mut tel) = self.shared.telemetry.lock() {
            tel.paused = paused;
        }
    }

    pub fn attach_blender_bridge(&self, bridge: Arc<BlenderBridge>) {
        if let Ok(mut g) = self.shared.blender_bridge.lock() {
            *g = Some(bridge);
        }
    }

    pub fn attach_gamepad_backend(&self, backend: Box<dyn GamepadBackend>) {
        if let Ok(mut g) = self.shared.gamepad.lock() {
            g.reset();
            *g = backend;
        }
        if let Ok(mut seq) = self.shared.gamepad_seq.lock() {
            *seq = None;
        }
    }

    pub fn attach_pen_backend(&self, backend: Box<dyn PenBackend>) {
        if let Ok(mut p) = self.shared.pen.lock() {
            p.reset();
            *p = backend;
        }
        if let Ok(mut seq) = self.shared.pen_seq.lock() {
            *seq = None;
        }
        self.shared.pen_active.store(false, Ordering::Relaxed);
    }

    pub fn set_pen_settings(&self, mode: PenRegionMode, lock_aspect: bool) {
        if let Ok(mut m) = self.shared.pen_region_mode.lock() {
            *m = mode;
        }
        self.shared
            .pen_aspect_lock
            .store(lock_aspect, Ordering::Relaxed);
    }

    pub fn reset_pen(&self) {
        if let Ok(mut p) = self.shared.pen.lock() {
            p.reset();
        }
        if let Ok(mut seq) = self.shared.pen_seq.lock() {
            *seq = None;
        }
        self.shared.pen_active.store(false, Ordering::Relaxed);
    }

    pub fn configure_transfer(
        &self,
        receive_dir: Option<std::path::PathBuf>,
        clip_write: Option<ClipboardWriteHandler>,
        clip_read: Option<ClipboardReadHandler>,
    ) {
        let mgr = TransferManager::new(
            receive_dir,
            true,
            Arc::clone(&self.shared.last_input_us),
            self.shared.epoch_start,
            clip_write,
            clip_read,
        );
        if let Ok(mut g) = self.shared.transfer.lock() {
            *g = mgr;
        }
    }

    pub fn transfer_manager(&self) -> Arc<TransferManager> {
        self.shared
            .transfer
            .lock()
            .expect("transfer lock poisoned")
            .clone()
    }

    pub fn transfer_snapshot(&self) -> TransferSnapshot {
        self.transfer_manager().snapshot()
    }

    pub fn send_clipboard_text(&self, text: &str) -> Result<(), String> {
        self.transfer_manager().send_clipboard_text(text)
    }

    pub fn request_clipboard(&self) -> Result<(), String> {
        self.transfer_manager().request_clipboard()
    }

    pub fn offer_file(
        &self,
        source: OutgoingSource,
        display_name: &str,
        size_bytes: u64,
        mime: &str,
    ) -> Result<String, String> {
        self.transfer_manager()
            .offer_file(source, display_name, size_bytes, mime)
    }

    pub fn respond_file_offer(&self, transfer_id: &str, accepted: bool) -> Result<(), String> {
        self.transfer_manager().respond_offer(transfer_id, accepted)
    }

    pub fn cancel_transfer(&self, transfer_id: &str) {
        self.transfer_manager().cancel_transfer(transfer_id);
    }

    pub fn set_transfer_auto_accept(&self, enabled: bool) {
        self.transfer_manager().set_auto_accept(enabled);
    }

    pub fn reset_gamepad(&self) {
        if let Ok(mut g) = self.shared.gamepad.lock() {
            g.reset();
        }
        if let Ok(mut seq) = self.shared.gamepad_seq.lock() {
            *seq = None;
        }
        if let Ok(mut live) = self.shared.gamepad_live.lock() {
            *live = LiveGamepadSnapshot::default();
        }
        if let Ok(frame) = encode_deck_sync_msg(&PhoneDeckSyncMsg::GamepadRumble {
            large_motor: 0,
            small_motor: 0,
        }) {
            let _ = self.shared.sync_tx.send(frame);
        }
    }

    pub fn gamepad_live_snapshot(&self) -> LiveGamepadSnapshot {
        self.shared
            .gamepad_live
            .lock()
            .map(|g| *g)
            .unwrap_or_default()
    }

    /// Sends a short, self-cancelling rumble pulse to the phone so the owner
    /// can test vibration end-to-end without opening a game.
    pub fn send_test_rumble(&self, large_motor: u8, small_motor: u8, duration_ms: u64) {
        let clamped_ms = duration_ms.clamp(100, 1500);
        if let Ok(frame) = encode_deck_sync_msg(&PhoneDeckSyncMsg::GamepadRumble {
            large_motor,
            small_motor,
        }) {
            let _ = self.shared.sync_tx.send(frame);
        }
        let tx = self.shared.sync_tx.clone();
        tokio::spawn(async move {
            tokio::time::sleep(Duration::from_millis(clamped_ms)).await;
            if let Ok(stop_frame) = encode_deck_sync_msg(&PhoneDeckSyncMsg::GamepadRumble {
                large_motor: 0,
                small_motor: 0,
            }) {
                let _ = tx.send(stop_frame);
            }
        });
    }

    pub fn refresh_gamepad_status(&self) {
        if let Ok(mut g) = self.shared.gamepad.lock() {
            let _ = g.refresh_status();
        }
    }

    pub fn push_blender_state(&self, state: BlenderStateInfo) {
        if let Ok(frame) = encode_deck_sync_msg(&PhoneDeckSyncMsg::BlenderState { state }) {
            let _ = self.shared.sync_tx.send(frame);
        }
    }

    pub fn get_decks(&self) -> DeckBundle {
        self.shared
            .deck_store
            .lock()
            .map(|s| s.bundle_cloned())
            .unwrap_or_else(|_| crate::deck_store::starter_deck_bundle())
    }

    pub fn save_decks(&self, next: DeckBundle) -> Result<DeckBundle, String> {
        let saved = self
            .shared
            .deck_store
            .lock()
            .map_err(|_| "deck store lock poisoned".to_string())?
            .replace_bundle(next)?;
        if let Ok(mut active) = self.shared.active_deck_id.lock()
            && !saved.decks.iter().any(|d| d.id == *active)
        {
            *active = saved.default_deck_id.clone();
        }
        self.shared.broadcast_snapshot();
        Ok(saved)
    }

    pub fn approve_deck(&self, deck_id: &str) -> Result<bool, String> {
        let ok = self
            .shared
            .deck_store
            .lock()
            .map_err(|_| "deck store lock poisoned".to_string())?
            .approve_deck(deck_id)?;
        if ok {
            self.shared.broadcast_snapshot();
        }
        Ok(ok)
    }

    pub fn import_decks_json(&self, raw_json: &str) -> Result<ImportDecksResult, String> {
        let res = self
            .shared
            .deck_store
            .lock()
            .map_err(|_| "deck store lock poisoned".to_string())?
            .import_json(raw_json)?;
        self.shared.broadcast_snapshot();
        Ok(res)
    }

    pub fn export_decks_json(&self, deck_id: Option<&str>) -> Result<String, String> {
        self.shared
            .deck_store
            .lock()
            .map_err(|_| "deck store lock poisoned".to_string())?
            .export_json(deck_id)
    }

    pub fn notify_active_app(&self, exe_name: Option<String>) {
        let matched = self
            .shared
            .deck_store
            .lock()
            .ok()
            .map(|s| s.match_deck_for_app(exe_name.as_deref()));
        let Some(next_deck) = matched else {
            return;
        };
        let changed = {
            let mut app_guard = self.shared.active_app.lock().ok();
            let mut deck_guard = self.shared.active_deck_id.lock().ok();
            let mut did_change = false;
            if let Some(ref mut a) = app_guard
                && **a != exe_name
            {
                **a = exe_name.clone();
                did_change = true;
            }
            if let Some(ref mut d) = deck_guard
                && **d != next_deck
            {
                **d = next_deck.clone();
                did_change = true;
            }
            did_change
        };
        if changed
            && let Ok(frame) = encode_deck_sync_msg(&PhoneDeckSyncMsg::ActiveDeckChanged {
                deck_id: next_deck,
                active_app: exe_name,
            })
        {
            let _ = self.shared.sync_tx.send(frame);
        }
    }

    pub fn active_deck_id(&self) -> String {
        self.shared
            .active_deck_id
            .lock()
            .ok()
            .map(|g| g.clone())
            .unwrap_or_else(|| "desktop".to_string())
    }

    pub fn take_last_launch_error(&self) -> Option<String> {
        self.shared
            .last_launch_error
            .lock()
            .ok()
            .and_then(|mut g| g.take())
    }

    pub fn is_paused(&self) -> bool {
        self.shared.paused.load(Ordering::SeqCst)
    }

    pub fn disconnect_client(&self) {
        self.shared
            .active_session_gen
            .fetch_add(1, Ordering::SeqCst);
        self.shared.release_all_now();
        self.shared.disconnect_notify.notify_waiters();
    }

    pub fn metrics(&self) -> ServerMetrics {
        let mut snap = self
            .shared
            .telemetry
            .lock()
            .map(|g| g.clone())
            .unwrap_or_default();
        if let Ok(tracker) = self.shared.tracker.lock() {
            snap.gap_count = tracker.gap_count;
            snap.ignored_stale = tracker.ignored_stale;
        }
        if let Ok(stats) = self.shared.input_stats.lock() {
            snap.recv_to_input = stats.summary();
        }
        let now = Instant::now();
        let (pairing_active, rem) = self
            .shared
            .pairing_session
            .lock()
            .ok()
            .and_then(|g| {
                g.as_ref()
                    .map(|s| (s.is_active(now), s.remaining_secs(now)))
            })
            .unwrap_or((false, 0));
        if !pairing_active && self.shared.pairing_open.load(Ordering::Relaxed) {
            self.shared.close_pairing_flag();
        }
        snap.pairing_active = pairing_active;
        snap.pairing_remaining_secs = rem;
        snap.pending_approval = self
            .shared
            .pending_approval
            .lock()
            .ok()
            .and_then(|g| g.as_ref().map(|s| s.info.clone()));
        if let Ok(gp) = self.shared.gamepad.lock() {
            let st: GamepadDriverStatus = gp.status();
            snap.gamepad_driver_name = gp.driver_name().to_string();
            snap.gamepad_driver_status = st.as_code().to_string();
            snap.gamepad_active = gp.is_active();
            snap.gamepad_error = st.error_message().map(|s| s.to_string());
        }
        snap.pen_active = self.shared.pen_active.load(Ordering::Relaxed);
        snap.pen_region_mode = self
            .shared
            .pen_region_mode
            .lock()
            .map(|m| m.as_str().to_string())
            .unwrap_or_else(|_| "primaryMonitor".to_string());
        snap.pen_aspect_lock = self.shared.pen_aspect_lock.load(Ordering::Relaxed);
        snap.paused = self.is_paused();
        snap
    }

    pub fn with_backend<R>(&self, f: impl FnOnce(&B) -> R) -> R {
        let guard = self.shared.backend.lock().expect("backend lock poisoned");
        f(&guard)
    }

    pub async fn stop(mut self) {
        self.shutdown_inner();
        if let Some(task) = self.accept_task.take() {
            let _ = task.await;
        }
    }

    fn shutdown_inner(&self) {
        if !self.shared.shutdown.swap(true, Ordering::SeqCst) {
            self.shared.close_pairing_flag();
            if let Ok(mut pending) = self.shared.pending_approval.lock()
                && let Some(old) = pending.take()
            {
                let _ = old.tx.send(false);
            }
            self.shared.release_all_now();
            self.shared.disconnect_notify.notify_waiters();
            self.shared.stop_notify.notify_waiters();
            self.endpoint.close(0u32.into(), b"server stopped");
            if let Ok(mut tel) = self.shared.telemetry.lock() {
                tel.running = false;
                tel.connected = false;
                tel.client_addr = None;
                tel.client_name = None;
                tel.client_fp_short = None;
            }
        }
    }
}

impl<B: InputBackend + Send + 'static> Drop for TouchDeckServer<B> {
    fn drop(&mut self) {
        self.shutdown_inner();
    }
}

async fn accept_loop<B: InputBackend + Send + 'static>(
    endpoint: Endpoint,
    shared: Arc<SharedState<B>>,
) {
    loop {
        tokio::select! {
            _ = shared.stop_notify.notified() => break,
            incoming = endpoint.accept() => {
                let Some(incoming) = incoming else { break; };
                let shared_conn = Arc::clone(&shared);
                tokio::spawn(async move {
                    if let Ok(conn) = incoming.await {
                        handle_connection(conn, shared_conn).await;
                    }
                });
            }
        }
    }
}

fn peer_cert_fp(conn: &Connection) -> Option<[u8; CERT_FP_LEN]> {
    let certs = conn
        .peer_identity()?
        .downcast::<Vec<CertificateDer<'static>>>()
        .ok()?;
    let leaf = certs.first()?;
    Some(compute_sha256_fp(leaf))
}

async fn read_framed(
    stream: &mut RecvStream,
    buf: &mut [u8; MAX_CONTROL_FRAME_LEN],
) -> Result<usize, ()> {
    let mut len_byte = [0u8; 1];
    stream.read_exact(&mut len_byte).await.map_err(|_| ())?;
    let len = usize::from(len_byte[0]);
    if !(HEADER_LEN..=MAX_CONTROL_FRAME_LEN).contains(&len) {
        return Err(());
    }
    stream.read_exact(&mut buf[..len]).await.map_err(|_| ())?;
    Ok(len)
}

async fn write_framed(stream: &mut SendStream, payload: &[u8]) -> Result<(), ()> {
    if payload.len() > MAX_CONTROL_FRAME_LEN {
        return Err(());
    }
    let mut out = [0u8; 1 + MAX_CONTROL_FRAME_LEN];
    out[0] = payload.len() as u8;
    out[1..1 + payload.len()].copy_from_slice(payload);
    stream
        .write_all(&out[..1 + payload.len()])
        .await
        .map_err(|_| ())
}

async fn send_pair_and_close(
    send: &mut SendStream,
    conn: &Connection,
    status: PairStatus,
    sas_code: [u8; 6],
    now_us: u64,
    reason: &[u8],
) {
    let reply = encode_pair_reply(PairReply {
        status,
        sas_code,
        server_time_us: now_us,
    });
    let _ = write_framed(send, &reply).await;
    let _ = send.finish();
    let _ = tokio::time::timeout(Duration::from_millis(200), send.stopped()).await;
    tokio::time::sleep(Duration::from_millis(30)).await;
    conn.close(1u32.into(), reason);
}

async fn send_reconnect_and_close(
    send: &mut SendStream,
    conn: &Connection,
    status: ReconnectStatus,
    now_us: u64,
    reason: &[u8],
) {
    let reply = encode_reconnect_reply(ReconnectReply {
        status,
        server_time_us: now_us,
    });
    let _ = write_framed(send, &reply).await;
    let _ = send.finish();
    let _ = tokio::time::timeout(Duration::from_millis(200), send.stopped()).await;
    tokio::time::sleep(Duration::from_millis(30)).await;
    conn.close(1u32.into(), reason);
}

async fn handle_connection<B: InputBackend + Send + 'static>(
    conn: Connection,
    shared: Arc<SharedState<B>>,
) {
    let peer_addr = conn.remote_address();
    let peer_ip = peer_addr.ip();

    let Some(phone_fp) = peer_cert_fp(&conn) else {
        conn.close(1u32.into(), b"missing client cert");
        return;
    };
    let phone_fp_hex = hex_encode(&phone_fp);

    let blocked = shared
        .rate_limiter
        .lock()
        .map(|mut rl| rl.is_blocked(peer_ip, Instant::now()))
        .unwrap_or(false);

    let (mut ctrl_send, mut ctrl_recv) =
        match tokio::time::timeout(AUTH_READ_TIMEOUT, conn.accept_bi()).await {
            Ok(Ok(streams)) => streams,
            _ => {
                conn.close(1u32.into(), b"auth timeout");
                return;
            }
        };

    if blocked {
        if let Ok(mut tel) = shared.telemetry.lock() {
            tel.rate_limited_count += 1;
        }
        send_pair_and_close(
            &mut ctrl_send,
            &conn,
            PairStatus::RateLimited,
            *b"000000",
            shared.now_us(),
            b"rate limited",
        )
        .await;
        return;
    }

    let mut frame_buf = [0u8; MAX_CONTROL_FRAME_LEN];
    let frame_len = match tokio::time::timeout(
        AUTH_READ_TIMEOUT,
        read_framed(&mut ctrl_recv, &mut frame_buf),
    )
    .await
    {
        Ok(Ok(len)) => len,
        _ => {
            if let Ok(mut tel) = shared.telemetry.lock() {
                tel.malformed_dropped += 1;
            }
            conn.close(1u32.into(), b"bad auth frame");
            return;
        }
    };

    match parse_raw_version(&frame_buf[..frame_len]) {
        Ok(v) if v == PROTOCOL_VERSION => {}
        Ok(_) => {
            send_reconnect_and_close(
                &mut ctrl_send,
                &conn,
                ReconnectStatus::BadVersion,
                shared.now_us(),
                b"bad version",
            )
            .await;
            return;
        }
        Err(_) => {
            let _ = shared
                .rate_limiter
                .lock()
                .map(|mut rl| rl.record_failure(peer_ip, Instant::now()));
            if let Ok(mut tel) = shared.telemetry.lock() {
                tel.malformed_dropped += 1;
            }
            conn.close(1u32.into(), b"malformed");
            return;
        }
    }

    let client_name = match decode_control_frame(&frame_buf[..frame_len]) {
        Ok(ControlFrame::PairRequest(req)) => {
            let now = Instant::now();
            let token_result = shared
                .pairing_session
                .lock()
                .map(|mut slot| match slot.as_mut() {
                    Some(sess) => sess.consume(&req.token, now),
                    None => Err(TokenError::ExpiredOrClosed),
                })
                .unwrap_or(Err(TokenError::ExpiredOrClosed));

            match token_result {
                Err(TokenError::ExpiredOrClosed) => {
                    shared.close_pairing_flag();
                    if let Ok(mut tel) = shared.telemetry.lock() {
                        tel.auth_failures += 1;
                    }
                    send_pair_and_close(
                        &mut ctrl_send,
                        &conn,
                        PairStatus::ExpiredToken,
                        *b"000000",
                        shared.now_us(),
                        b"expired token",
                    )
                    .await;
                    return;
                }
                Err(TokenError::AlreadyUsedOrInvalid) => {
                    let locked = shared
                        .rate_limiter
                        .lock()
                        .map(|mut rl| rl.record_failure(peer_ip, now))
                        .unwrap_or(false);
                    if let Ok(mut tel) = shared.telemetry.lock() {
                        tel.auth_failures += 1;
                        if locked {
                            tel.rate_limited_count += 1;
                        }
                    }
                    let status = if locked {
                        PairStatus::RateLimited
                    } else {
                        PairStatus::InvalidToken
                    };
                    send_pair_and_close(
                        &mut ctrl_send,
                        &conn,
                        status,
                        *b"000000",
                        shared.now_us(),
                        b"invalid token",
                    )
                    .await;
                    return;
                }
                Ok(()) => {}
            }

            // Single-use token verified — close pairing window immediately so
            // no other unknown device can connect during the approval prompt.
            shared.close_pairing_flag();

            // Check single pending popup slot.
            let sas_raw = compute_sas_code(&shared.pc_fp, &phone_fp);
            let sas_pretty = format_sas_code(&sas_raw);
            let (tx, rx) = oneshot::channel::<bool>();
            let inserted = shared
                .pending_approval
                .lock()
                .map(|mut g| {
                    if g.is_some() {
                        return false;
                    }
                    *g = Some(ApprovalSlot {
                        info: PendingApproval {
                            phone_name: req.phone_name.clone(),
                            phone_fp_short: format_short_fp(&phone_fp_hex),
                            sas_code: sas_pretty.clone(),
                            peer_addr: peer_addr.to_string(),
                        },
                        tx,
                    });
                    true
                })
                .unwrap_or(false);

            if !inserted {
                send_pair_and_close(
                    &mut ctrl_send,
                    &conn,
                    PairStatus::Busy,
                    *b"000000",
                    shared.now_us(),
                    b"approval busy",
                )
                .await;
                return;
            }

            let pending_reply = encode_pair_reply(PairReply {
                status: PairStatus::PendingApproval,
                sas_code: sas_raw,
                server_time_us: shared.now_us(),
            });
            if write_framed(&mut ctrl_send, &pending_reply).await.is_err() {
                if let Ok(mut g) = shared.pending_approval.lock() {
                    *g = None;
                }
                return;
            }

            let approved = tokio::select! {
                res = tokio::time::timeout(APPROVAL_TIMEOUT, rx) => matches!(res, Ok(Ok(true))),
                _ = shared.stop_notify.notified() => false,
            };
            if let Ok(mut g) = shared.pending_approval.lock() {
                *g = None;
            }

            if !approved {
                send_pair_and_close(
                    &mut ctrl_send,
                    &conn,
                    PairStatus::Denied,
                    sas_raw,
                    shared.now_us(),
                    b"denied",
                )
                .await;
                return;
            }

            let saved_name = shared
                .trust_store
                .lock()
                .ok()
                .and_then(|mut s| s.add_or_update(&req.phone_name, &phone_fp_hex).ok())
                .map(|d| d.name)
                .unwrap_or(req.phone_name);

            if let Ok(mut rl) = shared.rate_limiter.lock() {
                rl.record_success(peer_ip);
            }

            let ok_reply = encode_pair_reply(PairReply {
                status: PairStatus::Approved,
                sas_code: sas_raw,
                server_time_us: shared.now_us(),
            });
            if write_framed(&mut ctrl_send, &ok_reply).await.is_err() {
                return;
            }
            saved_name
        }
        Ok(ControlFrame::ReconnectHello(_)) => {
            let approved_name = shared.trust_store.lock().ok().and_then(|mut s| {
                if s.contains_fp(&phone_fp) {
                    s.touch_last_seen(&phone_fp_hex);
                    s.device_name_for_fp(&phone_fp_hex)
                } else {
                    None
                }
            });
            let Some(name) = approved_name else {
                send_reconnect_and_close(
                    &mut ctrl_send,
                    &conn,
                    ReconnectStatus::Revoked,
                    shared.now_us(),
                    b"revoked",
                )
                .await;
                return;
            };

            if shared
                .client_active
                .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
                .is_err()
            {
                send_reconnect_and_close(
                    &mut ctrl_send,
                    &conn,
                    ReconnectStatus::Busy,
                    shared.now_us(),
                    b"busy",
                )
                .await;
                return;
            }

            let ok_reply = encode_reconnect_reply(ReconnectReply {
                status: ReconnectStatus::Accepted,
                server_time_us: shared.now_us(),
            });
            if write_framed(&mut ctrl_send, &ok_reply).await.is_err() {
                cleanup_client(&shared);
                return;
            }
            // Active slot already acquired above; enter session directly below.
            run_active_session(
                conn,
                ctrl_send,
                ctrl_recv,
                shared,
                name,
                phone_fp_hex,
                peer_addr,
            )
            .await;
            return;
        }
        _ => {
            if let Ok(mut tel) = shared.telemetry.lock() {
                tel.malformed_dropped += 1;
            }
            conn.close(1u32.into(), b"unexpected frame");
            return;
        }
    };

    // For a newly paired phone, acquire the active control slot now.
    if shared
        .client_active
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        conn.close(5u32.into(), b"busy");
        return;
    }

    run_active_session(
        conn,
        ctrl_send,
        ctrl_recv,
        shared,
        client_name,
        phone_fp_hex,
        peer_addr,
    )
    .await;
}

async fn run_active_session<B: InputBackend + Send + 'static>(
    conn: Connection,
    mut ctrl_send: SendStream,
    mut ctrl_recv: RecvStream,
    shared: Arc<SharedState<B>>,
    client_name: String,
    phone_fp_hex: String,
    peer_addr: SocketAddr,
) {
    let my_session_gen = shared.active_session_gen.fetch_add(1, Ordering::SeqCst) + 1;

    if let Ok(mut tracker) = shared.tracker.lock() {
        tracker.reset();
    }
    if let Ok(mut stracker) = shared.scroll_tracker.lock() {
        stracker.reset();
    }
    if let Ok(mut tr) = shared.blender_orbit_tracker.lock() {
        tr.reset();
    }
    if let Ok(mut tr) = shared.blender_pan_tracker.lock() {
        tr.reset();
    }
    if let Ok(mut tr) = shared.blender_zoom_tracker.lock() {
        tr.reset();
    }
    if let Ok(mut tr) = shared.blender_xform_tracker.lock() {
        tr.reset();
    }
    if let Ok(mut seq) = shared.gamepad_seq.lock() {
        *seq = None;
    }
    if let Ok(mut live) = shared.gamepad_live.lock() {
        *live = LiveGamepadSnapshot::default();
    }
    if let Ok(mut fp) = shared.active_client_fp.lock() {
        *fp = Some(phone_fp_hex.clone());
    }
    if let Ok(mut tel) = shared.telemetry.lock() {
        tel.connected = true;
        tel.client_name = Some(client_name);
        tel.client_addr = Some(peer_addr.to_string());
        tel.client_fp_short = Some(format_short_fp(&phone_fp_hex));
    }

    let last_hb = Arc::new(Mutex::new(Instant::now()));
    let conn_done = Arc::new(Notify::new());

    // Stream A task: dedicated heartbeat + ping/pong.
    let ctrl_shared = Arc::clone(&shared);
    let ctrl_hb = Arc::clone(&last_hb);
    let ctrl_done = Arc::clone(&conn_done);
    let ctrl_task = tokio::spawn(async move {
        let mut buf = [0u8; MAX_CONTROL_FRAME_LEN];
        loop {
            let Ok(len) = read_framed(&mut ctrl_recv, &mut buf).await else {
                break;
            };
            let t2 = ctrl_shared.now_us();
            match decode_control_frame(&buf[..len]) {
                Ok(ControlFrame::Heartbeat) => {
                    if let Ok(mut hb) = ctrl_hb.lock() {
                        *hb = Instant::now();
                    }
                }
                Ok(ControlFrame::Ping(ping)) => {
                    if let Ok(mut hb) = ctrl_hb.lock() {
                        *hb = Instant::now();
                    }
                    let t3 = ctrl_shared.now_us();
                    let pong = encode_pong(PongMsg {
                        ping_id: ping.ping_id,
                        t1_client_send_us: ping.t1_client_send_us,
                        t2_pc_recv_us: t2,
                        t3_pc_send_us: t3,
                    });
                    if write_framed(&mut ctrl_send, &pong).await.is_err() {
                        break;
                    }
                }
                Ok(ControlFrame::Bye) => break,
                _ => {
                    if let Ok(mut tel) = ctrl_shared.telemetry.lock() {
                        tel.malformed_dropped += 1;
                    }
                }
            }
        }
        ctrl_done.notify_waiters();
    });

    // Stream B task: reliable discrete events (PointerEnd, MouseButton).
    let ev_conn = conn.clone();
    let ev_shared = Arc::clone(&shared);
    let ev_done = Arc::clone(&conn_done);
    let ev_task = tokio::spawn(async move {
        if let Ok((_send, mut recv)) = ev_conn.accept_bi().await {
            let mut buf = [0u8; MAX_CONTROL_FRAME_LEN];
            while let Ok(len) = read_framed(&mut recv, &mut buf).await {
                if ev_shared.active_session_gen.load(Ordering::SeqCst) != my_session_gen {
                    break;
                }
                match decode_event_frame(&buf[..len]) {
                    Ok(EventFrame::PointerEnd(end)) => {
                        let t_recv = ev_shared.now_us();
                        if ev_shared.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        let update = ev_shared
                            .tracker
                            .lock()
                            .map(|mut tr| tr.apply_end(end))
                            .unwrap_or(TrackerUpdate::Ignored);
                        if let TrackerUpdate::Move { dx, dy } = update {
                            if let Ok(mut backend) = ev_shared.backend.lock() {
                                backend.move_pointer(dx, dy);
                            }
                            let elapsed = ev_shared.now_us().saturating_sub(t_recv);
                            if let Ok(mut stats) = ev_shared.input_stats.lock() {
                                stats.push(elapsed);
                            }
                        }
                    }
                    Ok(EventFrame::MouseButton(btn)) => {
                        if ev_shared.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        let mapped = match btn.button {
                            MouseBtn::Left => InputMouseButton::Left,
                            MouseBtn::Right => InputMouseButton::Right,
                        };
                        if let Ok(mut backend) = ev_shared.backend.lock() {
                            backend.set_mouse_button(mapped, btn.down);
                        }
                    }
                    Ok(EventFrame::ScrollEnd(end)) => {
                        if ev_shared.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        let update = ev_shared
                            .scroll_tracker
                            .lock()
                            .map(|mut tr| tr.apply_end(end))
                            .unwrap_or(TrackerUpdate::Ignored);
                        if let TrackerUpdate::Move { dx, dy } = update
                            && let Ok(mut backend) = ev_shared.backend.lock()
                        {
                            backend.scroll(dx, dy);
                        }
                    }
                    Ok(EventFrame::KeyEvent(ke)) => {
                        if ev_shared.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        let mapped = map_input_key(ke.key);
                        if let Ok(mut backend) = ev_shared.backend.lock() {
                            backend.set_key(mapped, ke.down);
                        }
                    }
                    Ok(EventFrame::UnicodeText(text)) => {
                        if ev_shared.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        // Never log typed Unicode text.
                        if let Ok(mut backend) = ev_shared.backend.lock() {
                            backend.type_unicode(&text);
                        }
                    }
                    Ok(EventFrame::MediaKey(action)) => {
                        if ev_shared.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        let mapped = map_media_key(action);
                        if let Ok(mut backend) = ev_shared.backend.lock() {
                            backend.media_key(mapped);
                        }
                    }
                    Ok(EventFrame::ZoomStep(delta)) => {
                        if ev_shared.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        if let Ok(mut backend) = ev_shared.backend.lock() {
                            backend.zoom(delta);
                        }
                    }
                    Ok(EventFrame::DeckTrigger(trig)) => {
                        if ev_shared.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        handle_deck_trigger(&ev_shared, trig);
                    }
                    Ok(EventFrame::BlenderCommand(cmd)) => {
                        if ev_shared.paused.load(Ordering::Relaxed) {
                            continue;
                        }
                        if (cmd.cmd == touch_deck_protocol::BlenderCmd::TransformEnd
                            || cmd.cmd == touch_deck_protocol::BlenderCmd::TransformCancel)
                            && let Ok(mut tr) = ev_shared.blender_xform_tracker.lock()
                        {
                            tr.reset();
                        }
                        if let Ok(g) = ev_shared.blender_bridge.lock()
                            && let Some(ref br) = *g
                        {
                            br.send_cmd(cmd);
                        }
                    }
                    Ok(EventFrame::GamepadStateReliable(gp_msg)) => {
                        apply_gamepad_state(&ev_shared, gp_msg, true);
                    }
                    Ok(EventFrame::PenStateReliable(pen_msg)) => {
                        apply_pen_state(&ev_shared, pen_msg, true);
                    }
                    Ok(EventFrame::Bye) => break,
                    Err(_) => {
                        if let Ok(mut tel) = ev_shared.telemetry.lock() {
                            tel.malformed_dropped += 1;
                        }
                    }
                }
            }
            ev_done.notify_waiters();
        }
    });

    // Hot path: datagram reader (no logging, no heap allocation per packet).
    let dg_conn = conn.clone();
    let dg_shared = Arc::clone(&shared);
    let dg_task = tokio::spawn(async move {
        let mut count: u64 = 0;
        while let Ok(datagram) = dg_conn.read_datagram().await {
            if dg_shared.active_session_gen.load(Ordering::SeqCst) != my_session_gen {
                break;
            }
            if datagram.len() > MAX_DATAGRAM_LEN {
                if let Ok(mut tel) = dg_shared.telemetry.lock() {
                    tel.malformed_dropped += 1;
                }
                continue;
            }
            let Ok(frame) = decode_datagram(&datagram) else {
                if let Ok(mut tel) = dg_shared.telemetry.lock() {
                    tel.malformed_dropped += 1;
                }
                continue;
            };
            let t_recv = dg_shared.now_us();
            dg_shared.last_input_us.store(t_recv, Ordering::Relaxed);
            count += 1;
            if dg_shared.paused.load(Ordering::Relaxed) {
                continue;
            }
            match frame {
                DatagramFrame::PointerMove(msg) => {
                    let update = match dg_shared.tracker.lock() {
                        Ok(mut tr) => tr.apply_move(msg),
                        Err(_) => TrackerUpdate::Ignored,
                    };
                    if let TrackerUpdate::Move { dx, dy } = update {
                        if let Ok(mut backend) = dg_shared.backend.lock() {
                            backend.move_pointer(dx, dy);
                        }
                        let elapsed = dg_shared.now_us().saturating_sub(t_recv);
                        if let Ok(mut stats) = dg_shared.input_stats.lock() {
                            stats.push(elapsed);
                        }
                    }
                }
                DatagramFrame::ScrollMove(msg) => {
                    let update = match dg_shared.scroll_tracker.lock() {
                        Ok(mut tr) => tr.apply_move(msg),
                        Err(_) => TrackerUpdate::Ignored,
                    };
                    if let TrackerUpdate::Move { dx, dy } = update
                        && let Ok(mut backend) = dg_shared.backend.lock()
                    {
                        backend.scroll(dx, dy);
                    }
                }
                DatagramFrame::BlenderNav(nav) => {
                    let tr_slot = match nav.kind {
                        BlenderNavKind::Orbit => &dg_shared.blender_orbit_tracker,
                        BlenderNavKind::Pan => &dg_shared.blender_pan_tracker,
                        BlenderNavKind::Zoom => &dg_shared.blender_zoom_tracker,
                        BlenderNavKind::Transform => &dg_shared.blender_xform_tracker,
                    };
                    let update = match tr_slot.lock() {
                        Ok(mut tr) => tr.apply_move(PointerMove {
                            epoch: nav.epoch,
                            seq: nav.seq,
                            total_dx: nav.total_a,
                            total_dy: nav.total_b,
                            client_send_us: 0,
                        }),
                        Err(_) => TrackerUpdate::Ignored,
                    };
                    if let TrackerUpdate::Move { dx, dy } = update
                        && let Ok(g) = dg_shared.blender_bridge.lock()
                        && let Some(ref br) = *g
                    {
                        br.send_nav_delta(nav.kind, dx, dy);
                    }
                }
                DatagramFrame::GamepadState(gp_msg) => {
                    apply_gamepad_state(&dg_shared, gp_msg, false);
                }
                DatagramFrame::PenState(pen_msg) => {
                    apply_pen_state(&dg_shared, pen_msg, false);
                }
            }
            if count & 0x0F == 0
                && let Ok(mut tel) = dg_shared.telemetry.lock()
            {
                tel.packets_received += 16;
            }
        }
        let rem = count & 0x0F;
        if rem > 0
            && let Ok(mut tel) = dg_shared.telemetry.lock()
        {
            tel.packets_received += rem;
        }
    });

    // Stream C + Stream D server-initiated task (strictly ordered so client
    // `accept_bi()` #1 is always Stream C and #2 is always Stream D).
    let sync_conn = conn.clone();
    let sync_shared = Arc::clone(&shared);
    let mut sync_rx = shared.sync_tx.subscribe();
    let sync_task = tokio::spawn(async move {
        let Ok((mut sync_send, _sync_recv)) = sync_conn.open_bi().await else {
            return;
        };
        if let Some(initial) = sync_shared.snapshot_frame()
            && sync_send.write_all(&initial).await.is_err()
        {
            return;
        }
        let bl_state = sync_shared
            .blender_bridge
            .lock()
            .ok()
            .and_then(|g| g.as_ref().map(|b| b.current_state()))
            .unwrap_or_default();
        if let Ok(bl_frame) =
            encode_deck_sync_msg(&PhoneDeckSyncMsg::BlenderState { state: bl_state })
            && sync_send.write_all(&bl_frame).await.is_err()
        {
            return;
        }
        // Open low-priority Stream D after Stream C's initial frame is written.
        if let Ok((mut xfer_send, xfer_recv)) = sync_conn.open_bi().await {
            let _ = xfer_send.set_priority(STREAM_D_PRIORITY);
            if xfer_send.write_all(&[STREAM_D_ROLE_BYTE]).await.is_ok()
                && let Ok(mgr) = sync_shared.transfer.lock().map(|g| Arc::clone(&g))
            {
                tokio::spawn(mgr.run_stream(xfer_send, xfer_recv));
            }
        }
        loop {
            match sync_rx.recv().await {
                Ok(frame) => {
                    if sync_send.write_all(&frame).await.is_err() {
                        break;
                    }
                }
                Err(broadcast::error::RecvError::Lagged(_)) => {
                    if let Some(fresh) = sync_shared.snapshot_frame()
                        && sync_send.write_all(&fresh).await.is_err()
                    {
                        break;
                    }
                }
                Err(broadcast::error::RecvError::Closed) => break,
            }
        }
    });

    // Rumble feedback task: polls game vibration updates and pushes changes over Stream C.
    let rumble_shared = Arc::clone(&shared);
    let rumble_task = tokio::spawn(async move {
        let mut tick = tokio::time::interval(Duration::from_millis(40));
        let mut last_sent = RumbleState::default();
        loop {
            tick.tick().await;
            if rumble_shared.active_session_gen.load(Ordering::SeqCst) != my_session_gen {
                break;
            }
            let next = if rumble_shared.paused.load(Ordering::Relaxed) {
                if last_sent != RumbleState::default() {
                    Some(RumbleState::default())
                } else {
                    None
                }
            } else if let Ok(mut gp) = rumble_shared.gamepad.lock() {
                if !gp.is_active() {
                    if last_sent != RumbleState::default() {
                        Some(RumbleState::default())
                    } else {
                        None
                    }
                } else {
                    gp.poll_rumble()
                }
            } else {
                None
            };
            if let Some(r) = next
                && r != last_sent
            {
                last_sent = r;
                if let Ok(frame) = encode_deck_sync_msg(&PhoneDeckSyncMsg::GamepadRumble {
                    large_motor: r.large_motor,
                    small_motor: r.small_motor,
                }) {
                    let _ = rumble_shared.sync_tx.send(frame);
                }
            }
        }
    });

    // Heartbeat watchdog + manual disconnect / revoke / stop listener.
    let mut tick = tokio::time::interval(WATCHDOG_INTERVAL);
    loop {
        if shared.active_session_gen.load(Ordering::SeqCst) != my_session_gen
            || shared.shutdown.load(Ordering::SeqCst)
        {
            break;
        }
        tokio::select! {
            _ = tick.tick() => {
                let stale = last_hb
                    .lock()
                    .map(|t| t.elapsed() > HEARTBEAT_TIMEOUT)
                    .unwrap_or(true);
                if stale {
                    break;
                }
            }
            _ = conn_done.notified() => break,
            _ = shared.disconnect_notify.notified() => break,
            _ = shared.stop_notify.notified() => break,
        }
    }

    conn.close(0u32.into(), b"session ended");
    ctrl_task.abort();
    ev_task.abort();
    dg_task.abort();
    sync_task.abort();
    rumble_task.abort();
    cleanup_client(&shared);
}

fn apply_gamepad_state<B: InputBackend + Send + 'static>(
    shared: &Arc<SharedState<B>>,
    msg: GamepadStateMsg,
    is_reliable: bool,
) {
    if shared.paused.load(Ordering::Relaxed) {
        return;
    }
    let state = GamepadState {
        buttons: msg.buttons,
        left_trigger: msg.left_trigger,
        right_trigger: msg.right_trigger,
        left_x: msg.left_x,
        left_y: msg.left_y,
        right_x: msg.right_x,
        right_y: msg.right_y,
    };
    let should_apply = {
        let Ok(mut last_guard) = shared.gamepad_seq.lock() else {
            return;
        };
        if is_reliable && state.is_neutral() && msg.seq == 0 {
            *last_guard = None;
            true
        } else if let Some(last) = *last_guard {
            let diff = msg.seq.wrapping_sub(last);
            if diff == 0 || diff >= 0x8000_0000 {
                if let Ok(mut tel) = shared.telemetry.lock() {
                    tel.ignored_stale += 1;
                }
                false
            } else {
                *last_guard = Some(msg.seq);
                true
            }
        } else {
            *last_guard = Some(msg.seq);
            true
        }
    };
    if !should_apply {
        return;
    }
    if let Ok(mut live) = shared.gamepad_live.lock() {
        *live = LiveGamepadSnapshot {
            buttons: msg.buttons,
            left_trigger: msg.left_trigger,
            right_trigger: msg.right_trigger,
            left_x: msg.left_x,
            left_y: msg.left_y,
            right_x: msg.right_x,
            right_y: msg.right_y,
            tilt_active: (msg.flags & touch_deck_protocol::GP_FLAG_TILT_ACTIVE) != 0,
            seq: msg.seq,
        };
    }
    if let Ok(mut gp) = shared.gamepad.lock() {
        if is_reliable && state.is_neutral() && msg.seq == 0 {
            gp.reset();
        } else {
            gp.set_state(state);
        }
    }
}

fn apply_pen_state<B: InputBackend + Send + 'static>(
    shared: &Arc<SharedState<B>>,
    msg: PenStateMsg,
    is_reliable: bool,
) {
    if shared.paused.load(Ordering::Relaxed) {
        return;
    }
    let in_range = (msg.flags & PEN_BTN_IN_RANGE) != 0;
    let in_contact = (msg.flags & PEN_BTN_IN_CONTACT) != 0;
    let is_neutral_reset = is_reliable && !in_range && !in_contact && msg.seq == 0;

    let should_apply = {
        let Ok(mut last_guard) = shared.pen_seq.lock() else {
            return;
        };
        if is_neutral_reset {
            *last_guard = None;
            true
        } else if let Some(last) = *last_guard {
            let diff = msg.seq.wrapping_sub(last);
            if diff == 0 || diff >= 0x8000_0000 {
                if let Ok(mut tel) = shared.telemetry.lock() {
                    tel.ignored_stale += 1;
                }
                false
            } else {
                *last_guard = Some(msg.seq);
                true
            }
        } else {
            *last_guard = Some(msg.seq);
            true
        }
    };
    if !should_apply {
        return;
    }

    let mode = shared
        .pen_region_mode
        .lock()
        .map(|m| *m)
        .unwrap_or(PenRegionMode::PrimaryMonitor);
    let lock_aspect = shared.pen_aspect_lock.load(Ordering::Relaxed);

    if let Ok(mut pen) = shared.pen.lock() {
        if is_neutral_reset {
            pen.reset();
            shared.pen_active.store(false, Ordering::Relaxed);
        } else {
            let rect = pen.region_rect(mode);
            // Phone sends coords normalized inside its own aspect guide (16:9).
            let (x_px, y_px) = map_pen_to_pixels(msg.x, msg.y, rect, 16.0 / 9.0, lock_aspect);
            let state = PenState {
                in_range: in_range || in_contact,
                in_contact,
                barrel: (msg.flags & PEN_BTN_BARREL) != 0,
                eraser: (msg.flags & PEN_BTN_ERASER) != 0,
                x_px,
                y_px,
                pressure: msg.pressure,
                tilt_x: msg.tilt_x,
                tilt_y: msg.tilt_y,
            };
            let _ = pen.apply(state);
            shared
                .pen_active
                .store(in_range || in_contact, Ordering::Relaxed);
        }
    }
}

fn cleanup_client<B: InputBackend + Send + 'static>(shared: &Arc<SharedState<B>>) {
    shared.seq_cancel_gen.fetch_add(1, Ordering::SeqCst);
    shared.release_all_now();
    if let Ok(mut seq) = shared.gamepad_seq.lock() {
        *seq = None;
    }
    if let Ok(mut live) = shared.gamepad_live.lock() {
        *live = LiveGamepadSnapshot::default();
    }
    if let Ok(g) = shared.blender_bridge.lock()
        && let Some(ref br) = *g
    {
        br.cancel_transform();
    }
    if let Ok(mut fp) = shared.active_client_fp.lock() {
        *fp = None;
    }
    if let Ok(mgr) = shared.transfer.lock().map(|g| Arc::clone(&g)) {
        mgr.cleanup_on_disconnect();
    }
    shared.client_active.store(false, Ordering::SeqCst);
    if let Ok(mut tel) = shared.telemetry.lock() {
        tel.connected = false;
        tel.client_name = None;
        tel.client_addr = None;
        tel.client_fp_short = None;
    }
}

fn tap_combo<B: InputBackend>(backend: &mut B, mods: &[VirtualKey], key: VirtualKey) {
    for &m in mods {
        backend.set_key(map_input_key(m), true);
    }
    backend.set_key(map_input_key(key), true);
    backend.set_key(map_input_key(key), false);
    for &m in mods.iter().rev() {
        backend.set_key(map_input_key(m), false);
    }
}

fn handle_deck_trigger<B: InputBackend + Send + 'static>(
    shared: &Arc<SharedState<B>>,
    trig: DeckTriggerMsg,
) {
    let found = shared
        .deck_store
        .lock()
        .ok()
        .and_then(|s| s.find_control(&trig.deck_id, &trig.control_id));
    let Some((approved, control)) = found else {
        if let Ok(mut tel) = shared.telemetry.lock() {
            tel.malformed_dropped += 1;
        }
        return;
    };

    match control.action {
        DeckAction::KeyCombo { mods, key } => {
            if let Ok(mut backend) = shared.backend.lock() {
                match trig.phase {
                    TriggerPhase::Down => {
                        for &m in &mods {
                            backend.set_key(map_input_key(m), true);
                        }
                        backend.set_key(map_input_key(key), true);
                    }
                    TriggerPhase::Up => {
                        backend.set_key(map_input_key(key), false);
                        for &m in mods.iter().rev() {
                            backend.set_key(map_input_key(m), false);
                        }
                    }
                    _ => tap_combo(&mut *backend, &mods, key),
                }
            }
        }
        DeckAction::KeySequence { steps } => {
            if !approved {
                if let Ok(mut tel) = shared.telemetry.lock() {
                    tel.malformed_dropped += 1;
                }
                return;
            }
            let seq_shared = Arc::clone(shared);
            let cancel_gen = shared.seq_cancel_gen.load(Ordering::SeqCst);
            tokio::spawn(async move {
                for step in steps {
                    if seq_shared.seq_cancel_gen.load(Ordering::SeqCst) != cancel_gen
                        || seq_shared.paused.load(Ordering::Relaxed)
                    {
                        // Do NOT call release_all_now() late here: pause/disconnect
                        // already released everything immediately when cancelling.
                        break;
                    }
                    if let Ok(mut backend) = seq_shared.backend.lock() {
                        tap_combo(&mut *backend, &step.mods, step.key);
                    }
                    if step.delay_ms > 0 {
                        tokio::time::sleep(Duration::from_millis(u64::from(step.delay_ms))).await;
                    }
                }
            });
        }
        DeckAction::Media { action } => {
            let mapped = map_media_key(action);
            if let Ok(mut backend) = shared.backend.lock() {
                backend.media_key(mapped);
            }
        }
        DeckAction::DialStep { step, .. } => {
            let steps = trig.value.clamp(-10, 10);
            if steps == 0 {
                return;
            }
            if let Ok(mut backend) = shared.backend.lock() {
                match step {
                    DialStepMode::ScrollVertical => {
                        backend.scroll(0, i32::from(steps) * 120);
                    }
                    DialStepMode::Zoom => {
                        backend.zoom(steps * 120);
                    }
                    DialStepMode::Volume => {
                        let act = if steps > 0 {
                            InputMediaKey::VolumeUp
                        } else {
                            InputMediaKey::VolumeDown
                        };
                        for _ in 0..steps.unsigned_abs() {
                            backend.media_key(act);
                        }
                    }
                    DialStepMode::KeyPair {
                        dec_mods,
                        dec_key,
                        inc_mods,
                        inc_key,
                    } => {
                        let (mods, key) = if steps > 0 {
                            (&inc_mods, inc_key)
                        } else {
                            (&dec_mods, dec_key)
                        };
                        for _ in 0..steps.unsigned_abs() {
                            tap_combo(&mut *backend, mods, key);
                        }
                    }
                }
            }
        }
        DeckAction::OpenApp { exe_path, .. } => {
            if !approved {
                if let Ok(mut tel) = shared.telemetry.lock() {
                    tel.malformed_dropped += 1;
                }
                return;
            }
            let handler = Arc::clone(&shared.launch_handler);
            let err_shared = Arc::clone(shared);
            let target = LaunchTarget::App { exe_path };
            tokio::task::spawn_blocking(move || {
                if let Err(e) = handler(&target)
                    && let Ok(mut slot) = err_shared.last_launch_error.lock()
                {
                    *slot = Some(e);
                }
            });
        }
        DeckAction::OpenUrl { url, .. } => {
            if !approved {
                if let Ok(mut tel) = shared.telemetry.lock() {
                    tel.malformed_dropped += 1;
                }
                return;
            }
            let handler = Arc::clone(&shared.launch_handler);
            let err_shared = Arc::clone(shared);
            let target = LaunchTarget::Url { url };
            tokio::task::spawn_blocking(move || {
                if let Err(e) = handler(&target)
                    && let Ok(mut slot) = err_shared.last_launch_error.lock()
                {
                    *slot = Some(e);
                }
            });
        }
    }
}

fn map_input_key(key: VirtualKey) -> InputKey {
    match key {
        VirtualKey::Ctrl => InputKey::Ctrl,
        VirtualKey::Shift => InputKey::Shift,
        VirtualKey::Alt => InputKey::Alt,
        VirtualKey::Win => InputKey::Win,
        VirtualKey::Enter => InputKey::Enter,
        VirtualKey::Backspace => InputKey::Backspace,
        VirtualKey::Tab => InputKey::Tab,
        VirtualKey::Escape => InputKey::Escape,
        VirtualKey::Delete => InputKey::Delete,
        VirtualKey::Space => InputKey::Space,
        VirtualKey::Home => InputKey::Home,
        VirtualKey::End => InputKey::End,
        VirtualKey::PageUp => InputKey::PageUp,
        VirtualKey::PageDown => InputKey::PageDown,
        VirtualKey::ArrowLeft => InputKey::ArrowLeft,
        VirtualKey::ArrowRight => InputKey::ArrowRight,
        VirtualKey::ArrowUp => InputKey::ArrowUp,
        VirtualKey::ArrowDown => InputKey::ArrowDown,
        VirtualKey::KeyA => InputKey::KeyA,
        VirtualKey::KeyB => InputKey::KeyB,
        VirtualKey::KeyC => InputKey::KeyC,
        VirtualKey::KeyD => InputKey::KeyD,
        VirtualKey::KeyE => InputKey::KeyE,
        VirtualKey::KeyF => InputKey::KeyF,
        VirtualKey::KeyG => InputKey::KeyG,
        VirtualKey::KeyH => InputKey::KeyH,
        VirtualKey::KeyI => InputKey::KeyI,
        VirtualKey::KeyJ => InputKey::KeyJ,
        VirtualKey::KeyK => InputKey::KeyK,
        VirtualKey::KeyL => InputKey::KeyL,
        VirtualKey::KeyM => InputKey::KeyM,
        VirtualKey::KeyN => InputKey::KeyN,
        VirtualKey::KeyO => InputKey::KeyO,
        VirtualKey::KeyP => InputKey::KeyP,
        VirtualKey::KeyQ => InputKey::KeyQ,
        VirtualKey::KeyR => InputKey::KeyR,
        VirtualKey::KeyS => InputKey::KeyS,
        VirtualKey::KeyT => InputKey::KeyT,
        VirtualKey::KeyU => InputKey::KeyU,
        VirtualKey::KeyV => InputKey::KeyV,
        VirtualKey::KeyW => InputKey::KeyW,
        VirtualKey::KeyX => InputKey::KeyX,
        VirtualKey::KeyY => InputKey::KeyY,
        VirtualKey::KeyZ => InputKey::KeyZ,
        VirtualKey::Digit0 => InputKey::Digit0,
        VirtualKey::Digit1 => InputKey::Digit1,
        VirtualKey::Digit2 => InputKey::Digit2,
        VirtualKey::Digit3 => InputKey::Digit3,
        VirtualKey::Digit4 => InputKey::Digit4,
        VirtualKey::Digit5 => InputKey::Digit5,
        VirtualKey::Digit6 => InputKey::Digit6,
        VirtualKey::Digit7 => InputKey::Digit7,
        VirtualKey::Digit8 => InputKey::Digit8,
        VirtualKey::Digit9 => InputKey::Digit9,
        VirtualKey::F1 => InputKey::F1,
        VirtualKey::F2 => InputKey::F2,
        VirtualKey::F3 => InputKey::F3,
        VirtualKey::F4 => InputKey::F4,
        VirtualKey::F5 => InputKey::F5,
        VirtualKey::F6 => InputKey::F6,
        VirtualKey::F7 => InputKey::F7,
        VirtualKey::F8 => InputKey::F8,
        VirtualKey::F9 => InputKey::F9,
        VirtualKey::F10 => InputKey::F10,
        VirtualKey::F11 => InputKey::F11,
        VirtualKey::F12 => InputKey::F12,
        VirtualKey::Minus => InputKey::Minus,
        VirtualKey::Equal => InputKey::Equal,
        VirtualKey::BracketLeft => InputKey::BracketLeft,
        VirtualKey::BracketRight => InputKey::BracketRight,
        VirtualKey::Backslash => InputKey::Backslash,
        VirtualKey::Semicolon => InputKey::Semicolon,
        VirtualKey::Quote => InputKey::Quote,
        VirtualKey::Comma => InputKey::Comma,
        VirtualKey::Period => InputKey::Period,
        VirtualKey::Slash => InputKey::Slash,
        VirtualKey::Backquote => InputKey::Backquote,
    }
}

fn map_media_key(action: MediaAction) -> InputMediaKey {
    match action {
        MediaAction::PlayPause => InputMediaKey::PlayPause,
        MediaAction::Next => InputMediaKey::Next,
        MediaAction::Previous => InputMediaKey::Previous,
        MediaAction::VolumeDown => InputMediaKey::VolumeDown,
        MediaAction::VolumeUp => InputMediaKey::VolumeUp,
        MediaAction::Mute => InputMediaKey::Mute,
    }
}
