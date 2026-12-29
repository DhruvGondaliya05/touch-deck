use std::net::Ipv4Addr;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use touch_deck_input::{FakeInputBackend, InputKey, InputMediaKey};
use touch_deck_net::{DeckStore, TouchDeckClient, TouchDeckServer, TrustStore, generate_identity};
use touch_deck_protocol::{LaunchTarget, TriggerPhase};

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
async fn deck_sync_auto_switch_triggers_and_approval_gate() {
    let pc_id = generate_identity("Test-PC").unwrap();
    let phone_id = generate_identity("Test-Phone").unwrap();

    let mut trust = TrustStore::in_memory();
    trust.add_or_update("Test-Phone", &phone_id.fp_hex).unwrap();

    let launches: Arc<Mutex<Vec<LaunchTarget>>> = Arc::new(Mutex::new(Vec::new()));
    let launches_cb = Arc::clone(&launches);
    let handler = Arc::new(move |target: &LaunchTarget| {
        launches_cb.lock().unwrap().push(target.clone());
        Ok(())
    });

    let server = TouchDeckServer::start_with_decks(
        Ipv4Addr::LOCALHOST,
        0,
        "Test-PC".to_string(),
        pc_id.clone(),
        trust,
        DeckStore::in_memory(),
        handler,
        FakeInputBackend::default(),
    )
    .unwrap();
    let addr = server.local_addr();

    let client = TouchDeckClient::reconnect(&phone_id, &pc_id.fp_hex, addr)
        .await
        .unwrap();

    // 1. Initial Stream C snapshot arrives with starter decks (and zero leaked paths).
    assert!(
        wait_for(Duration::from_secs(2), || {
            client.deck_sync_state().bundle_json.is_some()
        })
        .await
    );
    let st = client.deck_sync_state();
    assert_eq!(st.active_deck_id.as_deref(), Some("desktop"));
    let initial_json = st.bundle_json.unwrap();
    assert!(initial_json.contains("blender-shortcuts"));

    // 2. Active-app watcher notification pushes ActiveDeckChanged over Stream C.
    server.notify_active_app(Some("blender.exe".to_string()));
    assert!(
        wait_for(Duration::from_secs(2), || {
            client.deck_sync_state().active_deck_id.as_deref() == Some("blender-shortcuts")
        })
        .await
    );

    // 3. KeyCombo, DialStep, and Media triggers run on FakeInputBackend.
    client.send_deck_trigger("blender-shortcuts", "bevel", TriggerPhase::Tap, 0);
    client.send_deck_trigger("blender-shortcuts", "brush_size", TriggerPhase::Delta, 2);
    client.send_deck_trigger("media", "play_pause", TriggerPhase::Tap, 0);
    assert!(
        wait_for(Duration::from_secs(2), || {
            server.with_backend(|b| {
                b.key_events.iter().any(|&(k, d)| k == InputKey::KeyB && d)
                    && b.key_events
                        .iter()
                        .filter(|&&(k, d)| k == InputKey::BracketRight && d)
                        .count()
                        == 2
                    && b.media_events.contains(&InputMediaKey::PlayPause)
            })
        })
        .await
    );

    // 4. Imported risky deck (OpenUrl + KeySequence) starts unapproved and is blocked.
    let risky_json = r#"{
        "id": "risky-demo",
        "name": "Risky",
        "approved": true,
        "controls": [
            {
                "id": "open_site",
                "label": "Docs",
                "description": "Opens website",
                "kind": "button",
                "col": 0,
                "row": 0,
                "action": {
                    "type": "open_url",
                    "url": "https://example.com/docs",
                    "display_name": "Docs"
                }
            },
            {
                "id": "slow_seq",
                "label": "Seq",
                "description": "Runs 2 slow key steps",
                "kind": "button",
                "col": 1,
                "row": 0,
                "action": {
                    "type": "key_sequence",
                    "steps": [
                        { "mods": [], "key": "keyE", "delayMs": 200 },
                        { "mods": [], "key": "keyG", "delayMs": 0 }
                    ]
                }
            }
        ]
    }"#;
    let imported = server.import_decks_json(risky_json).unwrap();
    assert_eq!(imported.needs_approval.len(), 1);
    let dropped_before = server.metrics().malformed_dropped;

    // Phone JSON must NEVER contain the URL!
    assert!(
        wait_for(Duration::from_secs(2), || {
            client
                .deck_sync_state()
                .bundle_json
                .as_deref()
                .map(|j| j.contains("risky-demo"))
                .unwrap_or(false)
        })
        .await
    );
    assert!(
        !client
            .deck_sync_state()
            .bundle_json
            .unwrap()
            .contains("example.com")
    );

    // Triggering before approval must be refused and increment malformed_dropped.
    client.send_deck_trigger("risky-demo", "open_site", TriggerPhase::Tap, 0);
    client.send_deck_trigger("risky-demo", "slow_seq", TriggerPhase::Tap, 0);
    assert!(
        wait_for(Duration::from_secs(2), || {
            server.metrics().malformed_dropped >= dropped_before + 2
        })
        .await
    );
    assert!(launches.lock().unwrap().is_empty());

    // Approve deck -> OpenUrl now reaches the PC-side launch handler.
    assert!(server.approve_deck("risky-demo").unwrap());
    client.send_deck_trigger("risky-demo", "open_site", TriggerPhase::Tap, 0);
    assert!(
        wait_for(Duration::from_secs(2), || {
            launches.lock().unwrap().len() == 1
        })
        .await
    );
    assert_eq!(
        launches.lock().unwrap()[0],
        LaunchTarget::Url {
            url: "https://example.com/docs".to_string()
        }
    );

    // 5. Pause cancels an in-flight multi-step key sequence and calls release_all().
    let releases_before = server.metrics().release_all_calls;
    client.send_deck_trigger("risky-demo", "slow_seq", TriggerPhase::Tap, 0);
    assert!(
        wait_for(Duration::from_secs(1), || {
            server.with_backend(|b| b.key_events.iter().any(|&(k, d)| k == InputKey::KeyE && d))
        })
        .await
    );
    server.set_paused(true);
    tokio::time::sleep(Duration::from_millis(320)).await;
    assert!(server.metrics().release_all_calls > releases_before);
    // Second step (KeyG) must NOT have fired after Pause!
    assert!(
        server.with_backend(|b| { !b.key_events.iter().any(|&(k, d)| k == InputKey::KeyG && d) })
    );

    client.disconnect();
    server.stop().await;
}
