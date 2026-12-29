//! Real QUIC mTLS pairing & security loopback suite (FakeInputBackend only).

use std::net::Ipv4Addr;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use touch_deck_input::{FakeInputBackend, InputMouseButton};
use touch_deck_net::{TouchDeckClient, TouchDeckServer, TrustStore, generate_identity};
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

fn make_server() -> TouchDeckServer<FakeInputBackend> {
    let pc_id = generate_identity("Test-PC").unwrap();
    TouchDeckServer::start(
        Ipv4Addr::LOCALHOST,
        0,
        "Test-PC".to_string(),
        pc_id,
        TrustStore::in_memory(),
        FakeInputBackend::default(),
    )
    .unwrap()
}

#[tokio::test]
async fn qr_pair_allow_moves_and_reconnect_without_qr() {
    let server = make_server();
    let qr = server.start_pairing().unwrap();
    let phone_id = generate_identity("Pixel 9").unwrap();
    let seen_sas = Arc::new(Mutex::new(String::new()));
    let sas_copy = Arc::clone(&seen_sas);

    let pair_task = tokio::spawn(async move {
        TouchDeckClient::pair_with_qr(&phone_id, "Pixel 9", &qr.qr_json, move |code| {
            *sas_copy.lock().unwrap() = code;
        })
        .await
    });

    // PC must receive pending approval with matching 6-digit SAS code.
    let pending_ok = wait_for(Duration::from_secs(2), || {
        server.metrics().pending_approval.is_some()
    })
    .await;
    assert!(pending_ok, "expected pending approval popup");
    let pc_sas = server.metrics().pending_approval.unwrap().sas_code;
    assert!(
        wait_for(Duration::from_secs(1), || !seen_sas
            .lock()
            .unwrap()
            .is_empty())
        .await
    );
    assert_eq!(pc_sas, *seen_sas.lock().unwrap());

    // Owner clicks Allow.
    assert!(server.respond_approval(true));
    let (client, pc_info) = pair_task.await.unwrap().unwrap();
    assert_eq!(server.list_devices().len(), 1);

    client.send_pointer_move(1, 1, 12, 8);
    client.send_pointer_move(1, 3, 40, -10);
    client.send_pointer_end(1, 4, 50, -5);
    assert!(
        wait_for(Duration::from_secs(2), || server
            .with_backend(|b| b.total_move() == (50, -5)))
        .await
    );

    client.disconnect();
    assert!(wait_for(Duration::from_secs(2), || !server.metrics().connected).await);
    assert_eq!(pc_info.pc_name, "Test-PC");
    server.stop().await;
}

#[tokio::test]
async fn paired_device_reconnects_and_revoke_disconnects_immediately() {
    let server = make_server();
    let qr = server.start_pairing().unwrap();
    let phone_id = generate_identity("OwnerPhone").unwrap();
    let phone_id_reconnect = phone_id.clone();

    let pair_task = tokio::spawn(async move {
        TouchDeckClient::pair_with_qr(&phone_id, "OwnerPhone", &qr.qr_json, |_| {}).await
    });
    assert!(
        wait_for(Duration::from_secs(2), || server
            .metrics()
            .pending_approval
            .is_some())
        .await
    );
    assert!(server.respond_approval(true));
    let (client, pc_info) = pair_task.await.unwrap().unwrap();
    client.disconnect();
    assert!(wait_for(Duration::from_secs(2), || !server.metrics().connected).await);

    // Reconnect using saved cert & pinned PC fingerprint (no QR, no token).
    let client2 =
        TouchDeckClient::reconnect(&phone_id_reconnect, &pc_info.pc_fp_hex, server.local_addr())
            .await
            .unwrap();

    client2.send_mouse_button(MouseBtn::Left, true);
    assert!(
        wait_for(Duration::from_secs(1), || server
            .with_backend(|b| b.held_left))
        .await
    );

    // Revoke while connected -> must disconnect immediately and release held button!
    let dev_id = server.list_devices()[0].id.clone();
    assert!(server.revoke_device(&dev_id).unwrap());
    assert!(
        wait_for(Duration::from_secs(2), || {
            !server.metrics().connected && server.with_backend(|b| !b.held_left)
        })
        .await
    );
    assert!(server.with_backend(|b| b.button_events.contains(&(InputMouseButton::Left, false))));

    // Subsequent reconnect must fail inside handshake.
    let err =
        TouchDeckClient::reconnect(&phone_id_reconnect, &pc_info.pc_fp_hex, server.local_addr())
            .await;
    assert!(err.is_err());

    server.stop().await;
}

