use std::io::Write;
use std::net::Ipv4Addr;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};
use touch_deck_input::FakeInputBackend;
use touch_deck_net::{
    OutgoingSource, TouchDeckClient, TouchDeckServer, TransferStatus, TrustStore, generate_identity,
};

async fn wait_until(timeout: Duration, mut cond: impl FnMut() -> bool) {
    let start = Instant::now();
    while !cond() {
        assert!(
            start.elapsed() < timeout,
            "timed out waiting for condition after {timeout:?}"
        );
        tokio::time::sleep(Duration::from_millis(15)).await;
    }
}

#[tokio::test]
async fn stream_d_clipboard_50mb_transfer_cancel_and_concurrent_latency() {
    let base = std::env::temp_dir().join(format!(
        "td-m11-test-{}",
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    let pc_recv_dir = base.join("pc_downloads");
    let phone_recv_dir = base.join("phone_cache");
    std::fs::create_dir_all(&pc_recv_dir).unwrap();
    std::fs::create_dir_all(&phone_recv_dir).unwrap();

    let pc_id = generate_identity("Test-PC").unwrap();
    let phone_id = generate_identity("Test-Phone").unwrap();
    let trust = TrustStore::in_memory();
    let server = TouchDeckServer::start(
        Ipv4Addr::LOCALHOST,
        0,
        "Test-PC".to_string(),
        pc_id.clone(),
        trust,
        FakeInputBackend::default(),
    )
    .unwrap();

    let pc_clip = Arc::new(Mutex::new(String::from("PC clip Héllo 🚀")));
    let pc_clip_w = Arc::clone(&pc_clip);
    let pc_clip_r = Arc::clone(&pc_clip);
    server.configure_transfer(
        Some(pc_recv_dir.clone()),
        Some(Arc::new(move |text| {
            *pc_clip_w.lock().unwrap() = text.to_string();
            Ok(())
        })),
        Some(Arc::new(move || {
            Ok(Some(pc_clip_r.lock().unwrap().clone()))
        })),
    );

    let qr = server.start_pairing().unwrap();
    let server_ref = &server;
    let pair_fut = TouchDeckClient::pair_with_qr(&phone_id, "Test-Phone", &qr.qr_json, |_| {});
    let approve_fut = async {
        wait_until(Duration::from_secs(3), || {
            server_ref.metrics().pending_approval.is_some()
        })
        .await;
        server_ref.respond_approval(true);
    };
    let (client_res, _) = tokio::join!(pair_fut, approve_fut);
    let (client, _) = client_res.unwrap();
    client.set_transfer_receive_dir(phone_recv_dir.clone());

    wait_until(Duration::from_secs(3), || {
        server.transfer_snapshot().stream_ready && client.transfer_snapshot().stream_ready
    })
    .await;

    // 1. Clipboard both ways (Unicode + Pull).
    client.request_clipboard().unwrap();
    wait_until(Duration::from_secs(3), || {
        client.transfer_snapshot().incoming_clipboard_version >= 1
    })
    .await;
    assert_eq!(
        client.take_incoming_clipboard().as_deref(),
        Some("PC clip Héllo 🚀")
    );

    client
        .send_clipboard_text("Phone clip with UTF-8 ✓")
        .unwrap();
    wait_until(Duration::from_secs(3), || {
        *pc_clip.lock().unwrap() == "Phone clip with UTF-8 ✓"
    })
    .await;

    // 2. 50 MiB file transfer with concurrent pointer moves & ping RTT check.
    let src_path = base.join("sample_50mb.bin");
    let total_bytes: usize = 50 * 1024 * 1024;
    let block: Vec<u8> = (0u8..=255).cycle().take(1024 * 1024).collect();
    {
        let mut f = std::fs::File::create(&src_path).unwrap();
        for _ in 0..50 {
            f.write_all(&block).unwrap();
        }
    }

    let offer_id = server
        .offer_file(
            OutgoingSource::Path(src_path.clone()),
            "../../evil/sample_50mb.bin",
            total_bytes as u64,
            "application/octet-stream",
        )
        .unwrap();
    wait_until(Duration::from_secs(3), || {
        client
            .transfer_snapshot()
            .items
            .iter()
            .any(|i| i.transfer_id == offer_id && i.status == TransferStatus::WaitingDecision)
    })
    .await;

    // Confirm path traversal was stripped immediately.
    let offered = client
        .transfer_snapshot()
        .items
        .into_iter()
        .find(|i| i.transfer_id == offer_id)
        .unwrap();
    assert_eq!(offered.file_name, "sample_50mb.bin");

    client.respond_file_offer(&offer_id, true).unwrap();

    // Send live pointer moves concurrently during the 50 MiB transfer!
    let mut seq = 1u32;
    let mut last_ping_check = Instant::now();
    while !client
        .transfer_snapshot()
        .items
        .iter()
        .any(|i| i.transfer_id == offer_id && i.status == TransferStatus::Completed)
    {
        client.send_pointer_move(1, seq, (seq * 2) as i32, seq as i32);
        seq += 1;
        tokio::time::sleep(Duration::from_millis(8)).await;
        if last_ping_check.elapsed() > Duration::from_secs(20) {
            panic!("50 MiB loopback transfer timed out");
        }
        last_ping_check = Instant::now();
    }

    let done_item = client
        .transfer_snapshot()
        .items
        .into_iter()
        .find(|i| i.transfer_id == offer_id)
        .unwrap();
    assert!(done_item.verified_sha256);
    assert!(done_item.needs_android_commit);
    let saved_temp = PathBuf::from(done_item.saved_path.unwrap());
    assert_eq!(
        std::fs::metadata(&saved_temp).unwrap().len(),
        total_bytes as u64
    );

    let m = client.metrics();
    println!(
        "Concurrent 50 MiB transfer RTT: median={}us p95={}us max={}us pings={}",
        m.rtt.median_us, m.rtt.p95_us, m.rtt.max_us, m.ping_count
    );
    assert!(client.is_connected());
    let moved_total = server.with_backend(|b| b.moves.len());
    assert!(
        moved_total > 0,
        "pointer moves must continue during transfer"
    );

    // 3. Collision naming on PC + Decline & Cancel .part cleanup.
    let small_path = base.join("dup.txt");
    std::fs::write(&small_path, b"hello world").unwrap();
    let id1 = client
        .offer_file(
            OutgoingSource::Path(small_path.clone()),
            "dup.txt",
            11,
            "text/plain",
        )
        .unwrap();
    wait_until(Duration::from_secs(3), || {
        server
            .transfer_snapshot()
            .items
            .iter()
            .any(|i| i.transfer_id == id1 && i.status == TransferStatus::WaitingDecision)
    })
    .await;
    server.respond_file_offer(&id1, true).unwrap();
    wait_until(Duration::from_secs(3), || {
        server
            .transfer_snapshot()
            .items
            .iter()
            .any(|i| i.transfer_id == id1 && i.status == TransferStatus::Completed)
    })
    .await;

    let id2 = client
        .offer_file(
            OutgoingSource::Path(small_path.clone()),
            "dup.txt",
            11,
            "text/plain",
        )
        .unwrap();
    wait_until(Duration::from_secs(3), || {
        server
            .transfer_snapshot()
            .items
            .iter()
            .any(|i| i.transfer_id == id2 && i.status == TransferStatus::WaitingDecision)
    })
    .await;
    server.respond_file_offer(&id2, true).unwrap();
    wait_until(Duration::from_secs(3), || {
        server
            .transfer_snapshot()
            .items
            .iter()
            .any(|i| i.transfer_id == id2 && i.status == TransferStatus::Completed)
    })
    .await;
    assert!(pc_recv_dir.join("dup.txt").exists());
    assert!(pc_recv_dir.join("dup (2).txt").exists());

    // Decline leaves no file and keeps connection live.
    let id_dec = client
        .offer_file(
            OutgoingSource::Path(small_path.clone()),
            "no.txt",
            11,
            "text/plain",
        )
        .unwrap();
    wait_until(Duration::from_secs(3), || {
        server
            .transfer_snapshot()
            .items
            .iter()
            .any(|i| i.transfer_id == id_dec && i.status == TransferStatus::WaitingDecision)
    })
    .await;
    server.respond_file_offer(&id_dec, false).unwrap();
    wait_until(Duration::from_secs(3), || {
        client
            .transfer_snapshot()
            .items
            .iter()
            .any(|i| i.transfer_id == id_dec && i.status == TransferStatus::Declined)
    })
    .await;
    assert!(!pc_recv_dir.join("no.txt").exists());

    // Cancel active transfer cleans up .part file immediately.
    let id_cancel = server
        .offer_file(
            OutgoingSource::Path(src_path.clone()),
            "cancel_me.bin",
            total_bytes as u64,
            "application/octet-stream",
        )
        .unwrap();
    wait_until(Duration::from_secs(3), || {
        client
            .transfer_snapshot()
            .items
            .iter()
            .any(|i| i.transfer_id == id_cancel && i.status == TransferStatus::WaitingDecision)
    })
    .await;
    client.respond_file_offer(&id_cancel, true).unwrap();
    client.cancel_transfer(&id_cancel);
    wait_until(Duration::from_secs(3), || {
        !phone_recv_dir.join(format!("{id_cancel}.part")).exists()
    })
    .await;
    assert!(client.is_connected());

    client.disconnect();
    server.stop().await;
    let _ = std::fs::remove_dir_all(&base);
}
