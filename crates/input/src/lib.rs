//! Input backend abstraction for Touch Deck.
//!
//! All tests use [`FakeInputBackend`] so automated runs never move the real
//! mouse or press real keys. The Windows `SendInput` backend lands in
//! Milestone 1+.

/// Platform-independent interface for injecting PC input safely.
pub trait InputBackend {
    /// Move the pointer by a relative delta in pixels.
    fn move_pointer(&mut self, dx: i32, dy: i32);

    /// Release every held key, mouse button, and virtual gamepad input.
    ///
    /// Called automatically on disconnect, timeout, or pause.
    fn release_all(&mut self);
}

/// In-memory backend used by automated tests (never touches real hardware).
#[derive(Debug, Default)]
pub struct FakeInputBackend {
    pub moves: Vec<(i32, i32)>,
    pub release_all_calls: usize,
}

impl InputBackend for FakeInputBackend {
    fn move_pointer(&mut self, dx: i32, dy: i32) {
        self.moves.push((dx, dy));
    }

    fn release_all(&mut self) {
        self.release_all_calls += 1;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fake_backend_records_moves_and_releases() {
        let mut backend = FakeInputBackend::default();
        backend.move_pointer(12, -4);
        backend.release_all();

        assert_eq!(backend.moves, vec![(12, -4)]);
        assert_eq!(backend.release_all_calls, 1);
    }
}
