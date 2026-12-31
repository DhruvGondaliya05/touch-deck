//! Touch Deck QUIC mTLS client (shared by Android via `mobile-ffi` and by
//! security loopback tests).

use crate::identity::{DeviceIdentity, format_sas_code, format_short_fp};
use crate::tls::build_client_config;
use crate::transfer::{OutgoingSource, STREAM_D_ROLE_BYTE, TransferManager, TransferSnapshot};
use quinn::{Connection, Endpoint, RecvStream, SendStream};
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::mpsc;
use touch_deck_protocol::{
    BlenderCmd, BlenderCmdMsg, BlenderNavKind, BlenderNavMsg, CERT_FP_LEN, ClockEstimator,
    ControlFrame, DeckTriggerMsg, GamepadStateMsg, HEADER_LEN, KeyEventMsg, MAX_CONTROL_FRAME_LEN,
    MAX_UNICODE_TEXT_BYTES, MediaAction, MouseBtn, MouseButtonMsg, PairRequest, PairStatus,
    PenStateMsg, PhoneDeckSyncMsg, PingMsg, PointerEnd, PointerMove, QrPayload, ReconnectHello,
    ReconnectStatus, RollingWindow, SummaryStats, TriggerPhase, VirtualKey, decode_control_frame,
    encode_blender_cmd, encode_blender_nav, encode_bye, encode_deck_trigger, encode_gamepad_state,
    encode_heartbeat, encode_key_event, encode_media_key, encode_mouse_button, encode_pair_request,
    encode_pen_state, encode_ping, encode_pointer_end, encode_pointer_move, encode_reconnect_hello,
    encode_scroll_end, encode_scroll_move, encode_unicode_text, encode_zoom_step, hex_decode_exact,
    parse_deck_sync_len,
};

pub const HEARTBEAT_INTERVAL: Duration = Duration::from_millis(500);
pub const PING_INTERVAL: Duration = Duration::from_millis(100);
const CONNECT_TIMEOUT: Duration = Duration::from_secs(5);
const APPROVAL_WAIT_TIMEOUT: Duration = Duration::from_secs(95);

#[derive(Debug, Clone)]
pub struct PairedPcInfo {
    pub pc_name: String,
    pub pc_fp_hex: String,
    pub pc_fp_short: String,
    pub last_addr: String,
}

#[derive(Debug, Clone, Default)]
pub struct ClientMetrics {
    pub connected: bool,
    pub fp_short: String,
    pub packets_sent: u64,
    pub ping_count: u64,
    pub rtt: SummaryStats,
    pub one_way_est_us: i64,
    pub one_way_uncertainty_us: u64,
    pub has_one_way: bool,
    pub last_error: Option<String>,
}

#[derive(Debug, Clone, Default)]
pub struct DeckSyncClientState {
    pub version: u64,
    pub active_deck_id: Option<String>,
    pub active_app: Option<String>,
    pub bundle_json: Option<String>,
}

#[derive(Debug, Clone, Default)]
pub struct BlenderClientState {
    pub version: u64,
    pub state_json: Option<String>,
}

#[derive(Debug, Clone, Copy, Default)]
pub struct GamepadRumbleClientState {
    pub version: u64,
    pub large_motor: u8,
    pub small_motor: u8,
}

enum OutgoingEvent {
    PointerEnd(PointerEnd),
    MouseButton(MouseButtonMsg),
    ScrollEnd(PointerEnd),
    KeyEvent(KeyEventMsg),
    UnicodeText(String),
    MediaKey(MediaAction),
    ZoomStep(i16),
    DeckTrigger(DeckTriggerMsg),
    BlenderCommand(BlenderCmdMsg),
    GamepadStateReliable(GamepadStateMsg),
    PenStateReliable(PenStateMsg),
    Bye,
}

