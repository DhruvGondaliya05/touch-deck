//! Fixed-size, zero-allocation binary wire codec for Touch Deck.
//!
//! Every frame starts with a 5-byte header:
//! - bytes 0..2: magic `b"TD"`
//! - bytes 2..4: protocol version (little-endian `u16`, currently `1`)
//! - byte 4: message type tag

use crate::pairing::{MAX_DEVICE_NAME_LEN, PAIR_TOKEN_LEN, sanitize_device_name};
use serde::{Deserialize, Serialize};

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
    DeckTrigger = 20,
    BlenderNav = 21,
    BlenderCommand = 22,
    GamepadState = 23,
    GamepadStateReliable = 24,
    PenState = 25,
    PenStateReliable = 26,
}

/// Fixed size of a `GamepadState` / `GamepadStateReliable` frame (full current state).
pub const GAMEPAD_STATE_LEN: usize = HEADER_LEN + 4 + 2 + 1 + 1 + 2 + 2 + 2 + 2 + 1; // 22

/// Fixed size of a `PenState` / `PenStateReliable` frame (full current pen state).
pub const PEN_STATE_LEN: usize = HEADER_LEN + 4 + 1 + 2 + 2 + 2 + 1 + 1; // 18

pub const PEN_BTN_IN_RANGE: u8 = 0x01;
pub const PEN_BTN_IN_CONTACT: u8 = 0x02;
pub const PEN_BTN_BARREL: u8 = 0x04;
pub const PEN_BTN_ERASER: u8 = 0x08;
pub const PEN_VALID_FLAGS_MASK: u8 = 0x0F;
pub const PEN_MAX_PRESSURE_U16: u16 = 1024;
pub const PEN_MIN_TILT_I8: i8 = -90;
pub const PEN_MAX_TILT_I8: i8 = 90;

/// Standard Xbox 360 (XInput) button bitmask constants.
pub const GP_BTN_DPAD_UP: u16 = 0x0001;
pub const GP_BTN_DPAD_DOWN: u16 = 0x0002;
pub const GP_BTN_DPAD_LEFT: u16 = 0x0004;
pub const GP_BTN_DPAD_RIGHT: u16 = 0x0008;
pub const GP_BTN_START: u16 = 0x0010;
pub const GP_BTN_BACK: u16 = 0x0020;
pub const GP_BTN_LEFT_THUMB: u16 = 0x0040;
pub const GP_BTN_RIGHT_THUMB: u16 = 0x0080;
pub const GP_BTN_LEFT_SHOULDER: u16 = 0x0100;
pub const GP_BTN_RIGHT_SHOULDER: u16 = 0x0200;
pub const GP_BTN_GUIDE: u16 = 0x0400;
pub const GP_BTN_A: u16 = 0x1000;
pub const GP_BTN_B: u16 = 0x2000;
pub const GP_BTN_X: u16 = 0x4000;
pub const GP_BTN_Y: u16 = 0x8000;

/// Bitmask of all valid Xbox 360 button bits (`0x0800` is unused in XInput).
pub const GP_BTN_VALID_MASK: u16 = 0xF7FF;

/// Flag indicating Android tilt steering is actively driving the left stick.
pub const GP_FLAG_TILT_ACTIVE: u8 = 0x01;
/// Valid flags mask for `GamepadStateMsg`.
pub const GP_VALID_FLAGS_MASK: u8 = 0x01;

/// Fixed size of a `BlenderNav` loss-tolerant running-total datagram.
pub const BLENDER_NAV_LEN: usize = HEADER_LEN + 1 + 4 + 4 + 4 + 4; // 22

/// Fixed size of a reliable `BlenderCommand` Stream B frame.
pub const BLENDER_CMD_LEN: usize = HEADER_LEN + 1 + 2 + 1; // 9

/// Running-total navigation or transform gesture sent over UDP datagrams.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BlenderNavKind {
    Orbit = 0,
    Pan = 1,
    Zoom = 2,
    Transform = 3,
}

