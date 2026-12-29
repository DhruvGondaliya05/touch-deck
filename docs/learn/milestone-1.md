# Milestone 1 — Plain-English Guide

## What we built

Milestone 1 is the **real Wi-Fi speed test (gate)**. Your Android phone and Windows PC now talk over **encrypted QUIC Wi-Fi** using **one shared Rust engine** on both devices:
- The **PC app** starts a temporary test server *only* when you click **Start Experiment**, binds only to your chosen Wi-Fi IP, generates a **fresh random 8-character secret code**, and shows a short **fingerprint prefix** (`XXXX-XXXX`).
- The **phone app** connects with that address and code, locks Wi-Fi into **Android low-latency mode** (`WIFI_MODE_FULL_LOW_LATENCY`), keeps the screen awake while testing, and turns a large dark area into a live cursor pad.
- Moving your finger immediately sends **running totals** over fast QUIC datagrams (so a dropped Wi-Fi packet is automatically made up by the next one). Lifting your finger sends a **reliable end message** that closes that gesture so late packets can't jump the cursor back.
- Every **500 ms**, the phone sends a heartbeat on a dedicated stream. If the PC hears nothing for **1.5 seconds**, or if you pause/disconnect/stop, the PC automatically releases every held mouse button.
- Press **`Ctrl+Alt+Shift+P`** anywhere on Windows to instantly freeze input and release held buttons.

## How messages flow

```mermaid
flowchart LR
    Phone["Android Phone<br/>(Flutter Listener + WifiLock)"] -->|"QUIC Datagrams (29 bytes)<br/>epoch + seq + running totals"| Net["Windows PC<br/>(crates/net QUIC Server)"]
    Phone <-->|"Stream A (Dedicated Reliable)<br/>Secret code, 500 ms Heartbeat, 100 ms Ping/Pong"| Net
    Phone -->|"Stream B (Reliable)<br/>PointerEnd + Left/Right click"| Net
    Net --> Tracker["PointerTracker<br/>Drops old seq / closed epochs"]
    Tracker --> WinIn["Windows SendInput<br/>(Fake backend in tests)"]
```

## How delay is measured (and its limits)

- **Network round trip (RTT):** exact on the phone's own clock (`(t4 - t1) - (t3 - t2)`).
- **Estimated one-way delay:** `RTT / 2` shown alongside its **`±RTT/2` uncertainty bound**, because Wi-Fi upload and download speeds are often unequal.
- **PC receive → `SendInput`:** exact on the PC's own clock (in microseconds).
- **Touch batching probe:** measures both Flutter's `PointerMoveEvent` arrival gaps and Android's native `MotionEvent.historySize` so we can see with real data whether Flutter holds touch events until the next screen frame.

## Automated checks (real measured results)

- **Rust workspace (`fmt`, `clippy -- -D warnings`, `test`):** all **13 tests passed, 0 failed**:
  - `crates/protocol` (5 unit tests): round-trip, malformed/oversized rejection, lost/reordered/late-after-end tracking, rolling stats & clock-offset math.
  - `crates/input` (1 unit test): `FakeInputBackend` tracks moves and releases held buttons (never moves the real mouse).
  - `crates/net` (2 unit tests + **5 real QUIC loopback tests**): valid auth + move totals, wrong code rejected + 5-strike rate limit, duplicate/reordered/late/malformed ignored, 1.5 s heartbeat timeout releases held button, pause & disconnect release held buttons.
- **Desktop (`desktop/`):** `tsc --noEmit` clean, `vite build` in `201 ms`, standalone `target/debug/touch-deck-desktop.exe` (`16.97 MB`), smoke launch stayed alive 3 s with title `Touch Deck`.
- **Android Rust library (`libtouch_deck_mobile_ffi.so`):** compiled in `--release` mode for `arm64-v8a` — only **`2.0 MB`** (containing `quinn`, `rustls`, `ring`, `tokio`, and `flutter_rust_bridge`).
- **Mobile (`mobile/`):** `dart format` clean, `flutter analyze` zero issues, `flutter test` passed (`1 passed, 0 failed`), ARM64 debug APK built cleanly and confirmed to contain `lib/arm64-v8a/libtouch_deck_mobile_ffi.so`.

## Security boundaries for Milestone 1

- Ephemeral TLS 1.3 certificate is generated **in memory only** per start (never saved to disk or committed).
- Secret code is random (OS CSPRNG), compared in constant time, and rate-limited (5 wrong tries → 30-second lockout).
- Single active phone only; zero input accepted before authentication succeeds.
- Zero logging and no per-packet heap allocation in the decoder/tracker/stats path (note: `quinn`'s `send_datagram` takes a `Bytes` handle for the 29-byte frame).
- Full QR SHA-256 fingerprint pinning, client certificates, and the "Allow `<phone name>`?" popup arrive in **Milestone 2**.

## Known limits until you test on real hardware

- **Only you can measure real Wi-Fi delay** — the loopback tests prove correctness, not your room's 5 GHz Wi-Fi latency or Flutter's real-device touch batching.
- **PC Wi-Fi is still marked Public** — switch it to **Private** (or allow UDP through Windows Firewall) before connecting from your phone.
- **Unstripped Flutter debug engine** still makes `app-debug.apk` large (though our Rust library itself is only `2.0 MB`).
- **No arbitrary command execution** exists anywhere in the protocol.