struct ClientShared {
    epoch_start: Instant,
    connected: AtomicBool,
    packets_sent: std::sync::atomic::AtomicU64,
    rtt_window: Mutex<RollingWindow<256>>,
    clock_est: Mutex<ClockEstimator<32>>,
    last_one_way: Mutex<Option<(i64, u64)>>,
    last_error: Mutex<Option<String>>,
    deck_sync: Mutex<DeckSyncClientState>,
    blender_state: Mutex<BlenderClientState>,
    gamepad_rumble: Mutex<GamepadRumbleClientState>,
    last_input_us: Arc<AtomicU64>,
    transfer: Arc<TransferManager>,
    fp_short: String,
}

impl ClientShared {
    fn now_us(&self) -> u64 {
        self.epoch_start.elapsed().as_micros() as u64
    }
}

/// Active mTLS connection to a paired PC.
pub struct TouchDeckClient {
    conn: Connection,
    endpoint: Endpoint,
    shared: Arc<ClientShared>,
    event_tx: mpsc::UnboundedSender<OutgoingEvent>,
    tasks: Vec<tokio::task::JoinHandle<()>>,
    suppress_heartbeat: Arc<AtomicBool>,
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

async fn dial_pinned(
    identity: &DeviceIdentity,
    pc_fp: [u8; CERT_FP_LEN],
    addr: SocketAddr,
) -> Result<(Endpoint, Connection), String> {
    let client_config = build_client_config(identity, pc_fp)?;
    let mut endpoint = Endpoint::client(SocketAddr::new(IpAddr::V4(Ipv4Addr::UNSPECIFIED), 0))
        .map_err(|e| format!("failed to open UDP socket: {e}"))?;
    endpoint.set_default_client_config(client_config);

    let connecting = endpoint
        .connect(addr, "touch-deck.local")
        .map_err(|e| format!("connect failed: {e}"))?;
    let conn = tokio::time::timeout(CONNECT_TIMEOUT, connecting)
        .await
        .map_err(|_| "Timed out connecting to PC (check Wi-Fi and Windows Firewall).".to_string())?
        .map_err(|e| {
            format!("Secure handshake failed (certificate mismatch or unapproved): {e}")
        })?;
    Ok((endpoint, conn))
}

impl TouchDeckClient {
    /// Scan-and-pair flow: strictly pins the QR fingerprint, sends the 128-bit
    /// one-time token, reports the 6-digit SAS code via `on_sas_code`, and
    /// transitions directly into an active session once the owner clicks Allow.
    pub async fn pair_with_qr(
        identity: &DeviceIdentity,
        phone_name: &str,
        qr_json: &str,
        on_sas_code: impl FnOnce(String),
    ) -> Result<(Self, PairedPcInfo), String> {
        let validated = QrPayload::parse_and_validate(qr_json)
            .map_err(|e| format!("Invalid QR code: {e:?}"))?;
        let parsed = validated.payload;
        let pc_fp = validated.fp;
        let token = validated.token;
        let valid_ips = validated.ips;

        let mut last_err = String::from("Could not reach PC.");
        let mut connected_pair = None;
        for ip in valid_ips {
            let addr = SocketAddr::new(IpAddr::V4(ip), parsed.port);
            match dial_pinned(identity, pc_fp, addr).await {
                Ok((ep, conn)) => {
                    connected_pair = Some((ep, conn, addr));
                    break;
                }
                Err(e) => last_err = e,
            }
        }
        let (endpoint, conn, addr) = connected_pair.ok_or(last_err)?;

        let (mut ctrl_send, mut ctrl_recv) = conn
            .open_bi()
            .await
            .map_err(|e| format!("failed to open pairing stream: {e}"))?;

        let epoch_start = Instant::now();
        let req_bytes = encode_pair_request(&PairRequest {
            token,
            phone_name: phone_name.to_string(),
            client_send_us: epoch_start.elapsed().as_micros() as u64,
        })
        .map_err(|_| "Invalid phone name.".to_string())?;

        write_framed(&mut ctrl_send, &req_bytes)
            .await
            .map_err(|_| "Failed to send pairing request.".to_string())?;

        let mut buf = [0u8; MAX_CONTROL_FRAME_LEN];
        let len = tokio::time::timeout(CONNECT_TIMEOUT, read_framed(&mut ctrl_recv, &mut buf))
            .await
            .map_err(|_| "Timed out waiting for PC pairing reply.".to_string())?
            .map_err(|_| "PC closed connection during pairing.".to_string())?;

        let first_reply = match decode_control_frame(&buf[..len]) {
            Ok(ControlFrame::PairReply(r)) => r,
            _ => return Err("Unexpected pairing reply from PC.".to_string()),
        };

        match first_reply.status {
            PairStatus::PendingApproval => {
                on_sas_code(format_sas_code(&first_reply.sas_code));
            }
            PairStatus::InvalidToken => {
                conn.close(1u32.into(), b"invalid token");
                return Err(
                    "Pairing code invalid or already used. Click Add device on PC for a new QR."
                        .to_string(),
                );
            }
            PairStatus::ExpiredToken => {
                conn.close(1u32.into(), b"expired token");
                return Err(
                    "QR code expired (2-minute limit). Click Add device on PC for a new QR."
                        .to_string(),
                );
            }
            PairStatus::RateLimited => {
                conn.close(2u32.into(), b"rate limited");
                return Err("Too many failed pairing attempts. Wait 30 seconds.".to_string());
            }
            PairStatus::Busy => {
                conn.close(3u32.into(), b"busy");
                return Err("Another pairing request is waiting on the PC.".to_string());
            }
            PairStatus::BadVersion => {
                conn.close(4u32.into(), b"bad version");
                return Err("App version mismatch between phone and PC.".to_string());
            }
            PairStatus::Denied => {
                conn.close(5u32.into(), b"denied");
                return Err("Pairing was denied on the PC.".to_string());
            }
            PairStatus::Approved => {}
        }

        if first_reply.status == PairStatus::PendingApproval {
            let len2 =
                tokio::time::timeout(APPROVAL_WAIT_TIMEOUT, read_framed(&mut ctrl_recv, &mut buf))
                    .await
                    .map_err(|_| "Approval timed out on PC.".to_string())?
                    .map_err(|_| "Pairing canceled or PC closed connection.".to_string())?;

            let final_reply = match decode_control_frame(&buf[..len2]) {
                Ok(ControlFrame::PairReply(r)) => r,
                _ => return Err("Unexpected approval reply from PC.".to_string()),
            };
            match final_reply.status {
                PairStatus::Approved => {}
                PairStatus::Denied => {
                    conn.close(5u32.into(), b"denied");
                    return Err("Pairing was denied on the PC.".to_string());
                }
                _ => {
                    conn.close(5u32.into(), b"not approved");
                    return Err("Pairing was not approved.".to_string());
                }
            }
        }

        let pc_info = PairedPcInfo {
            pc_name: parsed.name,
            pc_fp_short: format_short_fp(&parsed.fp),
            pc_fp_hex: parsed.fp,
            last_addr: addr.to_string(),
        };
        let client = Self::start_loops(
            endpoint,
            conn,
            ctrl_send,
            ctrl_recv,
            epoch_start,
            pc_info.pc_fp_short.clone(),
        )
        .await?;
        Ok((client, pc_info))
    }

