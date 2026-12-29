//! Shared message types, encoding, QR payload, pointer tracking, and latency math.

pub mod codec;
pub mod pairing;
pub mod stats;
pub mod tracker;

pub use codec::*;
pub use pairing::*;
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
    fn pairing_and_reconnect_frames_round_trip() {
        let req = PairRequest {
            token: [0x11; PAIR_TOKEN_LEN],
            phone_name: "Pixel\n 9\t".to_string(),
            client_send_us: 42,
        };
        let encoded = encode_pair_request(&req).unwrap();
        let decoded = decode_control_frame(&encoded).unwrap();
        assert_eq!(
            decoded,
            ControlFrame::PairRequest(PairRequest {
                token: [0x11; PAIR_TOKEN_LEN],
                phone_name: "Pixel 9".to_string(),
                client_send_us: 42,
            })
        );

        let reply = PairReply {
            status: PairStatus::PendingApproval,
            sas_code: *b"123456",
            server_time_us: 99,
        };
        assert_eq!(
            decode_control_frame(&encode_pair_reply(reply)),
            Ok(ControlFrame::PairReply(reply))
        );

        let rhello = ReconnectHello { client_send_us: 77 };
        assert_eq!(
            decode_control_frame(&encode_reconnect_hello(rhello)),
            Ok(ControlFrame::ReconnectHello(rhello))
        );

        let rreply = ReconnectReply {
            status: ReconnectStatus::Accepted,
            server_time_us: 88,
        };
        assert_eq!(
            decode_control_frame(&encode_reconnect_reply(rreply)),
            Ok(ControlFrame::ReconnectReply(rreply))
        );
    }

    #[test]
    fn qr_payload_validation() {
        let payload = QrPayload {
            v: PROTOCOL_VERSION,
            name: "My-PC".to_string(),
            ips: vec!["192.168.1.10".to_string()],
            port: 47830,
            fp: hex_encode(&[0xAB; CERT_FP_LEN]),
            tok: hex_encode(&[0xCD; PAIR_TOKEN_LEN]),
        };
        let json = payload.to_json().unwrap();
        let validated = QrPayload::parse_and_validate(&json).unwrap();
        assert_eq!(validated.payload.name, "My-PC");
        assert_eq!(validated.fp, [0xAB; CERT_FP_LEN]);
        assert_eq!(validated.token, [0xCD; PAIR_TOKEN_LEN]);
        assert_eq!(validated.ips.len(), 1);

        assert_eq!(
            QrPayload::parse_and_validate(&"x".repeat(MAX_QR_PAYLOAD_LEN + 1)),
            Err(QrValidationError::Oversized)
        );
        let bad_ver = json.replace("\"v\":1", "\"v\":9");
        assert_eq!(
            QrPayload::parse_and_validate(&bad_ver),
            Err(QrValidationError::UnsupportedVersion(9))
        );
    }

    #[test]
    fn tracker_handles_loss_reorder_and_late_after_end() {
        let mut tracker = PointerTracker::new();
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
    }

    #[test]
    fn stats_and_clock_offset_math() {
        let mut win = RollingWindow::<20>::new();
        for v in [10, 20, 30, 40, 50, 60, 70, 80, 90, 100] {
            win.push(v);
        }
        let s = win.summary();
        assert_eq!(s.median_us, 60);
        assert_eq!(s.p95_us, 90);

        let mut est = ClockEstimator::<8>::new();
        let c = est.record(10_000, 15_000, 15_500, 18_500).unwrap();
        assert_eq!(c.rtt_us, 8_000);
        assert_eq!(c.offset_us, 1_000);
        assert_eq!(c.uncertainty_us, 4_000);
    }

    #[test]
    fn scroll_key_unicode_media_zoom_round_trip() {
        let sm = PointerMove {
            epoch: 2,
            seq: 5,
            total_dx: -12,
            total_dy: 240,
            client_send_us: 1234,
        };
        let enc_sm = encode_scroll_move(sm);
        assert_eq!(enc_sm.len(), SCROLL_MOVE_LEN);
        assert_eq!(decode_datagram(&enc_sm), Ok(DatagramFrame::ScrollMove(sm)));

        let se = PointerEnd {
            epoch: 2,
            seq: 6,
            total_dx: 0,
            total_dy: 360,
            client_send_us: 5678,
        };
        assert_eq!(
            decode_event_frame(&encode_scroll_end(se)),
            Ok(EventFrame::ScrollEnd(se))
        );

        let ke = KeyEventMsg {
            key: VirtualKey::Ctrl,
            down: true,
        };
        assert_eq!(
            decode_event_frame(&encode_key_event(ke)),
            Ok(EventFrame::KeyEvent(ke))
        );

        let txt = "Héllo 😊";
        let enc_txt = encode_unicode_text(txt).unwrap();
        assert_eq!(
            decode_event_frame(&enc_txt),
            Ok(EventFrame::UnicodeText(txt.to_string()))
        );
        assert_eq!(
            encode_unicode_text(&"a".repeat(MAX_UNICODE_TEXT_BYTES + 1)),
            Err(ProtocolError::InvalidPayload)
        );
        assert_eq!(encode_unicode_text(""), Err(ProtocolError::InvalidPayload));
        assert_eq!(
            encode_unicode_text("a\0b"),
            Err(ProtocolError::InvalidPayload)
        );

        assert_eq!(
            decode_event_frame(&encode_media_key(MediaAction::PlayPause)),
            Ok(EventFrame::MediaKey(MediaAction::PlayPause))
        );
        assert_eq!(
            decode_event_frame(&encode_zoom_step(120)),
            Ok(EventFrame::ZoomStep(120))
        );
        assert_eq!(
            decode_event_frame(&encode_zoom_step(0)),
            Err(ProtocolError::InvalidPayload)
        );
    }
}
