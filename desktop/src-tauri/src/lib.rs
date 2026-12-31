mod app_watcher;
mod clipboard;
mod hotkey;

use app_watcher::{AppWatcherHandle, list_visible_apps, safe_launch};
use hotkey::HotkeyHandle;
use serde::Serialize;
use std::net::Ipv4Addr;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use tauri::{
    Manager, RunEvent, State, WindowEvent,
    menu::{MenuBuilder, MenuItemBuilder},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
};
use tokio::runtime::Runtime;
use touch_deck_input::{
    PenRegionMode, PenTestReport, WindowsInputBackend, WindowsPenBackend,
    create_default_gamepad_backend, run_tapered_pen_test,
};
use touch_deck_net::{
    BlenderBridge, ConnectionDoctorReport, DEFAULT_BLENDER_BRIDGE_PORT, DEFAULT_PORT,
    DeckGalleryEntry, DeckStore, DoctorContext, ImportDecksResult, MdnsAdvertiser, OutgoingSource,
    PairedDevice, ServerMetrics, TouchDeckServer, TransferSnapshot, TrustStore, candidate_bind_ips,
    deck_gallery, load_or_create_pc_identity, preferred_local_ipv4, run_pc_connection_doctor,
};
use touch_deck_protocol::{DeckBundle, LaunchTarget};

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct PendingApprovalDto {
    phone_name: String,
    phone_fp_short: String,
    sas_code: String,
    peer_addr: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct PairingQrDto {
    qr_svg: String,
    qr_json: String,
    expires_in_secs: u64,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct PairedDeviceDto {
    id: String,
    name: String,
    fp_short: String,
    paired_at_unix: u64,
    last_seen_unix: u64,
}

impl From<PairedDevice> for PairedDeviceDto {
    fn from(d: PairedDevice) -> Self {
        Self {
            id: d.id,
            name: d.name,
            fp_short: touch_deck_net::format_short_fp(&d.fp_hex),
            paired_at_unix: d.paired_at_unix,
            last_seen_unix: d.last_seen_unix,
        }
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct DesktopStatus {
    running: bool,
    paused: bool,
    connected: bool,
    bind_addr: String,
    pc_name: String,
    pc_fp_short: String,
    client_name: Option<String>,
    client_addr: Option<String>,
    client_fp_short: Option<String>,
    pairing_active: bool,
    pairing_remaining_secs: u64,
    pending_approval: Option<PendingApprovalDto>,
    packets_received: u64,
    gap_count: u64,
    ignored_stale: u64,
    malformed_dropped: u64,
    auth_failures: u64,
    rate_limited_count: u64,
    release_all_calls: u64,
    input_count: usize,
    input_min_us: u64,
    input_median_us: u64,
    input_p95_us: u64,
    input_max_us: u64,
    hotkey_registered: bool,
    hotkey_error: Option<String>,
    mdns_active: bool,
    mdns_error: Option<String>,
    active_deck_id: String,
    launch_error: Option<String>,
    blender_connected: bool,
    blender_version: String,
    blender_mode: String,
    blender_workspace: String,
    blender_port: u16,
    blender_auth_failures: u64,
    gamepad_driver_name: String,
    gamepad_driver_status: String,
    gamepad_active: bool,
    gamepad_error: Option<String>,
    pen_active: bool,
    pen_region_mode: String,
    pen_aspect_lock: bool,
    devices: Vec<PairedDeviceDto>,
}

impl DesktopStatus {
    #[allow(clippy::too_many_arguments)]
    fn from_metrics(
        m: ServerMetrics,
        hotkey: &HotkeyHandle,
        mdns_active: bool,
        mdns_error: Option<String>,
        active_deck_id: String,
        launch_error: Option<String>,
        blender_bridge: Option<&BlenderBridge>,
        devices: Vec<PairedDevice>,
    ) -> Self {
        let bl = blender_bridge.map(|b| {
            (
                b.is_connected(),
                b.port(),
                b.auth_failures(),
                b.current_state(),
            )
        });
        let (bl_conn, bl_port, bl_fails, bl_st) =
            bl.unwrap_or((false, DEFAULT_BLENDER_BRIDGE_PORT, 0, Default::default()));
        Self {
            running: m.running,
            paused: m.paused,
            connected: m.connected,
            bind_addr: m.bind_addr,
            pc_name: m.pc_name,
            pc_fp_short: m.pc_fp_short,
            client_name: m.client_name,
            client_addr: m.client_addr,
            client_fp_short: m.client_fp_short,
            pairing_active: m.pairing_active,
            pairing_remaining_secs: m.pairing_remaining_secs,
            pending_approval: m.pending_approval.map(|p| PendingApprovalDto {
                phone_name: p.phone_name,
                phone_fp_short: p.phone_fp_short,
                sas_code: p.sas_code,
                peer_addr: p.peer_addr,
            }),
            packets_received: m.packets_received,
            gap_count: m.gap_count,
            ignored_stale: m.ignored_stale,
            malformed_dropped: m.malformed_dropped,
            auth_failures: m.auth_failures,
            rate_limited_count: m.rate_limited_count,
            release_all_calls: m.release_all_calls,
            input_count: m.recv_to_input.count,
            input_min_us: m.recv_to_input.min_us,
            input_median_us: m.recv_to_input.median_us,
            input_p95_us: m.recv_to_input.p95_us,
            input_max_us: m.recv_to_input.max_us,
            hotkey_registered: hotkey.registered,
            hotkey_error: hotkey.error.clone(),
            mdns_active,
            mdns_error,
            active_deck_id,
            launch_error,
            blender_connected: bl_conn,
            blender_version: bl_st.version,
            blender_mode: bl_st.mode,
            blender_workspace: bl_st.workspace,
            blender_port: bl_port,
            blender_auth_failures: bl_fails,
            gamepad_driver_name: m.gamepad_driver_name,
            gamepad_driver_status: m.gamepad_driver_status,
            gamepad_active: m.gamepad_active,
            gamepad_error: m.gamepad_error,
            pen_active: m.pen_active,
            pen_region_mode: m.pen_region_mode,
            pen_aspect_lock: m.pen_aspect_lock,
            devices: devices.into_iter().map(Into::into).collect(),
        }
    }
}

struct AppState {
    runtime: Runtime,
    data_dir: PathBuf,
    pc_name: String,
    server: Arc<Mutex<Option<TouchDeckServer<WindowsInputBackend>>>>,
    blender_bridge: Mutex<Option<Arc<BlenderBridge>>>,
    mdns: Mutex<Option<MdnsAdvertiser>>,
    mdns_error: Mutex<Option<String>>,
    hotkey: HotkeyHandle,
    watcher: AppWatcherHandle,
}

impl AppState {
    fn decks_path(&self) -> PathBuf {
        self.data_dir.join("decks.json")
    }

    fn start_server_on(&self, ip: Ipv4Addr) -> Result<(), String> {
        self.stop_server();
        let identity = load_or_create_pc_identity(&self.data_dir, &self.pc_name)?;
        let trust_store = TrustStore::load_or_create(self.data_dir.join("devices.json"))?;
        let deck_store =
            DeckStore::load_or_create(self.decks_path()).unwrap_or_else(|_| DeckStore::in_memory());
        let launcher: touch_deck_net::LaunchHandler = Arc::new(safe_launch);

        let _guard = self.runtime.enter();
        let srv = match TouchDeckServer::start_with_decks(
            ip,
            DEFAULT_PORT,
            self.pc_name.clone(),
            identity.clone(),
            trust_store,
            deck_store,
            Arc::clone(&launcher),
            WindowsInputBackend::new(),
        ) {
            Ok(s) => s,
            Err(_) => {
                let fallback_decks = DeckStore::load_or_create(self.decks_path())
                    .unwrap_or_else(|_| DeckStore::in_memory());
                TouchDeckServer::start_with_decks(
                    ip,
                    0,
                    self.pc_name.clone(),
                    identity,
                    TrustStore::load_or_create(self.data_dir.join("devices.json"))?,
                    fallback_decks,
                    launcher,
                    WindowsInputBackend::new(),
                )?
            }
        };

        let port = srv.local_addr().port();
        let fp_hex = srv.pc_fp_hex().to_string();
        if let Ok(br_guard) = self.blender_bridge.lock()
            && let Some(ref br) = *br_guard
        {
            srv.attach_blender_bridge(Arc::clone(br));
        }
        srv.attach_gamepad_backend(create_default_gamepad_backend());
        srv.attach_pen_backend(Box::new(WindowsPenBackend::new()));
        srv.configure_transfer(
            Some(clipboard::downloads_touch_deck_dir()),
            Some(Arc::new(clipboard::write_clipboard_text)),
            Some(Arc::new(clipboard::read_clipboard_text)),
        );
        if let Ok(mut guard) = self.server.lock() {
            *guard = Some(srv);
        }

        match MdnsAdvertiser::start(&self.pc_name, ip, port, &fp_hex) {
            Ok(adv) => {
                if let Ok(mut g) = self.mdns.lock() {
                    *g = Some(adv);
                }
                if let Ok(mut e) = self.mdns_error.lock() {
                    *e = None;
                }
            }
            Err(err) => {
                if let Ok(mut e) = self.mdns_error.lock() {
                    *e = Some(err);
                }
            }
        }
        Ok(())
    }

    fn stop_server(&self) {
        if let Ok(mut g) = self.mdns.lock()
            && let Some(adv) = g.take()
        {
            adv.stop();
        }
        let existing = self.server.lock().ok().and_then(|mut g| g.take());
        if let Some(srv) = existing {
            self.runtime.block_on(srv.stop());
        }
    }

    fn status(&self) -> DesktopStatus {
        let (m, devices, active_deck_id, launch_error) = self
            .server
            .lock()
            .ok()
            .and_then(|g| {
                g.as_ref().map(|s| {
                    (
                        s.metrics(),
                        s.list_devices(),
                        s.active_deck_id(),
                        s.take_last_launch_error(),
                    )
                })
            })
            .unwrap_or_else(|| {
                let stored = TrustStore::load_or_create(self.data_dir.join("devices.json"))
                    .map(|s| s.list())
                    .unwrap_or_default();
                (
                    ServerMetrics::default(),
                    stored,
                    "desktop".to_string(),
                    None,
                )
            });
        let mdns_active = self.mdns.lock().map(|g| g.is_some()).unwrap_or(false);
        let mdns_err = self.mdns_error.lock().ok().and_then(|g| g.clone());
        let br_opt = self.blender_bridge.lock().ok().and_then(|g| g.clone());
        DesktopStatus::from_metrics(
            m,
            &self.hotkey,
            mdns_active,
            mdns_err,
            active_deck_id,
            launch_error,
            br_opt.as_deref(),
            devices,
        )
    }
}

#[tauri::command]
fn list_local_ips() -> Vec<String> {
    candidate_bind_ips()
}

#[tauri::command]
fn start_server(bind_ip: String, state: State<'_, AppState>) -> Result<DesktopStatus, String> {
    let ip: Ipv4Addr = bind_ip
        .trim()
        .parse()
        .map_err(|_| "Select a valid IPv4 address.".to_string())?;
    state.start_server_on(ip)?;
    Ok(state.status())
}

#[tauri::command]
fn stop_server(state: State<'_, AppState>) -> DesktopStatus {
    state.stop_server();
    state.status()
}

#[tauri::command]
fn start_pairing(state: State<'_, AppState>) -> Result<PairingQrDto, String> {
    let guard = state
        .server
        .lock()
        .map_err(|_| "Server lock poisoned".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "Start the server first.".to_string())?;
    let qr = srv.start_pairing()?;
    Ok(PairingQrDto {
        qr_svg: qr.qr_svg,
        qr_json: qr.qr_json,
        expires_in_secs: qr.expires_in_secs,
    })
}

#[tauri::command]
fn cancel_pairing(state: State<'_, AppState>) -> DesktopStatus {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.cancel_pairing();
    }
    state.status()
}

#[tauri::command]
fn respond_approval(allow: bool, state: State<'_, AppState>) -> DesktopStatus {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.respond_approval(allow);
    }
    state.status()
}

#[tauri::command]
fn rename_device(
    id: String,
    new_name: String,
    state: State<'_, AppState>,
) -> Result<DesktopStatus, String> {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.rename_device(&id, &new_name)?;
    } else {
        let mut store = TrustStore::load_or_create(state.data_dir.join("devices.json"))?;
        store.rename(&id, &new_name)?;
    }
    Ok(state.status())
}

#[tauri::command]
fn revoke_device(id: String, state: State<'_, AppState>) -> Result<DesktopStatus, String> {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.revoke_device(&id)?;
    } else {
        let mut store = TrustStore::load_or_create(state.data_dir.join("devices.json"))?;
        store.remove(&id)?;
    }
    Ok(state.status())
}

