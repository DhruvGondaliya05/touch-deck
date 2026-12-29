//! Fixed-size, zero-allocation binary wire codec for Touch Deck.
//!
//! Every frame starts with a 5-byte header:
//! - bytes 0..2: magic `b"TD"`
//! - bytes 2..4: protocol version (little-endian `u16`, currently `1`)
//! - byte 4: message type tag

use crate::pairing::{MAX_DEVICE_NAME_LEN, PAIR_TOKEN_LEN, sanitize_device_name};

/// Magic bytes prefixing every Touch Deck frame.
pub const MAGIC: [u8; 2] = *b"TD";

/// Current wire protocol version.
pub const PROTOCOL_VERSION: u16 = 1;

/// Size of the common frame header in bytes.
pub const HEADER_LEN: usize = 5;

/// Fixed size of a `PointerMove` datagram in bytes (hot path — unchanged).
pub const POINTER_MOVE_LEN: usize = HEADER_LEN + 4 + 4 + 4 + 4 + 8; // 29

/// Fixed size of a `PointerEnd` reliable message in bytes.
pub const POINTER_END_LEN: usize = HEADER_LEN + 4 + 4 + 4 + 4 + 8; // 29

/// Fixed size of a `MouseButton` reliable message in bytes.
pub const MOUSE_BUTTON_LEN: usize = HEADER_LEN + 2; // 7

/// Fixed size of a `Heartbeat` message in bytes.
pub const HEARTBEAT_LEN: usize = HEADER_LEN; // 5

/// Fixed size of a `Ping` message in bytes.
pub const PING_LEN: usize = HEADER_LEN + 4 + 8; // 17

/// Fixed size of a `Pong` message in bytes.
pub const PONG_LEN: usize = HEADER_LEN + 4 + 8 + 8 + 8; // 33

/// Fixed size of a `Bye` message in bytes.
pub const BYE_LEN: usize = HEADER_LEN; // 5

/// Fixed size of a `ReconnectHello` message in bytes.
pub const RECONNECT_HELLO_LEN: usize = HEADER_LEN + 8; // 13

/// Fixed size of a `ReconnectReply` message in bytes.
pub const RECONNECT_REPLY_LEN: usize = HEADER_LEN + 1 + 8; // 14

/// Fixed size of a `PairReply` message in bytes (status + 6-digit SAS + server time).
pub const SAS_CODE_LEN: usize = 6;
pub const PAIR_REPLY_LEN: usize = HEADER_LEN + 1 + SAS_CODE_LEN + 8; // 20

/// Fixed size of a `ScrollMove` / `ScrollEnd` message in bytes.
pub const SCROLL_MOVE_LEN: usize = HEADER_LEN + 4 + 4 + 4 + 4 + 8; // 29

/// Fixed size of a `KeyEvent` message in bytes.
pub const KEY_EVENT_LEN: usize = HEADER_LEN + 2; // 7

/// Fixed size of a `MediaKey` message in bytes.
pub const MEDIA_KEY_LEN: usize = HEADER_LEN + 1; // 6

/// Fixed size of a `ZoomStep` message in bytes.
pub const ZOOM_STEP_LEN: usize = HEADER_LEN + 2; // 7

/// Hard maximum UTF-8 bytes allowed in a single `UnicodeText` frame.
pub const MAX_UNICODE_TEXT_BYTES: usize = 64;

/// Hard maximum size for any datagram accepted from the network.
pub const MAX_DATAGRAM_LEN: usize = 64;

/// Hard maximum size for any single control/event frame accepted from a stream.
pub const MAX_CONTROL_FRAME_LEN: usize = 255;

/// Message type tags.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MsgTag {
    PointerMove = 1,
    PointerEnd = 2,
    MouseButton = 3,
    Heartbeat = 4,
    Ping = 5,
    Pong = 6,
    Bye = 9,
    PairRequest = 10,
    PairReply = 11,
    ReconnectHello = 12,
    ReconnectReply = 13,
    ScrollMove = 14,
    ScrollEnd = 15,
    KeyEvent = 16,
    UnicodeText = 17,
    MediaKey = 18,
    ZoomStep = 19,
}

