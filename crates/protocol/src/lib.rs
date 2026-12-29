//! Shared message types, encoding, and protocol versioning for Touch Deck.
//!
//! Milestone 0 keeps this crate intentionally minimal; wire messages and
//! versioning land in Milestone 1+.

/// Current wire protocol version.
pub const PROTOCOL_VERSION: u16 = 1;

/// Placeholder hello check used by Milestone 0 smoke tests.
pub fn protocol_summary() -> &'static str {
    "touch-deck-protocol v1"
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn protocol_version_is_nonzero() {
        assert_eq!(PROTOCOL_VERSION, 1);
        assert!(protocol_summary().contains("v1"));
    }
}
