//! Milestone 1 ephemeral QUIC experiment server.
//!
//! Binds strictly to one chosen local IPv4 address, requires a fresh random
//! secret code before accepting any input, allows one active client at a time,
//! rate-limits failed auth attempts, and guarantees `release_all()` on pause,
//! heartbeat timeout (1.5 s), disconnect, or server stop.

use crate::auth::{RateLimiter, format_secret_code, generate_secret_code, verify_secret_code};
use crate::tls::{build_server_config, format_fp_prefix, generate_ephemeral_server_cert};
use quinn::{Connection, Endpoint, RecvStream, SendStream};
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::Notify;
use touch_deck_input::{InputBackend, InputMouseButton};
use touch_deck_protocol::{
    AuthStatus, ControlFrame, EventFrame, FINGERPRINT_PREFIX_LEN, HEADER_LEN,
    MAX_CONTROL_FRAME_LEN, MAX_DATAGRAM_LEN, MouseBtn, PROTOCOL_VERSION, PointerTracker, PongMsg,
    RollingWindow, SECRET_CODE_LEN, ServerHello, SummaryStats, TrackerUpdate, decode_control_frame,
    decode_event_frame, decode_pointer_move, encode_pong, encode_server_hello, parse_raw_version,
};

pub const HEARTBEAT_TIMEOUT: Duration = Duration::from_millis(1500);
const WATCHDOG_INTERVAL: Duration = Duration::from_millis(200);
const AUTH_READ_TIMEOUT: Duration = Duration::from_secs(5);

#[derive(Debug, Clone, Default)]
pub struct ServerMetrics {
    pub running: bool,
    pub paused: bool,
    pub connected: bool,
    pub bind_addr: String,
    pub secret_code: String,
    pub fp_prefix: String,
    pub client_addr: Option<String>,
    pub packets_received: u64,
    pub gap_count: u64,
    pub ignored_stale: u64,
    pub malformed_dropped: u64,
    pub auth_failures: u64,
    pub rate_limited_count: u64,
    pub release_all_calls: u64,
    pub recv_to_input: SummaryStats,
}

struct SharedState<B: InputBackend + Send + 'static> {
    secret_code: [u8; SECRET_CODE_LEN],
    fp_prefix: [u8; FINGERPRINT_PREFIX_LEN],
    epoch_start: Instant,
    paused: AtomicBool,
    client_active: AtomicBool,
    shutdown: AtomicBool,
    disconnect_notify: Notify,
    stop_notify: Notify,
    rate_limiter: Mutex<RateLimiter>,
    backend: Mutex<B>,
    tracker: Mutex<PointerTracker>,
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
        if let Ok(mut tel) = self.telemetry.lock() {
            tel.release_all_calls += 1;
        }
    }
}

/// Handle to a running Milestone 1 experiment server.
pub struct ExperimentServer<B: InputBackend + Send + 'static> {
    addr: SocketAddr,
    secret_code: [u8; SECRET_CODE_LEN],
    fp_prefix: [u8; FINGERPRINT_PREFIX_LEN],
    shared: Arc<SharedState<B>>,
    endpoint: Endpoint,
    accept_task: Option<tokio::task::JoinHandle<()>>,
}