#[tauri::command]
fn disconnect_client(state: State<'_, AppState>) -> DesktopStatus {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.disconnect_client();
    }
    state.status()
}

#[tauri::command]
fn set_paused(paused: bool, state: State<'_, AppState>) -> DesktopStatus {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.set_paused(paused);
    }
    state.status()
}

#[tauri::command]
fn get_status(state: State<'_, AppState>) -> DesktopStatus {
    state.status()
}

#[tauri::command]
fn get_decks(state: State<'_, AppState>) -> Result<DeckBundle, String> {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        return Ok(srv.get_decks());
    }
    Ok(DeckStore::load_or_create(state.decks_path())?.bundle_cloned())
}

#[tauri::command]
fn save_decks(bundle: DeckBundle, state: State<'_, AppState>) -> Result<DeckBundle, String> {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        return srv.save_decks(bundle);
    }
    let mut store = DeckStore::load_or_create(state.decks_path())?;
    store.replace_bundle(bundle)
}

#[tauri::command]
fn approve_deck(deck_id: String, state: State<'_, AppState>) -> Result<DeckBundle, String> {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.approve_deck(&deck_id)?;
        return Ok(srv.get_decks());
    }
    let mut store = DeckStore::load_or_create(state.decks_path())?;
    store.approve_deck(&deck_id)?;
    Ok(store.bundle_cloned())
}