/// Safe allowlist of discrete keyboard keys (no arbitrary command execution).
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum VirtualKey {
    Ctrl = 1,
    Shift = 2,
    Alt = 3,
    Win = 4,
    Enter = 10,
    Backspace = 11,
    Tab = 12,
    Escape = 13,
    Delete = 14,
    Space = 15,
    Home = 16,
    End = 17,
    PageUp = 18,
    PageDown = 19,
    ArrowLeft = 20,
    ArrowRight = 21,
    ArrowUp = 22,
    ArrowDown = 23,
    KeyA = 30,
    KeyC = 31,
    KeyF = 32,
    KeyS = 33,
    KeyV = 34,
    KeyW = 35,
    KeyX = 36,
    KeyY = 37,
    KeyZ = 38,
}

impl VirtualKey {
    pub fn from_u8(v: u8) -> Option<Self> {
        Some(match v {
            1 => Self::Ctrl,
            2 => Self::Shift,
            3 => Self::Alt,
            4 => Self::Win,
            10 => Self::Enter,
            11 => Self::Backspace,
            12 => Self::Tab,
            13 => Self::Escape,
            14 => Self::Delete,
            15 => Self::Space,
            16 => Self::Home,
            17 => Self::End,
            18 => Self::PageUp,
            19 => Self::PageDown,
            20 => Self::ArrowLeft,
            21 => Self::ArrowRight,
            22 => Self::ArrowUp,
            23 => Self::ArrowDown,
            30 => Self::KeyA,
            31 => Self::KeyC,
            32 => Self::KeyF,
            33 => Self::KeyS,
            34 => Self::KeyV,
            35 => Self::KeyW,
            36 => Self::KeyX,
            37 => Self::KeyY,
            38 => Self::KeyZ,
            _ => return None,
        })
    }
}

/// Safe media and volume controls.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum MediaAction {
    PlayPause = 1,
    Next = 2,
    Previous = 3,
    VolumeDown = 4,
    VolumeUp = 5,
    Mute = 6,
}

impl MediaAction {
    pub fn from_u8(v: u8) -> Option<Self> {
        Some(match v {
            1 => Self::PlayPause,
            2 => Self::Next,
            3 => Self::Previous,
            4 => Self::VolumeDown,
            5 => Self::VolumeUp,
            6 => Self::Mute,
            _ => return None,
        })
    }
}

/// Mouse buttons supported so far.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MouseBtn {
    Left = 1,
    Right = 2,
}

/// Pairing status sent from PC to phone on Stream A.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PairStatus {
    PendingApproval = 0,
    Approved = 1,
    Denied = 2,
    InvalidToken = 3,
    ExpiredToken = 4,
    RateLimited = 5,
    Busy = 6,
    BadVersion = 7,
}

/// Reconnect status sent from PC to phone on Stream A after mTLS succeeds.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReconnectStatus {
    Accepted = 0,
    Revoked = 1,
    Busy = 2,
    BadVersion = 3,
}

/// Errors returned when validating or decoding a frame.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ProtocolError {
    Oversized,
    Truncated,
    BadMagic,
    UnsupportedVersion(u16),
    UnknownTag(u8),
    InvalidPayload,
    UnexpectedLength,
}

/// Loss-tolerant pointer running-total datagram.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PointerMove {
    pub epoch: u32,
    pub seq: u32,
    pub total_dx: i32,
    pub total_dy: i32,
    pub client_send_us: u64,
}

/// Reliable finger-lift message delivering final totals and closing the epoch.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PointerEnd {
    pub epoch: u32,
    pub seq: u32,
    pub total_dx: i32,
    pub total_dy: i32,
    pub client_send_us: u64,
}

/// Reliable mouse button transition.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct MouseButtonMsg {
    pub button: MouseBtn,
    pub down: bool,
}

/// Dedicated timing ping sent from phone to PC.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PingMsg {
    pub ping_id: u32,
    pub t1_client_send_us: u64,
}

/// Dedicated timing pong echoed by PC back to phone.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PongMsg {
    pub ping_id: u32,
    pub t1_client_send_us: u64,
    pub t2_pc_recv_us: u64,
    pub t3_pc_send_us: u64,
}

/// First message sent inside an encrypted mTLS pairing connection.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PairRequest {
    pub token: [u8; PAIR_TOKEN_LEN],
    pub phone_name: String,
    pub client_send_us: u64,
}

