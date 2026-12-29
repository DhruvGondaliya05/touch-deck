//! Real QUIC loopback integration tests using `FakeInputBackend`.
//! Never moves the real mouse or touches real hardware.

use std::net::Ipv4Addr;
use std::time::Duration;
use touch_deck_input::{FakeInputBackend, InputMouseButton};
use touch_deck_net::{ExperimentClient, ExperimentServer};
use touch_deck_protocol::{MouseBtn, PointerMove, encode_pointer_move};

async fn wait_for(timeout: Duration, mut pred: impl FnMut() -> bool) -> bool {
    let deadline = tokio::time::Instant::now() + timeout;
    while tokio::time::Instant::now() < deadline {
        if pred() {
            return true;
        }
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
    pred()
}

#[tokio::test]
async fn valid_code_moves_and_pointer_end_sum_accurately() {
    let server =
        ExperimentServer::start(Ipv4Addr::LOCALHOST, 0, FakeInputBackend::default()).unwrap();
    let code = server.secret_code_display();
    let client = ExperimentClient::connect(server.local_addr(), &code)
        .await
        .unwrap();

    assert_eq!(
        client.fingerprint_prefix_display(),
        server.fingerprint_prefix_display()
    );

    // Send running totals (even if packet 2 were dropped, packet 3 recovers total).
    client.send_pointer_move(1, 1, 10, 5);
    client.send_pointer_move(1, 3, 40, -10);
    client.send_pointer_end(1, 4, 50, -5);

    let ok = wait_for(Duration::from_secs(2), || {
        server.with_backend(|b| b.total_move() == (50, -5))
    })
    .await;
    assert!(
        ok,
        "expected total move (50, -5), got {:?}",
        server.with_backend(|b| b.total_move())
    );

    // Wait briefly for ping/pong to populate RTT metrics.
    let ping_ok = wait_for(Duration::from_secs(2), || client.metrics().ping_count >= 2).await;
    assert!(ping_ok, "expected at least 2 ping samples");

    client.disconnect();
    server.stop().await;
}

#[tokio::test]
async fn wrong_code_rejected_and_rate_limited_after_five_tries() {
    let server =
        ExperimentServer::start(Ipv4Addr::LOCALHOST, 0, FakeInputBackend::default()).unwrap();
    let addr = server.local_addr();

    for attempt in 1..=5 {
        let err = ExperimentClient::connect(addr, "ZZZZ-9999")
            .await
            .err()
            .unwrap();
        if attempt < 5 {
            assert!(
                err.contains("Wrong secret code"),
                "attempt {attempt}: {err}"
            );
        } else {
            assert!(
                err.contains("Too many wrong attempts"),
                "attempt {attempt}: {err}"
            );
        }
    }

    // Even with the right code, the 6th attempt is locked out immediately.
    let right_code = server.secret_code_display();
    let blocked = ExperimentClient::connect(addr, &right_code)
        .await
        .err()
        .unwrap();
    assert!(
        blocked.contains("Too many wrong attempts"),
        "got: {blocked}"
    );

    assert_eq!(server.with_backend(|b| b.moves.len()), 0);
    server.stop().await;
}

#[tokio::test]
async fn duplicate_reordered_late_after_end_and_malformed_are_ignored() {
    let server =
        ExperimentServer::start(Ipv4Addr::LOCALHOST, 0, FakeInputBackend::default()).unwrap();
    let client = ExperimentClient::connect(server.local_addr(), &server.secret_code_display())
        .await
        .unwrap();

    // Malformed oversized & garbage datagrams.
    let _ = client.send_raw_datagram(vec![0u8; 80]);
    let _ = client.send_raw_datagram(b"BAD!".to_vec());

    // seq 2 arrives before seq 1; seq 1 must be ignored.
    let p2 = encode_pointer_move(PointerMove {
        epoch: 1,
        seq: 2,
        total_dx: 30,
        total_dy: 20,
        client_send_us: 2,
    });
    let p1 = encode_pointer_move(PointerMove {
        epoch: 1,
        seq: 1,
        total_dx: 10,
        total_dy: 5,
        client_send_us: 1,
    });
    client.send_raw_datagram(p2.to_vec()).unwrap();
    tokio::time::sleep(Duration::from_millis(20)).await;
    client.send_raw_datagram(p1.to_vec()).unwrap();
    client.send_pointer_end(1, 3, 35, 25);

    let ok = wait_for(Duration::from_secs(2), || {
        server.with_backend(|b| b.total_move() == (35, 25))
    })
    .await;
    assert!(ok);

    // Late packet from finished epoch 1 must be ignored.
    let late = encode_pointer_move(PointerMove {
        epoch: 1,
        seq: 9,
        total_dx: 999,
        total_dy: 999,
        client_send_us: 9,
    });
    client.send_raw_datagram(late.to_vec()).unwrap();
    tokio::time::sleep(Duration::from_millis(60)).await;

    assert_eq!(server.with_backend(|b| b.total_move()), (35, 25));
    assert!(server.metrics().malformed_dropped >= 2);
    assert!(server.metrics().ignored_stale >= 2);

    client.disconnect();
    server.stop().await;
}

#[tokio::test]
async fn heartbeat_timeout_releases_held_button() {
    let server =
        ExperimentServer::start(Ipv4Addr::LOCALHOST, 0, FakeInputBackend::default()).unwrap();
    let client = ExperimentClient::connect(server.local_addr(), &server.secret_code_display())
        .await
        .unwrap();

    client.send_mouse_button(MouseBtn::Left, true);
    let pressed = wait_for(Duration::from_secs(1), || {
        server.with_backend(|b| b.held_left)
    })
    .await;
    assert!(pressed);

    // Silence heartbeats and pings -> server must release button after ~1.5 s.
    client.set_heartbeat_suppressed(true);
    let released = wait_for(Duration::from_secs(3), || {
        server.with_backend(|b| !b.held_left) && !server.metrics().connected
    })
    .await;
    assert!(
        released,
        "expected held button released after heartbeat timeout"
    );

    server.stop().await;
}

#[tokio::test]
async fn pause_and_disconnect_release_held_buttons() {
    let server =
        ExperimentServer::start(Ipv4Addr::LOCALHOST, 0, FakeInputBackend::default()).unwrap();
    let client = ExperimentClient::connect(server.local_addr(), &server.secret_code_display())
        .await
        .unwrap();

    client.send_mouse_button(MouseBtn::Left, true);
    assert!(
        wait_for(Duration::from_secs(1), || server
            .with_backend(|b| b.held_left))
        .await
    );

    server.set_paused(true);
    assert!(server.with_backend(|b| !b.held_left));
    client.send_pointer_move(1, 1, 100, 100);
    tokio::time::sleep(Duration::from_millis(50)).await;
    assert_eq!(server.with_backend(|b| b.total_move()), (0, 0));

    // Also verify disconnect releases a re-pressed button after unpausing.
    server.set_paused(false);
    client.send_mouse_button(MouseBtn::Right, true);
    assert!(
        wait_for(Duration::from_secs(1), || server
            .with_backend(|b| b.held_right))
        .await
    );
    client.disconnect();
    let released = wait_for(Duration::from_secs(2), || {
        server.with_backend(|b| !b.held_right) && !server.metrics().connected
    })
    .await;
    assert!(released);
    assert!(server.with_backend(|b| b.button_events.contains(&(InputMouseButton::Right, false))));

    server.stop().await;
}
