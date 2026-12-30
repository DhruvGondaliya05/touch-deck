//! Platform-agnostic virtual Xbox 360 gamepad backend abstraction.
//!
//! Keeps driver-specific code isolated behind [`GamepadBackend`] so:
//! - Automated tests use [`FakeGamepadBackend`] and never touch real drivers.
//! - Systems without a driver installed fall back gracefully to
//!   [`NoopGamepadBackend`] or report [`GamepadDriverStatus::DriverMissing`].
//! - If ViGEmBus is replaced in the future (e.g., a signed successor driver),
//!   only the adapter module changes.

use std::collections::VecDeque;

/// Standard Xbox 360 (XInput) digital button bitmask values.
pub mod gp_btn {
    pub const DPAD_UP: u16 = 0x0001;
    pub const DPAD_DOWN: u16 = 0x0002;
    pub const DPAD_LEFT: u16 = 0x0004;
    pub const DPAD_RIGHT: u16 = 0x0008;
    pub const START: u16 = 0x0010;
    pub const BACK: u16 = 0x0020;
    pub const LEFT_THUMB: u16 = 0x0040;
    pub const RIGHT_THUMB: u16 = 0x0080;
    pub const LEFT_SHOULDER: u16 = 0x0100;
    pub const RIGHT_SHOULDER: u16 = 0x0200;
    pub const GUIDE: u16 = 0x0400;
    pub const A: u16 = 0x1000;
    pub const B: u16 = 0x2000;
    pub const X: u16 = 0x4000;
    pub const Y: u16 = 0x8000;
}

/// Full current virtual Xbox 360 controller state.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct GamepadState {
    pub buttons: u16,
    pub left_trigger: u8,
    pub right_trigger: u8,
    pub left_x: i16,
    pub left_y: i16,
    pub right_x: i16,
    pub right_y: i16,
}

impl GamepadState {
    pub const NEUTRAL: Self = Self {
        buttons: 0,
        left_trigger: 0,
        right_trigger: 0,
        left_x: 0,
        left_y: 0,
        right_x: 0,
        right_y: 0,
    };

    pub fn is_neutral(&self) -> bool {
        *self == Self::NEUTRAL
    }
}

/// Dual-motor vibration command sent back by PC games.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct RumbleState {
    pub large_motor: u8,
    pub small_motor: u8,
}

/// Current status of the virtual gamepad driver adapter.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum GamepadDriverStatus {
    /// Connected to driver and virtual Xbox 360 controller is plugged in.
    Ready,
    /// Driver is available; virtual controller spawns on first gamepad input.
    Standby,
    /// No supported virtual gamepad driver is installed on this PC.
    DriverMissing,
    /// Virtual gamepad adapter disabled on this platform/build.
    Disabled,
    /// Driver returned an error.
    Error(String),
}

impl GamepadDriverStatus {
    pub fn as_code(&self) -> &'static str {
        match self {
            Self::Ready => "ready",
            Self::Standby => "standby",
            Self::DriverMissing => "missing",
            Self::Disabled => "disabled",
            Self::Error(_) => "error",
        }
    }

    pub fn error_message(&self) -> Option<&str> {
        match self {
            Self::Error(msg) => Some(msg.as_str()),
            _ => None,
        }
    }
}

/// Interface for any Windows/future-platform virtual Xbox 360 controller driver.
pub trait GamepadBackend: Send {
    /// Human-readable driver name (e.g., `"ViGEmBus v1.22 (Xbox 360)"`).
    fn driver_name(&self) -> &'static str;

    /// Current health/availability status.
    fn status(&self) -> GamepadDriverStatus;

    /// Whether the virtual controller is currently plugged into the OS.
    fn is_active(&self) -> bool;

    /// Apply a full controller state snapshot.
    fn set_state(&mut self, state: GamepadState);

    /// Drain the latest game vibration (rumble) update if one arrived.
    fn poll_rumble(&mut self) -> Option<RumbleState>;

