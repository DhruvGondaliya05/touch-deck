# Milestone 2 — Plain-English Guide

## What we built

Milestone 2 replaces Milestone 1's temporary secret-code test with **real QR pairing and mutual-TLS (mTLS) security**:
- **Add device QR code (PC):** Click **Add device** to show a QR code containing the PC name, Wi-Fi IP & port (`47830` by default), protocol version, PC certificate fingerprint, and a **128-bit single-use token** that expires after **2 minutes**.
- **Strict TLS 1.3 mTLS:**
  - The phone **pins strictly** to the PC's exact 32-byte certificate fingerprint from the QR (or saved pairing).
  - The PC **requires a phone certificate** on every connection. Unknown phones are dropped immediately inside the handshake unless a 2-minute QR pairing session is open.
- **No spam popups + anti-spoofing code:** The PC verifies and **burns** the one-time token *before* showing **"Allow `<phone name>`?"**. Both screens display a matching **6-digit verification code** derived from both certificates. Nothing is saved until you click **Allow**.
- **Encrypted key storage on both devices:**
  - **Windows PC:** Private key encrypted with **Windows DPAPI** (locked to your Windows account) at `%APPDATA%\TouchDeck\identity.dpapi`; approved phones stored in `devices.json`.
  - **Android phone:** Private key and saved PC fingerprint encrypted with **AndroidKeyStore AES-256-GCM** (`android:allowBackup="false"` so cloud backups cannot restore unusable ciphertext).
- **Reconnect with no QR:** On startup, the PC advertises `_touchdeck._udp.local.` via **mDNS** (only its public fingerprint and port — never tokens). The phone discovers it with Android's built-in `NsdManager`, falling back to last-known `ip:port` or manual entry.
- **Device management:** Rename or remove any paired phone from the PC's list. Removing a connected phone **disconnects it immediately** and releases every held button.

## Pairing & reconnect flow

```mermaid
sequenceDiagram
    participant Phone as Android Phone
    participant PC as Windows PC

    Note over PC: Owner clicks "Add device"
    PC->>PC: Create 128-bit single-use token (120 s) + QR SVG
    Phone->>PC: Scan QR -> TLS 1.3 mTLS (pins PC fingerprint)
    Phone->>PC: PairRequest(token, phone name)
    PC->>PC: Verify & burn token BEFORE popup
    PC-->>Phone: PendingApproval + 6-digit code
    Note over PC: Owner checks code & clicks Allow
    PC->>PC: Save phone fingerprint (devices.json)
    PC-->>Phone: Approved -> touch pad ready

    Note over Phone,PC: Next time (no QR, no code)
    Phone->>PC: mDNS _touchdeck._udp (or saved ip:port)
    Phone->>PC: TLS 1.3 mTLS (pinned PC cert + saved phone cert)
    PC-->>Phone: Accepted -> touch pad ready
```

## Automated checks (real measured results)

- **Rust (`fmt`, `clippy -- -D warnings`, `test`):** **19 passed, 0 failed**
  - `crates/protocol` (6 unit tests): wire codec, pairing frames, QR validation, tracker loss/reorder/late-after-end, rolling stats & clock offset.
  - `crates/input` (1 unit test): `FakeInputBackend` tracks moves and releases held buttons.
  - `crates/net` unit (6 tests): DPAPI round-trip, identity blob round-trip, 6-digit SAS code, single-use/expired token, trust store add/rename/remove, 5-strike rate limiter.
  - `crates/net::security` (6 real-QUIC mTLS loopback tests): QR pair + matching 6-digit code + Allow + cursor moves, reconnect without QR + immediate revoke releasing held button, Deny + wrong/expired/reused tokens show **no** popup, wrong server pin + unapproved client rejected in TLS handshake, 5-strike rate limiter, datagram safety + heartbeat timeout + pause.
- **PC app:** TypeScript check clean, Vite build in `116 ms`, `target/debug/touch-deck-desktop.exe` (`19.1 MB`), smoke launch stayed alive 3 s with title `Touch Deck`.
- **Android Rust library:** `libtouch_deck_mobile_ffi.so` (`arm64-v8a`, `--release`) = **`2.19 MB`** (only `+0.19 MB` over Milestone 1!).
- **Android Flutter app:** `dart format` clean, `flutter analyze` zero issues, `flutter test` passed (`1 passed, 0 failed`), `mobile_scanner 7.5.1` compiled cleanly with AGP `9.1.0` & Kotlin `2.4.0`.

## Note on the Milestone 1 firewall rule

Your PC's `Touch Deck (M1 Test)` firewall rule points at `D:\Dhruv\Projects\touch-deck\target\debug\touch-deck-desktop.exe`, which is the **exact same path** — so it continues to work right away. (Regular users will get this rule added automatically by the Milestone 8 installer.)