#[tauri::command]
fn import_decks_json(
    raw_json: String,
    state: State<'_, AppState>,
) -> Result<ImportDecksResult, String> {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        return srv.import_decks_json(&raw_json);
    }
    let mut store = DeckStore::load_or_create(state.decks_path())?;
    store.import_json(&raw_json)
}

#[tauri::command]
fn export_decks_json(
    deck_id: Option<String>,
    state: State<'_, AppState>,
) -> Result<String, String> {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        return srv.export_decks_json(deck_id.as_deref());
    }
    let store = DeckStore::load_or_create(state.decks_path())?;
    store.export_json(deck_id.as_deref())
}

#[tauri::command]
fn list_deck_gallery() -> Vec<DeckGalleryEntry> {
    deck_gallery()
}

#[tauri::command]
fn open_community_github() -> Result<(), String> {
    safe_launch(&LaunchTarget::Url {
        url: "https://github.com/DhruvGondaliya05/touch-deck/tree/main/community-decks".to_string(),
    })
}

#[tauri::command]
fn list_running_apps() -> Vec<String> {
    list_visible_apps()
}

#[tauri::command]
fn rotate_blender_token(state: State<'_, AppState>) -> Result<DesktopStatus, String> {
    if let Ok(g) = state.blender_bridge.lock()
        && let Some(ref br) = *g
    {
        br.rotate_token()?;
    }
    Ok(state.status())
}

