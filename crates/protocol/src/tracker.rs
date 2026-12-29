//! Running-total pointer tracker that tolerates lost, duplicate, and
//! out-of-order datagrams as well as delayed packets after finger lift.

use crate::codec::{PointerEnd, PointerMove};

/// Result of applying a pointer packet.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrackerUpdate {
    /// Relative movement delta `(dx, dy)` to forward to the input backend.
    Move { dx: i32, dy: i32 },
    /// Packet was duplicate, out-of-order, or belonged to a finished gesture.
    Ignored,
}

/// Tracks running totals for the active pointer gesture.
#[derive(Debug, Default)]
pub struct PointerTracker {
    active_epoch: Option<u32>,
    closed_epoch: Option<u32>,
    last_seq: u32,
    last_total_dx: i32,
    last_total_dy: i32,
    pub ignored_stale: u64,
    pub gap_count: u64,
}

impl PointerTracker {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn reset(&mut self) {
        *self = Self::default();
    }

    /// Apply a loss-tolerant `PointerMove` datagram.
    #[inline]
    pub fn apply_move(&mut self, msg: PointerMove) -> TrackerUpdate {
        if let Some(closed) = self.closed_epoch
            && msg.epoch <= closed
        {
            self.ignored_stale += 1;
            return TrackerUpdate::Ignored;
        }

        match self.active_epoch {
            None => {
                self.active_epoch = Some(msg.epoch);
                self.last_seq = msg.seq;
                self.last_total_dx = msg.total_dx;
                self.last_total_dy = msg.total_dy;
                if msg.total_dx == 0 && msg.total_dy == 0 {
                    TrackerUpdate::Ignored
                } else {
                    TrackerUpdate::Move {
                        dx: msg.total_dx,
                        dy: msg.total_dy,
                    }
                }
            }
            Some(epoch) if msg.epoch < epoch => {
                self.ignored_stale += 1;
                TrackerUpdate::Ignored
            }
            Some(epoch) if msg.epoch > epoch => {
                // New gesture started without us seeing the previous end packet.
                self.closed_epoch = Some(epoch);
                self.active_epoch = Some(msg.epoch);
                self.last_seq = msg.seq;
                self.last_total_dx = msg.total_dx;
                self.last_total_dy = msg.total_dy;
                if msg.total_dx == 0 && msg.total_dy == 0 {
                    TrackerUpdate::Ignored
                } else {
                    TrackerUpdate::Move {
                        dx: msg.total_dx,
                        dy: msg.total_dy,
                    }
                }
            }
            Some(_) => {
                if msg.seq <= self.last_seq {
                    self.ignored_stale += 1;
                    return TrackerUpdate::Ignored;
                }
                if msg.seq > self.last_seq + 1 {
                    self.gap_count += u64::from(msg.seq - self.last_seq - 1);
                }
                let dx = msg.total_dx.wrapping_sub(self.last_total_dx);
                let dy = msg.total_dy.wrapping_sub(self.last_total_dy);
                self.last_seq = msg.seq;
                self.last_total_dx = msg.total_dx;
                self.last_total_dy = msg.total_dy;
                if dx == 0 && dy == 0 {
                    TrackerUpdate::Ignored
                } else {
                    TrackerUpdate::Move { dx, dy }
                }
            }
        }
    }

    /// Apply a reliable `PointerEnd` message, delivering any remaining delta
    /// and closing the epoch so delayed datagrams from that gesture are ignored.
    pub fn apply_end(&mut self, msg: PointerEnd) -> TrackerUpdate {
        if let Some(closed) = self.closed_epoch
            && msg.epoch <= closed
        {
            return TrackerUpdate::Ignored;
        }

        let update = match self.active_epoch {
            Some(epoch) if msg.epoch == epoch => {
                if msg.seq > self.last_seq {
                    if msg.seq > self.last_seq + 1 {
                        self.gap_count += u64::from(msg.seq - self.last_seq - 1);
                    }
                    let dx = msg.total_dx.wrapping_sub(self.last_total_dx);
                    let dy = msg.total_dy.wrapping_sub(self.last_total_dy);
                    if dx == 0 && dy == 0 {
                        TrackerUpdate::Ignored
                    } else {
                        TrackerUpdate::Move { dx, dy }
                    }
                } else {
                    TrackerUpdate::Ignored
                }
            }
            Some(epoch) if msg.epoch < epoch => return TrackerUpdate::Ignored,
            _ => {
                if msg.total_dx == 0 && msg.total_dy == 0 {
                    TrackerUpdate::Ignored
                } else {
                    TrackerUpdate::Move {
                        dx: msg.total_dx,
                        dy: msg.total_dy,
                    }
                }
            }
        };

        self.closed_epoch = Some(msg.epoch);
        self.active_epoch = None;
        self.last_seq = 0;
        self.last_total_dx = 0;
        self.last_total_dy = 0;
        update
    }
}