    /// Reconnect to an already-paired PC (no QR and no token).
    pub async fn reconnect(
        identity: &DeviceIdentity,
        pc_fp_hex: &str,
        server_addr: SocketAddr,
    ) -> Result<Self, String> {
        let pc_fp = hex_decode_exact::<CERT_FP_LEN>(pc_fp_hex)
            .ok_or_else(|| "Saved PC fingerprint is invalid.".to_string())?;
        let (endpoint, conn) = dial_pinned(identity, pc_fp, server_addr).await?;

        let (mut ctrl_send, mut ctrl_recv) = conn
            .open_bi()
            .await
            .map_err(|e| format!("failed to open control stream: {e}"))?;
        let epoch_start = Instant::now();
        let hello = encode_reconnect_hello(ReconnectHello {
            client_send_us: epoch_start.elapsed().as_micros() as u64,
        });
        write_framed(&mut ctrl_send, &hello)
            .await
            .map_err(|_| "Failed to send reconnect hello.".to_string())?;

        let mut buf = [0u8; MAX_CONTROL_FRAME_LEN];
        let len = tokio::time::timeout(CONNECT_TIMEOUT, read_framed(&mut ctrl_recv, &mut buf))
            .await
            .map_err(|_| "Timed out waiting for PC reply.".to_string())?
            .map_err(|_| "PC closed connection.".to_string())?;

        let reply = match decode_control_frame(&buf[..len]) {
            Ok(ControlFrame::ReconnectReply(r)) => r,
            _ => return Err("Unexpected reply from PC.".to_string()),
        };

        match reply.status {
            ReconnectStatus::Accepted => {}
            ReconnectStatus::Revoked => {
                conn.close(1u32.into(), b"revoked");
                return Err(
                    "This phone was removed on the PC. Scan a new QR code to pair again."
                        .to_string(),
                );
            }
            ReconnectStatus::Busy => {
                conn.close(2u32.into(), b"busy");
                return Err("Another phone is already connected to this PC.".to_string());
            }
            ReconnectStatus::BadVersion => {
                conn.close(3u32.into(), b"bad version");
                return Err("App version mismatch between phone and PC.".to_string());
            }
        }

        Self::start_loops(
            endpoint,
            conn,
            ctrl_send,
            ctrl_recv,
            epoch_start,
            format_short_fp(pc_fp_hex),
        )
        .await
    }