impl BlenderNavKind {
    pub fn from_u8(v: u8) -> Option<Self> {
        Some(match v {
            0 => Self::Orbit,
            1 => Self::Pan,
            2 => Self::Zoom,
            3 => Self::Transform,
            _ => return None,
        })
    }
}

/// Strict allowlist of discrete commands sent to the Blender 5.2 add-on.
/// No arbitrary Python strings or shell commands exist anywhere in this protocol.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BlenderCmd {
    SetMode = 1,            // arg_u8: 0=Object, 1=Edit, 2=Sculpt
    TransformBegin = 2,     // arg_u8: 0=Move, 1=Rotate, 2=Scale; arg_i16: precision*100
    TransformEnd = 3,       // commits 1 undo step
    TransformCancel = 4,    // restores pre-gesture snapshot
    SetAxis = 5,            // arg_u8: 0=Free, 1=X, 2=Y, 3=Z, 4=XY, 5=XZ, 6=YZ
    SetPrecision = 6,       // arg_i16: precision*100 (10..=200)
    BrushSizeDelta = 7,     // arg_i16: delta px
    BrushStrengthDelta = 8, // arg_i16: delta * 100
    BrushSymmetryX = 9,     // toggle X symmetry
    FrameDelta = 10,        // arg_i16: delta frames
    TogglePlay = 11,
    JumpStart = 12,
    JumpEnd = 13,
    ViewPreset = 14, // arg_u8: 0=Front,1=Back,2=Right,3=Left,4=Top,5=Bottom,6=Camera,7=OrthoToggle,8=FrameSelected
    SaveViewSlot = 15, // arg_u8: 0..3
    LoadViewSlot = 16, // arg_u8: 0..3
    Undo = 17,
    Redo = 18,
    ToolMenu = 19,
    AddCube = 20,
    ExtrudeRegion = 21,
    Subdivide = 22,
    ShadeSmoothToggle = 23,
    XRayToggle = 24,
}

impl BlenderCmd {
    pub fn from_u8(v: u8) -> Option<Self> {
        Some(match v {
            1 => Self::SetMode,
            2 => Self::TransformBegin,
            3 => Self::TransformEnd,
            4 => Self::TransformCancel,
            5 => Self::SetAxis,
            6 => Self::SetPrecision,
            7 => Self::BrushSizeDelta,
            8 => Self::BrushStrengthDelta,
            9 => Self::BrushSymmetryX,
            10 => Self::FrameDelta,
            11 => Self::TogglePlay,
            12 => Self::JumpStart,
            13 => Self::JumpEnd,
            14 => Self::ViewPreset,
            15 => Self::SaveViewSlot,
            16 => Self::LoadViewSlot,
            17 => Self::Undo,
            18 => Self::Redo,
            19 => Self::ToolMenu,
            20 => Self::AddCube,
            21 => Self::ExtrudeRegion,
            22 => Self::Subdivide,
            23 => Self::ShadeSmoothToggle,
            24 => Self::XRayToggle,
            _ => return None,
        })
    }
}

/// Loss-tolerant running-total navigation / transform datagram for Blender.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BlenderNavMsg {
    pub kind: BlenderNavKind,
    pub epoch: u32,
    pub seq: u32,
    pub total_a: i32,
    pub total_b: i32,
}

/// Reliable discrete command sent to the Blender 5.2 add-on via PC bridge.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct BlenderCmdMsg {
    pub cmd: BlenderCmd,
    pub arg_i16: i16,
    pub arg_u8: u8,
}

/// Full current Xbox 360 controller state (sent as loss-tolerant datagram or
/// reliably on button release / neutral reset so nothing ever stays stuck).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct GamepadStateMsg {
    pub seq: u32,
    pub buttons: u16,
    pub left_trigger: u8,
    pub right_trigger: u8,
    pub left_x: i16,
    pub left_y: i16,
    pub right_x: i16,
    pub right_y: i16,
    pub flags: u8,
}