impl<B: InputBackend + Send + 'static> ExperimentServer<B> {
    /// Start listening on `bind_ip:port` (pass `port = 0` for an ephemeral port).
    pub fn start(bind_ip: Ipv4Addr, port: u16, backend: B) -> Result<Self, String> {
        let cert = generate_ephemeral_server_cert()?;
        let secret_code = generate_secret_code()?;
        let server_config = build_server_config(&cert)?;

        let bind_addr = SocketAddr::new(IpAddr::V4(bind_ip), port);
        let endpoint = Endpoint::server(server_config, bind_addr)
            .map_err(|e| format!("failed to bind QUIC server on {bind_addr}: {e}"))?;
        let local_addr = endpoint
            .local_addr()
            .map_err(|e| format!("failed to read local address: {e}"))?;

        let metrics = ServerMetrics {
            running: true,
            paused: false,
            connected: false,
            bind_addr: local_addr.to_string(),
            secret_code: format_secret_code(&secret_code),
            fp_prefix: format_fp_prefix(&cert.fp_prefix),
            ..ServerMetrics::default()
        };

        let shared = Arc::new(SharedState {
            secret_code,
            fp_prefix: cert.fp_prefix,
            epoch_start: Instant::now(),
            paused: AtomicBool::new(false),
            client_active: AtomicBool::new(false),
            shutdown: AtomicBool::new(false),
            disconnect_notify: Notify::new(),
            stop_notify: Notify::new(),
            rate_limiter: Mutex::new(RateLimiter::new(
                5,
                Duration::from_secs(60),
                Duration::from_secs(30),
            )),
            backend: Mutex::new(backend),
            tracker: Mutex::new(PointerTracker::new()),
            input_stats: Mutex::new(RollingWindow::new()),
            telemetry: Mutex::new(metrics),
        });

        let accept_task = tokio::spawn(accept_loop(endpoint.clone(), Arc::clone(&shared)));

        Ok(Self {
            addr: local_addr,
            secret_code,
            fp_prefix: cert.fp_prefix,
            shared,
            endpoint,
            accept_task: Some(accept_task),
        })
    }

    pub fn local_addr(&self) -> SocketAddr {
        self.addr
    }

    pub fn secret_code_raw(&self) -> [u8; SECRET_CODE_LEN] {
        self.secret_code
    }

    pub fn secret_code_display(&self) -> String {
        format_secret_code(&self.secret_code)
    }

    pub fn fingerprint_prefix_display(&self) -> String {
        format_fp_prefix(&self.fp_prefix)
    }

    pub fn set_paused(&self, paused: bool) {
        self.shared.paused.store(paused, Ordering::SeqCst);
        if paused {
            self.shared.release_all_now();
        }
        if let Ok(mut tel) = self.shared.telemetry.lock() {
            tel.paused = paused;
        }
    }

    pub fn is_paused(&self) -> bool {
        self.shared.paused.load(Ordering::SeqCst)
    }

    /// Force-disconnect the active phone immediately (keeps server listening).
    pub fn disconnect_client(&self) {
        self.shared.release_all_now();
        self.shared.disconnect_notify.notify_waiters();
    }

    /// Read a snapshot of current server telemetry without touching the hot path.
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
        snap.paused = self.is_paused();
        snap
    }

    /// Inspect backend state in unit/loopback tests using `FakeInputBackend`.
    pub fn with_backend<R>(&self, f: impl FnOnce(&B) -> R) -> R {
        let guard = self.shared.backend.lock().expect("backend lock poisoned");
        f(&guard)
    }

    /// Stop listening immediately and release every held input.
    pub async fn stop(mut self) {
        self.shutdown_inner();
        if let Some(task) = self.accept_task.take() {
            let _ = task.await;
        }
    }

    fn shutdown_inner(&self) {
        if !self.shared.shutdown.swap(true, Ordering::SeqCst) {
            self.shared.release_all_now();
            self.shared.disconnect_notify.notify_waiters();
            self.shared.stop_notify.notify_waiters();
            self.endpoint.close(0u32.into(), b"server stopped");
            if let Ok(mut tel) = self.shared.telemetry.lock() {
                tel.running = false;
                tel.connected = false;
                tel.client_addr = None;
            }
        }
    }
}

impl<B: InputBackend + Send + 'static> Drop for ExperimentServer<B> {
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

async fn send_auth_reply(
    send: &mut SendStream,
    shared_fp: [u8; FINGERPRINT_PREFIX_LEN],
    now_us: u64,
    status: AuthStatus,
) {
    let reply = encode_server_hello(ServerHello {
        status,
        fp_prefix: shared_fp,
        server_time_us: now_us,
    });
    let _ = write_framed(send, &reply).await;
    let _ = send.finish();
    // Wait briefly so the QUIC packet containing the rejection status is sent
    // before `conn.close()` tears down the connection.
    let _ = tokio::time::timeout(Duration::from_millis(200), send.stopped()).await;
    tokio::time::sleep(Duration::from_millis(30)).await;
}

