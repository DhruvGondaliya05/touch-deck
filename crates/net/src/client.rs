//! Milestone 1 QUIC experiment client (shared by Android via `mobile-ffi` and
//! by loopback integration tests).

use crate::auth::normalize_secret_code;
use crate::tls::{build_client_config, format_fp_prefix};
use quinn::{Connection, Endpoint, RecvStream, SendStream};
use std::net::{Ipv4Addr, SocketAddr};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::mpsc;
use touch_deck_protocol::{
    AuthStatus, ClientHello, ClockEstimator, ControlFrame, HEADER_LEN, MAX_CONTROL_FRAME_LEN,
    MouseBtn, MouseButtonMsg, PingMsg, PointerEnd, PointerMove, RollingWindow, SummaryStats,
    decode_control_frame, encode_bye, encode_client_hello, encode_heartbeat, encode_mouse_button,
    encode_ping, encode_pointer_end, encode_pointer_move,
};

pub const HEARTBEAT_INTERVAL: Duration = Duration::from_millis(500);
pub const PING_INTERVAL: Duration = Duration::from_millis(100);

#[derive(Debug, Clone, Default)]
pub struct ClientMetrics {
    pub connected: bool,
    pub fp_prefix: String,
    pub packets_sent: u64,
    pub ping_count: u64,
    pub rtt: SummaryStats,
    pub one_way_est_us: i64,
    pub one_way_uncertainty_us: u64,
    pub has_one_way: bool,
    pub last_error: Option<String>,
}

enum OutgoingEvent {
    PointerEnd(PointerEnd),
    MouseButton(MouseButtonMsg),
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
    fp_prefix: String,
}

impl ClientShared {
    fn now_us(&self) -> u64 {
        self.epoch_start.elapsed().as_micros() as u64
    }
}

