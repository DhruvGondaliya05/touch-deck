//! Shared message types, encoding, QR payload, pointer tracking, and latency math.

pub mod codec;
pub mod deck;
pub mod pairing;
pub mod stats;
pub mod tracker;
pub mod transfer;

pub use codec::*;
pub use deck::*;
pub use pairing::*;
pub use stats::*;
pub use tracker::*;
pub use transfer::*;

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
    fn pen_state_round_trip_and_validation() {
        let msg = PenStateMsg {
            seq: 17,
            flags: PEN_BTN_IN_CONTACT | PEN_BTN_BARREL,
            x: 32768,
            y: 16384,
            pressure: 780,
            tilt_x: -24,
            tilt_y: 45,
        };
        let dg = encode_pen_state(msg, false);
        assert_eq!(dg.len(), PEN_STATE_LEN);
        let expected = PenStateMsg {
            flags: msg.flags | PEN_BTN_IN_RANGE,
            ..msg
        };
        assert_eq!(decode_datagram(&dg), Ok(DatagramFrame::PenState(expected)));

        let rel = encode_pen_state(PenStateMsg::lifted(18), true);
        assert_eq!(
            decode_event_frame(&rel),
            Ok(EventFrame::PenStateReliable(PenStateMsg::lifted(18)))
        );

        let mut bad_flag = dg;
        bad_flag[9] = 0x80;
        assert_eq!(
            decode_datagram(&bad_flag),
            Err(ProtocolError::InvalidPayload)
        );

        let mut bad_pressure = dg;
        bad_pressure[14..16].copy_from_slice(&1500u16.to_le_bytes());
        assert_eq!(
            decode_datagram(&bad_pressure),
            Err(ProtocolError::InvalidPayload)
        );

        let mut bad_tilt = dg;
        bad_tilt[16] = (-100i8) as u8;
        assert_eq!(
            decode_datagram(&bad_tilt),
            Err(ProtocolError::InvalidPayload)
        );

        let mut clamped = msg;
        clamped.pressure = 5000;
        clamped.tilt_x = 120;
        clamped.tilt_y = -120;
        let enc_clamped = encode_pen_state(clamped, false);
        let decoded = decode_datagram(&enc_clamped).unwrap();
        assert_eq!(
            decoded,
            DatagramFrame::PenState(PenStateMsg {
                pressure: PEN_MAX_PRESSURE_U16,
                tilt_x: PEN_MAX_TILT_I8,
                tilt_y: PEN_MIN_TILT_I8,
                flags: msg.flags | PEN_BTN_IN_RANGE,
                ..msg
            })
        );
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

    #[test]
    fn deck_trigger_and_expanded_keys_round_trip() {
        for key in [
            VirtualKey::KeyB,
            VirtualKey::KeyE,
            VirtualKey::KeyG,
            VirtualKey::KeyR,
            VirtualKey::KeyU,
            VirtualKey::Digit0,
            VirtualKey::Digit9,
            VirtualKey::F1,
            VirtualKey::F12,
            VirtualKey::BracketLeft,
            VirtualKey::Slash,
            VirtualKey::Backquote,
        ] {
            let ke = KeyEventMsg { key, down: true };
            assert_eq!(
                decode_event_frame(&encode_key_event(ke)),
                Ok(EventFrame::KeyEvent(ke))
            );
        }

        let trig = DeckTriggerMsg {
            deck_id: "blender-shortcuts".to_string(),
            control_id: "brush_size".to_string(),
            phase: TriggerPhase::Delta,
            value: -2,
        };
        let encoded = encode_deck_trigger(&trig).unwrap();
        assert_eq!(
            decode_event_frame(&encoded),
            Ok(EventFrame::DeckTrigger(trig))
        );

        assert_eq!(
            encode_deck_trigger(&DeckTriggerMsg {
                deck_id: "BAD/ID".to_string(),
                control_id: "ok".to_string(),
                phase: TriggerPhase::Tap,
                value: 0,
            }),
            Err(ProtocolError::InvalidPayload)
        );
    }

    #[test]
    fn deck_validation_security_and_sanitization() {
        let mut bundle = DeckBundle {
            schema_version: DECK_SCHEMA_VERSION,
            default_deck_id: "main".to_string(),
            decks: vec![DeckDefinition {
                id: "main".to_string(),
                name: "Main".to_string(),
                app_match: Some("blender.exe".to_string()),
                auto_switch: true,
                approved: false,
                controls: vec![
                    DeckControl {
                        id: "open_site".to_string(),
                        label: "Docs".to_string(),
                        description: "Opens Blender docs".to_string(),
                        kind: ControlKind::Button,
                        col: 0,
                        row: 0,
                        col_span: 1,
                        row_span: 1,
                        action: DeckAction::OpenUrl {
                            url: "https://example.com/secret-path".to_string(),
                            display_name: "Docs".to_string(),
                        },
                    },
                    DeckControl {
                        id: "open_app".to_string(),
                        label: "Notepad".to_string(),
                        description: "Opens Notepad".to_string(),
                        kind: ControlKind::Button,
                        col: 1,
                        row: 0,
                        col_span: 1,
                        row_span: 1,
                        action: DeckAction::OpenApp {
                            exe_path: "C:\\Windows\\notepad.exe".to_string(),
                            display_name: "Notepad".to_string(),
                        },
                    },
                ],
            }],
        };

        assert!(validate_deck_bundle(&bundle).is_ok());
        assert!(deck_requires_approval(&bundle.decks[0]));

        // Phone sync JSON must NEVER leak exe_path or url.
        let phone_json = serde_json::to_string(&to_phone_bundle(&bundle)).unwrap();
        assert!(!phone_json.contains("notepad.exe"));
        assert!(!phone_json.contains("secret-path"));
        assert!(!phone_json.contains("example.com"));

        // Reject overlapping tiles.
        bundle.decks[0].controls.push(DeckControl {
            id: "overlap".to_string(),
            label: "Overlap".to_string(),
            description: String::new(),
            kind: ControlKind::Button,
            col: 1,
            row: 0,
            col_span: 1,
            row_span: 1,
            action: DeckAction::KeyCombo {
                mods: vec![],
                key: VirtualKey::KeyA,
            },
        });
        assert!(validate_deck_bundle(&bundle).is_err());

        assert!(validate_url("javascript:alert(1)").is_err());
        assert!(validate_url("file:///C:/Windows/System32").is_err());
        assert!(validate_exe_path("C:\\Scripts\\run.bat").is_err());
        assert!(validate_exe_path("notepad.exe --arg").is_err());
    }

    #[test]
    fn blender_nav_cmd_and_state_round_trip() {
        let nav = BlenderNavMsg {
            kind: BlenderNavKind::Orbit,
            epoch: 4,
            seq: 19,
            total_a: -120,
            total_b: 85,
        };
        let encoded = encode_blender_nav(nav);
        assert_eq!(encoded.len(), BLENDER_NAV_LEN);
        assert_eq!(
            decode_datagram(&encoded),
            Ok(DatagramFrame::BlenderNav(nav))
        );

        let cmd = BlenderCmdMsg {
            cmd: BlenderCmd::BrushSizeDelta,
            arg_i16: -6,
            arg_u8: 0,
        };
        let c_enc = encode_blender_cmd(cmd);
        assert_eq!(c_enc.len(), BLENDER_CMD_LEN);
        assert_eq!(
            decode_event_frame(&c_enc),
            Ok(EventFrame::BlenderCommand(cmd))
        );

        let state_msg = PhoneDeckSyncMsg::BlenderState {
            state: BlenderStateInfo {
                connected: true,
                version: "5.2.0 LTS".to_string(),
                mode: "SCULPT".to_string(),
                workspace: "Sculpting".to_string(),
                brush_size: 42,
                brush_strength: 0.65,
                frame: 12,
                frame_start: 1,
                frame_end: 250,
                ..BlenderStateInfo::default()
            },
        };
        let wire = encode_deck_sync_msg(&state_msg).unwrap();
        let len = parse_deck_sync_len([wire[0], wire[1], wire[2], wire[3]]).unwrap();
        let decoded: PhoneDeckSyncMsg = serde_json::from_slice(&wire[4..4 + len]).unwrap();
        assert_eq!(decoded, state_msg);
    }

    #[test]
    fn gamepad_state_and_rumble_round_trip() {
        let gp = GamepadStateMsg {
            seq: 77,
            buttons: GP_BTN_A | GP_BTN_RIGHT_SHOULDER | GP_BTN_DPAD_UP,
            left_trigger: 0,
            right_trigger: 255,
            left_x: i16::MIN,
            left_y: i16::MAX,
            right_x: -1234,
            right_y: 5678,
            flags: GP_FLAG_TILT_ACTIVE,
        };
        let dg = encode_gamepad_state(gp, false);
        assert_eq!(dg.len(), GAMEPAD_STATE_LEN);
        assert_eq!(decode_datagram(&dg), Ok(DatagramFrame::GamepadState(gp)));

        let rel = encode_gamepad_state(GamepadStateMsg::neutral(78), true);
        assert_eq!(
            decode_event_frame(&rel),
            Ok(EventFrame::GamepadStateReliable(GamepadStateMsg::neutral(
                78
            )))
        );

        // Reject invalid reserved button bit and unknown flag bit.
        let mut bad_btn = dg;
        bad_btn[9..11].copy_from_slice(&0x0800u16.to_le_bytes());
        assert_eq!(
            decode_datagram(&bad_btn),
            Err(ProtocolError::InvalidPayload)
        );

        let mut bad_flag = dg;
        bad_flag[21] = 0x80;
        assert_eq!(
            decode_datagram(&bad_flag),
            Err(ProtocolError::InvalidPayload)
        );

        // Stream C rumble message round trip.
        let rumble = PhoneDeckSyncMsg::GamepadRumble {
            large_motor: 180,
            small_motor: 95,
        };
        let wire = encode_deck_sync_msg(&rumble).unwrap();
        let len = parse_deck_sync_len([wire[0], wire[1], wire[2], wire[3]]).unwrap();
        let decoded: PhoneDeckSyncMsg = serde_json::from_slice(&wire[4..4 + len]).unwrap();
        assert_eq!(decoded, rumble);
    }
}