#[derive(Debug, Clone, Serialize, Default)]
#[serde(rename_all = "camelCase")]
struct GamepadLiveDto {
    buttons: u16,
    left_trigger: u8,
    right_trigger: u8,
    left_x: i16,
    left_y: i16,
    right_x: i16,
    right_y: i16,
    tilt_active: bool,
    seq: u32,
}

#[tauri::command]
fn get_gamepad_live(state: State<'_, AppState>) -> GamepadLiveDto {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        let s = srv.gamepad_live_snapshot();
        return GamepadLiveDto {
            buttons: s.buttons,
            left_trigger: s.left_trigger,
            right_trigger: s.right_trigger,
            left_x: s.left_x,
            left_y: s.left_y,
            right_x: s.right_x,
            right_y: s.right_y,
            tilt_active: s.tilt_active,
            seq: s.seq,
        };
    }
    GamepadLiveDto::default()
}

#[tauri::command]
fn test_gamepad_rumble(state: State<'_, AppState>) -> Result<(), String> {
    let guard = state
        .server
        .lock()
        .map_err(|_| "Server lock poisoned".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "Start the server first.".to_string())?;
    let _rt = state.runtime.enter();
    srv.send_test_rumble(210, 120, 600);
    Ok(())
}

#[tauri::command]
fn reset_gamepad(state: State<'_, AppState>) -> DesktopStatus {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.reset_gamepad();
    }
    state.status()
}

