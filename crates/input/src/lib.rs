//! Input backend abstraction for Touch Deck.
//!
//! Automated tests always use [`FakeInputBackend`] so they never move the real
//! mouse or press real keys.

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

/// Platform-independent interface for injecting PC input safely.
pub trait InputBackend {
    /// Move the pointer by a relative delta in pixels.
    fn move_pointer(&mut self, dx: i32, dy: i32);

    /// Press or release a mouse button.
    fn set_mouse_button(&mut self, button: InputMouseButton, down: bool);

    /// Release every held key, mouse button, and virtual gamepad input.
    ///
    /// Must always be called on disconnect, timeout, pause, or shutdown.
    fn release_all(&mut self);
}

/// In-memory backend used by automated tests (never touches real hardware).
#[derive(Debug, Default)]
pub struct FakeInputBackend {
    pub moves: Vec<(i32, i32)>,
    pub button_events: Vec<(InputMouseButton, bool)>,
    pub held_left: bool,
    pub held_right: bool,
    pub release_all_calls: usize,
}

impl FakeInputBackend {
    pub fn total_move(&self) -> (i32, i32) {
        self.moves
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
}
