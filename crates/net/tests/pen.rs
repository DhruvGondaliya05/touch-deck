//! Loopback integration tests for Milestone 12b (Drawing Tablet `PenState`
//! ordering, aspect-locked region mapping, reliable lift, and stuck-pen release
//! on pause / disconnect).

use std::net::Ipv4Addr;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use touch_deck_input::{
    FakeInputBackend, FakePenBackend, PenBackend, PenRegionMode, PenState, ScreenRect,
};
use touch_deck_net::{TouchDeckClient, TouchDeckServer, TrustStore, generate_identity};
use touch_deck_protocol::{PEN_BTN_ERASER, PEN_BTN_IN_CONTACT, PEN_BTN_IN_RANGE, PenStateMsg};

struct SharedFakePen(Arc<Mutex<FakePenBackend>>);

impl PenBackend for SharedFakePen {
    fn backend_name(&self) -> &'static str {
        "FakePenBackend (tests)"
    }

    fn region_rect(&self, mode: PenRegionMode) -> ScreenRect {
        self.0.lock().unwrap().region_rect(mode)
    }

    fn apply(&mut self, state: PenState) -> Result<(), String> {
        self.0.lock().unwrap().apply(state)
    }

    fn reset(&mut self) {
        self.0.lock().unwrap().reset();
    }
}

#[tokio::test]
async fn pen_ordering_reliable_lift_pause_and_disconnect_release() {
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
    let fake_pen = Arc::new(Mutex::new(FakePenBackend::default()));
    server.attach_pen_backend(Box::new(SharedFakePen(Arc::clone(&fake_pen))));

    let client = TouchDeckClient::reconnect(&phone_id, &pc_id.fp_hex, server.local_addr())
        .await
        .unwrap();
    tokio::time::sleep(Duration::from_millis(80)).await;

    // Newer pen contact arrives first; stale lower-seq packet must be ignored.
    let newer = PenStateMsg {
        seq: 10,
        flags: PEN_BTN_IN_RANGE | PEN_BTN_IN_CONTACT | PEN_BTN_ERASER,
        x: 32768,
        y: 32768,
        pressure: 800,
        tilt_x: 15,
        tilt_y: -10,
    };
    let stale = PenStateMsg {
        seq: 7,
        flags: PEN_BTN_IN_RANGE | PEN_BTN_IN_CONTACT,
        x: 0,
        y: 0,
        pressure: 200,
        tilt_x: 0,
        tilt_y: 0,
    };
    client.send_pen_state(newer);
    tokio::time::sleep(Duration::from_millis(50)).await;
    client.send_pen_state(stale);
    tokio::time::sleep(Duration::from_millis(50)).await;

    {
        let p = fake_pen.lock().unwrap();
        assert_eq!(p.states.len(), 1, "stale datagram should have been dropped");
        let s = p.states[0];
        assert!(s.in_contact);
        assert!(s.eraser);
        assert_eq!(s.pressure, 800);
        assert!((s.x_px - 960).abs() <= 1);
        assert!((s.y_px - 540).abs() <= 1);
    }
    assert!(server.metrics().pen_active);

    // Pause must immediately lift active pen contact.
    server.set_paused(true);
    {
        let p = fake_pen.lock().unwrap();
        assert_eq!(p.forced_up_on_reset, 1);
        assert!(!p.states.last().unwrap().in_contact);
    }
    assert!(!server.metrics().pen_active);

    // Unpause, resume stroke, then disconnect — cleanup must force pen up.
    server.set_paused(false);
    client.send_pen_state(PenStateMsg {
        seq: 11,
        flags: PEN_BTN_IN_RANGE | PEN_BTN_IN_CONTACT,
        x: 40000,
        y: 20000,
        pressure: 512,
        tilt_x: 0,
        tilt_y: 0,
    });
    tokio::time::sleep(Duration::from_millis(60)).await;
    assert!(fake_pen.lock().unwrap().was_in_contact);

    // Reliable lift clears contact cleanly.
    client.send_pen_state_reliable(PenStateMsg::lifted(12));
    tokio::time::sleep(Duration::from_millis(80)).await;
    assert!(!fake_pen.lock().unwrap().was_in_contact);
    assert!(!server.metrics().pen_active);

    // Start another contact and drop the client — disconnect forces lift.
    client.send_pen_state(PenStateMsg {
        seq: 13,
        flags: PEN_BTN_IN_RANGE | PEN_BTN_IN_CONTACT,
        x: 20000,
        y: 30000,
        pressure: 640,
        tilt_x: 0,
        tilt_y: 0,
    });
    tokio::time::sleep(Duration::from_millis(60)).await;
    assert!(fake_pen.lock().unwrap().was_in_contact);

    client.disconnect();
    tokio::time::sleep(Duration::from_millis(120)).await;
    {
        let p = fake_pen.lock().unwrap();
        assert!(!p.was_in_contact);
        assert_eq!(p.forced_up_on_reset, 2);
    }
    server.stop().await;
}