impl GamepadStateMsg {
    /// Returns a completely neutral (zeroed) controller state keeping `seq`.
    pub const fn neutral(seq: u32) -> Self {
        Self {
            seq,
            buttons: 0,
            left_trigger: 0,
            right_trigger: 0,
            left_x: 0,
            left_y: 0,
            right_x: 0,
            right_y: 0,
            flags: 0,
        }
    }
}

/// Full current drawing-tablet pen state (loss-tolerant UDP datagram while
/// dragging, reliable Stream B frame on lift / exit / reset so contact never
/// stays stuck down).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct PenStateMsg {
    pub seq: u32,
    pub flags: u8,
    pub x: u16,
    pub y: u16,
    pub pressure: u16,
    pub tilt_x: i8,
    pub tilt_y: i8,
}

impl PenStateMsg {
    /// Returns a completely lifted (out-of-range, zero pressure) pen state.
    pub const fn lifted(seq: u32) -> Self {
        Self {
            seq,
            flags: 0,
            x: 0,
            y: 0,
            pressure: 0,
            tilt_x: 0,
            tilt_y: 0,
        }
    }
}

/// Phase reported by the phone when triggering a PC-defined deck control.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TriggerPhase {
    Tap = 0,
    Down = 1,
    Up = 2,
    Toggle = 3,
    Delta = 4,
}

impl TriggerPhase {
    pub fn from_u8(v: u8) -> Option<Self> {
        Some(match v {
            0 => Self::Tap,
            1 => Self::Down,
            2 => Self::Up,
            3 => Self::Toggle,
            4 => Self::Delta,
            _ => return None,
        })
    }
}

