use std::net::Ipv4Addr;
use std::sync::Arc;
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::TcpStream;
use touch_deck_input::FakeInputBackend;
use touch_deck_net::{
    BlenderBridge, DeckStore, TouchDeckClient, TouchDeckServer, TrustStore, generate_identity,
};
use touch_deck_protocol::{BlenderCmd, BlenderNavKind};

async fn wait_for(timeout: Duration, mut pred: impl FnMut() -> bool) -> bool {
    let start = tokio::time::Instant::now();
    while start.elapsed() < timeout {
        if pred() {
            return true;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    false
}

#[tokio::test]
async fn blender_bridge_auth_nav_state_and_pause_cancel() {
    let pc_id = generate_identity("Test-PC").unwrap();
    let phone_id = generate_identity("Test-Phone").unwrap();
    let mut trust = TrustStore::in_memory();
    trust.add_or_update("Test-Phone", &phone_id.fp_hex).unwrap();

    let server = Arc::new(
        TouchDeckServer::start_with_decks(
            Ipv4Addr::LOCALHOST,
            0,
            "Test-PC".to_string(),
            pc_id.clone(),
            trust,
            DeckStore::in_memory(),
            Arc::new(|_| Ok(())),
            FakeInputBackend::default(),
        )
        .unwrap(),
    );
    let server_cb = Arc::clone(&server);
    let bridge = Arc::new(
        BlenderBridge::start(
            0,
            None,
            Arc::new(move |st| {
                server_cb.push_blender_state(st);
            }),
        )
        .unwrap(),
    );
    server.attach_blender_bridge(Arc::clone(&bridge));
    let bridge_port = bridge.port();
    let token = bridge.token_hex_for_tests();

    // 1. Bad token MUST be rejected without marking connected.
    let mut bad_sock = TcpStream::connect((Ipv4Addr::LOCALHOST, bridge_port))
        .await
        .unwrap();
    bad_sock
        .write_all(b"{\"type\":\"auth\",\"token\":\"deadbeef\"}\n")
        .await
        .unwrap();
    assert!(wait_for(Duration::from_secs(1), || bridge.auth_failures() == 1).await);
    assert!(!bridge.is_connected());

    // 2. Valid token authenticates and receives auth_ok.
    let good_sock = TcpStream::connect((Ipv4Addr::LOCALHOST, bridge_port))
        .await
        .unwrap();
    let (rh, mut wh) = good_sock.into_split();
    let mut reader = BufReader::new(rh);
    wh.write_all(format!("{{\"type\":\"auth\",\"token\":\"{token}\"}}\n").as_bytes())
        .await
        .unwrap();
    let mut line = String::new();
    reader.read_line(&mut line).await.unwrap();
    assert!(line.contains("auth_ok"));
    assert!(bridge.is_connected());

    // 3. Phone connects and receives BlenderState pushed over Stream C.
    let client = TouchDeckClient::reconnect(&phone_id, &pc_id.fp_hex, server.local_addr())
        .await
        .unwrap();
    wh.write_all(
        b"{\"type\":\"state\",\"state\":{\"connected\":true,\"version\":\"5.2.0 LTS\",\"mode\":\"SCULPT\",\"workspace\":\"Sculpting\",\"brushSize\":42,\"brushStrength\":0.75,\"frame\":15,\"frameStart\":1,\"frameEnd\":250}}\n",
    )
    .await
    .unwrap();
    assert!(
        wait_for(Duration::from_secs(2), || {
            client
                .blender_state()
                .state_json
                .as_deref()
                .map(|j| j.contains("\"SCULPT\"") && j.contains("\"brushSize\":42"))
                .unwrap_or(false)
        })
        .await
    );

    // 4. Running-total BlenderNav datagrams and commands flow to mock Blender socket.
    client.send_blender_nav(BlenderNavKind::Orbit, 1, 1, 10, -5);
    client.send_blender_nav(BlenderNavKind::Orbit, 1, 3, 25, 1); // delta = (+15, +6)
    client.send_blender_command(BlenderCmd::BrushSizeDelta, 4, 0);

    let mut received = Vec::new();
    for _ in 0..3 {
        let mut l = String::new();
        tokio::time::timeout(Duration::from_secs(2), reader.read_line(&mut l))
            .await
            .unwrap()
            .unwrap();
        received.push(l);
    }
    assert!(
        received
            .iter()
            .any(|s| s.contains("\"orbit\"") && s.contains("\"a\":10"))
    );
    assert!(
        received
            .iter()
            .any(|s| s.contains("\"orbit\"") && s.contains("\"a\":15"))
    );
    assert!(
        received
            .iter()
            .any(|s| s.contains("\"brush_size_delta\"") && s.contains("\"i\":4"))
    );

    // 5. Pause immediately emits transform_cancel.
    server.set_paused(true);
    let mut cancel_line = String::new();
    tokio::time::timeout(Duration::from_secs(2), reader.read_line(&mut cancel_line))
        .await
        .unwrap()
        .unwrap();
    assert!(cancel_line.contains("transform_cancel"));

    client.disconnect();
    bridge.stop();
}

#[tokio::test]
async fn blender_bridge_replacement_socket_stays_connected() {
    let bridge = Arc::new(BlenderBridge::start(0, None, Arc::new(|_| {})).unwrap());
    let port = bridge.port();
    let token = bridge.token_hex_for_tests();

    // First valid socket connects.
    let sock1 = TcpStream::connect((Ipv4Addr::LOCALHOST, port))
        .await
        .unwrap();
    let (r1, mut w1) = sock1.into_split();
    let mut rd1 = BufReader::new(r1);
    w1.write_all(format!("{{\"type\":\"auth\",\"token\":\"{token}\"}}\n").as_bytes())
        .await
        .unwrap();
    let mut line = String::new();
    rd1.read_line(&mut line).await.unwrap();
    assert!(line.contains("auth_ok"));
    assert!(bridge.is_connected());

    // Second valid socket replaces it before the first finishes exiting.
    let sock2 = TcpStream::connect((Ipv4Addr::LOCALHOST, port))
        .await
        .unwrap();
    let (r2, mut w2) = sock2.into_split();
    let mut rd2 = BufReader::new(r2);
    w2.write_all(format!("{{\"type\":\"auth\",\"token\":\"{token}\"}}\n").as_bytes())
        .await
        .unwrap();
    line.clear();
    rd2.read_line(&mut line).await.unwrap();
    assert!(line.contains("auth_ok"));

    // Wait for sock1 to be dropped and verify sock2 remains connected and receives commands.
    drop(w1);
    drop(rd1);
    tokio::time::sleep(Duration::from_millis(80)).await;
    assert!(bridge.is_connected());

    bridge.send_nav_delta(BlenderNavKind::Orbit, 7, -3);
    line.clear();
    tokio::time::timeout(Duration::from_secs(2), rd2.read_line(&mut line))
        .await
        .unwrap()
        .unwrap();
    assert!(line.contains("\"orbit\"") && line.contains("\"a\":7"));

    bridge.stop();
}
