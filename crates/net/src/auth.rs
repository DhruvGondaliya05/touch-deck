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
        if self.entries.len() >= 256 {
            self.prune(now);
        }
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

    pub fn prune(&mut self, now: Instant) {
        let win = self.window;
        self.entries.retain(|_, s| {
            let locked = s.locked_until.map(|u| now < u).unwrap_or(false);
            let recent = now.duration_since(s.first_failure) <= win;
            locked || recent
        });
        if self.entries.len() > 1024 {
            // Drop unlocked entries first if flooded by distinct IPs.
            self.entries
                .retain(|_, s| s.locked_until.map(|u| now < u).unwrap_or(false));
        }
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

    #[test]
    fn rate_limiter_prunes_expired_entries_and_keeps_active_lockouts() {
        let t0 = Instant::now();
        let mut limiter = RateLimiter::new(2, Duration::from_secs(60), Duration::from_secs(120));
        let stale_ip = IpAddr::V4(Ipv4Addr::new(10, 0, 0, 1));
        let locked_ip = IpAddr::V4(Ipv4Addr::new(10, 0, 0, 2));

        assert!(!limiter.record_failure(stale_ip, t0));
        assert!(!limiter.record_failure(locked_ip, t0));
        assert!(limiter.record_failure(locked_ip, t0));

        // Fill with enough expired distinct IPs to trigger automatic pruning.
        for i in 3u8..=255 {
            limiter.record_failure(IpAddr::V4(Ipv4Addr::new(10, 0, 1, i)), t0);
        }
        let later = t0 + Duration::from_secs(90);
        limiter.prune(later);
        assert_eq!(limiter.entries.len(), 1);
        assert!(!limiter.is_blocked(stale_ip, later));
        assert!(limiter.is_blocked(locked_ip, later));
    }
}