/// Reply sent from PC to phone during pairing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PairReply {
    pub status: PairStatus,
    pub sas_code: [u8; SAS_CODE_LEN],
    pub server_time_us: u64,
}

/// First message sent on a previously-paired mTLS reconnect.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ReconnectHello {
    pub client_send_us: u64,
}

/// Reply sent from PC to phone on reconnect.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ReconnectReply {
    pub status: ReconnectStatus,
    pub server_time_us: u64,
}

/// Decoded frame on Stream A (pairing, reconnect, heartbeat, ping/pong).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ControlFrame {
    PairRequest(PairRequest),
    PairReply(PairReply),
    ReconnectHello(ReconnectHello),
    ReconnectReply(ReconnectReply),
    Heartbeat,
    Ping(PingMsg),
    Pong(PongMsg),
    Bye,
}

/// Decoded datagram (loss-tolerant pointer or scroll running total).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DatagramFrame {
    PointerMove(PointerMove),
    ScrollMove(PointerMove),
}

/// Reliable key press/release event.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct KeyEventMsg {
    pub key: VirtualKey,
    pub down: bool,
}

/// Decoded frame on Stream B (reliable discrete input).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EventFrame {
    PointerEnd(PointerEnd),
    MouseButton(MouseButtonMsg),
    ScrollEnd(PointerEnd),
    KeyEvent(KeyEventMsg),
    UnicodeText(String),
    MediaKey(MediaAction),
    ZoomStep(i16),
    Bye,
}

#[inline]
fn write_header(buf: &mut [u8], tag: MsgTag) {
    buf[0..2].copy_from_slice(&MAGIC);
    buf[2..4].copy_from_slice(&PROTOCOL_VERSION.to_le_bytes());
    buf[4] = tag as u8;
}

#[inline]
fn parse_header(bytes: &[u8], max_len: usize) -> Result<u8, ProtocolError> {
    if bytes.len() > max_len {
        return Err(ProtocolError::Oversized);
    }
    if bytes.len() < HEADER_LEN {
        return Err(ProtocolError::Truncated);
    }
    if bytes[0..2] != MAGIC {
        return Err(ProtocolError::BadMagic);
    }
    let version = u16::from_le_bytes([bytes[2], bytes[3]]);
    if version != PROTOCOL_VERSION {
        return Err(ProtocolError::UnsupportedVersion(version));
    }
    Ok(bytes[4])
}

#[inline]
pub fn read_u32_le(bytes: &[u8], offset: usize) -> u32 {
    u32::from_le_bytes([
        bytes[offset],
        bytes[offset + 1],
        bytes[offset + 2],
        bytes[offset + 3],
    ])
}

#[inline]
pub fn read_i32_le(bytes: &[u8], offset: usize) -> i32 {
    i32::from_le_bytes([
        bytes[offset],
        bytes[offset + 1],
        bytes[offset + 2],
        bytes[offset + 3],
    ])
}

#[inline]
pub fn read_u64_le(bytes: &[u8], offset: usize) -> u64 {
    u64::from_le_bytes([
        bytes[offset],
        bytes[offset + 1],
        bytes[offset + 2],
        bytes[offset + 3],
        bytes[offset + 4],
        bytes[offset + 5],
        bytes[offset + 6],
        bytes[offset + 7],
    ])
}

#[inline]
pub fn encode_pointer_move(msg: PointerMove) -> [u8; POINTER_MOVE_LEN] {
    let mut buf = [0u8; POINTER_MOVE_LEN];
    write_header(&mut buf, MsgTag::PointerMove);
    buf[5..9].copy_from_slice(&msg.epoch.to_le_bytes());
    buf[9..13].copy_from_slice(&msg.seq.to_le_bytes());
    buf[13..17].copy_from_slice(&msg.total_dx.to_le_bytes());
    buf[17..21].copy_from_slice(&msg.total_dy.to_le_bytes());
    buf[21..29].copy_from_slice(&msg.client_send_us.to_le_bytes());
    buf
}

