//! Loopback-only (`127.0.0.1`) secret-token NDJSON bridge between the Touch
//! Deck PC server and the Blender 5.2 LTS add-on.
//!
//! Security rules:
//! - Binds strictly to `127.0.0.1` (never `0.0.0.0`).
//! - Requires a 256-bit random token checked in constant time on the first line.
//! - Caps every line at 4096 bytes and never logs tokens.
//! - Emits only strict allowlisted command names (no Python code strings).

use crate::auth::constant_time_eq;
use ring::rand::{SecureRandom, SystemRandom};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::{Notify, mpsc};
use touch_deck_protocol::{
    BlenderCmd, BlenderCmdMsg, BlenderNavKind, BlenderStateInfo, hex_decode_exact, hex_encode,
};

pub const DEFAULT_BLENDER_BRIDGE_PORT: u16 = 47831;
pub const BLENDER_TOKEN_BYTES: usize = 32;
pub const MAX_BRIDGE_LINE_BYTES: usize = 4096;
const AUTH_TIMEOUT: Duration = Duration::from_secs(3);

#[derive(Debug, Clone, Serialize, Deserialize)]
struct BridgeConfigFile {
    port: u16,
    token: String,
}

#[derive(Debug, Deserialize)]
struct IncomingMsg {
    #[serde(rename = "type")]
    msg_type: String,
    #[serde(default)]
    token: String,
    #[serde(default)]
    state: Option<BlenderStateInfo>,
}

type StateCallback = Arc<dyn Fn(BlenderStateInfo) + Send + Sync>;

struct BridgeInner {
    port: u16,
    token_path: Option<PathBuf>,
    token_bytes: Mutex<[u8; BLENDER_TOKEN_BYTES]>,
    connected: AtomicBool,
    active_conn_id: AtomicU64,
    auth_failures: AtomicU64,
    shutdown: AtomicBool,
    drop_client: Notify,
    stop_notify: Notify,
    state: Mutex<BlenderStateInfo>,
    tx: Mutex<Option<mpsc::UnboundedSender<String>>>,
    on_state: StateCallback,
}

pub struct BlenderBridge {
    inner: Arc<BridgeInner>,
    accept_task: Mutex<Option<tokio::task::JoinHandle<()>>>,
}

impl BlenderBridge {
    /// Start the bridge strictly on `127.0.0.1:port` (or port `0` for tests).
    /// If `token_path` is provided, writes `{ port, token }` atomically for the
    /// Blender add-on to read automatically on localhost.
    pub fn start(
        port: u16,
        token_path: Option<PathBuf>,
        on_state: StateCallback,
    ) -> Result<Self, String> {
        let token_bytes = generate_token()?;
        let std_listener = match std::net::TcpListener::bind(SocketAddr::new(
            IpAddr::V4(Ipv4Addr::LOCALHOST),
            port,
        )) {
            Ok(l) => l,
            Err(_) => {
                std::net::TcpListener::bind(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0))
                    .map_err(|e| format!("Failed to bind localhost Blender bridge: {e}"))?
            }
        };
        std_listener
            .set_nonblocking(true)
            .map_err(|e| format!("Failed to configure bridge socket: {e}"))?;
        let local_port = std_listener
            .local_addr()
            .map_err(|e| format!("Failed to read bridge port: {e}"))?
            .port();
        let listener = TcpListener::from_std(std_listener)
            .map_err(|e| format!("Failed to wrap bridge listener: {e}"))?;

        if let Some(ref path) = token_path {
            save_config_atomic(path, local_port, &token_bytes)?;
        }

        let inner = Arc::new(BridgeInner {
            port: local_port,
            token_path,
            token_bytes: Mutex::new(token_bytes),
            connected: AtomicBool::new(false),
            active_conn_id: AtomicU64::new(0),
            auth_failures: AtomicU64::new(0),
            shutdown: AtomicBool::new(false),
            drop_client: Notify::new(),
            stop_notify: Notify::new(),
            state: Mutex::new(BlenderStateInfo::default()),
            tx: Mutex::new(None),
            on_state,
        });

