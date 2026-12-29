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

/// Decoded frame on Stream B (reliable discrete input).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum EventFrame {
    PointerEnd(PointerEnd),
    MouseButton(MouseButtonMsg),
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
        t if t == MsgTag::Bye as u8 => {
            if bytes.len() != BYE_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            Ok(EventFrame::Bye)
        }
        other => Err(ProtocolError::UnknownTag(other)),
    }
}
