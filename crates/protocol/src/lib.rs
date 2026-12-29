//! Shared message types, encoding, pointer tracking, and latency math.

pub mod codec;
pub mod stats;
pub mod tracker;

pub use codec::*;
pub use stats::*;
pub use tracker::*;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pointer_move_round_trip() {
        let msg = PointerMove {
            epoch: 3,
            seq: 42,
            total_dx: -120,
            total_dy: 350,
            client_send_us: 987_654_321,
        };
        let encoded = encode_pointer_move(msg);
        assert_eq!(encoded.len(), POINTER_MOVE_LEN);
        assert_eq!(decode_pointer_move(&encoded), Ok(msg));
    }

    #[test]
    fn rejects_malformed_or_oversized_frames() {
        assert_eq!(decode_pointer_move(&[]), Err(ProtocolError::Truncated));
        assert_eq!(
            decode_pointer_move(&[0u8; MAX_DATAGRAM_LEN + 1]),
            Err(ProtocolError::Oversized)
        );

        let mut bad_magic = encode_heartbeat();
        bad_magic[0] = b'X';
        assert_eq!(
            decode_control_frame(&bad_magic),
            Err(ProtocolError::BadMagic)
        );

        let mut bad_ver = encode_heartbeat();
        bad_ver[2..4].copy_from_slice(&99u16.to_le_bytes());
        assert_eq!(
            decode_control_frame(&bad_ver),
            Err(ProtocolError::UnsupportedVersion(99))
        );

        let mut truncated = encode_pointer_move(PointerMove {
            epoch: 1,
            seq: 1,
            total_dx: 1,
            total_dy: 1,
            client_send_us: 1,
        })
        .to_vec();
        truncated.pop();
        assert_eq!(
            decode_pointer_move(&truncated),
            Err(ProtocolError::UnexpectedLength)
        );

        let mut bad_btn = encode_mouse_button(MouseButtonMsg {
            button: MouseBtn::Left,
            down: true,
        });
        bad_btn[5] = 99;
        assert_eq!(
            decode_event_frame(&bad_btn),
            Err(ProtocolError::InvalidPayload)
        );
    }

    #[test]
    fn control_and_event_round_trips() {
        let hello = ClientHello {
            secret_code: *b"ABCD2345",
            client_send_us: 1234,
        };
        assert_eq!(
            decode_control_frame(&encode_client_hello(hello)),
            Ok(ControlFrame::ClientHello(hello))
        );

        let shelo = ServerHello {
            status: AuthStatus::Accepted,
            fp_prefix: [0xDE, 0xAD, 0xBE, 0xEF],
            server_time_us: 5678,
        };
        assert_eq!(
            decode_control_frame(&encode_server_hello(shelo)),
            Ok(ControlFrame::ServerHello(shelo))
        );

        let ping = PingMsg {
            ping_id: 7,
            t1_client_send_us: 100,
        };
        assert_eq!(
            decode_control_frame(&encode_ping(ping)),
            Ok(ControlFrame::Ping(ping))
        );

        let pong = PongMsg {
            ping_id: 7,
            t1_client_send_us: 100,
            t2_pc_recv_us: 510,
            t3_pc_send_us: 520,
        };
        assert_eq!(
            decode_control_frame(&encode_pong(pong)),
            Ok(ControlFrame::Pong(pong))
        );

        let end = PointerEnd {
            epoch: 2,
            seq: 9,
            total_dx: 55,
            total_dy: -10,
            client_send_us: 999,
        };
        assert_eq!(
            decode_event_frame(&encode_pointer_end(end)),
            Ok(EventFrame::PointerEnd(end))
        );
    }

    #[test]
    fn tracker_handles_loss_reorder_and_late_after_end() {
        let mut tracker = PointerTracker::new();

        // seq 1 arrives (+10, +5)
        assert_eq!(
            tracker.apply_move(PointerMove {
                epoch: 1,
                seq: 1,
                total_dx: 10,
                total_dy: 5,
                client_send_us: 1,
            }),
            TrackerUpdate::Move { dx: 10, dy: 5 }
        );

        // seq 2 lost; seq 3 arrives (+25, -3) -> delta makes up for seq 2 automatically
        assert_eq!(
            tracker.apply_move(PointerMove {
                epoch: 1,
                seq: 3,
                total_dx: 25,
                total_dy: -3,
                client_send_us: 3,
            }),
            TrackerUpdate::Move { dx: 15, dy: -8 }
        );
        assert_eq!(tracker.gap_count, 1);

        // late seq 2 arrives -> ignored
        assert_eq!(
            tracker.apply_move(PointerMove {
                epoch: 1,
                seq: 2,
                total_dx: 18,
                total_dy: 2,
                client_send_us: 2,
            }),
            TrackerUpdate::Ignored
        );
        assert_eq!(tracker.ignored_stale, 1);

        // finger lift final total seq 4 (+30, 0)
        assert_eq!(
            tracker.apply_end(PointerEnd {
                epoch: 1,
                seq: 4,
                total_dx: 30,
                total_dy: 0,
                client_send_us: 4,
            }),
            TrackerUpdate::Move { dx: 5, dy: 3 }
        );

        // delayed datagram from epoch 1 arrives after PointerEnd -> ignored!
        assert_eq!(
            tracker.apply_move(PointerMove {
                epoch: 1,
                seq: 5,
                total_dx: 99,
                total_dy: 99,
                client_send_us: 5,
            }),
            TrackerUpdate::Ignored
        );

        // new gesture epoch 2 starts cleanly from zero
        assert_eq!(
            tracker.apply_move(PointerMove {
                epoch: 2,
                seq: 1,
                total_dx: 4,
                total_dy: 4,
                client_send_us: 6,
            }),
            TrackerUpdate::Move { dx: 4, dy: 4 }
        );
    }

    #[test]
    fn stats_and_clock_offset_math() {
        let mut win = RollingWindow::<20>::new();
        for v in [10, 20, 30, 40, 50, 60, 70, 80, 90, 100] {
            win.push(v);
        }
        let s = win.summary();
        assert_eq!(s.count, 10);
        assert_eq!(s.min_us, 10);
        assert_eq!(s.max_us, 100);
        assert_eq!(s.median_us, 60);
        assert_eq!(s.p95_us, 90);

        // PC clock is +1000 us ahead of phone; true one-way delay is 4000 us each way
        let mut est = ClockEstimator::<8>::new();
        let c = est.record(10_000, 15_000, 15_500, 18_500).unwrap();
        assert_eq!(c.rtt_us, 8_000);
        assert_eq!(c.offset_us, 1_000);
        assert_eq!(c.uncertainty_us, 4_000);

        let (one_way, unc) = est.estimate_one_way_us(20_000, 25_000).unwrap();
        assert_eq!(one_way, 4_000);
        assert_eq!(unc, 4_000);
    }
}
