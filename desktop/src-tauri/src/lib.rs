mod hotkey;

use hotkey::HotkeyHandle;
use serde::Serialize;
use std::net::Ipv4Addr;
use std::sync::{Arc, Mutex};
use tauri::{RunEvent, State};
use tokio::runtime::Runtime;
use touch_deck_input::WindowsInputBackend;
use touch_deck_net::{ExperimentServer, ServerMetrics, candidate_bind_ips};

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct DesktopStatus {
    running: bool,
    paused: bool,
    connected: bool,
    bind_addr: String,
    secret_code: String,
    fp_prefix: String,
    client_addr: Option<String>,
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
}

impl DesktopStatus {
    fn from_metrics(m: ServerMetrics, hotkey: &HotkeyHandle) -> Self {
        Self {
            running: m.running,
            paused: m.paused,
            connected: m.connected,
            bind_addr: m.bind_addr,
            secret_code: m.secret_code,
            fp_prefix: m.fp_prefix,
            client_addr: m.client_addr,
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
        }
    }
}

struct AppState {
    runtime: Runtime,
    server: Arc<Mutex<Option<ExperimentServer<WindowsInputBackend>>>>,
    hotkey: HotkeyHandle,
}

impl AppState {
    fn status(&self) -> DesktopStatus {
        let m = self
            .server
            .lock()
            .ok()
            .and_then(|g| g.as_ref().map(ExperimentServer::metrics))
            .unwrap_or_default();
        DesktopStatus::from_metrics(m, &self.hotkey)
    }

    fn stop_server(&self) {
        let existing = self.server.lock().ok().and_then(|mut g| g.take());
        if let Some(srv) = existing {
            self.runtime.block_on(srv.stop());
        }
    }
}

#[tauri::command]
fn list_local_ips() -> Vec<String> {
    candidate_bind_ips()
}

#[tauri::command]
fn start_experiment(bind_ip: String, state: State<'_, AppState>) -> Result<DesktopStatus, String> {
    let ip: Ipv4Addr = bind_ip
        .trim()
        .parse()
        .map_err(|_| "Select a valid IPv4 address.".to_string())?;

    state.stop_server();

    let _guard = state.runtime.enter();
    let srv = ExperimentServer::start(ip, 0, WindowsInputBackend::new())?;
    if let Ok(mut guard) = state.server.lock() {
        *guard = Some(srv);
    }
    Ok(state.status())
}

#[tauri::command]
fn stop_experiment(state: State<'_, AppState>) -> DesktopStatus {
    state.stop_server();
    state.status()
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

    let server_slot: Arc<Mutex<Option<ExperimentServer<WindowsInputBackend>>>> =
        Arc::new(Mutex::new(None));
    let hk_slot = Arc::clone(&server_slot);
    let hotkey = HotkeyHandle::start(Arc::new(move || {
        if let Ok(guard) = hk_slot.lock()
            && let Some(srv) = guard.as_ref()
        {
            srv.set_paused(!srv.is_paused());
        }
    }));

    let state = AppState {
        runtime,
        server: server_slot,
        hotkey,
    };

    let app = tauri::Builder::default()
        .manage(state)
        .invoke_handler(tauri::generate_handler![
            list_local_ips,
            start_experiment,
            stop_experiment,
            disconnect_client,
            set_paused,
            get_status,
        ])
        .build(tauri::generate_context!())
        .expect("error while building Touch Deck desktop application");

    app.run(|app_handle, event| {
        if matches!(event, RunEvent::Exit | RunEvent::ExitRequested { .. }) {
            let state: State<'_, AppState> = tauri::Manager::state(app_handle);
            state.stop_server();
            state.hotkey.stop();
        }
    });
}