#[tauri::command]
fn refresh_gamepad_driver(state: State<'_, AppState>) -> DesktopStatus {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.refresh_gamepad_status();
    }
    state.status()
}

#[tauri::command]
async fn run_connection_doctor(
    state: State<'_, AppState>,
) -> Result<ConnectionDoctorReport, String> {
    let st = state.status();
    let ctx = DoctorContext {
        server_running: st.running,
        bind_addr: st.bind_addr,
        client_connected: st.connected,
        mdns_active: st.mdns_active,
        mdns_error: st.mdns_error,
        hotkey_registered: st.hotkey_registered,
        blender_connected: st.blender_connected,
        blender_port: st.blender_port,
        gamepad_driver_status: st.gamepad_driver_status,
    };
    tauri::async_runtime::spawn_blocking(move || run_pc_connection_doctor(&ctx))
        .await
        .map_err(|e| format!("Connection Doctor task failed: {e}"))
}

fn offer_path_with_server(
    srv: &TouchDeckServer<WindowsInputBackend>,
    path: &std::path::Path,
) -> Result<String, String> {
    let meta = std::fs::metadata(path).map_err(|e| format!("Could not read file info: {e}"))?;
    if !meta.is_file() {
        return Err("Only regular files can be shared (zip folders first).".to_string());
    }
    let name = path
        .file_name()
        .and_then(|s| s.to_str())
        .unwrap_or("file")
        .to_string();
    let mime = clipboard::guess_mime(path);
    srv.offer_file(
        OutgoingSource::Path(path.to_path_buf()),
        &name,
        meta.len(),
        mime,
    )
}

#[tauri::command]
fn get_share_state(state: State<'_, AppState>) -> TransferSnapshot {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        return srv.transfer_snapshot();
    }
    TransferSnapshot {
        receive_dir: Some(clipboard::downloads_touch_deck_dir().display().to_string()),
        ..TransferSnapshot::default()
    }
}

#[tauri::command]
fn send_pc_clipboard(state: State<'_, AppState>) -> Result<usize, String> {
    let text = clipboard::read_clipboard_text()?
        .ok_or_else(|| "Windows clipboard has no text to send.".to_string())?;
    let chars = text.chars().count();
    let guard = state
        .server
        .lock()
        .map_err(|_| "Server lock poisoned".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "Start the server first.".to_string())?;
    srv.send_clipboard_text(&text)?;
    Ok(chars)
}

#[tauri::command]
fn pull_phone_clipboard(state: State<'_, AppState>) -> Result<(), String> {
    let guard = state
        .server
        .lock()
        .map_err(|_| "Server lock poisoned".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "Start the server first.".to_string())?;
    srv.request_clipboard()
}

#[tauri::command]
async fn pick_and_send_files(state: State<'_, AppState>) -> Result<usize, String> {
    let paths = tauri::async_runtime::spawn_blocking(clipboard::pick_files_native)
        .await
        .map_err(|e| format!("Picker task failed: {e}"))??;
    if paths.is_empty() {
        return Ok(0);
    }
    let guard = state
        .server
        .lock()
        .map_err(|_| "Server lock poisoned".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "Start the server first.".to_string())?;
    let mut sent = 0usize;
    for p in paths {
        offer_path_with_server(srv, &p)?;
        sent += 1;
    }
    Ok(sent)
}