/// Safe allowlist of discrete keyboard keys (no arbitrary command execution).
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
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
    KeyB = 39,
    KeyD = 40,
    KeyE = 41,
    KeyG = 42,
    KeyH = 43,
    KeyI = 44,
    KeyJ = 45,
    KeyK = 46,
    KeyL = 47,
    KeyM = 48,
    KeyN = 49,
    KeyO = 50,
    KeyP = 51,
    KeyQ = 52,
    KeyR = 53,
    KeyT = 54,
    KeyU = 55,
    Digit0 = 60,
    Digit1 = 61,
    Digit2 = 62,
    Digit3 = 63,
    Digit4 = 64,
    Digit5 = 65,
    Digit6 = 66,
    Digit7 = 67,
    Digit8 = 68,
    Digit9 = 69,
    F1 = 70,
    F2 = 71,
    F3 = 72,
    F4 = 73,
    F5 = 74,
    F6 = 75,
    F7 = 76,
    F8 = 77,
    F9 = 78,
    F10 = 79,
    F11 = 80,
    F12 = 81,
    Minus = 90,
    Equal = 91,
    BracketLeft = 92,
    BracketRight = 93,
    Backslash = 94,
    Semicolon = 95,
    Quote = 96,
    Comma = 97,
    Period = 98,
    Slash = 99,
    Backquote = 100,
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
            39 => Self::KeyB,
            40 => Self::KeyD,
            41 => Self::KeyE,
            42 => Self::KeyG,
            43 => Self::KeyH,
            44 => Self::KeyI,
            45 => Self::KeyJ,
            46 => Self::KeyK,
            47 => Self::KeyL,
            48 => Self::KeyM,
            49 => Self::KeyN,
            50 => Self::KeyO,
            51 => Self::KeyP,
            52 => Self::KeyQ,
            53 => Self::KeyR,
            54 => Self::KeyT,
            55 => Self::KeyU,
            60 => Self::Digit0,
            61 => Self::Digit1,
            62 => Self::Digit2,
            63 => Self::Digit3,
            64 => Self::Digit4,
            65 => Self::Digit5,
            66 => Self::Digit6,
            67 => Self::Digit7,
            68 => Self::Digit8,
            69 => Self::Digit9,
            70 => Self::F1,
            71 => Self::F2,
            72 => Self::F3,
            73 => Self::F4,
            74 => Self::F5,
            75 => Self::F6,
            76 => Self::F7,
            77 => Self::F8,
            78 => Self::F9,
            79 => Self::F10,
            80 => Self::F11,
            81 => Self::F12,
            90 => Self::Minus,
            91 => Self::Equal,
            92 => Self::BracketLeft,
            93 => Self::BracketRight,
            94 => Self::Backslash,
            95 => Self::Semicolon,
            96 => Self::Quote,
            97 => Self::Comma,
            98 => Self::Period,
            99 => Self::Slash,
            100 => Self::Backquote,
            _ => return None,
        })
    }

    pub fn display_name(self) -> &'static str {
        match self {
            Self::Ctrl => "Ctrl",
            Self::Shift => "Shift",
            Self::Alt => "Alt",
            Self::Win => "Win",
            Self::Enter => "Enter",
            Self::Backspace => "Bksp",
            Self::Tab => "Tab",
            Self::Escape => "Esc",
            Self::Delete => "Del",
            Self::Space => "Space",
            Self::Home => "Home",
            Self::End => "End",
            Self::PageUp => "PgUp",
            Self::PageDown => "PgDn",
            Self::ArrowLeft => "←",
            Self::ArrowRight => "→",
            Self::ArrowUp => "↑",
            Self::ArrowDown => "↓",
            Self::KeyA => "A",
            Self::KeyB => "B",
            Self::KeyC => "C",
            Self::KeyD => "D",
            Self::KeyE => "E",
            Self::KeyF => "F",
            Self::KeyG => "G",
            Self::KeyH => "H",
            Self::KeyI => "I",
            Self::KeyJ => "J",
            Self::KeyK => "K",
            Self::KeyL => "L",
            Self::KeyM => "M",
            Self::KeyN => "N",
            Self::KeyO => "O",
            Self::KeyP => "P",
            Self::KeyQ => "Q",
            Self::KeyR => "R",
            Self::KeyS => "S",
            Self::KeyT => "T",
            Self::KeyU => "U",
            Self::KeyV => "V",
            Self::KeyW => "W",
            Self::KeyX => "X",
            Self::KeyY => "Y",
            Self::KeyZ => "Z",
            Self::Digit0 => "0",
            Self::Digit1 => "1",
            Self::Digit2 => "2",
            Self::Digit3 => "3",
            Self::Digit4 => "4",
            Self::Digit5 => "5",
            Self::Digit6 => "6",
            Self::Digit7 => "7",
            Self::Digit8 => "8",
            Self::Digit9 => "9",
            Self::F1 => "F1",
            Self::F2 => "F2",
            Self::F3 => "F3",
            Self::F4 => "F4",
            Self::F5 => "F5",
            Self::F6 => "F6",
            Self::F7 => "F7",
            Self::F8 => "F8",
            Self::F9 => "F9",
            Self::F10 => "F10",
            Self::F11 => "F11",
            Self::F12 => "F12",
            Self::Minus => "-",
            Self::Equal => "=",
            Self::BracketLeft => "[",
            Self::BracketRight => "]",
            Self::Backslash => "\\",
            Self::Semicolon => ";",
            Self::Quote => "'",
            Self::Comma => ",",
            Self::Period => ".",
            Self::Slash => "/",
            Self::Backquote => "`",
        }
    }
}

/// Safe media and volume controls.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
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

/// Decoded datagram (loss-tolerant pointer, scroll, Blender nav, or gamepad state).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DatagramFrame {
    PointerMove(PointerMove),
    ScrollMove(PointerMove),
    BlenderNav(BlenderNavMsg),
    GamepadState(GamepadStateMsg),
    PenState(PenStateMsg),
}

