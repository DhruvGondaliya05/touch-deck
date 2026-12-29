mod hotkey;

use hotkey::HotkeyHandle;
use serde::Serialize;
use std::net::Ipv4Addr;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use tauri::{Manager, RunEvent, State};
use tokio::runtime::Runtime;
use touch_deck_input::WindowsInputBackend;
use touch_deck_net::{
    DEFAULT_PORT, MdnsAdvertiser, PairedDevice, ServerMetrics, TouchDeckServer, TrustStore,
    candidate_bind_ips, load_or_create_pc_identity, preferred_local_ipv4,
};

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
    devices: Vec<PairedDeviceDto>,
}

impl DesktopStatus {
    fn from_metrics(
        m: ServerMetrics,
        hotkey: &HotkeyHandle,
        mdns_active: bool,
        mdns_error: Option<String>,
        devices: Vec<PairedDevice>,
    ) -> Self {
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
            devices: devices.into_iter().map(Into::into).collect(),
        }
    }
}

struct AppState {
    runtime: Runtime,
    data_dir: PathBuf,
    pc_name: String,
    server: Arc<Mutex<Option<TouchDeckServer<WindowsInputBackend>>>>,
    mdns: Mutex<Option<MdnsAdvertiser>>,
    mdns_error: Mutex<Option<String>>,
    hotkey: HotkeyHandle,
}

impl AppState {
    fn start_server_on(&self, ip: Ipv4Addr) -> Result<(), String> {
        self.stop_server();
        let identity = load_or_create_pc_identity(&self.data_dir, &self.pc_name)?;
        let trust_store = TrustStore::load_or_create(self.data_dir.join("devices.json"))?;

        let _guard = self.runtime.enter();
        let srv = match TouchDeckServer::start(
            ip,
            DEFAULT_PORT,
            self.pc_name.clone(),
            identity.clone(),
            trust_store,
            WindowsInputBackend::new(),
        ) {
            Ok(s) => s,
            Err(_) => TouchDeckServer::start(
                ip,
                0,
                self.pc_name.clone(),
                identity,
                TrustStore::load_or_create(self.data_dir.join("devices.json"))?,
                WindowsInputBackend::new(),
            )?,
        };

        let port = srv.local_addr().port();
        let fp_hex = srv.pc_fp_hex().to_string();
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
        let (m, devices) = self
            .server
            .lock()
            .ok()
            .and_then(|g| g.as_ref().map(|s| (s.metrics(), s.list_devices())))
            .unwrap_or_else(|| {
                let stored = TrustStore::load_or_create(self.data_dir.join("devices.json"))
                    .map(|s| s.list())
                    .unwrap_or_default();
                (ServerMetrics::default(), stored)
            });
        let mdns_active = self.mdns.lock().map(|g| g.is_some()).unwrap_or(false);
        let mdns_err = self.mdns_error.lock().ok().and_then(|g| g.clone());
        DesktopStatus::from_metrics(m, &self.hotkey, mdns_active, mdns_err, devices)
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

pub fn run() {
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

    let app = tauri::Builder::default()
        .setup(move |app| {
            let data_dir = app
                .path()
                .app_data_dir()
                .unwrap_or_else(|_| PathBuf::from(".touch-deck-data"));
            let state = AppState {
                runtime,
                data_dir,
                pc_name,
                server: server_slot,
                mdns: Mutex::new(None),
                mdns_error: Mutex::new(None),
                hotkey,
            };
            // Auto-start on the primary local IPv4 so paired phones can reconnect immediately.
            let _ = state.start_server_on(preferred_local_ipv4());
            app.manage(state);
            Ok(())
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
        ])
        .build(tauri::generate_context!())
        .expect("error while building Touch Deck desktop application");

    app.run(|app_handle, event| {
        if matches!(event, RunEvent::Exit | RunEvent::ExitRequested { .. }) {
            let state: State<'_, AppState> = app_handle.state();
            state.stop_server();
            state.hotkey.stop();
        }
    });
}