#[inline]
pub fn decode_pointer_move(bytes: &[u8]) -> Result<PointerMove, ProtocolError> {
    let tag = parse_header(bytes, MAX_DATAGRAM_LEN)?;
    if tag != MsgTag::PointerMove as u8 {
        return Err(ProtocolError::UnknownTag(tag));
    }
    if bytes.len() != POINTER_MOVE_LEN {
        return Err(ProtocolError::UnexpectedLength);
    }
    Ok(PointerMove {
        epoch: read_u32_le(bytes, 5),
        seq: read_u32_le(bytes, 9),
        total_dx: read_i32_le(bytes, 13),
        total_dy: read_i32_le(bytes, 17),
        client_send_us: read_u64_le(bytes, 21),
    })
}

#[inline]
pub fn decode_datagram(bytes: &[u8]) -> Result<DatagramFrame, ProtocolError> {
    let tag = parse_header(bytes, MAX_DATAGRAM_LEN)?;
    if bytes.len() != POINTER_MOVE_LEN {
        return Err(ProtocolError::UnexpectedLength);
    }
    let msg = PointerMove {
        epoch: read_u32_le(bytes, 5),
        seq: read_u32_le(bytes, 9),
        total_dx: read_i32_le(bytes, 13),
        total_dy: read_i32_le(bytes, 17),
        client_send_us: read_u64_le(bytes, 21),
    };
    if tag == MsgTag::PointerMove as u8 {
        Ok(DatagramFrame::PointerMove(msg))
    } else if tag == MsgTag::ScrollMove as u8 {
        Ok(DatagramFrame::ScrollMove(msg))
    } else {
        Err(ProtocolError::UnknownTag(tag))
    }
}

#[inline]
pub fn encode_scroll_move(msg: PointerMove) -> [u8; SCROLL_MOVE_LEN] {
    let mut buf = [0u8; SCROLL_MOVE_LEN];
    write_header(&mut buf, MsgTag::ScrollMove);
    buf[5..9].copy_from_slice(&msg.epoch.to_le_bytes());
    buf[9..13].copy_from_slice(&msg.seq.to_le_bytes());
    buf[13..17].copy_from_slice(&msg.total_dx.to_le_bytes());
    buf[17..21].copy_from_slice(&msg.total_dy.to_le_bytes());
    buf[21..29].copy_from_slice(&msg.client_send_us.to_le_bytes());
    buf
}

#[inline]
pub fn encode_scroll_end(msg: PointerEnd) -> [u8; SCROLL_MOVE_LEN] {
    let mut buf = [0u8; SCROLL_MOVE_LEN];
    write_header(&mut buf, MsgTag::ScrollEnd);
    buf[5..9].copy_from_slice(&msg.epoch.to_le_bytes());
    buf[9..13].copy_from_slice(&msg.seq.to_le_bytes());
    buf[13..17].copy_from_slice(&msg.total_dx.to_le_bytes());
    buf[17..21].copy_from_slice(&msg.total_dy.to_le_bytes());
    buf[21..29].copy_from_slice(&msg.client_send_us.to_le_bytes());
    buf
}

#[inline]
pub fn encode_key_event(msg: KeyEventMsg) -> [u8; KEY_EVENT_LEN] {
    let mut buf = [0u8; KEY_EVENT_LEN];
    write_header(&mut buf, MsgTag::KeyEvent);
    buf[5] = msg.key as u8;
    buf[6] = u8::from(msg.down);
    buf
}

pub fn encode_unicode_text(text: &str) -> Result<Vec<u8>, ProtocolError> {
    let bytes = text.as_bytes();
    if bytes.is_empty() || bytes.len() > MAX_UNICODE_TEXT_BYTES || bytes.contains(&0) {
        return Err(ProtocolError::InvalidPayload);
    }
    let mut buf = vec![0u8; HEADER_LEN + 1 + bytes.len()];
    write_header(&mut buf, MsgTag::UnicodeText);
    buf[5] = bytes.len() as u8;
    buf[6..].copy_from_slice(bytes);
    Ok(buf)
}

#[inline]
pub fn encode_media_key(action: MediaAction) -> [u8; MEDIA_KEY_LEN] {
    let mut buf = [0u8; MEDIA_KEY_LEN];
    write_header(&mut buf, MsgTag::MediaKey);
    buf[5] = action as u8;
    buf
}

#[inline]
pub fn encode_zoom_step(delta: i16) -> [u8; ZOOM_STEP_LEN] {
    let mut buf = [0u8; ZOOM_STEP_LEN];
    write_header(&mut buf, MsgTag::ZoomStep);
    buf[5..7].copy_from_slice(&delta.to_le_bytes());
    buf
}