    /// Release all buttons/triggers/sticks to neutral and unplug if appropriate.
    ///
    /// Called on disconnect, heartbeat timeout, global pause, or leaving Gamepad mode.
    fn reset(&mut self);

    /// Probe the OS again to refresh driver availability (e.g., after install).
    fn refresh_status(&mut self) -> GamepadDriverStatus {
        self.status()
    }
}

/// Safe fallback used when no driver is built or installed.
#[derive(Debug, Default)]
pub struct NoopGamepadBackend;

impl GamepadBackend for NoopGamepadBackend {
    fn driver_name(&self) -> &'static str {
        "None (virtual gamepad driver disabled)"
    }

    fn status(&self) -> GamepadDriverStatus {
        GamepadDriverStatus::Disabled
    }

    fn is_active(&self) -> bool {
        false
    }

    fn set_state(&mut self, _state: GamepadState) {}

    fn poll_rumble(&mut self) -> Option<RumbleState> {
        None
    }

    fn reset(&mut self) {}
}

/// In-memory fake gamepad backend for unit and loopback tests.
#[derive(Debug, Default)]
pub struct FakeGamepadBackend {
    pub states: Vec<GamepadState>,
    pub current: GamepadState,
    pub reset_calls: usize,
    pub pending_rumble: VecDeque<RumbleState>,
    pub active: bool,
}

impl FakeGamepadBackend {
    pub fn queue_rumble(&mut self, large_motor: u8, small_motor: u8) {
        self.pending_rumble.push_back(RumbleState {
            large_motor,
            small_motor,
        });
    }
}

impl GamepadBackend for FakeGamepadBackend {
    fn driver_name(&self) -> &'static str {
        "FakeGamepadBackend (tests)"
    }

    fn status(&self) -> GamepadDriverStatus {
        if self.active {
            GamepadDriverStatus::Ready
        } else {
            GamepadDriverStatus::Standby
        }
    }

    fn is_active(&self) -> bool {
        self.active
    }

    fn set_state(&mut self, state: GamepadState) {
        self.active = true;
        self.current = state;
        self.states.push(state);
    }

    fn poll_rumble(&mut self) -> Option<RumbleState> {
        self.pending_rumble.pop_front()
    }

    fn reset(&mut self) {
        self.reset_calls += 1;
        self.current = GamepadState::NEUTRAL;
        self.active = false;
        self.pending_rumble.clear();
    }
}

/// Creates the best available platform gamepad backend.
pub fn create_default_gamepad_backend() -> Box<dyn GamepadBackend> {
    #[cfg(all(windows, feature = "vigem"))]
    {
        Box::new(crate::vigem_backend::VigemGamepadBackend::new())
    }
    #[cfg(not(all(windows, feature = "vigem")))]
    {
        Box::new(NoopGamepadBackend)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fake_gamepad_records_states_rumble_and_resets() {
        let mut gp = FakeGamepadBackend::default();
        assert_eq!(gp.status(), GamepadDriverStatus::Standby);

        let pressed = GamepadState {
            buttons: gp_btn::A | gp_btn::RIGHT_SHOULDER,
            left_trigger: 0,
            right_trigger: 255,
            left_x: -16_000,
            left_y: 8_000,
            right_x: 0,
            right_y: 0,
        };
        gp.set_state(pressed);
        assert_eq!(gp.status(), GamepadDriverStatus::Ready);
        assert_eq!(gp.current, pressed);
        assert_eq!(gp.states.len(), 1);

        gp.queue_rumble(200, 100);
        assert_eq!(
            gp.poll_rumble(),
            Some(RumbleState {
                large_motor: 200,
                small_motor: 100,
            })
        );
        assert_eq!(gp.poll_rumble(), None);

        gp.queue_rumble(50, 50);
        gp.reset();
        assert_eq!(gp.reset_calls, 1);
        assert!(gp.current.is_neutral());
        assert!(!gp.is_active());
        assert_eq!(gp.poll_rumble(), None);
    }
}