#[tauri::command]
fn send_pc_files(paths: Vec<String>, state: State<'_, AppState>) -> Result<usize, String> {
    let guard = state
        .server
        .lock()
        .map_err(|_| "Server lock poisoned".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "Start the server first.".to_string())?;
    let mut sent = 0usize;
    for raw in paths {
        offer_path_with_server(srv, std::path::Path::new(&raw))?;
        sent += 1;
    }
    Ok(sent)
}

#[tauri::command]
fn respond_file_offer(
    transfer_id: String,
    accepted: bool,
    state: State<'_, AppState>,
) -> Result<(), String> {
    let guard = state
        .server
        .lock()
        .map_err(|_| "Server lock poisoned".to_string())?;
    let srv = guard
        .as_ref()
        .ok_or_else(|| "Start the server first.".to_string())?;
    srv.respond_file_offer(&transfer_id, accepted)
}

#[tauri::command]
fn cancel_file_transfer(transfer_id: String, state: State<'_, AppState>) {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.cancel_transfer(&transfer_id);
    }
}

#[tauri::command]
fn set_auto_accept_files(enabled: bool, state: State<'_, AppState>) {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.set_transfer_auto_accept(enabled);
    }
}

#[tauri::command]
fn set_pen_settings(
    state: State<'_, AppState>,
    region_mode: String,
    lock_aspect: bool,
) -> DesktopStatus {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.set_pen_settings(PenRegionMode::from_code(&region_mode), lock_aspect);
    }
    state.status()
}

#[tauri::command]
fn reset_pen(state: State<'_, AppState>) -> DesktopStatus {
    if let Ok(guard) = state.server.lock()
        && let Some(srv) = guard.as_ref()
    {
        srv.reset_pen();
    }
    state.status()
}

#[tauri::command]
async fn run_pen_self_test() -> Result<PenTestReport, String> {
    tauri::async_runtime::spawn_blocking(|| {
        std::thread::sleep(std::time::Duration::from_secs(3));
        run_tapered_pen_test()
    })
    .await
    .map_err(|e| format!("Pen test task failed: {e}"))
}

#[tauri::command]
fn open_downloads_folder() -> Result<String, String> {
    let dir = clipboard::downloads_touch_deck_dir();
    std::fs::create_dir_all(&dir)
        .map_err(|e| format!("Could not create Downloads\\Touch Deck: {e}"))?;
    let _ = std::process::Command::new("explorer.exe").arg(&dir).spawn();
    Ok(dir.display().to_string())
}

#[tauri::command]
fn open_blender_addon_folder(app: tauri::AppHandle) -> Result<String, String> {
    let mut candidates = Vec::new();
    if let Ok(res_dir) = app.path().resource_dir() {
        candidates.push(res_dir.join("blender-addon"));
        candidates.push(res_dir);
    }
    if let Ok(exe) = std::env::current_exe() {
        for anc in exe.ancestors().take(5) {
            candidates.push(anc.join("blender-addon").join("dist"));
            candidates.push(anc.join("blender-addon"));
        }
    }
    if let Ok(cwd) = std::env::current_dir() {
        candidates.push(cwd.join("blender-addon").join("dist"));
        candidates.push(cwd.join("blender-addon"));
    }
    let found = candidates
        .into_iter()
        .find(|p| p.join("touch_deck_blender-0.3.0.zip").is_file() || p.is_dir())
        .ok_or_else(|| "Could not locate blender-addon folder.".to_string())?;
    let _ = std::process::Command::new("explorer.exe")
        .arg(&found)
        .spawn();
    Ok(found.display().to_string())
}