        let task = tokio::spawn(accept_loop(listener, Arc::clone(&inner)));
        Ok(Self {
            inner,
            accept_task: Mutex::new(Some(task)),
        })
    }

    pub fn port(&self) -> u16 {
        self.inner.port
    }

    pub fn is_connected(&self) -> bool {
        self.inner.connected.load(Ordering::Relaxed)
    }

    pub fn auth_failures(&self) -> u64 {
        self.inner.auth_failures.load(Ordering::Relaxed)
    }

    pub fn current_state(&self) -> BlenderStateInfo {
        self.inner
            .state
            .lock()
            .map(|g| g.clone())
            .unwrap_or_default()
    }

    pub fn token_hex_for_tests(&self) -> String {
        let g = self.inner.token_bytes.lock().expect("token lock poisoned");
        hex_encode(&*g)
    }

    pub fn rotate_token(&self) -> Result<(), String> {
        let next = generate_token()?;
        if let Some(ref path) = self.inner.token_path {
            save_config_atomic(path, self.inner.port, &next)?;
        }
        if let Ok(mut g) = self.inner.token_bytes.lock() {
            *g = next;
        }
        self.inner.drop_client.notify_waiters();
        Ok(())
    }

    pub fn send_json(&self, val: Value) -> bool {
        if let Ok(line) = serde_json::to_string(&val)
            && line.len() < MAX_BRIDGE_LINE_BYTES
            && let Ok(guard) = self.inner.tx.lock()
            && let Some(ref tx) = *guard
        {
            return tx.send(line).is_ok();
        }
        false
    }

    pub fn send_nav_delta(&self, kind: BlenderNavKind, da: i32, db: i32) {
        if da == 0 && db == 0 {
            return;
        }
        let cmd = match kind {
            BlenderNavKind::Orbit => "orbit",
            BlenderNavKind::Pan => "pan",
            BlenderNavKind::Zoom => "zoom",
            BlenderNavKind::Transform => "transform_delta",
        };
        let _ = self.send_json(json!({
            "type": "cmd",
            "cmd": cmd,
            "a": da,
            "b": db,
        }));
    }

    pub fn send_cmd(&self, msg: BlenderCmdMsg) {
        let name = match msg.cmd {
            BlenderCmd::SetMode => "set_mode",
            BlenderCmd::TransformBegin => "transform_begin",
            BlenderCmd::TransformEnd => "transform_end",
            BlenderCmd::TransformCancel => "transform_cancel",
            BlenderCmd::SetAxis => "set_axis",
            BlenderCmd::SetPrecision => "set_precision",
            BlenderCmd::BrushSizeDelta => "brush_size_delta",
            BlenderCmd::BrushStrengthDelta => "brush_strength_delta",
            BlenderCmd::BrushSymmetryX => "brush_symmetry_x",
            BlenderCmd::FrameDelta => "frame_delta",
            BlenderCmd::TogglePlay => "toggle_play",
            BlenderCmd::JumpStart => "jump_start",
            BlenderCmd::JumpEnd => "jump_end",
            BlenderCmd::ViewPreset => "view_preset",
            BlenderCmd::SaveViewSlot => "save_view_slot",
            BlenderCmd::LoadViewSlot => "load_view_slot",
            BlenderCmd::Undo => "undo",
            BlenderCmd::Redo => "redo",
            BlenderCmd::ToolMenu => "tool_menu",
            BlenderCmd::AddCube => "add_cube",
            BlenderCmd::ExtrudeRegion => "extrude_region",
            BlenderCmd::Subdivide => "subdivide",
            BlenderCmd::ShadeSmoothToggle => "shade_smooth_toggle",
            BlenderCmd::XRayToggle => "xray_toggle",
        };
        let _ = self.send_json(json!({
            "type": "cmd",
            "cmd": name,
            "i": msg.arg_i16,
            "u": msg.arg_u8,
        }));
    }

    pub fn cancel_transform(&self) {
        let _ = self.send_json(json!({
            "type": "cmd",
            "cmd": "transform_cancel",
        }));
    }

    pub fn stop(&self) {
        if !self.inner.shutdown.swap(true, Ordering::SeqCst) {
            self.inner.drop_client.notify_waiters();
            self.inner.stop_notify.notify_waiters();
            if let Ok(mut tx) = self.inner.tx.lock() {
                *tx = None;
            }
        }
        if let Ok(mut g) = self.accept_task.lock()
            && let Some(t) = g.take()
        {
            t.abort();
        }
    }
}

impl Drop for BlenderBridge {
    fn drop(&mut self) {
        self.stop();
    }
}

fn generate_token() -> Result<[u8; BLENDER_TOKEN_BYTES], String> {
    let rng = SystemRandom::new();
    let mut bytes = [0u8; BLENDER_TOKEN_BYTES];
    rng.fill(&mut bytes)
        .map_err(|_| "Failed to generate random Blender bridge token.".to_string())?;
    Ok(bytes)
}

fn save_config_atomic(
    path: &Path,
    port: u16,
    token: &[u8; BLENDER_TOKEN_BYTES],
) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent)
            .map_err(|e| format!("Failed to create bridge config directory: {e}"))?;
    }
    let body = serde_json::to_string_pretty(&BridgeConfigFile {
        port,
        token: hex_encode(token),
    })
    .map_err(|e| format!("Failed to serialize bridge config: {e}"))?;
    let mut os = path.as_os_str().to_os_string();
    os.push(".tmp");
    let tmp = PathBuf::from(os);
    std::fs::write(&tmp, body).map_err(|e| format!("Failed to write blender-bridge.tmp: {e}"))?;
    std::fs::rename(&tmp, path).map_err(|e| format!("Failed to save blender-bridge.json: {e}"))?;
    Ok(())
}