#[tokio::test]
async fn deny_does_not_trust_and_wrong_expired_reused_tokens_show_no_popup() {
    let server = make_server();

    // 1. Wrong token -> rejected immediately, NO pending approval popup!
    let qr1 = server.start_pairing().unwrap();
    let bad_json = qr1.qr_json.replace(
        &qr1.qr_json[qr1.qr_json.find("\"tok\":\"").unwrap() + 7
            ..qr1.qr_json.find("\"tok\":\"").unwrap() + 11],
        "0000",
    );
    let phone = generate_identity("Attacker").unwrap();
    let err = TouchDeckClient::pair_with_qr(&phone, "Attacker", &bad_json, |_| {})
        .await
        .err()
        .unwrap();
    assert!(
        err.contains("invalid") || err.contains("already used"),
        "got: {err}"
    );
    assert!(server.metrics().pending_approval.is_none());

    // 2. Deny on PC -> nothing saved in trust store.
    let phone_d = generate_identity("DeniedPhone").unwrap();
    let qr_d = server.start_pairing().unwrap();
    let qr_d_copy = qr_d.qr_json.clone();
    let deny_task = tokio::spawn(async move {
        TouchDeckClient::pair_with_qr(&phone_d, "DeniedPhone", &qr_d_copy, |_| {}).await
    });
    assert!(
        wait_for(Duration::from_secs(2), || server
            .metrics()
            .pending_approval
            .is_some())
        .await
    );
    assert!(server.respond_approval(false));
    let deny_err = deny_task.await.unwrap().err().unwrap();
    assert!(deny_err.contains("denied"), "got: {deny_err}");
    assert!(server.list_devices().is_empty());

    // 3. Reused token -> rejected!
    let phone_r = generate_identity("Replayer").unwrap();
    let replay_err = TouchDeckClient::pair_with_qr(&phone_r, "Replayer", &qr_d.qr_json, |_| {})
        .await
        .err()
        .unwrap();
    assert!(!replay_err.is_empty());
    assert!(server.metrics().pending_approval.is_none());

    // 4. Expired token -> rejected!
    let qr_exp = server
        .start_pairing_with_ttl(Duration::from_millis(50))
        .unwrap();
    tokio::time::sleep(Duration::from_millis(80)).await;
    let phone_e = generate_identity("LatePhone").unwrap();
    let exp_err = TouchDeckClient::pair_with_qr(&phone_e, "LatePhone", &qr_exp.qr_json, |_| {})
        .await
        .err()
        .unwrap();
    assert!(
        exp_err.contains("expired") || exp_err.contains("Secure handshake"),
        "got: {exp_err}"
    );
    assert!(server.metrics().pending_approval.is_none());

    server.stop().await;
}

#[tokio::test]
async fn wrong_server_pin_and_unapproved_client_are_blocked() {
    let server = make_server();
    let phone = generate_identity("Stranger").unwrap();

    // Unapproved client with no pairing session open -> rejected in TLS handshake.
    let err = TouchDeckClient::reconnect(&phone, server.pc_fp_hex(), server.local_addr()).await;
    assert!(err.is_err());

    // Wrong pinned PC fingerprint -> rejected even while pairing is open!
    let qr = server.start_pairing().unwrap();
    let wrong_fp_qr = qr.qr_json.replace(server.pc_fp_hex(), &"11".repeat(32));
    let pin_err = TouchDeckClient::pair_with_qr(&phone, "Stranger", &wrong_fp_qr, |_| {})
        .await
        .err()
        .unwrap();
    assert!(
        pin_err.contains("handshake") || pin_err.contains("certificate"),
        "got: {pin_err}"
    );
    assert!(server.metrics().pending_approval.is_none());

    server.stop().await;
}

#[tokio::test]
async fn rate_limiter_blocks_after_five_bad_tokens() {
    let server = make_server();
    let qr = server.start_pairing().unwrap();
    let idx = qr.qr_json.find("\"tok\":\"").unwrap() + 7;
    let bad_tok = if &qr.qr_json[idx..idx + 4] == "0000" {
        "1111"
    } else {
        "0000"
    };
    let bad_json = qr.qr_json.replace(&qr.qr_json[idx..idx + 4], bad_tok);
    let phone = generate_identity("Brute").unwrap();

    for attempt in 1..=5 {
        let err = TouchDeckClient::pair_with_qr(&phone, "Brute", &bad_json, |_| {})
            .await
            .err()
            .unwrap();
        if attempt == 5 {
            assert!(err.contains("Too many"), "attempt {attempt}: {err}");
        }
    }
    assert!(server.metrics().rate_limited_count >= 1);
    server.stop().await;
}