#[inline]
pub fn encode_pointer_end(msg: PointerEnd) -> [u8; POINTER_END_LEN] {
    let mut buf = [0u8; POINTER_END_LEN];
    write_header(&mut buf, MsgTag::PointerEnd);
    buf[5..9].copy_from_slice(&msg.epoch.to_le_bytes());
    buf[9..13].copy_from_slice(&msg.seq.to_le_bytes());
    buf[13..17].copy_from_slice(&msg.total_dx.to_le_bytes());
    buf[17..21].copy_from_slice(&msg.total_dy.to_le_bytes());
    buf[21..29].copy_from_slice(&msg.client_send_us.to_le_bytes());
    buf
}

#[inline]
pub fn encode_mouse_button(msg: MouseButtonMsg) -> [u8; MOUSE_BUTTON_LEN] {
    let mut buf = [0u8; MOUSE_BUTTON_LEN];
    write_header(&mut buf, MsgTag::MouseButton);
    buf[5] = msg.button as u8;
    buf[6] = u8::from(msg.down);
    buf
}

#[inline]
pub fn encode_heartbeat() -> [u8; HEARTBEAT_LEN] {
    let mut buf = [0u8; HEARTBEAT_LEN];
    write_header(&mut buf, MsgTag::Heartbeat);
    buf
}

#[inline]
pub fn encode_bye() -> [u8; BYE_LEN] {
    let mut buf = [0u8; BYE_LEN];
    write_header(&mut buf, MsgTag::Bye);
    buf
}

#[inline]
pub fn encode_ping(msg: PingMsg) -> [u8; PING_LEN] {
    let mut buf = [0u8; PING_LEN];
    write_header(&mut buf, MsgTag::Ping);
    buf[5..9].copy_from_slice(&msg.ping_id.to_le_bytes());
    buf[9..17].copy_from_slice(&msg.t1_client_send_us.to_le_bytes());
    buf
}

#[inline]
pub fn encode_pong(msg: PongMsg) -> [u8; PONG_LEN] {
    let mut buf = [0u8; PONG_LEN];
    write_header(&mut buf, MsgTag::Pong);
    buf[5..9].copy_from_slice(&msg.ping_id.to_le_bytes());
    buf[9..17].copy_from_slice(&msg.t1_client_send_us.to_le_bytes());
    buf[17..25].copy_from_slice(&msg.t2_pc_recv_us.to_le_bytes());
    buf[25..33].copy_from_slice(&msg.t3_pc_send_us.to_le_bytes());
    buf
}

pub fn encode_pair_request(msg: &PairRequest) -> Result<Vec<u8>, ProtocolError> {
    let name = sanitize_device_name(&msg.phone_name);
    let name_bytes = name.as_bytes();
    if name_bytes.is_empty() || name_bytes.len() > MAX_DEVICE_NAME_LEN {
        return Err(ProtocolError::InvalidPayload);
    }
    let total = HEADER_LEN + PAIR_TOKEN_LEN + 8 + 1 + name_bytes.len();
    if total > MAX_CONTROL_FRAME_LEN {
        return Err(ProtocolError::Oversized);
    }
    let mut buf = vec![0u8; total];
    write_header(&mut buf, MsgTag::PairRequest);
    buf[5..21].copy_from_slice(&msg.token);
    buf[21..29].copy_from_slice(&msg.client_send_us.to_le_bytes());
    buf[29] = name_bytes.len() as u8;
    buf[30..].copy_from_slice(name_bytes);
    Ok(buf)
}

#[inline]
pub fn encode_pair_reply(msg: PairReply) -> [u8; PAIR_REPLY_LEN] {
    let mut buf = [0u8; PAIR_REPLY_LEN];
    write_header(&mut buf, MsgTag::PairReply);
    buf[5] = msg.status as u8;
    buf[6..12].copy_from_slice(&msg.sas_code);
    buf[12..20].copy_from_slice(&msg.server_time_us.to_le_bytes());
    buf
}

#[inline]
pub fn encode_reconnect_hello(msg: ReconnectHello) -> [u8; RECONNECT_HELLO_LEN] {
    let mut buf = [0u8; RECONNECT_HELLO_LEN];
    write_header(&mut buf, MsgTag::ReconnectHello);
    buf[5..13].copy_from_slice(&msg.client_send_us.to_le_bytes());
    buf
}