/// Reliable key press/release event.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct KeyEventMsg {
    pub key: VirtualKey,
    pub down: bool,
}

/// Reliable deck trigger referencing a PC-stored, approved control ID.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeckTriggerMsg {
    pub deck_id: String,
    pub control_id: String,
    pub phase: TriggerPhase,
    pub value: i16,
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
    DeckTrigger(DeckTriggerMsg),
    BlenderCommand(BlenderCmdMsg),
    GamepadStateReliable(GamepadStateMsg),
    PenStateReliable(PenStateMsg),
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
    if tag == MsgTag::BlenderNav as u8 {
        if bytes.len() != BLENDER_NAV_LEN {
            return Err(ProtocolError::UnexpectedLength);
        }
        let kind = BlenderNavKind::from_u8(bytes[5]).ok_or(ProtocolError::InvalidPayload)?;
        return Ok(DatagramFrame::BlenderNav(BlenderNavMsg {
            kind,
            epoch: read_u32_le(bytes, 6),
            seq: read_u32_le(bytes, 10),
            total_a: read_i32_le(bytes, 14),
            total_b: read_i32_le(bytes, 18),
        }));
    }
    if tag == MsgTag::GamepadState as u8 {
        return Ok(DatagramFrame::GamepadState(decode_gamepad_state_body(
            bytes,
        )?));
    }
    if tag == MsgTag::PenState as u8 {
        return Ok(DatagramFrame::PenState(decode_pen_state_body(bytes)?));
    }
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
pub fn encode_blender_nav(msg: BlenderNavMsg) -> [u8; BLENDER_NAV_LEN] {
    let mut buf = [0u8; BLENDER_NAV_LEN];
    write_header(&mut buf, MsgTag::BlenderNav);
    buf[5] = msg.kind as u8;
    buf[6..10].copy_from_slice(&msg.epoch.to_le_bytes());
    buf[10..14].copy_from_slice(&msg.seq.to_le_bytes());
    buf[14..18].copy_from_slice(&msg.total_a.to_le_bytes());
    buf[18..22].copy_from_slice(&msg.total_b.to_le_bytes());
    buf
}

#[inline]
pub fn encode_blender_cmd(msg: BlenderCmdMsg) -> [u8; BLENDER_CMD_LEN] {
    let mut buf = [0u8; BLENDER_CMD_LEN];
    write_header(&mut buf, MsgTag::BlenderCommand);
    buf[5] = msg.cmd as u8;
    buf[6..8].copy_from_slice(&msg.arg_i16.to_le_bytes());
    buf[8] = msg.arg_u8;
    buf
}

#[inline]
pub fn encode_gamepad_state(msg: GamepadStateMsg, reliable: bool) -> [u8; GAMEPAD_STATE_LEN] {
    let mut buf = [0u8; GAMEPAD_STATE_LEN];
    let tag = if reliable {
        MsgTag::GamepadStateReliable
    } else {
        MsgTag::GamepadState
    };
    write_header(&mut buf, tag);
    buf[5..9].copy_from_slice(&msg.seq.to_le_bytes());
    buf[9..11].copy_from_slice(&(msg.buttons & GP_BTN_VALID_MASK).to_le_bytes());
    buf[11] = msg.left_trigger;
    buf[12] = msg.right_trigger;
    buf[13..15].copy_from_slice(&msg.left_x.to_le_bytes());
    buf[15..17].copy_from_slice(&msg.left_y.to_le_bytes());
    buf[17..19].copy_from_slice(&msg.right_x.to_le_bytes());
    buf[19..21].copy_from_slice(&msg.right_y.to_le_bytes());
    buf[21] = msg.flags & GP_VALID_FLAGS_MASK;
    buf
}

