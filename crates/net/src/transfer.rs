//! Shared low-priority chunked file & clipboard transfer engine for Stream D
//! (Milestone 11). Runs identically on Windows PC (`TouchDeckServer`) and
//! Android (`TouchDeckClient`) with < 2 MB RAM usage even for multi-GB files.

use crate::auth::constant_time_eq;
use quinn::{RecvStream, SendStream};
use ring::digest;
use ring::rand::{SecureRandom, SystemRandom};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, VecDeque};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use tokio::sync::mpsc;
use touch_deck_protocol::{
    MAX_CLIPBOARD_BYTES, TRANSFER_CHUNK_MAX, TRANSFER_FRAME_CHUNK, TRANSFER_FRAME_CTRL,
    TRANSFER_ID_LEN, TransferCtrlMsg, decode_transfer_chunk, decode_transfer_ctrl,
    encode_transfer_chunk, encode_transfer_ctrl, hex_decode_exact, hex_encode,
    parse_transfer_header, sanitize_filename,
};

/// Single-byte role marker written by the server on Stream D immediately after
/// opening Stream C so client `accept_bi()` order is strictly deterministic.
pub const STREAM_D_ROLE_BYTE: u8 = 0xD4;

/// Quinn stream priority for bulk transfers (default streams use `0`).
pub const STREAM_D_PRIORITY: i32 = -10;