#[inline]
pub fn encode_reconnect_reply(msg: ReconnectReply) -> [u8; RECONNECT_REPLY_LEN] {
    let mut buf = [0u8; RECONNECT_REPLY_LEN];
    write_header(&mut buf, MsgTag::ReconnectReply);
    buf[5] = msg.status as u8;
    buf[6..14].copy_from_slice(&msg.server_time_us.to_le_bytes());
    buf
}

/// Peek only the protocol version from a raw header without checking tag.
pub fn parse_raw_version(bytes: &[u8]) -> Result<u16, ProtocolError> {
    if bytes.len() > MAX_CONTROL_FRAME_LEN {
        return Err(ProtocolError::Oversized);
    }
    if bytes.len() < HEADER_LEN {
        return Err(ProtocolError::Truncated);
    }
    if bytes[0..2] != MAGIC {
        return Err(ProtocolError::BadMagic);
    }
    Ok(u16::from_le_bytes([bytes[2], bytes[3]]))
}

pub fn decode_control_frame(bytes: &[u8]) -> Result<ControlFrame, ProtocolError> {
    let tag = parse_header(bytes, MAX_CONTROL_FRAME_LEN)?;
    match tag {
        t if t == MsgTag::PairRequest as u8 => {
            if bytes.len() < 31 {
                return Err(ProtocolError::Truncated);
            }
            let name_len = usize::from(bytes[29]);
            if name_len == 0 || name_len > MAX_DEVICE_NAME_LEN || bytes.len() != 30 + name_len {
                return Err(ProtocolError::InvalidPayload);
            }
            let raw_name =
                std::str::from_utf8(&bytes[30..]).map_err(|_| ProtocolError::InvalidPayload)?;
            let phone_name = sanitize_device_name(raw_name);
            if phone_name.is_empty() {
                return Err(ProtocolError::InvalidPayload);
            }
            let mut token = [0u8; PAIR_TOKEN_LEN];
            token.copy_from_slice(&bytes[5..21]);
            Ok(ControlFrame::PairRequest(PairRequest {
                token,
                phone_name,
                client_send_us: read_u64_le(bytes, 21),
            }))
        }
        t if t == MsgTag::PairReply as u8 => {
            if bytes.len() != PAIR_REPLY_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            let status = match bytes[5] {
                0 => PairStatus::PendingApproval,
                1 => PairStatus::Approved,
                2 => PairStatus::Denied,
                3 => PairStatus::InvalidToken,
                4 => PairStatus::ExpiredToken,
                5 => PairStatus::RateLimited,
                6 => PairStatus::Busy,
                7 => PairStatus::BadVersion,
                _ => return Err(ProtocolError::InvalidPayload),
            };
            let mut sas_code = [0u8; SAS_CODE_LEN];
            sas_code.copy_from_slice(&bytes[6..12]);
            Ok(ControlFrame::PairReply(PairReply {
                status,
                sas_code,
                server_time_us: read_u64_le(bytes, 12),
            }))
        }
        t if t == MsgTag::ReconnectHello as u8 => {
            if bytes.len() != RECONNECT_HELLO_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            Ok(ControlFrame::ReconnectHello(ReconnectHello {
                client_send_us: read_u64_le(bytes, 5),
            }))
        }
        t if t == MsgTag::ReconnectReply as u8 => {
            if bytes.len() != RECONNECT_REPLY_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            let status = match bytes[5] {
                0 => ReconnectStatus::Accepted,
                1 => ReconnectStatus::Revoked,
                2 => ReconnectStatus::Busy,
                3 => ReconnectStatus::BadVersion,
                _ => return Err(ProtocolError::InvalidPayload),
            };
            Ok(ControlFrame::ReconnectReply(ReconnectReply {
                status,
                server_time_us: read_u64_le(bytes, 6),
            }))
        }
        t if t == MsgTag::Heartbeat as u8 => {
            if bytes.len() != HEARTBEAT_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            Ok(ControlFrame::Heartbeat)
        }
        t if t == MsgTag::Ping as u8 => {
            if bytes.len() != PING_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            Ok(ControlFrame::Ping(PingMsg {
                ping_id: read_u32_le(bytes, 5),
                t1_client_send_us: read_u64_le(bytes, 9),
            }))
        }
        t if t == MsgTag::Pong as u8 => {
            if bytes.len() != PONG_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            Ok(ControlFrame::Pong(PongMsg {
                ping_id: read_u32_le(bytes, 5),
                t1_client_send_us: read_u64_le(bytes, 9),
                t2_pc_recv_us: read_u64_le(bytes, 17),
                t3_pc_send_us: read_u64_le(bytes, 25),
            }))
        }
        t if t == MsgTag::Bye as u8 => {
            if bytes.len() != BYE_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            Ok(ControlFrame::Bye)
        }
        other => Err(ProtocolError::UnknownTag(other)),
    }
}