async fn read_bounded_line(
    reader: &mut BufReader<tokio::net::tcp::OwnedReadHalf>,
) -> Option<String> {
    let mut buf = Vec::with_capacity(256);
    loop {
        let avail = reader.fill_buf().await.ok()?;
        if avail.is_empty() {
            return None;
        }
        if let Some(pos) = avail.iter().position(|&b| b == b'\n') {
            if buf.len() + pos > MAX_BRIDGE_LINE_BYTES {
                return None;
            }
            buf.extend_from_slice(&avail[..pos]);
            reader.consume(pos + 1);
            return String::from_utf8(buf).ok();
        }
        let len = avail.len();
        if buf.len() + len > MAX_BRIDGE_LINE_BYTES {
            return None;
        }
        buf.extend_from_slice(avail);
        reader.consume(len);
    }
}

async fn accept_loop(listener: TcpListener, inner: Arc<BridgeInner>) {
    loop {
        tokio::select! {
            _ = inner.stop_notify.notified() => break,
            res = listener.accept() => {
                let Ok((stream, addr)) = res else { break; };
                if !addr.ip().is_loopback() {
                    continue;
                }
                let inner_conn = Arc::clone(&inner);
                tokio::spawn(async move {
                    handle_client(stream, inner_conn).await;
                });
            }
        }
    }
}

async fn handle_client(stream: TcpStream, inner: Arc<BridgeInner>) {
    let _ = stream.set_nodelay(true);
    let (read_half, mut write_half) = stream.into_split();
    let mut reader = BufReader::new(read_half);

    let first_line = match tokio::time::timeout(AUTH_TIMEOUT, read_bounded_line(&mut reader)).await
    {
        Ok(Some(line)) => line,
        _ => {
            inner.auth_failures.fetch_add(1, Ordering::Relaxed);
            return;
        }
    };

    let Ok(auth_msg) = serde_json::from_str::<IncomingMsg>(&first_line) else {
        inner.auth_failures.fetch_add(1, Ordering::Relaxed);
        return;
    };
    if auth_msg.msg_type != "auth" {
        inner.auth_failures.fetch_add(1, Ordering::Relaxed);
        return;
    }
    let provided = hex_decode_exact::<BLENDER_TOKEN_BYTES>(auth_msg.token.trim());
    let expected = *inner.token_bytes.lock().expect("token lock poisoned");
    let valid = provided
        .map(|p| constant_time_eq(&p, &expected))
        .unwrap_or(false);
    if !valid {
        inner.auth_failures.fetch_add(1, Ordering::Relaxed);
        return;
    }

    // Disconnect any previous Blender socket and claim the slot with a unique ID
    // so the exiting old socket cannot wipe out this newer connection's state.
    let my_conn_id = inner.active_conn_id.fetch_add(1, Ordering::SeqCst) + 1;
    inner.drop_client.notify_waiters();

    let (tx, mut rx) = mpsc::unbounded_channel::<String>();
    let auth_ok = "{\"type\":\"auth_ok\"}\n";
    if write_half.write_all(auth_ok.as_bytes()).await.is_err() {
        return;
    }

    if let Ok(mut slot) = inner.tx.lock() {
        *slot = Some(tx);
    }
    inner.connected.store(true, Ordering::SeqCst);

    let mut initial = inner.state.lock().map(|g| g.clone()).unwrap_or_default();
    initial.connected = true;
    if let Ok(mut st) = inner.state.lock() {
        *st = initial.clone();
    }
    (inner.on_state)(initial);

    let write_task = tokio::spawn(async move {
        while let Some(mut line) = rx.recv().await {
            line.push('\n');
            if write_half.write_all(line.as_bytes()).await.is_err() {
                break;
            }
        }
    });

    loop {
        tokio::select! {
            _ = inner.drop_client.notified() => {
                if inner.active_conn_id.load(Ordering::SeqCst) != my_conn_id
                    || inner.shutdown.load(Ordering::SeqCst)
                {
                    break;
                }
            }
            _ = inner.stop_notify.notified() => break,
            maybe_line = read_bounded_line(&mut reader) => {
                let Some(line) = maybe_line else { break; };
                if let Ok(msg) = serde_json::from_str::<IncomingMsg>(&line)
                    && msg.msg_type == "state"
                    && let Some(mut st) = msg.state
                    && inner.active_conn_id.load(Ordering::SeqCst) == my_conn_id
                {
                    st.connected = true;
                    if let Ok(mut guard) = inner.state.lock() {
                        *guard = st.clone();
                    }
                    (inner.on_state)(st);
                }
            }
        }
    }

    write_task.abort();
    // Only clear shared state if we are still the active connection.
    if inner.active_conn_id.load(Ordering::SeqCst) == my_conn_id {
        if let Ok(mut slot) = inner.tx.lock() {
            *slot = None;
        }
        inner.connected.store(false, Ordering::SeqCst);
        let disconnected = BlenderStateInfo {
            connected: false,
            ..BlenderStateInfo::default()
        };
        if let Ok(mut st) = inner.state.lock() {
            *st = disconnected.clone();
        }
        (inner.on_state)(disconnected);
    }
}