const MAX_HISTORY_ITEMS: usize = 20;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TransferDirection {
    Sending,
    Receiving,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TransferStatus {
    Offered,
    WaitingDecision,
    Active,
    Verifying,
    Completed,
    Declined,
    Cancelled,
    Failed,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TransferItem {
    pub transfer_id: String,
    pub direction: TransferDirection,
    pub file_name: String,
    pub size_bytes: u64,
    pub bytes_done: u64,
    pub speed_bps: u64,
    pub status: TransferStatus,
    pub mime: String,
    pub saved_path: Option<String>,
    pub verified_sha256: bool,
    pub needs_android_commit: bool,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct TransferSnapshot {
    pub version: u64,
    pub stream_ready: bool,
    pub auto_accept: bool,
    pub receive_dir: Option<String>,
    pub items: Vec<TransferItem>,
    pub incoming_clipboard_version: u64,
    pub last_error: Option<String>,
}

/// Source for an outgoing file transfer (real disk path on PC, or detached FD on Android).
pub enum OutgoingSource {
    Path(PathBuf),
    File(std::fs::File),
}

pub type ClipboardWriteHandler = Arc<dyn Fn(&str) -> Result<(), String> + Send + Sync>;
pub type ClipboardReadHandler = Arc<dyn Fn() -> Result<Option<String>, String> + Send + Sync>;

struct ActiveOutgoing {
    source: Option<OutgoingSource>,
    size_bytes: u64,
    file_name: String,
    cancel: Arc<AtomicBool>,
    started: bool,
}

struct ActiveIncoming {
    safe_name: String,
    size_bytes: u64,
    part_path: PathBuf,
    file: std::fs::File,
    hasher: digest::Context,
    bytes_written: u64,
    started_at: Instant,
    last_speed_at: Instant,
    last_speed_bytes: u64,
}

struct PendingIncomingOffer {
    safe_name: String,
    size_bytes: u64,
}

struct Inner {
    version: u64,
    stream_ready: bool,
    auto_accept: bool,
    commit_in_place: bool,
    receive_dir: Option<PathBuf>,
    items: VecDeque<TransferItem>,
    outgoing: HashMap<String, ActiveOutgoing>,
    incoming_pending: HashMap<String, PendingIncomingOffer>,
    incoming_active: HashMap<String, ActiveIncoming>,
    clipboard_incoming: VecDeque<String>,
    clipboard_version: u64,
    last_error: Option<String>,
    ctrl_tx: Option<mpsc::UnboundedSender<Vec<u8>>>,
    data_tx: Option<mpsc::Sender<Vec<u8>>>,
}

impl Inner {
    fn bump(&mut self) {
        self.version = self.version.wrapping_add(1);
    }

    fn upsert_item(&mut self, item: TransferItem) {
        if let Some(existing) = self
            .items
            .iter_mut()
            .find(|i| i.transfer_id == item.transfer_id)
        {
            *existing = item;
        } else {
            self.items.push_front(item);
            while self.items.len() > MAX_HISTORY_ITEMS {
                self.items.pop_back();
            }
        }
        self.bump();
    }

    fn item_mut(&mut self, transfer_id: &str) -> Option<&mut TransferItem> {
        self.items.iter_mut().find(|i| i.transfer_id == transfer_id)
    }
}

/// Shared transfer coordinator attached to Stream D on both PC and phone.
pub struct TransferManager {
    inner: Mutex<Inner>,
    last_input_us: Arc<AtomicU64>,
    epoch_start: Instant,
    clip_write: Option<ClipboardWriteHandler>,
    clip_read: Option<ClipboardReadHandler>,
    rng: SystemRandom,
}

impl TransferManager {
    pub fn new(
        receive_dir: Option<PathBuf>,
        commit_in_place: bool,
        last_input_us: Arc<AtomicU64>,
        epoch_start: Instant,
        clip_write: Option<ClipboardWriteHandler>,
        clip_read: Option<ClipboardReadHandler>,
    ) -> Arc<Self> {
        Arc::new(Self {
            inner: Mutex::new(Inner {
                version: 0,
                stream_ready: false,
                auto_accept: false,
                commit_in_place,
                receive_dir,
                items: VecDeque::new(),
                outgoing: HashMap::new(),
                incoming_pending: HashMap::new(),
                incoming_active: HashMap::new(),
                clipboard_incoming: VecDeque::new(),
                clipboard_version: 0,
                last_error: None,
                ctrl_tx: None,
                data_tx: None,
            }),
            last_input_us,
            epoch_start,
            clip_write,
            clip_read,
            rng: SystemRandom::new(),
        })
    }

    pub fn set_receive_dir(&self, dir: PathBuf) {
        if let Ok(mut g) = self.inner.lock() {
            g.receive_dir = Some(dir);
            g.bump();
        }
    }

    pub fn set_auto_accept(&self, enabled: bool) {
        if let Ok(mut g) = self.inner.lock() {
            g.auto_accept = enabled;
            g.bump();
        }
    }

    pub fn snapshot(&self) -> TransferSnapshot {
        let Ok(g) = self.inner.lock() else {
            return TransferSnapshot::default();
        };
        TransferSnapshot {
            version: g.version,
            stream_ready: g.stream_ready,
            auto_accept: g.auto_accept,
            receive_dir: g.receive_dir.as_ref().map(|p| p.display().to_string()),
            items: g.items.iter().cloned().collect(),
            incoming_clipboard_version: g.clipboard_version,
            last_error: g.last_error.clone(),
        }
    }

    /// Pops the newest received clipboard text (never logged).
    pub fn take_incoming_clipboard(&self) -> Option<String> {
        let mut g = self.inner.lock().ok()?;
        g.clipboard_incoming.pop_front()
    }

    /// Marks an Android received file as committed into `MediaStore.Downloads`.
    pub fn mark_android_committed(&self, transfer_id: &str, display_path: String) {
        if let Ok(mut g) = self.inner.lock()
            && let Some(item) = g.item_mut(transfer_id)
        {
            item.needs_android_commit = false;
            item.saved_path = Some(display_path);
            g.bump();
        }
    }

    /// Attach an active Stream D bidirectional pair. Cleans up partial files
    /// automatically when the stream closes.
    pub async fn run_stream(self: Arc<Self>, mut send: SendStream, mut recv: RecvStream) {
        let _ = send.set_priority(STREAM_D_PRIORITY);
        let (ctrl_tx, mut ctrl_rx) = mpsc::unbounded_channel::<Vec<u8>>();
        // Bounded to 16 × 64 KiB (1 MiB) so multi-GB sends never bloat RAM.
        let (data_tx, mut data_rx) = mpsc::channel::<Vec<u8>>(16);
        if let Ok(mut g) = self.inner.lock() {
            g.stream_ready = true;
            g.ctrl_tx = Some(ctrl_tx);
            g.data_tx = Some(data_tx);
            g.last_error = None;
            g.bump();
        }

        let writer = tokio::spawn(async move {
            loop {
                tokio::select! {
                    biased;
                    Some(ctrl) = ctrl_rx.recv() => {
                        if send.write_all(&ctrl).await.is_err() {
                            break;
                        }
                    }
                    Some(chunk) = data_rx.recv() => {
                        if send.write_all(&chunk).await.is_err() {
                            break;
                        }
                    }
                    else => break,
                }
            }
            let _ = send.finish();
        });

        let mut header = [0u8; 5];
        while recv.read_exact(&mut header).await.is_ok() {
            let Ok((kind, len)) = parse_transfer_header(header) else {
                break;
            };
            let mut payload = vec![0u8; len];
            if recv.read_exact(&mut payload).await.is_err() {
                break;
            }
            match kind {
                TRANSFER_FRAME_CTRL => {
                    if let Ok(msg) = decode_transfer_ctrl(&payload) {
                        self.handle_ctrl(msg);
                    }
                }
                TRANSFER_FRAME_CHUNK => {
                    if let Ok(chunk) = decode_transfer_chunk(&payload) {
                        self.handle_chunk(&chunk.transfer_id, chunk.offset, &chunk.data);
                    }
                }
                _ => break,
            }
        }

        writer.abort();
        self.cleanup_on_disconnect();
    }

    /// Send clipboard text to the peer (capped at 128 KiB UTF-8; never logged).
    pub fn send_clipboard_text(&self, text: &str) -> Result<(), String> {
        if text.is_empty() {
            return Err("Clipboard is empty.".to_string());
        }
        if text.len() > MAX_CLIPBOARD_BYTES {
            return Err(format!(
                "Clipboard text exceeds {} KB limit.",
                MAX_CLIPBOARD_BYTES / 1024
            ));
        }
        let wire = encode_transfer_ctrl(&TransferCtrlMsg::ClipboardSet {
            text: text.to_string(),
        })
        .map_err(|_| "Failed to encode clipboard message.".to_string())?;
        self.enqueue(wire)
    }

    /// Request the peer's current clipboard text (explicit 1-tap Pull).
    pub fn request_clipboard(&self) -> Result<(), String> {
        let wire = encode_transfer_ctrl(&TransferCtrlMsg::ClipboardRequest)
            .map_err(|_| "Failed to encode clipboard request.".to_string())?;
        self.enqueue(wire)
    }

    /// Offer a local file (path or detached FD) over Stream D.
    pub fn offer_file(
        &self,
        source: OutgoingSource,
        display_name: &str,
        size_bytes: u64,
        mime: &str,
    ) -> Result<String, String> {
        let safe_name = sanitize_filename(display_name);
        let mut raw_id = [0u8; TRANSFER_ID_LEN];
        self.rng
            .fill(&mut raw_id)
            .map_err(|_| "Failed to generate transfer ID.".to_string())?;
        let transfer_id = hex_encode(&raw_id);

        let wire = encode_transfer_ctrl(&TransferCtrlMsg::FileOffer {
            transfer_id: transfer_id.clone(),
            file_name: safe_name.clone(),
            size_bytes,
            mime: mime.to_string(),
        })
        .map_err(|_| "Failed to encode file offer.".to_string())?;

        {
            let mut g = self
                .inner
                .lock()
                .map_err(|_| "Transfer lock poisoned.".to_string())?;
            if !g.stream_ready {
                return Err("File sharing channel is not ready yet.".to_string());
            }
            g.outgoing.insert(
                transfer_id.clone(),
                ActiveOutgoing {
                    source: Some(source),
                    size_bytes,
                    file_name: safe_name.clone(),
                    cancel: Arc::new(AtomicBool::new(false)),
                    started: false,
                },
            );
            g.upsert_item(TransferItem {
                transfer_id: transfer_id.clone(),
                direction: TransferDirection::Sending,
                file_name: safe_name,
                size_bytes,
                bytes_done: 0,
                speed_bps: 0,
                status: TransferStatus::Offered,
                mime: mime.to_string(),
                saved_path: None,
                verified_sha256: false,
                needs_android_commit: false,
                error: None,
            });
        }

        if let Err(e) = self.enqueue(wire) {
            if let Ok(mut g) = self.inner.lock() {
                g.outgoing.remove(&transfer_id);
                if let Some(item) = g.item_mut(&transfer_id) {
                    item.status = TransferStatus::Failed;
                    item.error = Some(e.clone());
                    g.bump();
                }
            }
            return Err(e);
        }
        Ok(transfer_id)
    }

    /// Accept or decline an incoming file offer.
    pub fn respond_offer(&self, transfer_id: &str, accepted: bool) -> Result<(), String> {
        let decision_wire = if !accepted {
            if let Ok(mut g) = self.inner.lock() {
                g.incoming_pending.remove(transfer_id);
                if let Some(item) = g.item_mut(transfer_id) {
                    item.status = TransferStatus::Declined;
                    g.bump();
                }
            }
            encode_transfer_ctrl(&TransferCtrlMsg::FileDecision {
                transfer_id: transfer_id.to_string(),
                accepted: false,
                reason: "Declined by user.".to_string(),
            })
            .map_err(|_| "Encode failed.".to_string())?
        } else {
            let (safe_name, size_bytes, dir) = {
                let mut g = self
                    .inner
                    .lock()
                    .map_err(|_| "Transfer lock poisoned.".to_string())?;
                let Some(offer) = g.incoming_pending.remove(transfer_id) else {
                    return Err("File offer is no longer available.".to_string());
                };
                let Some(dir) = g.receive_dir.clone() else {
                    return Err("Receive folder is not configured.".to_string());
                };
                (offer.safe_name, offer.size_bytes, dir)
            };

            if let Err(e) = std::fs::create_dir_all(&dir) {
                return Err(format!("Could not create folder: {e}"));
            }
            let part_path = dir.join(format!("{transfer_id}.part"));
            let file = match std::fs::OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(&part_path)
            {
                Ok(f) => f,
                Err(e) => {
                    let msg = format!("Could not create temp file: {e}");
                    self.mark_failed(transfer_id, msg.clone());
                    let _ = self.enqueue_ctrl(TransferCtrlMsg::FileDecision {
                        transfer_id: transfer_id.to_string(),
                        accepted: false,
                        reason: msg.clone(),
                    });
                    return Err(msg);
                }
            };

            let now = Instant::now();
            if let Ok(mut g) = self.inner.lock() {
                g.incoming_active.insert(
                    transfer_id.to_string(),
                    ActiveIncoming {
                        safe_name,
                        size_bytes,
                        part_path,
                        file,
                        hasher: digest::Context::new(&digest::SHA256),
                        bytes_written: 0,
                        started_at: now,
                        last_speed_at: now,
                        last_speed_bytes: 0,
                    },
                );
                if let Some(item) = g.item_mut(transfer_id) {
                    item.status = TransferStatus::Active;
                    g.bump();
                }
            }
            encode_transfer_ctrl(&TransferCtrlMsg::FileDecision {
                transfer_id: transfer_id.to_string(),
                accepted: true,
                reason: String::new(),
            })
            .map_err(|_| "Encode failed.".to_string())?
        };
        self.enqueue(decision_wire)
    }

    /// Cancel an active or pending transfer without affecting trackpad/keys.
    pub fn cancel_transfer(&self, transfer_id: &str) {
        let mut notify_peer = false;
        let mut part_to_delete: Option<PathBuf> = None;
        if let Ok(mut g) = self.inner.lock() {
            if let Some(out) = g.outgoing.remove(transfer_id) {
                out.cancel.store(true, Ordering::SeqCst);
                notify_peer = true;
            }
            if g.incoming_pending.remove(transfer_id).is_some() {
                notify_peer = true;
            }
            if let Some(inc) = g.incoming_active.remove(transfer_id) {
                drop(inc.file);
                part_to_delete = Some(inc.part_path);
                notify_peer = true;
            }
            if let Some(item) = g.item_mut(transfer_id) {
                item.status = TransferStatus::Cancelled;
                g.bump();
            }
        }
        if let Some(p) = part_to_delete {
            let _ = std::fs::remove_file(p);
        }
        if notify_peer {
            let _ = self.enqueue_ctrl(TransferCtrlMsg::FileCancel {
                transfer_id: transfer_id.to_string(),
                reason: "Cancelled.".to_string(),
            });
        }
    }

    pub fn cleanup_on_disconnect(&self) {
        let mut parts = Vec::new();
        if let Ok(mut g) = self.inner.lock() {
            g.stream_ready = false;
            g.ctrl_tx = None;
            g.data_tx = None;
            for (_, out) in g.outgoing.drain() {
                out.cancel.store(true, Ordering::SeqCst);
            }
            g.incoming_pending.clear();
            for (_, inc) in g.incoming_active.drain() {
                drop(inc.file);
                parts.push(inc.part_path);
            }
            for item in g.items.iter_mut() {
                if matches!(
                    item.status,
                    TransferStatus::Offered
                        | TransferStatus::WaitingDecision
                        | TransferStatus::Active
                        | TransferStatus::Verifying
                ) {
                    item.status = TransferStatus::Cancelled;
                    item.error = Some("Connection ended.".to_string());
                }
            }
            g.bump();
        }
        for p in parts {
            let _ = std::fs::remove_file(p);
        }
    }

    fn enqueue(&self, wire: Vec<u8>) -> Result<(), String> {
        let tx = self
            .inner
            .lock()
            .ok()
            .and_then(|g| g.ctrl_tx.clone())
            .ok_or_else(|| "Transfer channel is disconnected.".to_string())?;
        tx.send(wire)
            .map_err(|_| "Transfer channel closed.".to_string())
    }

    fn enqueue_ctrl(&self, msg: TransferCtrlMsg) -> Result<(), String> {
        let wire = encode_transfer_ctrl(&msg).map_err(|_| "Encode failed.".to_string())?;
        self.enqueue(wire)
    }

    fn mark_failed(&self, transfer_id: &str, message: String) {
        if let Ok(mut g) = self.inner.lock() {
            g.last_error = Some(message.clone());
            if let Some(item) = g.item_mut(transfer_id) {
                item.status = TransferStatus::Failed;
                item.error = Some(message);
            }
            g.bump();
        }
    }

    fn handle_ctrl(self: &Arc<Self>, msg: TransferCtrlMsg) {
        match msg {
            TransferCtrlMsg::ClipboardSet { text } => {
                // Never log clipboard text.
                if let Some(ref writer) = self.clip_write {
                    if let Err(e) = writer(&text)
                        && let Ok(mut g) = self.inner.lock()
                    {
                        g.last_error = Some(e);
                        g.bump();
                    }
                } else if let Ok(mut g) = self.inner.lock() {
                    g.clipboard_incoming.push_back(text);
                    while g.clipboard_incoming.len() > 8 {
                        g.clipboard_incoming.pop_front();
                    }
                    g.clipboard_version = g.clipboard_version.wrapping_add(1);
                    g.bump();
                }
            }
            TransferCtrlMsg::ClipboardRequest => {
                if let Some(ref reader) = self.clip_read {
                    let reply = match reader() {
                        Ok(Some(text)) if !text.is_empty() && text.len() <= MAX_CLIPBOARD_BYTES => {
                            TransferCtrlMsg::ClipboardData { text, empty: false }
                        }
                        Ok(_) => TransferCtrlMsg::ClipboardData {
                            text: String::new(),
                            empty: true,
                        },
                        Err(_) => TransferCtrlMsg::ClipboardData {
                            text: String::new(),
                            empty: true,
                        },
                    };
                    let _ = self.enqueue_ctrl(reply);
                } else {
                    let _ = self.enqueue_ctrl(TransferCtrlMsg::ClipboardData {
                        text: String::new(),
                        empty: true,
                    });
                }
            }
            TransferCtrlMsg::ClipboardData { text, empty } => {
                if !empty && !text.is_empty() {
                    if let Some(ref writer) = self.clip_write {
                        let _ = writer(&text);
                    }
                    if let Ok(mut g) = self.inner.lock() {
                        g.clipboard_incoming.push_back(text);
                        while g.clipboard_incoming.len() > 8 {
                            g.clipboard_incoming.pop_front();
                        }
                        g.clipboard_version = g.clipboard_version.wrapping_add(1);
                        g.bump();
                    }
                }
            }
            TransferCtrlMsg::FileOffer {
                transfer_id,
                file_name,
                size_bytes,
                mime,
            } => {
                let safe_name = sanitize_filename(&file_name);
                let auto_accept = {
                    let Ok(mut g) = self.inner.lock() else {
                        return;
                    };
                    if g.incoming_pending.contains_key(&transfer_id)
                        || g.incoming_active.contains_key(&transfer_id)
                    {
                        return;
                    }
                    let auto = g.auto_accept && g.receive_dir.is_some();
                    g.incoming_pending.insert(
                        transfer_id.clone(),
                        PendingIncomingOffer {
                            safe_name: safe_name.clone(),
                            size_bytes,
                        },
                    );
                    g.upsert_item(TransferItem {
                        transfer_id: transfer_id.clone(),
                        direction: TransferDirection::Receiving,
                        file_name: safe_name,
                        size_bytes,
                        bytes_done: 0,
                        speed_bps: 0,
                        status: TransferStatus::WaitingDecision,
                        mime,
                        saved_path: None,
                        verified_sha256: false,
                        needs_android_commit: false,
                        error: None,
                    });
                    auto
                };
                if auto_accept {
                    let _ = self.respond_offer(&transfer_id, true);
                }
            }
            TransferCtrlMsg::FileDecision {
                transfer_id,
                accepted,
                reason,
            } => {
                if !accepted {
                    if let Ok(mut g) = self.inner.lock() {
                        if let Some(out) = g.outgoing.remove(&transfer_id) {
                            out.cancel.store(true, Ordering::SeqCst);
                        }
                        if let Some(item) = g.item_mut(&transfer_id) {
                            item.status = TransferStatus::Declined;
                            if !reason.is_empty() {
                                item.error = Some(reason);
                            }
                            g.bump();
                        }
                    }
                    return;
                }
                self.start_sending_task(transfer_id);
            }
            TransferCtrlMsg::FileDone {
                transfer_id,
                sha256_hex,
            } => {
                self.finalize_incoming(&transfer_id, &sha256_hex);
            }
            TransferCtrlMsg::FileCancel {
                transfer_id,
                reason,
            } => {
                let mut part_to_delete = None;
                if let Ok(mut g) = self.inner.lock() {
                    if let Some(out) = g.outgoing.remove(&transfer_id) {
                        out.cancel.store(true, Ordering::SeqCst);
                    }
                    g.incoming_pending.remove(&transfer_id);
                    if let Some(inc) = g.incoming_active.remove(&transfer_id) {
                        drop(inc.file);
                        part_to_delete = Some(inc.part_path);
                    }
                    if let Some(item) = g.item_mut(&transfer_id) {
                        item.status = TransferStatus::Cancelled;
                        if !reason.is_empty() {
                            item.error = Some(reason);
                        }
                        g.bump();
                    }
                }
                if let Some(p) = part_to_delete {
                    let _ = std::fs::remove_file(p);
                }
            }
            TransferCtrlMsg::FileError {
                transfer_id,
                message,
            } => {
                let mut part_to_delete = None;
                if let Ok(mut g) = self.inner.lock() {
                    if let Some(out) = g.outgoing.remove(&transfer_id) {
                        out.cancel.store(true, Ordering::SeqCst);
                    }
                    if let Some(inc) = g.incoming_active.remove(&transfer_id) {
                        drop(inc.file);
                        part_to_delete = Some(inc.part_path);
                    }
                    if let Some(item) = g.item_mut(&transfer_id) {
                        item.status = TransferStatus::Failed;
                        item.error = Some(message.clone());
                    }
                    g.last_error = Some(message);
                    g.bump();
                }
                if let Some(p) = part_to_delete {
                    let _ = std::fs::remove_file(p);
                }
            }
        }
    }

    fn start_sending_task(self: &Arc<Self>, transfer_id: String) {
        let (source, size_bytes, file_name, cancel, data_tx, ctrl_tx) = {
            let Ok(mut g) = self.inner.lock() else {
                return;
            };
            let (Some(data_tx), Some(ctrl_tx)) = (g.data_tx.clone(), g.ctrl_tx.clone()) else {
                return;
            };
            let Some(out) = g.outgoing.get_mut(&transfer_id) else {
                return;
            };
            if out.started {
                return;
            }
            out.started = true;
            let Some(source) = out.source.take() else {
                return;
            };
            let size = out.size_bytes;
            let name = out.file_name.clone();
            let cancel = Arc::clone(&out.cancel);
            if let Some(item) = g.item_mut(&transfer_id) {
                item.status = TransferStatus::Active;
                g.bump();
            }
            (source, size, name, cancel, data_tx, ctrl_tx)
        };

        let Some(id_bytes) = hex_decode_exact::<TRANSFER_ID_LEN>(&transfer_id) else {
            self.mark_failed(&transfer_id, "Invalid transfer ID.".to_string());
            return;
        };

        let mgr = Arc::clone(self);
        tokio::spawn(async move {
            let mut reader = match source {
                OutgoingSource::Path(p) => match std::fs::File::open(&p) {
                    Ok(f) => f,
                    Err(e) => {
                        let msg = format!("Could not open {file_name}: {e}");
                        mgr.mark_failed(&transfer_id, msg.clone());
                        let _ = mgr.enqueue_ctrl(TransferCtrlMsg::FileError {
                            transfer_id: transfer_id.clone(),
                            message: msg,
                        });
                        return;
                    }
                },
                OutgoingSource::File(f) => f,
            };

            let mut buf = vec![0u8; TRANSFER_CHUNK_MAX];
            let mut hasher = digest::Context::new(&digest::SHA256);
            let mut offset: u64 = 0;
            let started = Instant::now();
            let mut last_ui_push = started;

            loop {
                if cancel.load(Ordering::Relaxed) {
                    return;
                }
                // Yield gently if pointer/gamepad input was active within 15 ms
                // so bulk transfers never compete with real-time cursor smoothness.
                let now_us = mgr.epoch_start.elapsed().as_micros() as u64;
                let last_in = mgr.last_input_us.load(Ordering::Relaxed);
                if last_in > 0 && now_us.saturating_sub(last_in) < 15_000 {
                    tokio::time::sleep(Duration::from_millis(1)).await;
                }

                let n = match reader.read(&mut buf) {
                    Ok(0) => break,
                    Ok(n) => n,
                    Err(e) => {
                        let msg = format!("Read error on {file_name}: {e}");
                        mgr.mark_failed(&transfer_id, msg.clone());
                        let _ = mgr.enqueue_ctrl(TransferCtrlMsg::FileError {
                            transfer_id: transfer_id.clone(),
                            message: msg,
                        });
                        return;
                    }
                };
                hasher.update(&buf[..n]);
                let Ok(frame) = encode_transfer_chunk(id_bytes, offset, &buf[..n]) else {
                    break;
                };
                if data_tx.send(frame).await.is_err() {
                    return;
                }
                offset += n as u64;

                if last_ui_push.elapsed() >= Duration::from_millis(120) || offset >= size_bytes {
                    last_ui_push = Instant::now();
                    let secs = started.elapsed().as_secs_f64().max(0.001);
                    let speed = (offset as f64 / secs) as u64;
                    if let Ok(mut g) = mgr.inner.lock()
                        && let Some(item) = g.item_mut(&transfer_id)
                    {
                        item.bytes_done = offset;
                        item.speed_bps = speed;
                        g.bump();
                    }
                }
                tokio::task::yield_now().await;
            }

            // Wait for any already-enqueued chunks to flush into the writer before FileDone.
            while data_tx.capacity() < 16 {
                if cancel.load(Ordering::Relaxed) {
                    return;
                }
                tokio::time::sleep(Duration::from_millis(2)).await;
            }
            let sha_hex = hex_encode(hasher.finish().as_ref());
            if let Ok(wire) = encode_transfer_ctrl(&TransferCtrlMsg::FileDone {
                transfer_id: transfer_id.clone(),
                sha256_hex: sha_hex,
            }) {
                let _ = ctrl_tx.send(wire);
            }
            if let Ok(mut g) = mgr.inner.lock() {
                g.outgoing.remove(&transfer_id);
                if let Some(item) = g.item_mut(&transfer_id) {
                    item.bytes_done = offset;
                    item.status = TransferStatus::Completed;
                    item.verified_sha256 = true;
                    g.bump();
                }
            }
        });
    }

    fn handle_chunk(&self, id_bytes: &[u8; TRANSFER_ID_LEN], offset: u64, data: &[u8]) {
        let transfer_id = hex_encode(id_bytes);
        let mut fail_msg: Option<String> = None;
        let mut part_to_delete: Option<PathBuf> = None;

        if let Ok(mut g) = self.inner.lock()
            && let Some(inc) = g.incoming_active.get_mut(&transfer_id)
        {
            if offset != inc.bytes_written
                || inc.bytes_written.saturating_add(data.len() as u64) > inc.size_bytes
            {
                fail_msg = Some("Unexpected chunk offset or size mismatch.".to_string());
            } else if let Err(e) = inc.file.write_all(data) {
                fail_msg = Some(format!("Disk write failed: {e}"));
            } else {
                inc.hasher.update(data);
                inc.bytes_written += data.len() as u64;
                let now = Instant::now();
                let should_bump = now.duration_since(inc.last_speed_at)
                    >= Duration::from_millis(120)
                    || inc.bytes_written == inc.size_bytes;
                if should_bump {
                    let secs = now.duration_since(inc.started_at).as_secs_f64().max(0.001);
                    let speed = (inc.bytes_written as f64 / secs) as u64;
                    inc.last_speed_at = now;
                    inc.last_speed_bytes = inc.bytes_written;
                    let done = inc.bytes_written;
                    if let Some(item) = g.item_mut(&transfer_id) {
                        item.bytes_done = done;
                        item.speed_bps = speed;
                        g.bump();
                    }
                }
            }
            if fail_msg.is_some()
                && let Some(removed) = g.incoming_active.remove(&transfer_id)
            {
                drop(removed.file);
                part_to_delete = Some(removed.part_path);
            }
        }

        if let Some(p) = part_to_delete {
            let _ = std::fs::remove_file(p);
        }
        if let Some(msg) = fail_msg {
            self.mark_failed(&transfer_id, msg.clone());
            let _ = self.enqueue_ctrl(TransferCtrlMsg::FileError {
                transfer_id,
                message: msg,
            });
        }
    }

    fn finalize_incoming(&self, transfer_id: &str, expected_sha_hex: &str) {
        let taken = {
            let Ok(mut g) = self.inner.lock() else {
                return;
            };
            let Some(inc) = g.incoming_active.remove(transfer_id) else {
                return;
            };
            let commit_in_place = g.commit_in_place;
            let receive_dir = g.receive_dir.clone();
            if let Some(item) = g.item_mut(transfer_id) {
                item.status = TransferStatus::Verifying;
                g.bump();
            }
            (inc, commit_in_place, receive_dir)
        };
        let (mut inc, commit_in_place, receive_dir) = taken;
        let _ = inc.file.flush();
        let _ = inc.file.sync_all();
        drop(inc.file);

        if inc.bytes_written != inc.size_bytes {
            let _ = std::fs::remove_file(&inc.part_path);
            self.mark_failed(transfer_id, "Incomplete file received.".to_string());
            return;
        }
        let actual_digest = inc.hasher.finish();
        let expected_opt = hex_decode_exact::<32>(expected_sha_hex);
        let ok = expected_opt
            .map(|exp| constant_time_eq(actual_digest.as_ref(), &exp))
            .unwrap_or(false);
        if !ok {
            let _ = std::fs::remove_file(&inc.part_path);
            self.mark_failed(transfer_id, "SHA-256 checksum mismatch.".to_string());
            return;
        }

        if commit_in_place {
            let Some(dir) = receive_dir else {
                let _ = std::fs::remove_file(&inc.part_path);
                self.mark_failed(transfer_id, "Missing receive folder.".to_string());
                return;
            };
            let final_path = unique_path_in_dir(&dir, &inc.safe_name);
            if let Err(e) = std::fs::rename(&inc.part_path, &final_path) {
                let _ = std::fs::remove_file(&inc.part_path);
                self.mark_failed(transfer_id, format!("Failed to save file: {e}"));
                return;
            }
            if let Ok(mut g) = self.inner.lock()
                && let Some(item) = g.item_mut(transfer_id)
            {
                item.bytes_done = inc.bytes_written;
                item.status = TransferStatus::Completed;
                item.verified_sha256 = true;
                item.saved_path = Some(final_path.display().to_string());
                g.bump();
            }
        } else if let Ok(mut g) = self.inner.lock()
            && let Some(item) = g.item_mut(transfer_id)
        {
            item.bytes_done = inc.bytes_written;
            item.status = TransferStatus::Completed;
            item.verified_sha256 = true;
            item.needs_android_commit = true;
            item.saved_path = Some(inc.part_path.display().to_string());
            g.bump();
        }
    }
}

/// Returns a non-overwriting path inside `dir`, appending ` (2)`, ` (3)`, etc.
pub fn unique_path_in_dir(dir: &Path, safe_name: &str) -> PathBuf {
    let candidate = dir.join(safe_name);
    if !candidate.exists() {
        return candidate;
    }
    let (stem, ext) = match safe_name.rfind('.') {
        Some(idx) if idx > 0 => (&safe_name[..idx], &safe_name[idx..]),
        _ => (safe_name, ""),
    };
    let mut n = 2u32;
    loop {
        let next = dir.join(format!("{stem} ({n}){ext}"));
        if !next.exists() {
            return next;
        }
        n += 1;
    }
}