use windows::Win32::Foundation::{CloseHandle, ERROR_ALREADY_EXISTS, GetLastError, HANDLE};
use windows::Win32::System::Threading::CreateMutexW;
use windows::Win32::UI::WindowsAndMessaging::{
    FindWindowW, SW_RESTORE, SW_SHOW, SetForegroundWindow, ShowWindow,
};
use windows::core::w;

struct SingleInstanceGuard(HANDLE);
impl Drop for SingleInstanceGuard {
    fn drop(&mut self) {
        if !self.0.is_invalid() {
            unsafe {
                let _ = CloseHandle(self.0);
            }
        }
    }
}

/// Ensure only one Touch Deck PC window/tray instance runs at a time so port
/// 47830 (allowed in Windows Firewall) and the global hotkey stay conflict-free.
fn acquire_single_instance() -> Option<SingleInstanceGuard> {
    unsafe {
        let handle = CreateMutexW(None, false, w!("Local\\TouchDeckDesktopSingleInstance")).ok()?;
        if GetLastError() == ERROR_ALREADY_EXISTS {
            if let Ok(hwnd) = FindWindowW(None, w!("Touch Deck")) {
                let _ = ShowWindow(hwnd, SW_SHOW);
                let _ = ShowWindow(hwnd, SW_RESTORE);
                let _ = SetForegroundWindow(hwnd);
            }
            let _ = CloseHandle(handle);
            return None;
        }
        Some(SingleInstanceGuard(handle))
    }
}