#[inline]
fn decode_gamepad_state_body(bytes: &[u8]) -> Result<GamepadStateMsg, ProtocolError> {
    if bytes.len() != GAMEPAD_STATE_LEN {
        return Err(ProtocolError::UnexpectedLength);
    }
    let buttons = u16::from_le_bytes([bytes[9], bytes[10]]);
    if (buttons & !GP_BTN_VALID_MASK) != 0 {
        return Err(ProtocolError::InvalidPayload);
    }
    let flags = bytes[21];
    if (flags & !GP_VALID_FLAGS_MASK) != 0 {
        return Err(ProtocolError::InvalidPayload);
    }
    Ok(GamepadStateMsg {
        seq: read_u32_le(bytes, 5),
        buttons,
        left_trigger: bytes[11],
        right_trigger: bytes[12],
        left_x: i16::from_le_bytes([bytes[13], bytes[14]]),
        left_y: i16::from_le_bytes([bytes[15], bytes[16]]),
        right_x: i16::from_le_bytes([bytes[17], bytes[18]]),
        right_y: i16::from_le_bytes([bytes[19], bytes[20]]),
        flags,
    })
}

#[inline]
pub fn encode_pen_state(msg: PenStateMsg, reliable: bool) -> [u8; PEN_STATE_LEN] {
    let mut buf = [0u8; PEN_STATE_LEN];
    let tag = if reliable {
        MsgTag::PenStateReliable
    } else {
        MsgTag::PenState
    };
    write_header(&mut buf, tag);
    let mut flags = msg.flags & PEN_VALID_FLAGS_MASK;
    if (flags & PEN_BTN_IN_CONTACT) != 0 {
        flags |= PEN_BTN_IN_RANGE;
    }
    buf[5..9].copy_from_slice(&msg.seq.to_le_bytes());
    buf[9] = flags;
    buf[10..12].copy_from_slice(&msg.x.to_le_bytes());
    buf[12..14].copy_from_slice(&msg.y.to_le_bytes());
    buf[14..16].copy_from_slice(&msg.pressure.min(PEN_MAX_PRESSURE_U16).to_le_bytes());
    buf[16] = msg.tilt_x.clamp(PEN_MIN_TILT_I8, PEN_MAX_TILT_I8) as u8;
    buf[17] = msg.tilt_y.clamp(PEN_MIN_TILT_I8, PEN_MAX_TILT_I8) as u8;
    buf
}

