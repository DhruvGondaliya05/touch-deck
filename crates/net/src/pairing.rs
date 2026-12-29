//! One-time QR pairing token lifecycle (128-bit, single-use, 120 s TTL)
//! and SVG QR code generation on the PC.

use crate::auth::constant_time_eq;
use ring::rand::{SecureRandom, SystemRandom};
use std::time::{Duration, Instant};
#[cfg(not(target_os = "android"))]
use touch_deck_protocol::QrPayload;
use touch_deck_protocol::{PAIR_TOKEN_LEN, hex_encode};

pub const PAIRING_TTL: Duration = Duration::from_secs(120);

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TokenError {
    ExpiredOrClosed,
    AlreadyUsedOrInvalid,
}

#[derive(Debug)]
pub struct PairingSession {
    token: [u8; PAIR_TOKEN_LEN],
    pub expires_at: Instant,
    used: bool,
}

impl PairingSession {
    pub fn start(now: Instant, ttl: Duration) -> Result<Self, String> {
        let rng = SystemRandom::new();
        let mut token = [0u8; PAIR_TOKEN_LEN];
        rng.fill(&mut token)
            .map_err(|_| "CSPRNG failed to generate pairing token".to_string())?;
        Ok(Self {
            token,
            expires_at: now + ttl,
            used: false,
        })
    }

    pub fn token_hex(&self) -> String {
        hex_encode(&self.token)
    }

    pub fn remaining_secs(&self, now: Instant) -> u64 {
        if self.used || now >= self.expires_at {
            0
        } else {
            (self.expires_at - now).as_secs()
        }
    }

    pub fn is_active(&self, now: Instant) -> bool {
        !self.used && now < self.expires_at
    }

    /// Consume the one-time token. Always burns the token on valid match or
    /// after verification so it can never be replayed.
    pub fn consume(
        &mut self,
        provided: &[u8; PAIR_TOKEN_LEN],
        now: Instant,
    ) -> Result<(), TokenError> {
        if self.used {
            return Err(TokenError::AlreadyUsedOrInvalid);
        }
        if now >= self.expires_at {
            self.used = true;
            return Err(TokenError::ExpiredOrClosed);
        }
        if !constant_time_eq(&self.token, provided) {
            return Err(TokenError::AlreadyUsedOrInvalid);
        }
        // Single-use: burn immediately on first valid presentation.
        self.used = true;
        Ok(())
    }
}

/// Render a crisp black-on-white SVG QR code (no JS libraries needed).
#[cfg(not(target_os = "android"))]
pub fn build_qr_svg(payload: &QrPayload) -> Result<String, String> {
    use qrcode::QrCode;
    use qrcode::render::svg;

    let json = payload.to_json()?;
    let code = QrCode::new(json.as_bytes()).map_err(|e| format!("QR encode failed: {e}"))?;
    Ok(code
        .render::<svg::Color<'_>>()
        .min_dimensions(260, 260)
        .quiet_zone(true)
        .dark_color(svg::Color("#111315"))
        .light_color(svg::Color("#FFFFFF"))
        .build())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn token_is_single_use_and_expires() {
        let t0 = Instant::now();
        let mut s = PairingSession::start(t0, PAIRING_TTL).unwrap();
        let tok = s.token;

        // Wrong token rejected without burning valid session.
        let mut wrong = tok;
        wrong[0] ^= 0xFF;
        assert_eq!(s.consume(&wrong, t0), Err(TokenError::AlreadyUsedOrInvalid));
        assert!(s.is_active(t0));

        // First right token succeeds and burns.
        assert_eq!(s.consume(&tok, t0 + Duration::from_secs(10)), Ok(()));
        // Second try fails even with right token.
        assert_eq!(
            s.consume(&tok, t0 + Duration::from_secs(11)),
            Err(TokenError::AlreadyUsedOrInvalid)
        );

        // Expired session rejected.
        let mut s2 = PairingSession::start(t0, Duration::from_secs(10)).unwrap();
        let tok2 = s2.token;
        assert_eq!(
            s2.consume(&tok2, t0 + Duration::from_secs(11)),
            Err(TokenError::ExpiredOrClosed)
        );
    }
}