    async fn start_loops(
        endpoint: Endpoint,
        conn: Connection,
        mut ctrl_send: SendStream,
        mut ctrl_recv: RecvStream,
        epoch_start: Instant,
        fp_short: String,
    ) -> Result<Self, String> {
        let last_input_us = Arc::new(AtomicU64::new(0));
        let transfer = TransferManager::new(
            None,
            false,
            Arc::clone(&last_input_us),
            epoch_start,
            None,
            None,
        );
        let shared = Arc::new(ClientShared {
            epoch_start,
            connected: AtomicBool::new(true),
            packets_sent: std::sync::atomic::AtomicU64::new(0),
            rtt_window: Mutex::new(RollingWindow::new()),
            clock_est: Mutex::new(ClockEstimator::new()),
            last_one_way: Mutex::new(None),
            last_error: Mutex::new(None),
            deck_sync: Mutex::new(DeckSyncClientState::default()),
            blender_state: Mutex::new(BlenderClientState::default()),
            gamepad_rumble: Mutex::new(GamepadRumbleClientState::default()),
            last_input_us,
            transfer,
            fp_short,
        });

        let (mut ev_send, _ev_recv) = conn
            .open_bi()
            .await
            .map_err(|e| format!("failed to open event stream: {e}"))?;
        let (event_tx, mut event_rx) = mpsc::unbounded_channel::<OutgoingEvent>();
        let suppress_heartbeat = Arc::new(AtomicBool::new(false));

        let ev_shared = Arc::clone(&shared);
        let ev_task = tokio::spawn(async move {
            while let Some(ev) = event_rx.recv().await {
                let res = match ev {
                    OutgoingEvent::PointerEnd(end) => {
                        write_framed(&mut ev_send, &encode_pointer_end(end)).await
                    }
                    OutgoingEvent::MouseButton(btn) => {
                        write_framed(&mut ev_send, &encode_mouse_button(btn)).await
                    }
                    OutgoingEvent::ScrollEnd(end) => {
                        write_framed(&mut ev_send, &encode_scroll_end(end)).await
                    }
                    OutgoingEvent::KeyEvent(ke) => {
                        write_framed(&mut ev_send, &encode_key_event(ke)).await
                    }
                    OutgoingEvent::UnicodeText(text) => {
                        if let Ok(bytes) = encode_unicode_text(&text) {
                            write_framed(&mut ev_send, &bytes).await
                        } else {
                            Ok(())
                        }
                    }
                    OutgoingEvent::MediaKey(action) => {
                        write_framed(&mut ev_send, &encode_media_key(action)).await
                    }
                    OutgoingEvent::ZoomStep(delta) => {
                        write_framed(&mut ev_send, &encode_zoom_step(delta)).await
                    }
                    OutgoingEvent::DeckTrigger(trig) => {
                        if let Ok(bytes) = encode_deck_trigger(&trig) {
                            write_framed(&mut ev_send, &bytes).await
                        } else {
                            Ok(())
                        }
                    }
                    OutgoingEvent::BlenderCommand(cmd) => {
                        write_framed(&mut ev_send, &encode_blender_cmd(cmd)).await
                    }
                    OutgoingEvent::GamepadStateReliable(gp) => {
                        write_framed(&mut ev_send, &encode_gamepad_state(gp, true)).await
                    }
                    OutgoingEvent::PenStateReliable(pen) => {
                        write_framed(&mut ev_send, &encode_pen_state(pen, true)).await
                    }
                    OutgoingEvent::Bye => {
                        let _ = write_framed(&mut ev_send, &encode_bye()).await;
                        break;
                    }
                };
                if res.is_err() {
                    ev_shared.connected.store(false, Ordering::SeqCst);
                    break;
                }
            }
        });

        let hb_shared = Arc::clone(&shared);
        let hb_suppress = Arc::clone(&suppress_heartbeat);
        let ctrl_write_task = tokio::spawn(async move {
            let mut hb_tick = tokio::time::interval(HEARTBEAT_INTERVAL);
            let mut ping_tick = tokio::time::interval(PING_INTERVAL);
            let mut ping_id: u32 = 0;
            loop {
                tokio::select! {
                    _ = hb_tick.tick() => {
                        if hb_suppress.load(Ordering::Relaxed) {
                            continue;
                        }
                        if write_framed(&mut ctrl_send, &encode_heartbeat()).await.is_err() {
                            hb_shared.connected.store(false, Ordering::SeqCst);
                            break;
                        }
                    }
                    _ = ping_tick.tick() => {
                        if hb_suppress.load(Ordering::Relaxed) {
                            continue;
                        }
                        ping_id = ping_id.wrapping_add(1);
                        let t1 = hb_shared.now_us();
                        let ping = encode_ping(PingMsg {
                            ping_id,
                            t1_client_send_us: t1,
                        });
                        if write_framed(&mut ctrl_send, &ping).await.is_err() {
                            hb_shared.connected.store(false, Ordering::SeqCst);
                            break;
                        }
                    }
                }
            }
        });

        let rd_shared = Arc::clone(&shared);
        let ctrl_read_task = tokio::spawn(async move {
            let mut rbuf = [0u8; MAX_CONTROL_FRAME_LEN];
            while let Ok(len) = read_framed(&mut ctrl_recv, &mut rbuf).await {
                let t4 = rd_shared.now_us();
                if let Ok(ControlFrame::Pong(pong)) = decode_control_frame(&rbuf[..len])
                    && let Ok(mut est) = rd_shared.clock_est.lock()
                    && let Some(sample) = est.record(
                        pong.t1_client_send_us,
                        pong.t2_pc_recv_us,
                        pong.t3_pc_send_us,
                        t4,
                    )
                {
                    if let Ok(mut win) = rd_shared.rtt_window.lock() {
                        win.push(sample.rtt_us);
                    }
                    if let Ok(mut ow) = rd_shared.last_one_way.lock() {
                        *ow = Some(((sample.rtt_us / 2) as i64, sample.uncertainty_us));
                    }
                }
            }
            rd_shared.connected.store(false, Ordering::SeqCst);
            if let Ok(mut err) = rd_shared.last_error.lock() {
                *err = Some("Disconnected from PC.".to_string());
            }
        });

        // Stream C reader + Stream D acceptor (strictly sequential so Stream D
        // role byte `0xD4` can never collide with Stream C).
        let sync_conn = conn.clone();
        let sync_shared = Arc::clone(&shared);
        let sync_read_task = tokio::spawn(async move {
            let Ok((_s, mut sync_recv)) = sync_conn.accept_bi().await else {
                return;
            };
            let xfer_conn = sync_conn.clone();
            let xfer_mgr = Arc::clone(&sync_shared.transfer);
            let xfer_task = tokio::spawn(async move {
                if let Ok((xfer_send, mut xfer_recv)) = xfer_conn.accept_bi().await {
                    let mut marker = [0u8; 1];
                    if xfer_recv.read_exact(&mut marker).await.is_ok()
                        && marker[0] == STREAM_D_ROLE_BYTE
                    {
                        xfer_mgr.run_stream(xfer_send, xfer_recv).await;
                    }
                }
            });
            let mut len_buf = [0u8; 4];
            while sync_recv.read_exact(&mut len_buf).await.is_ok() {
                let Ok(len) = parse_deck_sync_len(len_buf) else {
                    break;
                };
                let mut payload = vec![0u8; len];
                if sync_recv.read_exact(&mut payload).await.is_err() {
                    break;
                }
                if let Ok(msg) = serde_json::from_slice::<PhoneDeckSyncMsg>(&payload) {
                    match msg {
                        PhoneDeckSyncMsg::Snapshot {
                            bundle,
                            active_deck_id,
                            active_app,
                        } => {
                            if let Ok(mut st) = sync_shared.deck_sync.lock()
                                && let Ok(json) = serde_json::to_string(&bundle)
                            {
                                st.bundle_json = Some(json);
                                st.active_deck_id = Some(active_deck_id);
                                st.active_app = active_app;
                                st.version = st.version.wrapping_add(1);
                            }
                        }
                        PhoneDeckSyncMsg::ActiveDeckChanged {
                            deck_id,
                            active_app,
                        } => {
                            if let Ok(mut st) = sync_shared.deck_sync.lock() {
                                st.active_deck_id = Some(deck_id);
                                st.active_app = active_app;
                                st.version = st.version.wrapping_add(1);
                            }
                        }
                        PhoneDeckSyncMsg::BlenderState { state } => {
                            if let Ok(mut bs) = sync_shared.blender_state.lock()
                                && let Ok(json) = serde_json::to_string(&state)
                            {
                                bs.state_json = Some(json);
                                bs.version = bs.version.wrapping_add(1);
                            }
                        }
                        PhoneDeckSyncMsg::GamepadRumble {
                            large_motor,
                            small_motor,
                        } => {
                            if let Ok(mut rs) = sync_shared.gamepad_rumble.lock() {
                                rs.large_motor = large_motor;
                                rs.small_motor = small_motor;
                                rs.version = rs.version.wrapping_add(1);
                            }
                        }
                    }
                }
            }
            xfer_task.abort();
            sync_shared.transfer.cleanup_on_disconnect();
        });

        Ok(Self {
            conn,
            endpoint,
            shared,
            event_tx,
            tasks: vec![ev_task, ctrl_write_task, ctrl_read_task, sync_read_task],
            suppress_heartbeat,
        })
    }

