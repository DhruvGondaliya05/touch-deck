//! Constant-time byte comparison and per-IP failure rate limiter.

use std::collections::HashMap;
use std::net::IpAddr;
use std::time::{Duration, Instant};

/// Constant-time equality check for equal-length secrets (tokens, fingerprints).
pub fn constant_time_eq(a: &[u8], b: &[u8]) -> bool {
    if a.len() != b.len() {
        return false;
    }
    let mut diff = 0u8;
    for i in 0..a.len() {
        diff |= std::hint::black_box(a[i] ^ b[i]);
    }
    diff == 0
}

/// Simple per-IP failure rate limiter preventing brute-force pairing attempts.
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
