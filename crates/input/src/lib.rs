//! Input backend abstraction for Touch Deck.
//!
//! Automated tests always use [`FakeInputBackend`] so they never move the real
//! mouse or press real keys.

use std::collections::HashSet;

pub mod gamepad;
pub mod pen;
pub use gamepad::{
    FakeGamepadBackend, GamepadBackend, GamepadDriverStatus, GamepadState, NoopGamepadBackend,
    RumbleState, create_default_gamepad_backend, gp_btn,
};
#[cfg(windows)]
pub use pen::WindowsPenBackend;
pub use pen::{
    FakePenBackend, NoopPenBackend, PenBackend, PenRegionMode, PenState, PenTestReport, ScreenRect,
    map_pen_to_pixels, run_tapered_pen_test,
};

#[cfg(all(windows, feature = "vigem"))]
mod vigem_backend;

#[cfg(all(windows, feature = "vigem"))]
pub use vigem_backend::VigemGamepadBackend;

#[cfg(windows)]
mod windows_backend;

#[cfg(windows)]
pub use windows_backend::WindowsInputBackend;

/// Mouse buttons supported by Touch Deck.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum InputMouseButton {
    Left,
    Right,
}

/// Safe allowlist of keyboard keys mapped by the input backend.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum InputKey {
    Ctrl,
    Shift,
    Alt,
    Win,
    Enter,
    Backspace,
    Tab,
    Escape,
    Delete,
    Space,
    Home,
    End,
    PageUp,
    PageDown,
    ArrowLeft,
    ArrowRight,
    ArrowUp,
    ArrowDown,
    KeyA,
    KeyB,
    KeyC,
    KeyD,
    KeyE,
    KeyF,
    KeyG,
    KeyH,
    KeyI,
    KeyJ,
    KeyK,
    KeyL,
    KeyM,
    KeyN,
    KeyO,
    KeyP,
    KeyQ,
    KeyR,
    KeyS,
    KeyT,
    KeyU,
    KeyV,
    KeyW,
    KeyX,
    KeyY,
    KeyZ,
    Digit0,
    Digit1,
    Digit2,
    Digit3,
    Digit4,
    Digit5,
    Digit6,
    Digit7,
    Digit8,
    Digit9,
    F1,
    F2,
    F3,
    F4,
    F5,
    F6,
    F7,
    F8,
    F9,
    F10,
    F11,
    F12,
    Minus,
    Equal,
    BracketLeft,
    BracketRight,
    Backslash,
    Semicolon,
    Quote,
    Comma,
    Period,
    Slash,
    Backquote,
}

/// Safe media and volume controls.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum InputMediaKey {
    PlayPause,
    Next,
    Previous,
    VolumeDown,
    VolumeUp,
    Mute,
}

/// Platform-independent interface for injecting PC input safely.
pub trait InputBackend {
    /// Move the pointer by a relative delta in pixels.
    fn move_pointer(&mut self, dx: i32, dy: i32);

    /// Press or release a mouse button.
    fn set_mouse_button(&mut self, button: InputMouseButton, down: bool);

    /// Scroll horizontally (`dx`) and vertically (`dy`) in Win32 wheel units
    /// (`120` = one standard wheel notch; positive `dy` scrolls up).
    fn scroll(&mut self, dx: i32, dy: i32);

    /// Emit one atomic zoom step (`Ctrl` + vertical wheel delta).
    fn zoom(&mut self, delta: i16);

    /// Press or release a keyboard key.
    fn set_key(&mut self, key: InputKey, down: bool);

    /// Type a validated Unicode string (never logged).
    fn type_unicode(&mut self, text: &str);

    /// Tap a media or volume key.
    fn media_key(&mut self, action: InputMediaKey);

    /// Release every held key, mouse button, and virtual gamepad input.
    ///
    /// Must always be called on disconnect, timeout, pause, or shutdown.
    fn release_all(&mut self);
}