    pub fn fp_short(&self) -> &str {
        &self.shared.fp_short
    }

    pub fn is_connected(&self) -> bool {
        self.shared.connected.load(Ordering::Relaxed)
    }

    pub fn set_heartbeat_suppressed(&self, suppressed: bool) {
        self.suppress_heartbeat.store(suppressed, Ordering::Relaxed);
    }

    #[inline]
    pub fn send_pointer_move(&self, epoch: u32, seq: u32, total_dx: i32, total_dy: i32) {
        let now = self.shared.now_us();
        self.shared.last_input_us.store(now, Ordering::Relaxed);
        let bytes = encode_pointer_move(PointerMove {
            epoch,
            seq,
            total_dx,
            total_dy,
            client_send_us: now,
        });
        if self.conn.send_datagram(bytes.to_vec().into()).is_ok() {
            self.shared.packets_sent.fetch_add(1, Ordering::Relaxed);
        }
    }

    pub fn send_raw_datagram(&self, payload: Vec<u8>) -> Result<(), String> {
        self.conn
            .send_datagram(payload.into())
            .map_err(|e| format!("send_datagram failed: {e}"))
    }

    pub fn send_pointer_end(&self, epoch: u32, seq: u32, total_dx: i32, total_dy: i32) {
        let _ = self.event_tx.send(OutgoingEvent::PointerEnd(PointerEnd {
            epoch,
            seq,
            total_dx,
            total_dy,
            client_send_us: self.shared.now_us(),
        }));
    }

