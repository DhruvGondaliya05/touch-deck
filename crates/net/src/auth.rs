//! Ephemeral secret code generation, constant-time comparison, and rate limiting.

use ring::rand::{SecureRandom, SystemRandom};
use std::collections::HashMap;
use std::net::IpAddr;
use std::time::{Duration, Instant};
use touch_deck_protocol::SECRET_CODE_LEN;

/// Unambiguous uppercase alphanumeric alphabet (omits O/0/I/1).
const ALPHABET: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";

/// Generate a fresh random 8-character secret code using the OS CSPRNG.
pub fn generate_secret_code() -> Result<[u8; SECRET_CODE_LEN], String> {
    let rng = SystemRandom::new();
    let mut raw = [0u8; SECRET_CODE_LEN];
    rng.fill(&mut raw)
        .map_err(|_| "CSPRNG failed to generate secret code".to_string())?;
    let mut code = [0u8; SECRET_CODE_LEN];
    for i in 0..SECRET_CODE_LEN {
        code[i] = ALPHABET[(raw[i] as usize) % ALPHABET.len()];
    }
    Ok(code)
}

/// Normalize user-entered code (trim whitespace, uppercase ASCII) into fixed bytes.
pub fn normalize_secret_code(input: &str) -> Option<[u8; SECRET_CODE_LEN]> {
    let trimmed: Vec<u8> = input
        .bytes()
        .filter(|b| !b.is_ascii_whitespace() && *b != b'-')
        .map(|b| b.to_ascii_uppercase())
        .collect();
    if trimmed.len() != SECRET_CODE_LEN {
        return None;
    }
    let mut out = [0u8; SECRET_CODE_LEN];
    out.copy_from_slice(&trimmed);
    Some(out)
}

/// Constant-time comparison against the active secret code.
pub fn verify_secret_code(
    expected: &[u8; SECRET_CODE_LEN],
    provided: &[u8; SECRET_CODE_LEN],
) -> bool {
    let mut diff = 0u8;
    for i in 0..SECRET_CODE_LEN {
        diff |= std::hint::black_box(expected[i] ^ provided[i]);
    }
    diff == 0
}

/// Format code as `XXXX-XXXX` for readability on screen.
pub fn format_secret_code(code: &[u8; SECRET_CODE_LEN]) -> String {
    let s = std::str::from_utf8(code).unwrap_or("????????");
    format!("{}-{}", &s[0..4], &s[4..8])
}

/// Simple per-IP failure rate limiter preventing brute-force guessing.
#[derive(Debug)]
pub struct RateLimiter {
    max_failures: u32,
    window: Duration,
    lockout: Duration,
    entries: HashMap<IpAddr, FailureState>,
}

#[derive(Debug)]
struct FailureState {
    failures: u32,
    first_failure: Instant,
    locked_until: Option<Instant>,
}

impl RateLimiter {
    pub fn new(max_failures: u32, window: Duration, lockout: Duration) -> Self {
        Self {
            max_failures,
            window,
            lockout,
            entries: HashMap::new(),
        }
    }

    pub fn is_blocked(&mut self, ip: IpAddr, now: Instant) -> bool {
        if let Some(state) = self.entries.get_mut(&ip) {
            if let Some(until) = state.locked_until {
                if now < until {
                    return true;
                }
                state.locked_until = None;
                state.failures = 0;
                state.first_failure = now;
            }
            if now.duration_since(state.first_failure) > self.window {
                state.failures = 0;
                state.first_failure = now;
            }
        }
        false
    }

    /// Record a failed attempt; returns `true` if this IP is now locked out.
    pub fn record_failure(&mut self, ip: IpAddr, now: Instant) -> bool {
        let state = self.entries.entry(ip).or_insert(FailureState {
            failures: 0,
            first_failure: now,
            locked_until: None,
        });
        if now.duration_since(state.first_failure) > self.window {
            state.failures = 0;
            state.first_failure = now;
        }
        state.failures += 1;
        if state.failures >= self.max_failures {
            state.locked_until = Some(now + self.lockout);
            return true;
        }
        false
    }

    pub fn record_success(&mut self, ip: IpAddr) {
        self.entries.remove(&ip);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::Ipv4Addr;

    #[test]
    fn code_normalizes_and_verifies() {
        let code = generate_secret_code().unwrap();
        let pretty = format_secret_code(&code).to_lowercase();
        let normalized = normalize_secret_code(&pretty).unwrap();
        assert!(verify_secret_code(&code, &normalized));

        let mut wrong = normalized;
        wrong[0] = if wrong[0] == b'A' { b'B' } else { b'A' };
        assert!(!verify_secret_code(&code, &wrong));
    }

    #[test]
    fn rate_limiter_locks_after_five_failures() {
        let ip = IpAddr::V4(Ipv4Addr::LOCALHOST);
        let t0 = Instant::now();
        let mut limiter = RateLimiter::new(5, Duration::from_secs(60), Duration::from_secs(30));
        for _ in 0..4 {
            assert!(!limiter.record_failure(ip, t0));
            assert!(!limiter.is_blocked(ip, t0));
        }
        assert!(limiter.record_failure(ip, t0));
        assert!(limiter.is_blocked(ip, t0 + Duration::from_secs(10)));
        assert!(!limiter.is_blocked(ip, t0 + Duration::from_secs(31)));
    }
}