/// Active client connection to the PC experiment server.
pub struct ExperimentClient {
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

impl ExperimentClient {
    /// Connect to `server_addr` and authenticate with `secret_code_str`.
    pub async fn connect(server_addr: SocketAddr, secret_code_str: &str) -> Result<Self, String> {
        let code = normalize_secret_code(secret_code_str)
            .ok_or_else(|| "Secret code must be 8 characters (like ABCD-2345).".to_string())?;

        let (client_config, seen_prefix) = build_client_config()?;
        let mut endpoint = Endpoint::client(SocketAddr::new(Ipv4Addr::UNSPECIFIED.into(), 0))
            .map_err(|e| format!("failed to open UDP socket: {e}"))?;
        endpoint.set_default_client_config(client_config);

        let connecting = endpoint
            .connect(server_addr, "touch-deck.local")
            .map_err(|e| format!("connect failed: {e}"))?;
        let conn = tokio::time::timeout(Duration::from_secs(5), connecting)
            .await
            .map_err(|_| {
                "Timed out connecting to PC (check IP:port and Windows Firewall).".to_string()
            })?
            .map_err(|e| format!("QUIC handshake failed: {e}"))?;

        let (mut ctrl_send, mut ctrl_recv) = conn
            .open_bi()
            .await
            .map_err(|e| format!("failed to open control stream: {e}"))?;

        let epoch_start = Instant::now();
        let hello = encode_client_hello(ClientHello {
            secret_code: code,
            client_send_us: epoch_start.elapsed().as_micros() as u64,
        });
        write_framed(&mut ctrl_send, &hello)
            .await
            .map_err(|_| "failed to send auth hello".to_string())?;

        let mut buf = [0u8; MAX_CONTROL_FRAME_LEN];
        let len = tokio::time::timeout(
            Duration::from_secs(5),
            read_framed(&mut ctrl_recv, &mut buf),
        )
        .await
        .map_err(|_| "Timed out waiting for PC auth reply.".to_string())?
        .map_err(|_| "PC closed connection during authentication.".to_string())?;

        let reply = match decode_control_frame(&buf[..len]) {
            Ok(ControlFrame::ServerHello(h)) => h,
            _ => return Err("Unexpected reply from PC.".to_string()),
        };

        match reply.status {
            AuthStatus::Accepted => {}
            AuthStatus::InvalidCode => {
                conn.close(1u32.into(), b"invalid code");
                return Err("Wrong secret code.".to_string());
            }
            AuthStatus::RateLimited => {
                conn.close(2u32.into(), b"rate limited");
                return Err("Too many wrong attempts. Wait 30 seconds and try again.".to_string());
            }
            AuthStatus::Busy => {
                conn.close(3u32.into(), b"busy");
                return Err("Another phone is already connected to this PC.".to_string());
            }
            AuthStatus::BadVersion => {
                conn.close(4u32.into(), b"bad version");
                return Err("App version mismatch between phone and PC.".to_string());
            }
        }

        let captured_fp = seen_prefix
            .lock()
            .ok()
            .and_then(|g| *g)
            .unwrap_or(reply.fp_prefix);

        let shared = Arc::new(ClientShared {
            epoch_start,
            connected: AtomicBool::new(true),
            packets_sent: std::sync::atomic::AtomicU64::new(0),
            rtt_window: Mutex::new(RollingWindow::new()),
            clock_est: Mutex::new(ClockEstimator::new()),
            last_one_way: Mutex::new(None),
            last_error: Mutex::new(None),
            fp_prefix: format_fp_prefix(&captured_fp),
        });

        let (mut ev_send, _ev_recv) = conn
            .open_bi()
            .await
            .map_err(|e| format!("failed to open event stream: {e}"))?;
        let (event_tx, mut event_rx) = mpsc::unbounded_channel::<OutgoingEvent>();

        let suppress_heartbeat = Arc::new(AtomicBool::new(false));

        // Task 1: reliable discrete event writer (Stream B).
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

        // Task 2: Stream A writer (heartbeat 500 ms + ping 100 ms).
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

        // Task 3: Stream A reader (Pong updates RTT and clock-offset estimate).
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
                        let leg_est = (sample.rtt_us / 2) as i64;
                        *ow = Some((leg_est, sample.uncertainty_us));
                    }
                }
            }
            rd_shared.connected.store(false, Ordering::SeqCst);
            if let Ok(mut err) = rd_shared.last_error.lock() {
                *err = Some("Disconnected from PC.".to_string());
            }
        });

        Ok(Self {
            conn,
            endpoint,
            shared,
            event_tx,
            tasks: vec![ev_task, ctrl_write_task, ctrl_read_task],
            suppress_heartbeat,
        })
    }

    pub fn fingerprint_prefix_display(&self) -> String {
        self.shared.fp_prefix.clone()
    }

    pub fn is_connected(&self) -> bool {
        self.shared.connected.load(Ordering::Relaxed)
    }

    /// Test helper: simulate silent network loss without closing the socket.
    pub fn set_heartbeat_suppressed(&self, suppressed: bool) {
        self.suppress_heartbeat.store(suppressed, Ordering::Relaxed);
    }

    /// Send a loss-tolerant running-total pointer datagram immediately.
    #[inline]
    pub fn send_pointer_move(&self, epoch: u32, seq: u32, total_dx: i32, total_dy: i32) {
        let bytes = encode_pointer_move(PointerMove {
            epoch,
            seq,
            total_dx,
            total_dy,
            client_send_us: self.shared.now_us(),
        });
        // `bytes` is a fixed 29-byte stack array; copying into `Bytes` is tiny
        // and required by `quinn::Connection::send_datagram`.
        if self.conn.send_datagram(bytes.to_vec().into()).is_ok() {
            self.shared.packets_sent.fetch_add(1, Ordering::Relaxed);
        }
    }

    /// Send a raw datagram (used by loopback tests for reordering/malformed tests).
    pub fn send_raw_datagram(&self, payload: Vec<u8>) -> Result<(), String> {
        self.conn
            .send_datagram(payload.into())
            .map_err(|e| format!("send_datagram failed: {e}"))
    }

    /// Send the reliable finger-lift final total and close the gesture epoch.
    pub fn send_pointer_end(&self, epoch: u32, seq: u32, total_dx: i32, total_dy: i32) {
        let _ = self.event_tx.send(OutgoingEvent::PointerEnd(PointerEnd {
            epoch,
            seq,
            total_dx,
            total_dy,
            client_send_us: self.shared.now_us(),
        }));
    }

    /// Send a reliable mouse button press or release.
    pub fn send_mouse_button(&self, button: MouseBtn, down: bool) {
        let _ = self
            .event_tx
            .send(OutgoingEvent::MouseButton(MouseButtonMsg { button, down }));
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
            fp_prefix: self.shared.fp_prefix.clone(),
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

impl Drop for ExperimentClient {
    fn drop(&mut self) {
        self.shutdown_inner();
    }
}