/// In-memory backend used by automated tests (never touches real hardware).
#[derive(Debug, Default)]
pub struct FakeInputBackend {
    pub moves: Vec<(i32, i32)>,
    pub scrolls: Vec<(i32, i32)>,
    pub zooms: Vec<i16>,
    pub button_events: Vec<(InputMouseButton, bool)>,
    pub key_events: Vec<(InputKey, bool)>,
    pub unicode_typed: Vec<String>,
    pub media_events: Vec<InputMediaKey>,
    pub held_left: bool,
    pub held_right: bool,
    pub held_keys: HashSet<InputKey>,
    pub release_all_calls: usize,
}

impl FakeInputBackend {
    pub fn total_move(&self) -> (i32, i32) {
        self.moves
            .iter()
            .fold((0, 0), |(ax, ay), &(dx, dy)| (ax + dx, ay + dy))
    }

    pub fn total_scroll(&self) -> (i32, i32) {
        self.scrolls
            .iter()
            .fold((0, 0), |(ax, ay), &(dx, dy)| (ax + dx, ay + dy))
    }
}

impl InputBackend for FakeInputBackend {
    fn move_pointer(&mut self, dx: i32, dy: i32) {
        self.moves.push((dx, dy));
    }

    fn set_mouse_button(&mut self, button: InputMouseButton, down: bool) {
        self.button_events.push((button, down));
        match button {
            InputMouseButton::Left => self.held_left = down,
            InputMouseButton::Right => self.held_right = down,
        }
    }

    fn scroll(&mut self, dx: i32, dy: i32) {
        if dx != 0 || dy != 0 {
            self.scrolls.push((dx, dy));
        }
    }

    fn zoom(&mut self, delta: i16) {
        if delta != 0 {
            self.zooms.push(delta);
        }
    }

    fn set_key(&mut self, key: InputKey, down: bool) {
        self.key_events.push((key, down));
        if down {
            self.held_keys.insert(key);
        } else {
            self.held_keys.remove(&key);
        }
    }

    fn type_unicode(&mut self, text: &str) {
        self.unicode_typed.push(text.to_string());
    }

    fn media_key(&mut self, action: InputMediaKey) {
        self.media_events.push(action);
    }

    fn release_all(&mut self) {
        self.release_all_calls += 1;
        if self.held_left {
            self.held_left = false;
            self.button_events.push((InputMouseButton::Left, false));
        }
        if self.held_right {
            self.held_right = false;
            self.button_events.push((InputMouseButton::Right, false));
        }
        let keys: Vec<InputKey> = self.held_keys.drain().collect();
        for k in keys {
            self.key_events.push((k, false));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fake_backend_records_moves_and_releases_held_buttons() {
        let mut backend = FakeInputBackend::default();
        backend.move_pointer(12, -4);
        backend.move_pointer(-2, 10);
        backend.set_mouse_button(InputMouseButton::Left, true);
        assert!(backend.held_left);

        backend.release_all();
        assert!(!backend.held_left);
        assert_eq!(backend.total_move(), (10, 6));
        assert_eq!(backend.release_all_calls, 1);
        assert_eq!(
            backend.button_events,
            vec![
                (InputMouseButton::Left, true),
                (InputMouseButton::Left, false),
            ]
        );
    }

    #[test]
    fn fake_backend_releases_held_keys_and_records_extended_input() {
        let mut backend = FakeInputBackend::default();
        backend.set_key(InputKey::Ctrl, true);
        backend.set_key(InputKey::Shift, true);
        backend.scroll(10, -120);
        backend.zoom(120);
        backend.type_unicode("hi");
        backend.media_key(InputMediaKey::Mute);

        assert_eq!(backend.held_keys.len(), 2);
        backend.release_all();
        assert!(backend.held_keys.is_empty());
        assert_eq!(backend.total_scroll(), (10, -120));
        assert_eq!(backend.zooms, vec![120]);
        assert_eq!(backend.unicode_typed, vec!["hi".to_string()]);
        assert_eq!(backend.media_events, vec![InputMediaKey::Mute]);
    }

    #[test]
    fn fake_backend_tracks_expanded_deck_keys() {
        let mut backend = FakeInputBackend::default();
        backend.set_key(InputKey::KeyG, true);
        backend.set_key(InputKey::F5, true);
        backend.set_key(InputKey::BracketLeft, true);
        assert_eq!(backend.held_keys.len(), 3);
        backend.release_all();
        assert!(backend.held_keys.is_empty());
    }
}