    pub fn send_mouse_button(&self, button: MouseBtn, down: bool) {
        let _ = self
            .event_tx
            .send(OutgoingEvent::MouseButton(MouseButtonMsg { button, down }));
    }

    #[inline]
    pub fn send_scroll_move(&self, epoch: u32, seq: u32, total_dx: i32, total_dy: i32) {
        let bytes = encode_scroll_move(PointerMove {
            epoch,
            seq,
            total_dx,
            total_dy,
            client_send_us: self.shared.now_us(),
        });
        let _ = self.conn.send_datagram(bytes.to_vec().into());
    }

    pub fn send_scroll_end(&self, epoch: u32, seq: u32, total_dx: i32, total_dy: i32) {
        let _ = self.event_tx.send(OutgoingEvent::ScrollEnd(PointerEnd {
            epoch,
            seq,
            total_dx,
            total_dy,
            client_send_us: self.shared.now_us(),
        }));
    }

    pub fn send_key_event(&self, key: VirtualKey, down: bool) {
        let _ = self
            .event_tx
            .send(OutgoingEvent::KeyEvent(KeyEventMsg { key, down }));
    }

    /// Safely split any UTF-8 string into valid chunks ≤ `MAX_UNICODE_TEXT_BYTES`
    /// without splitting multi-byte characters or logging text.
    pub fn send_unicode_text(&self, text: &str) {
        let mut start = 0;
        while start < text.len() {
            let mut end = (start + MAX_UNICODE_TEXT_BYTES).min(text.len());
            while end > start && !text.is_char_boundary(end) {
                end -= 1;
            }
            if end == start {
                break;
            }
            let chunk = text[start..end].replace('\0', "");
            if !chunk.is_empty() {
                let _ = self.event_tx.send(OutgoingEvent::UnicodeText(chunk));
            }
            start = end;
        }
    }

