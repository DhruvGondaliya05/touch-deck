//! Shared QUIC networking, pairing, and trust store for Touch Deck.
//!
//! Milestone 0 keeps this crate intentionally minimal; QUIC transport lands in
//! Milestone 1 and pairing/security in Milestone 2.

/// Returns the protocol version this networking crate speaks.
pub fn supported_protocol_version() -> u16 {
    touch_deck_protocol::PROTOCOL_VERSION
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reexports_protocol_version() {
        assert_eq!(supported_protocol_version(), 1);
    }
}
