//! Fixed-size, zero-allocation binary wire codec for Touch Deck.
//!
//! Every frame starts with a 5-byte header:
//! - bytes 0..2: magic `b"TD"`
//! - bytes 2..4: protocol version (little-endian `u16`, currently `1`)
//! - byte 4: message type tag

/// Magic bytes prefixing every Touch Deck frame.
pub const MAGIC: [u8; 2] = *b"TD";

/// Current wire protocol version.
pub const PROTOCOL_VERSION: u16 = 1;

/// Size of the common frame header in bytes.
pub const HEADER_LEN: usize = 5;

/// Fixed size of a `PointerMove` datagram in bytes.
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

/// Fixed size of a `ClientHello` message in bytes (secret code is 8 ASCII bytes).
pub const SECRET_CODE_LEN: usize = 8;
pub const CLIENT_HELLO_LEN: usize = HEADER_LEN + SECRET_CODE_LEN + 8; // 21

/// Fixed size of a `ServerHello` message in bytes (4-byte fingerprint prefix).
pub const FINGERPRINT_PREFIX_LEN: usize = 4;
pub const SERVER_HELLO_LEN: usize = HEADER_LEN + 1 + 1 + FINGERPRINT_PREFIX_LEN + 8; // 19

/// Fixed size of a `Bye` message in bytes.
pub const BYE_LEN: usize = HEADER_LEN; // 5

/// Hard maximum size for any datagram accepted from the network.
pub const MAX_DATAGRAM_LEN: usize = 64;

/// Hard maximum size for any single control/event frame accepted from a stream.
pub const MAX_CONTROL_FRAME_LEN: usize = 128;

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
    ClientHello = 7,
    ServerHello = 8,
    Bye = 9,
}

/// Mouse buttons supported by Milestone 1.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MouseBtn {
    Left = 1,
    Right = 2,
}

/// Auth response code in `ServerHello`.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AuthStatus {
    Accepted = 0,
    InvalidCode = 1,
    RateLimited = 2,
    Busy = 3,
    BadVersion = 4,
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

/// Initial authentication frame sent over encrypted Stream A.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ClientHello {
    pub secret_code: [u8; SECRET_CODE_LEN],
    pub client_send_us: u64,
}

/// Server authentication reply over encrypted Stream A.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ServerHello {
    pub status: AuthStatus,
    pub fp_prefix: [u8; FINGERPRINT_PREFIX_LEN],
    pub server_time_us: u64,
}

/// Decoded frame on Stream A (auth, heartbeat, ping/pong).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ControlFrame {
    ClientHello(ClientHello),
    ServerHello(ServerHello),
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

#[inline]
pub fn encode_client_hello(msg: ClientHello) -> [u8; CLIENT_HELLO_LEN] {
    let mut buf = [0u8; CLIENT_HELLO_LEN];
    write_header(&mut buf, MsgTag::ClientHello);
    buf[5..13].copy_from_slice(&msg.secret_code);
    buf[13..21].copy_from_slice(&msg.client_send_us.to_le_bytes());
    buf
}

#[inline]
pub fn encode_server_hello(msg: ServerHello) -> [u8; SERVER_HELLO_LEN] {
    let mut buf = [0u8; SERVER_HELLO_LEN];
    write_header(&mut buf, MsgTag::ServerHello);
    buf[5] = msg.status as u8;
    buf[6] = 0; // reserved
    buf[7..11].copy_from_slice(&msg.fp_prefix);
    buf[11..19].copy_from_slice(&msg.server_time_us.to_le_bytes());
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
        t if t == MsgTag::ClientHello as u8 => {
            if bytes.len() != CLIENT_HELLO_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            let mut secret_code = [0u8; SECRET_CODE_LEN];
            secret_code.copy_from_slice(&bytes[5..13]);
            Ok(ControlFrame::ClientHello(ClientHello {
                secret_code,
                client_send_us: read_u64_le(bytes, 13),
            }))
        }
        t if t == MsgTag::ServerHello as u8 => {
            if bytes.len() != SERVER_HELLO_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            let status = match bytes[5] {
                0 => AuthStatus::Accepted,
                1 => AuthStatus::InvalidCode,
                2 => AuthStatus::RateLimited,
                3 => AuthStatus::Busy,
                4 => AuthStatus::BadVersion,
                _ => return Err(ProtocolError::InvalidPayload),
            };
            let mut fp_prefix = [0u8; FINGERPRINT_PREFIX_LEN];
            fp_prefix.copy_from_slice(&bytes[7..11]);
            Ok(ControlFrame::ServerHello(ServerHello {
                status,
                fp_prefix,
                server_time_us: read_u64_le(bytes, 11),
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