    pub fn send_media_key(&self, action: MediaAction) {
        let _ = self.event_tx.send(OutgoingEvent::MediaKey(action));
    }

    pub fn send_zoom_step(&self, delta: i16) {
        if delta != 0 {
            let _ = self.event_tx.send(OutgoingEvent::ZoomStep(delta));
        }
    }

    pub fn send_deck_trigger(
        &self,
        deck_id: &str,
        control_id: &str,
        phase: TriggerPhase,
        value: i16,
    ) {
        let _ = self
            .event_tx
            .send(OutgoingEvent::DeckTrigger(DeckTriggerMsg {
                deck_id: deck_id.to_string(),
                control_id: control_id.to_string(),
                phase,
                value,
            }));
    }

    pub fn deck_sync_state(&self) -> DeckSyncClientState {
        self.shared
            .deck_sync
            .lock()
            .map(|g| g.clone())
            .unwrap_or_default()
    }

    #[inline]
    pub fn send_blender_nav(
        &self,
        kind: BlenderNavKind,
        epoch: u32,
        seq: u32,
        total_a: i32,
        total_b: i32,
    ) {
        let bytes = encode_blender_nav(BlenderNavMsg {
            kind,
            epoch,
            seq,
            total_a,
            total_b,
        });
        let _ = self.conn.send_datagram(bytes.to_vec().into());
    }

    pub fn send_blender_command(&self, cmd: BlenderCmd, arg_i16: i16, arg_u8: u8) {
        let _ = self
            .event_tx
            .send(OutgoingEvent::BlenderCommand(BlenderCmdMsg {
                cmd,
                arg_i16,
                arg_u8,
            }));
    }

    pub fn blender_state(&self) -> BlenderClientState {
        self.shared
            .blender_state
            .lock()
            .map(|g| g.clone())
            .unwrap_or_default()
    }

    #[inline]
    pub fn send_gamepad_state(&self, msg: GamepadStateMsg) {
        let bytes = encode_gamepad_state(msg, false);
        let _ = self.conn.send_datagram(bytes.to_vec().into());
    }

