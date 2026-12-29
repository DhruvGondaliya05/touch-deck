//! Fixed-capacity rolling latency statistics and clock-offset estimator.
//!
//! No allocation occurs on `push` so the movement hot path stays allocation-free.

/// Summary percentiles computed from a rolling sample buffer.
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct SummaryStats {
    pub count: usize,
    pub min_us: u64,
    pub median_us: u64,
    pub p95_us: u64,
    pub max_us: u64,
}

/// Fixed-capacity ring buffer storing the most recent `N` microsecond samples.
#[derive(Debug, Clone)]
pub struct RollingWindow<const N: usize> {
    buf: [u64; N],
    len: usize,
    next: usize,
}

impl<const N: usize> Default for RollingWindow<N> {
    fn default() -> Self {
        Self::new()
    }
}

impl<const N: usize> RollingWindow<N> {
    pub const fn new() -> Self {
        Self {
            buf: [0u64; N],
            len: 0,
            next: 0,
        }
    }

    #[inline]
    pub fn push(&mut self, value_us: u64) {
        self.buf[self.next] = value_us;
        self.next = (self.next + 1) % N;
        if self.len < N {
            self.len += 1;
        }
    }

    pub fn clear(&mut self) {
        self.len = 0;
        self.next = 0;
    }

    pub fn summary(&self) -> SummaryStats {
        if self.len == 0 {
            return SummaryStats::default();
        }
        let mut sorted = self.buf;
        let slice = &mut sorted[..self.len];
        slice.sort_unstable();
        let median_idx = self.len / 2;
        let p95_idx = ((self.len - 1) * 95) / 100;
        SummaryStats {
            count: self.len,
            min_us: slice[0],
            median_us: slice[median_idx],
            p95_us: slice[p95_idx],
            max_us: slice[self.len - 1],
        }
    }
}

/// Clock-offset estimate derived from NTP-style ping/pong timestamps.
///
/// `offset_us` approximates `(pc_clock - phone_clock)` in microseconds.
/// `uncertainty_us` is `RTT / 2`, the worst-case symmetric-assumption error
/// caused by asymmetric Wi-Fi uplink vs downlink delay.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct ClockEstimate {
    pub rtt_us: u64,
    pub offset_us: i64,
    pub uncertainty_us: u64,
}

/// Tracks the lowest-RTT ping/pong sample in a rolling window to obtain the
/// sharpest clock-offset estimate between phone and PC.
#[derive(Debug, Clone)]
pub struct ClockEstimator<const N: usize> {
    samples: [ClockEstimate; N],
    len: usize,
    next: usize,
}

impl<const N: usize> Default for ClockEstimator<N> {
    fn default() -> Self {
        Self::new()
    }
}

impl<const N: usize> ClockEstimator<N> {
    pub const fn new() -> Self {
        Self {
            samples: [ClockEstimate {
                rtt_us: 0,
                offset_us: 0,
                uncertainty_us: 0,
            }; N],
            len: 0,
            next: 0,
        }
    }

    pub fn clear(&mut self) {
        self.len = 0;
        self.next = 0;
    }

    /// Record a ping/pong round trip using monotonic microsecond timestamps.
    pub fn record(&mut self, t1: u64, t2: u64, t3: u64, t4: u64) -> Option<ClockEstimate> {
        let total = t4.checked_sub(t1)?;
        let server_proc = t3.saturating_sub(t2);
        let rtt_us = total.saturating_sub(server_proc);
        let leg1 = (t2 as i128) - (t1 as i128);
        let leg2 = (t3 as i128) - (t4 as i128);
        let offset_us = ((leg1 + leg2) / 2) as i64;
        let est = ClockEstimate {
            rtt_us,
            offset_us,
            uncertainty_us: rtt_us / 2,
        };
        self.samples[self.next] = est;
        self.next = (self.next + 1) % N;
        if self.len < N {
            self.len += 1;
        }
        Some(est)
    }

    /// Returns the estimate from the lowest-RTT sample currently in the window.
    pub fn best_estimate(&self) -> Option<ClockEstimate> {
        if self.len == 0 {
            return None;
        }
        self.samples[..self.len]
            .iter()
            .copied()
            .min_by_key(|s| s.rtt_us)
    }

    /// Converts `(pc_recv_us - phone_send_us)` into an estimated one-way delay
    /// in microseconds using the current best offset, returning `None` if no
    /// ping has completed yet.
    pub fn estimate_one_way_us(&self, phone_send_us: u64, pc_recv_us: u64) -> Option<(i64, u64)> {
        let best = self.best_estimate()?;
        let raw = (pc_recv_us as i128) - (phone_send_us as i128) - (best.offset_us as i128);
        Some((raw as i64, best.uncertainty_us))
    }
}
