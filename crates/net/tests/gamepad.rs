//! Loopback integration tests for Milestone 7 (Gamepad state, ordering,
//! stuck-input release on pause/timeout/disconnect, and rumble feedback).

use std::net::Ipv4Addr;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use touch_deck_input::{
    FakeGamepadBackend, FakeInputBackend, GamepadBackend, GamepadDriverStatus, GamepadState,
    RumbleState, gp_btn,
};
use touch_deck_net::{TouchDeckClient, TouchDeckServer, TrustStore, generate_identity};
use touch_deck_protocol::{GP_FLAG_TILT_ACTIVE, GamepadStateMsg, encode_gamepad_state};

struct SharedFakeGamepad(Arc<Mutex<FakeGamepadBackend>>);

impl GamepadBackend for SharedFakeGamepad {
    fn driver_name(&self) -> &'static str {
        "FakeGamepadBackend (tests)"
    }

    fn status(&self) -> GamepadDriverStatus {
        self.0.lock().unwrap().status()
    }

    fn is_active(&self) -> bool {
        self.0.lock().unwrap().is_active()
    }

    fn set_state(&mut self, state: GamepadState) {
        self.0.lock().unwrap().set_state(state);
    }

    fn poll_rumble(&mut self) -> Option<RumbleState> {
        self.0.lock().unwrap().poll_rumble()
    }

    fn reset(&mut self) {
        self.0.lock().unwrap().reset();
    }
}

#[tokio::test]
async fn gamepad_ordering_rumble_pause_and_timeout_release() {
    let pc_id = generate_identity("Test-PC").unwrap();
    let phone_id = generate_identity("Test-Phone").unwrap();
    let mut trust = TrustStore::in_memory();
    trust.add_or_update("Test-Phone", &phone_id.fp_hex).unwrap();

    let server = TouchDeckServer::start(
        Ipv4Addr::LOCALHOST,
        0,
        "Test-PC".to_string(),
        pc_id.clone(),
        trust,
        FakeInputBackend::default(),
    )
    .unwrap();
    let fake_gp = Arc::new(Mutex::new(FakeGamepadBackend::default()));
    server.attach_gamepad_backend(Box::new(SharedFakeGamepad(Arc::clone(&fake_gp))));

    let client = TouchDeckClient::reconnect(&phone_id, &pc_id.fp_hex, server.local_addr())
        .await
        .unwrap();
    tokio::time::sleep(Duration::from_millis(80)).await;

    // Newer state arrives first, stale older packet arrives later and must be ignored.
    let newer = GamepadStateMsg {
        seq: 10,
        buttons: gp_btn::A | gp_btn::RIGHT_SHOULDER,
        left_trigger: 0,
        right_trigger: 220,
        left_x: 18_000,
        left_y: -4_000,
        right_x: 0,
        right_y: 0,
        flags: GP_FLAG_TILT_ACTIVE,
    };
    let stale = GamepadStateMsg {
        seq: 8,
        buttons: gp_btn::B,
        left_trigger: 255,
        right_trigger: 0,
        left_x: -30_000,
        left_y: 0,
        right_x: 0,
        right_y: 0,
        flags: 0,
    };
    client.send_gamepad_state(newer);
    tokio::time::sleep(Duration::from_millis(50)).await;
    let _ = client.send_raw_datagram(encode_gamepad_state(stale, false).to_vec());
    tokio::time::sleep(Duration::from_millis(50)).await;

    {
        let g = fake_gp.lock().unwrap();
        assert_eq!(g.current.buttons, gp_btn::A | gp_btn::RIGHT_SHOULDER);
        assert_eq!(g.current.right_trigger, 220);
        assert_eq!(g.current.left_x, 18_000);
    }

    // Queue rumble feedback on fake backend and verify phone receives it on Stream C.
    fake_gp.lock().unwrap().queue_rumble(210, 90);
    let mut got_rumble = false;
    for _ in 0..20 {
        tokio::time::sleep(Duration::from_millis(30)).await;
        let r = client.gamepad_rumble();
        if r.large_motor == 210 && r.small_motor == 90 {
            got_rumble = true;
            break;
        }
    }
    assert!(got_rumble, "expected phone to receive rumble over Stream C");

    // Global pause must immediately reset gamepad to neutral and zero rumble.
    server.set_paused(true);
    tokio::time::sleep(Duration::from_millis(80)).await;
    {
        let g = fake_gp.lock().unwrap();
        assert!(g.current.is_neutral());
        assert!(!g.is_active());
        assert!(g.reset_calls >= 1);
    }
    let r_after_pause = client.gamepad_rumble();
    assert_eq!(r_after_pause.large_motor, 0);
    assert_eq!(r_after_pause.small_motor, 0);

    // While paused, gamepad updates are ignored.
    client.send_gamepad_state(GamepadStateMsg {
        seq: 11,
        buttons: gp_btn::X,
        ..GamepadStateMsg::default()
    });
    tokio::time::sleep(Duration::from_millis(40)).await;
    assert!(fake_gp.lock().unwrap().current.is_neutral());

    // Unpause, send held trigger, then suppress heartbeat to verify 1.5s timeout reset.
    server.set_paused(false);
    client.send_gamepad_state_reliable(GamepadStateMsg {
        seq: 12,
        buttons: gp_btn::Y,
        right_trigger: 255,
        ..GamepadStateMsg::default()
    });
    tokio::time::sleep(Duration::from_millis(60)).await;
    assert_eq!(fake_gp.lock().unwrap().current.buttons, gp_btn::Y);

    let resets_before_timeout = fake_gp.lock().unwrap().reset_calls;
    client.set_heartbeat_suppressed(true);
    tokio::time::sleep(Duration::from_millis(1900)).await;
    {
        let g = fake_gp.lock().unwrap();
        assert!(
            g.current.is_neutral(),
            "expected timeout to release gamepad"
        );
        assert!(g.reset_calls > resets_before_timeout);
    }

    drop(client);
    server.stop().await;
}