pub fn run() {
    let Some(_instance_guard) = acquire_single_instance() else {
        return;
    };

    let runtime = tokio::runtime::Builder::new_multi_thread()
        .worker_threads(2)
        .enable_all()
        .build()
        .expect("failed to start Tokio runtime");

    let pc_name = std::env::var("COMPUTERNAME")
        .ok()
        .filter(|s| !s.trim().is_empty())
        .unwrap_or_else(|| "Touch-Deck-PC".to_string());

    let server_slot: Arc<Mutex<Option<TouchDeckServer<WindowsInputBackend>>>> =
        Arc::new(Mutex::new(None));
    let hk_slot = Arc::clone(&server_slot);
    let hotkey = HotkeyHandle::start(Arc::new(move || {
        if let Ok(guard) = hk_slot.lock()
            && let Some(srv) = guard.as_ref()
        {
            srv.set_paused(!srv.is_paused());
        }
    }));

    let watch_slot = Arc::clone(&server_slot);
    let watcher = AppWatcherHandle::start(Arc::new(move |exe_name| {
        if let Ok(guard) = watch_slot.lock()
            && let Some(srv) = guard.as_ref()
        {
            srv.notify_active_app(exe_name);
        }
    }));

    let quitting = Arc::new(AtomicBool::new(false));
    let quitting_for_win = Arc::clone(&quitting);
    let quitting_for_menu = Arc::clone(&quitting);
    let quitting_for_run = Arc::clone(&quitting);

    let app = tauri::Builder::default()
        .setup(move |app| {
            let data_dir = app
                .path()
                .app_data_dir()
                .unwrap_or_else(|_| PathBuf::from(".touch-deck-data"));
            let bridge_server = Arc::clone(&server_slot);
            let _guard = runtime.enter();
            let blender_bridge = BlenderBridge::start(
                DEFAULT_BLENDER_BRIDGE_PORT,
                Some(data_dir.join("blender-bridge.json")),
                Arc::new(move |st| {
                    if let Ok(g) = bridge_server.lock()
                        && let Some(srv) = g.as_ref()
                    {
                        srv.push_blender_state(st);
                    }
                }),
            )
            .ok()
            .map(Arc::new);
            let state = AppState {
                runtime,
                data_dir,
                pc_name,
                server: server_slot,
                blender_bridge: Mutex::new(blender_bridge),
                mdns: Mutex::new(None),
                mdns_error: Mutex::new(None),
                hotkey,
                watcher,
            };
            // Auto-start on the primary local IPv4 so paired phones can reconnect immediately.
            let _ = state.start_server_on(preferred_local_ipv4());
            app.manage(state);

            // System tray: Show window, Pause/Resume input, Quit cleanly.
            let show_item = MenuItemBuilder::with_id("show", "Show Touch Deck").build(app)?;
            let pause_item =
                MenuItemBuilder::with_id("pause", "Pause / Resume input").build(app)?;
            let quit_item = MenuItemBuilder::with_id("quit", "Quit Touch Deck").build(app)?;
            let tray_menu = MenuBuilder::new(app)
                .items(&[&show_item, &pause_item, &quit_item])
                .build()?;
            let mut tray = TrayIconBuilder::new()
                .tooltip("Touch Deck v2.0.0")
                .menu(&tray_menu)
                .show_menu_on_left_click(false)
                .on_menu_event(move |app_handle, ev| match ev.id().as_ref() {
                    "show" => {
                        if let Some(w) = app_handle.get_webview_window("main") {
                            let _ = w.show();
                            let _ = w.unminimize();
                            let _ = w.set_focus();
                        }
                    }
                    "pause" => {
                        let st: State<'_, AppState> = app_handle.state();
                        if let Ok(guard) = st.server.lock()
                            && let Some(srv) = guard.as_ref()
                        {
                            srv.set_paused(!srv.is_paused());
                        }
                    }
                    "quit" => {
                        quitting_for_menu.store(true, Ordering::SeqCst);
                        app_handle.exit(0);
                    }
                    _ => {}
                })
                .on_tray_icon_event(|tray, ev| {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        ..
                    } = ev
                        && let Some(w) = tray.app_handle().get_webview_window("main")
                    {
                        let _ = w.show();
                        let _ = w.unminimize();
                        let _ = w.set_focus();
                    }
                });
            if let Some(icon) = app.default_window_icon() {
                tray = tray.icon(icon.clone());
            }
            let _tray = tray.build(app)?;
            Ok(())
        })
        .on_window_event(move |window, event| {
            if let WindowEvent::CloseRequested { api, .. } = event
                && !quitting_for_win.load(Ordering::SeqCst)
            {
                // Keep Touch Deck running in the tray; Quit releases all keys cleanly.
                api.prevent_close();
                let _ = window.hide();
            } else if let WindowEvent::DragDrop(tauri::DragDropEvent::Drop { paths, .. }) = event {
                let st: State<'_, AppState> = window.app_handle().state();
                if let Ok(guard) = st.server.lock()
                    && let Some(srv) = guard.as_ref()
                {
                    for p in paths {
                        let _ = offer_path_with_server(srv, p);
                    }
                }
            }
        })
        .invoke_handler(tauri::generate_handler![
            list_local_ips,
            start_server,
            stop_server,
            start_pairing,
            cancel_pairing,
            respond_approval,
            rename_device,
            revoke_device,
            disconnect_client,
            set_paused,
            get_status,
            get_decks,
            save_decks,
            approve_deck,
            import_decks_json,
            export_decks_json,
            list_deck_gallery,
            open_community_github,
            list_running_apps,
            rotate_blender_token,
            open_blender_addon_folder,
            reset_gamepad,
            refresh_gamepad_driver,
            get_gamepad_live,
            test_gamepad_rumble,
            get_share_state,
            send_pc_clipboard,
            pull_phone_clipboard,
            pick_and_send_files,
            send_pc_files,
            respond_file_offer,
            cancel_file_transfer,
            set_auto_accept_files,
            open_downloads_folder,
            set_pen_settings,
            reset_pen,
            run_pen_self_test,
            run_connection_doctor,
        ])
        .build(tauri::generate_context!())
        .expect("error while building Touch Deck desktop application");

    app.run(move |app_handle, event| {
        if let RunEvent::ExitRequested { api, .. } = &event
            && !quitting_for_run.load(Ordering::SeqCst)
        {
            api.prevent_exit();
            return;
        }
        if matches!(event, RunEvent::Exit) {
            let state: State<'_, AppState> = app_handle.state();
            state.watcher.stop();
            if let Ok(g) = state.blender_bridge.lock()
                && let Some(ref br) = *g
            {
                br.stop();
            }
            state.stop_server();
            state.hotkey.stop();
        }
    });
}