#[tokio::test]
async fn datagram_safety_heartbeat_timeout_and_pause() {
    let server = make_server();
    let qr = server.start_pairing().unwrap();
    let phone = generate_identity("SafetyPhone").unwrap();
    let task = tokio::spawn(async move {
        TouchDeckClient::pair_with_qr(&phone, "SafetyPhone", &qr.qr_json, |_| {}).await
    });
    assert!(
        wait_for(Duration::from_secs(2), || server
            .metrics()
            .pending_approval
            .is_some())
        .await
    );
    assert!(server.respond_approval(true));
    let (client, _) = task.await.unwrap().unwrap();

    // Malformed & out-of-order datagrams + late after PointerEnd.
    let _ = client.send_raw_datagram(vec![0u8; 80]);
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
    assert!(
        wait_for(Duration::from_secs(2), || server
            .with_backend(|b| b.total_move() == (35, 25)))
        .await
    );
    let late = encode_pointer_move(PointerMove {
        epoch: 1,
        seq: 9,
        total_dx: 999,
        total_dy: 999,
        client_send_us: 9,
    });
    client.send_raw_datagram(late.to_vec()).unwrap();
    tokio::time::sleep(Duration::from_millis(40)).await;
    assert_eq!(server.with_backend(|b| b.total_move()), (35, 25));

    // Pause releases held button.
    client.send_mouse_button(MouseBtn::Left, true);
    assert!(
        wait_for(Duration::from_secs(1), || server
            .with_backend(|b| b.held_left))
        .await
    );
    server.set_paused(true);
    assert!(server.with_backend(|b| !b.held_left));
    server.set_paused(false);

    // Heartbeat timeout releases held button.
    client.send_mouse_button(MouseBtn::Right, true);
    assert!(
        wait_for(Duration::from_secs(1), || server
            .with_backend(|b| b.held_right))
        .await
    );
    client.set_heartbeat_suppressed(true);
    assert!(
        wait_for(Duration::from_secs(3), || {
            server.with_backend(|b| !b.held_right) && !server.metrics().connected
        })
        .await
    );

    server.stop().await;
}

#[tokio::test]
async fn scroll_unicode_media_zoom_and_held_key_release_on_pause() {
    use touch_deck_input::{InputKey, InputMediaKey};
    use touch_deck_protocol::{MediaAction, VirtualKey, encode_scroll_move};

    let server = make_server();
    let qr = server.start_pairing().unwrap();
    let phone = generate_identity("M4Phone").unwrap();
    let task = tokio::spawn(async move {
        TouchDeckClient::pair_with_qr(&phone, "M4Phone", &qr.qr_json, |_| {}).await
    });
    assert!(
        wait_for(Duration::from_secs(2), || server
            .metrics()
            .pending_approval
            .is_some())
        .await
    );
    assert!(server.respond_approval(true));
    let (client, _) = task.await.unwrap().unwrap();

    // Loss-tolerant scroll (seq 2 before seq 1) + reliable ScrollEnd.
    let s2 = encode_scroll_move(PointerMove {
        epoch: 1,
        seq: 2,
        total_dx: 0,
        total_dy: -120,
        client_send_us: 2,
    });
    let s1 = encode_scroll_move(PointerMove {
        epoch: 1,
        seq: 1,
        total_dx: 0,
        total_dy: -40,
        client_send_us: 1,
    });
    client.send_raw_datagram(s2.to_vec()).unwrap();
    tokio::time::sleep(Duration::from_millis(15)).await;
    client.send_raw_datagram(s1.to_vec()).unwrap();
    client.send_scroll_end(1, 3, 20, -240);

    // Unicode (including multi-byte + emoji), media, zoom, and held Ctrl key.
    client.send_unicode_text("Café 😊");
    client.send_media_key(MediaAction::PlayPause);
    client.send_zoom_step(120);
    client.send_key_event(VirtualKey::Ctrl, true);

    assert!(
        wait_for(Duration::from_secs(2), || server.with_backend(|b| {
            b.total_scroll() == (20, -240)
                && b.unicode_typed.join("") == "Café 😊"
                && b.media_events == vec![InputMediaKey::PlayPause]
                && b.zooms == vec![120]
                && b.held_keys.contains(&InputKey::Ctrl)
        }))
        .await
    );

    // Pause must release held modifier keys immediately.
    server.set_paused(true);
    assert!(server.with_backend(|b| b.held_keys.is_empty()));

    // Input sent while paused must be ignored.
    client.send_media_key(MediaAction::Mute);
    tokio::time::sleep(Duration::from_millis(40)).await;
    assert_eq!(
        server.with_backend(|b| b.media_events.clone()),
        vec![InputMediaKey::PlayPause]
    );

    server.stop().await;
}