async fn handle_connection<B: InputBackend + Send + 'static>(
    conn: Connection,
    shared: Arc<SharedState<B>>,
) {
    let peer_addr = conn.remote_address();
    let peer_ip = peer_addr.ip();

    // Check rate limiter immediately before even waiting for auth payload.
    let blocked = shared
        .rate_limiter
        .lock()
        .map(|mut rl| rl.is_blocked(peer_ip, Instant::now()))
        .unwrap_or(false);

    // Wait for Stream A (control & auth).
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
        send_auth_reply(
            &mut ctrl_send,
            shared.fp_prefix,
            shared.now_us(),
            AuthStatus::RateLimited,
        )
        .await;
        conn.close(2u32.into(), b"rate limited");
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
            send_auth_reply(
                &mut ctrl_send,
                shared.fp_prefix,
                shared.now_us(),
                AuthStatus::BadVersion,
            )
            .await;
            conn.close(3u32.into(), b"bad version");
            return;
        }
        Err(_) => {
            if let Ok(mut tel) = shared.telemetry.lock() {
                tel.malformed_dropped += 1;
            }
            conn.close(1u32.into(), b"malformed");
            return;
        }
    }

    let hello = match decode_control_frame(&frame_buf[..frame_len]) {
        Ok(ControlFrame::ClientHello(h)) => h,
        _ => {
            if let Ok(mut tel) = shared.telemetry.lock() {
                tel.malformed_dropped += 1;
            }
            conn.close(1u32.into(), b"expected hello");
            return;
        }
    };

    if !verify_secret_code(&shared.secret_code, &hello.secret_code) {
        let locked = shared
            .rate_limiter
            .lock()
            .map(|mut rl| rl.record_failure(peer_ip, Instant::now()))
            .unwrap_or(false);
        if let Ok(mut tel) = shared.telemetry.lock() {
            tel.auth_failures += 1;
            if locked {
                tel.rate_limited_count += 1;
            }
        }
        let status = if locked {
            AuthStatus::RateLimited
        } else {
            AuthStatus::InvalidCode
        };
        send_auth_reply(&mut ctrl_send, shared.fp_prefix, shared.now_us(), status).await;
        conn.close(4u32.into(), b"invalid code");
        return;
    }

    // Enforce single active client slot.
    if shared
        .client_active
        .compare_exchange(false, true, Ordering::SeqCst, Ordering::SeqCst)
        .is_err()
    {
        send_auth_reply(
            &mut ctrl_send,
            shared.fp_prefix,
            shared.now_us(),
            AuthStatus::Busy,
        )
        .await;
        conn.close(5u32.into(), b"busy");
        return;
    }

    if let Ok(mut rl) = shared.rate_limiter.lock() {
        rl.record_success(peer_ip);
    }
    if let Ok(mut tracker) = shared.tracker.lock() {
        tracker.reset();
    }
    if let Ok(mut tel) = shared.telemetry.lock() {
        tel.connected = true;
        tel.client_addr = Some(peer_addr.to_string());
    }

    let ok_reply = encode_server_hello(ServerHello {
        status: AuthStatus::Accepted,
        fp_prefix: shared.fp_prefix,
        server_time_us: shared.now_us(),
    });
    if write_framed(&mut ctrl_send, &ok_reply).await.is_err() {
        cleanup_client(&conn, &shared);
        return;
    }

    let last_hb = Arc::new(Mutex::new(Instant::now()));
    let conn_done = Arc::new(Notify::new());

    // Stream A task: heartbeat + ping/pong (never blocked by events/sync).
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
            if datagram.len() > MAX_DATAGRAM_LEN {
                if let Ok(mut tel) = dg_shared.telemetry.lock() {
                    tel.malformed_dropped += 1;
                }
                continue;
            }
            let Ok(msg) = decode_pointer_move(&datagram) else {
                if let Ok(mut tel) = dg_shared.telemetry.lock() {
                    tel.malformed_dropped += 1;
                }
                continue;
            };
            let t_recv = dg_shared.now_us();
            count += 1;
            if dg_shared.paused.load(Ordering::Relaxed) {
                continue;
            }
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

    // Heartbeat watchdog + manual disconnect/stop listener.
    let mut tick = tokio::time::interval(WATCHDOG_INTERVAL);
    loop {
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
    cleanup_client(&conn, &shared);
}

fn cleanup_client<B: InputBackend + Send + 'static>(
    conn: &Connection,
    shared: &Arc<SharedState<B>>,
) {
    let _ = conn;
    shared.release_all_now();
    shared.client_active.store(false, Ordering::SeqCst);
    if let Ok(mut tel) = shared.telemetry.lock() {
        tel.connected = false;
        tel.client_addr = None;
    }
}