    pub fn send_gamepad_state_reliable(&self, msg: GamepadStateMsg) {
        let _ = self.event_tx.send(OutgoingEvent::GamepadStateReliable(msg));
    }

    #[inline]
    pub fn send_pen_state(&self, msg: PenStateMsg) {
        let bytes = encode_pen_state(msg, false);
        let _ = self.conn.send_datagram(bytes.to_vec().into());
    }

    pub fn send_pen_state_reliable(&self, msg: PenStateMsg) {
        let _ = self.event_tx.send(OutgoingEvent::PenStateReliable(msg));
    }

    pub fn gamepad_rumble(&self) -> GamepadRumbleClientState {
        self.shared
            .gamepad_rumble
            .lock()
            .map(|g| *g)
            .unwrap_or_default()
    }

    pub fn transfer_manager(&self) -> Arc<TransferManager> {
        Arc::clone(&self.shared.transfer)
    }

    pub fn transfer_snapshot(&self) -> TransferSnapshot {
        self.shared.transfer.snapshot()
    }

    pub fn transfer_snapshot_json(&self) -> String {
        serde_json::to_string(&self.shared.transfer.snapshot()).unwrap_or_else(|_| "{}".to_string())
    }

    pub fn set_transfer_receive_dir(&self, dir: std::path::PathBuf) {
        self.shared.transfer.set_receive_dir(dir);
    }

    pub fn set_transfer_auto_accept(&self, enabled: bool) {
        self.shared.transfer.set_auto_accept(enabled);
    }

    pub fn send_clipboard_text(&self, text: &str) -> Result<(), String> {
        self.shared.transfer.send_clipboard_text(text)
    }

    pub fn request_clipboard(&self) -> Result<(), String> {
        self.shared.transfer.request_clipboard()
    }

    pub fn take_incoming_clipboard(&self) -> Option<String> {
        self.shared.transfer.take_incoming_clipboard()
    }

    pub fn offer_file(
        &self,
        source: OutgoingSource,
        display_name: &str,
        size_bytes: u64,
        mime: &str,
    ) -> Result<String, String> {
        self.shared
            .transfer
            .offer_file(source, display_name, size_bytes, mime)
    }

    pub fn respond_file_offer(&self, transfer_id: &str, accepted: bool) -> Result<(), String> {
        self.shared.transfer.respond_offer(transfer_id, accepted)
    }

    pub fn cancel_transfer(&self, transfer_id: &str) {
        self.shared.transfer.cancel_transfer(transfer_id);
    }

    pub fn mark_android_committed(&self, transfer_id: &str, display_path: String) {
        self.shared
            .transfer
            .mark_android_committed(transfer_id, display_path);
    }

    pub fn metrics(&self) -> ClientMetrics {
        let rtt = self
            .shared
            .rtt_window
            .lock()
            .map(|w| w.summary())
            .unwrap_or_default();
        let (has_ow, ow_est, ow_unc) = self
            .shared
            .last_one_way
            .lock()
            .ok()
            .and_then(|g| *g)
            .map(|(e, u)| (true, e, u))
            .unwrap_or((false, 0, 0));
        let last_error = self.shared.last_error.lock().ok().and_then(|g| g.clone());
        ClientMetrics {
            connected: self.is_connected(),
            fp_short: self.shared.fp_short.clone(),
            packets_sent: self.shared.packets_sent.load(Ordering::Relaxed),
            ping_count: rtt.count as u64,
            rtt,
            one_way_est_us: ow_est,
            one_way_uncertainty_us: ow_unc,
            has_one_way: has_ow,
            last_error,
        }
    }

    pub fn disconnect(mut self) {
        self.shutdown_inner();
    }

    fn shutdown_inner(&mut self) {
        self.shared.connected.store(false, Ordering::SeqCst);
        let _ = self.event_tx.send(OutgoingEvent::Bye);
        for task in self.tasks.drain(..) {
            task.abort();
        }
        self.conn.close(0u32.into(), b"client disconnect");
        self.endpoint.close(0u32.into(), b"client disconnect");
    }
}

impl Drop for TouchDeckClient {
    fn drop(&mut self) {
        self.shutdown_inner();
    }
}