#[inline]
fn decode_pen_state_body(bytes: &[u8]) -> Result<PenStateMsg, ProtocolError> {
    if bytes.len() != PEN_STATE_LEN {
        return Err(ProtocolError::UnexpectedLength);
    }
    let flags = bytes[9];
    if (flags & !PEN_VALID_FLAGS_MASK) != 0 {
        return Err(ProtocolError::InvalidPayload);
    }
    let pressure = u16::from_le_bytes([bytes[14], bytes[15]]);
    if pressure > PEN_MAX_PRESSURE_U16 {
        return Err(ProtocolError::InvalidPayload);
    }
    let tilt_x = bytes[16] as i8;
    let tilt_y = bytes[17] as i8;
    if !(PEN_MIN_TILT_I8..=PEN_MAX_TILT_I8).contains(&tilt_x)
        || !(PEN_MIN_TILT_I8..=PEN_MAX_TILT_I8).contains(&tilt_y)
    {
        return Err(ProtocolError::InvalidPayload);
    }
    Ok(PenStateMsg {
        seq: read_u32_le(bytes, 5),
        flags,
        x: u16::from_le_bytes([bytes[10], bytes[11]]),
        y: u16::from_le_bytes([bytes[12], bytes[13]]),
        pressure,
        tilt_x,
        tilt_y,
    })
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

pub fn encode_deck_trigger(msg: &DeckTriggerMsg) -> Result<Vec<u8>, ProtocolError> {
    if !crate::deck::is_valid_slug(&msg.deck_id) || !crate::deck::is_valid_slug(&msg.control_id) {
        return Err(ProtocolError::InvalidPayload);
    }
    let d_bytes = msg.deck_id.as_bytes();
    let c_bytes = msg.control_id.as_bytes();
    let total = HEADER_LEN + 1 + d_bytes.len() + 1 + c_bytes.len() + 1 + 2;
    if total > MAX_CONTROL_FRAME_LEN {
        return Err(ProtocolError::Oversized);
    }
    let mut buf = vec![0u8; total];
    write_header(&mut buf, MsgTag::DeckTrigger);
    let mut off = HEADER_LEN;
    buf[off] = d_bytes.len() as u8;
    off += 1;
    buf[off..off + d_bytes.len()].copy_from_slice(d_bytes);
    off += d_bytes.len();
    buf[off] = c_bytes.len() as u8;
    off += 1;
    buf[off..off + c_bytes.len()].copy_from_slice(c_bytes);
    off += c_bytes.len();
    buf[off] = msg.phase as u8;
    off += 1;
    buf[off..off + 2].copy_from_slice(&msg.value.to_le_bytes());
    Ok(buf)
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
        t if t == MsgTag::DeckTrigger as u8 => {
            if bytes.len() < HEADER_LEN + 7 {
                return Err(ProtocolError::Truncated);
            }
            let d_len = usize::from(bytes[HEADER_LEN]);
            if d_len == 0 || d_len > crate::deck::MAX_ID_LEN {
                return Err(ProtocolError::InvalidPayload);
            }
            let c_len_off = HEADER_LEN + 1 + d_len;
            if bytes.len() < c_len_off + 4 {
                return Err(ProtocolError::Truncated);
            }
            let c_len = usize::from(bytes[c_len_off]);
            if c_len == 0 || c_len > crate::deck::MAX_ID_LEN {
                return Err(ProtocolError::InvalidPayload);
            }
            let expected = c_len_off + 1 + c_len + 1 + 2;
            if bytes.len() != expected {
                return Err(ProtocolError::UnexpectedLength);
            }
            let deck_id = std::str::from_utf8(&bytes[HEADER_LEN + 1..c_len_off])
                .map_err(|_| ProtocolError::InvalidPayload)?;
            let control_id = std::str::from_utf8(&bytes[c_len_off + 1..c_len_off + 1 + c_len])
                .map_err(|_| ProtocolError::InvalidPayload)?;
            if !crate::deck::is_valid_slug(deck_id) || !crate::deck::is_valid_slug(control_id) {
                return Err(ProtocolError::InvalidPayload);
            }
            let phase_off = c_len_off + 1 + c_len;
            let phase =
                TriggerPhase::from_u8(bytes[phase_off]).ok_or(ProtocolError::InvalidPayload)?;
            let value = i16::from_le_bytes([bytes[phase_off + 1], bytes[phase_off + 2]]);
            Ok(EventFrame::DeckTrigger(DeckTriggerMsg {
                deck_id: deck_id.to_string(),
                control_id: control_id.to_string(),
                phase,
                value,
            }))
        }
        t if t == MsgTag::BlenderCommand as u8 => {
            if bytes.len() != BLENDER_CMD_LEN {
                return Err(ProtocolError::UnexpectedLength);
            }
            let cmd = BlenderCmd::from_u8(bytes[5]).ok_or(ProtocolError::InvalidPayload)?;
            let arg_i16 = i16::from_le_bytes([bytes[6], bytes[7]]);
            let arg_u8 = bytes[8];
            Ok(EventFrame::BlenderCommand(BlenderCmdMsg {
                cmd,
                arg_i16,
                arg_u8,
            }))
        }
        t if t == MsgTag::GamepadStateReliable as u8 => Ok(EventFrame::GamepadStateReliable(
            decode_gamepad_state_body(bytes)?,
        )),
        t if t == MsgTag::PenStateReliable as u8 => {
            Ok(EventFrame::PenStateReliable(decode_pen_state_body(bytes)?))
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