pub fn decode_event_frame(bytes: &[u8]) -> Result<EventFrame, ProtocolError> {
    let tag = parse_header(bytes, MAX_CONTROL_FRAME_LEN)?;
    match tag {
        t if t == MsgTag::PointerEnd as u8 => {
            if bytes.len() != POINTER_END_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            Ok(EventFrame::PointerEnd(PointerEnd {
                epoch: read_u32_le(bytes, 5),
                seq: read_u32_le(bytes, 9),
                total_dx: read_i32_le(bytes, 13),
                total_dy: read_i32_le(bytes, 17),
                client_send_us: read_u64_le(bytes, 21),
            }))
        }
        t if t == MsgTag::MouseButton as u8 => {
            if bytes.len() != MOUSE_BUTTON_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            let button = match bytes[5] {
                1 => MouseBtn::Left,
                2 => MouseBtn::Right,
                _ => return Err(ProtocolError::InvalidPayload),
            };
            let down = match bytes[6] {
                0 => false,
                1 => true,
                _ => return Err(ProtocolError::InvalidPayload),
            };
            Ok(EventFrame::MouseButton(MouseButtonMsg { button, down }))
        }
        t if t == MsgTag::ScrollEnd as u8 => {
            if bytes.len() != SCROLL_MOVE_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            Ok(EventFrame::ScrollEnd(PointerEnd {
                epoch: read_u32_le(bytes, 5),
                seq: read_u32_le(bytes, 9),
                total_dx: read_i32_le(bytes, 13),
                total_dy: read_i32_le(bytes, 17),
                client_send_us: read_u64_le(bytes, 21),
            }))
        }
        t if t == MsgTag::KeyEvent as u8 => {
            if bytes.len() != KEY_EVENT_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            let key = VirtualKey::from_u8(bytes[5]).ok_or(ProtocolError::InvalidPayload)?;
            let down = match bytes[6] {
                0 => false,
                1 => true,
                _ => return Err(ProtocolError::InvalidPayload),
            };
            Ok(EventFrame::KeyEvent(KeyEventMsg { key, down }))
        }
        t if t == MsgTag::UnicodeText as u8 => {
            if bytes.len() < HEADER_LEN + 2 {
                return Err(ProtocolError::Truncated);
            }
            let len = usize::from(bytes[5]);
            if len == 0 || len > MAX_UNICODE_TEXT_BYTES || bytes.len() != HEADER_LEN + 1 + len {
                return Err(ProtocolError::InvalidPayload);
            }
            let raw = &bytes[6..];
            if raw.contains(&0) {
                return Err(ProtocolError::InvalidPayload);
            }
            let s = std::str::from_utf8(raw).map_err(|_| ProtocolError::InvalidPayload)?;
            Ok(EventFrame::UnicodeText(s.to_string()))
        }
        t if t == MsgTag::MediaKey as u8 => {
            if bytes.len() != MEDIA_KEY_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            let action = MediaAction::from_u8(bytes[5]).ok_or(ProtocolError::InvalidPayload)?;
            Ok(EventFrame::MediaKey(action))
        }
        t if t == MsgTag::ZoomStep as u8 => {
            if bytes.len() != ZOOM_STEP_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            let delta = i16::from_le_bytes([bytes[5], bytes[6]]);
            if delta == 0 {
                return Err(ProtocolError::InvalidPayload);
            }
            Ok(EventFrame::ZoomStep(delta))
        }
        t if t == MsgTag::Bye as u8 => {
            if bytes.len() != BYE_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            Ok(EventFrame::Bye)
        }
        other => Err(ProtocolError::UnknownTag(other)),
    }
}
