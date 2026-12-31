<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/logo/lockup-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="design/logo/lockup-light.svg" />
    <img alt="Touch Deck" src="design/logo/lockup-dark.svg" width="460" />
  </picture>
</p>

<p align="center">
  <strong>Turn an Android phone into a fast, encrypted local Wi-Fi controller for Windows PC.</strong><br />
  <a href="https://github.com/DhruvGondaliya05/touch-deck/releases/latest"><strong>Download Latest Release (v2.0.0)</strong></a>
  &nbsp;·&nbsp;
  <a href="#5-minute-setup-install--pair">Quick Start</a>
  &nbsp;·&nbsp;
  <a href="#troubleshooting--connection-doctor">Connection Doctor</a>
</p>

# Touch Deck

Turn an Android phone (Android 10+) into a low-latency, local Wi-Fi controller for a Windows 10/11 PC:

- **Mobile 4-Tab App Shell & Focus Mode** — clean *Home*, *Controllers*, *Share*, and *Settings* tabs that step out of the way when using any full-screen controller.
- **Trackpad, Keyboard & Media** — smooth cursor control, double-tap-hold drag, two-finger scroll & right-click, pinch zoom, modifier keys, Unicode typing, and media/volume buttons.
- **Presentation Remote** — large blind-usable slide controls, start/exit slideshow, black/white screen, session timer with gentle haptic cues, and a spotlight pointer pad.
- **Custom Decks, Presets & Community Gallery** — drag-and-drop buttons, dials, sliders, and toggles with safe shortcut recording, auto-switching per active PC app, built-in **OBS Studio**, **DaVinci Resolve**, and **Premiere Pro** presets, static `community-decks/` gallery, JSON import/export, and approval gates for launch actions.
- **Encrypted File & Clipboard Sharing** — LocalSend-style direct transfer for any file type/size over a low-priority encrypted QUIC stream (`64 KiB` chunks, SHA-256 verification, Accept/Decline confirmation, Android Share menu, saves to `Downloads/Touch Deck`) plus 1-tap text/link clipboard sharing without interrupting trackpad latency.
- **Drawing Tablet (Windows Ink `PT_PEN`, zero driver)** — landscape canvas with `16:9` aspect-ratio guide, Express Keys (Undo/Redo/Brush `[`/`]`/Eraser/modifiers, Left or Right rail), **4 pressure modes** (*Speed* calligraphy taper for bare fingers, *Slider + Heavy*, *Auto / Pen* for active styluses with palm rejection & eraser end, and *Size*), plus Primary Monitor / Full Desktop mapping.
- **Blender 5.2 LTS Control** — direct viewport Orbit, Pan, Zoom, Move/Rotate/Scale with axis locks & single undo step per gesture, sculpt brush dials, timeline wheel, and saved views over localhost (`127.0.0.1`).
- **Virtual Xbox 360 Gamepad & Tilt Steering** — asymmetric Xbox 360 landscape layout, multitouch sticks/triggers/D-pad, editable positions, game vibration (rumble), rotation-sensor tilt steering, and a built-in PC Gamepad Tester.
- **6 Curated Themes × Dark & Light** — *Field Studio* (default), *Monolith*, *Atelier Stone*, *Amber Console*, *Copper Workshop*, and *Ultraviolet Lab*.

No internet relay, no cloud servers, no accounts, no screen streaming, no analytics.

---

## 5-Minute Setup (Install & Pair)

> **Downloads:** Grab the Windows installer (`Touch Deck_2.0.0_x64-setup.exe`), Android ARM64 APK (`app-release.apk`), and optional Blender 5.2 extension (`touch_deck_blender-0.3.0.zip`) from the **[Touch Deck Releases page](https://github.com/DhruvGondaliya05/touch-deck/releases/latest)**.

### 1. Install on Windows 10/11
1. Run `Touch Deck_2.0.0_x64-setup.exe`.
   - Because v2.0.0 does not use a paid commercial code-signing certificate yet, Windows SmartScreen may show **“Windows protected your PC”**. Click **More info → Run anyway**.
2. Approve the Windows administrator prompt during setup. The installer creates one scoped inbound Windows Firewall rule (`Touch Deck (UDP 47830)`) limited to your **local subnet only** (`LocalSubnet`), and removes it cleanly if you uninstall.
3. Touch Deck opens ready on your Wi-Fi network. Closing the window minimizes it to the **system tray**; right-click the tray icon and choose **Quit Touch Deck** to stop the server and release all held keys.

### 2. Install on Android (10+)
1. Copy `app-release.apk` (ARM64) onto your phone and install it (allow installs from your browser/file manager if prompted).
2. Connect your phone and PC to the **same home Wi-Fi network** (5 GHz recommended).

### 3. Pair Once (Encrypted mTLS)
1. On your Windows PC, click **Show pairing QR code** (valid for 2 minutes, single use).
2. On your Android phone, tap **Scan QR Code** and point the camera at your PC screen.
3. Verify the **6-digit code** matches on **both** screens, then click **Allow device** on the PC.
4. Future reconnects work automatically over local Wi-Fi without scanning another QR code.

---

## Optional Add-Ons

### Blender 5.2 LTS Bridge (`GPL-3.0-or-later`)
1. On the PC app, open **Settings → Blender 5.2 Bridge → Open add-on folder** to reveal the bundled `touch_deck_blender-0.3.0.zip`.
2. In Blender 5.2 LTS: **Edit → Preferences → Extensions → top-right ▾ → Install from Disk…** and select `touch_deck_blender-0.3.0.zip`.
3. Enable **Touch Deck Bridge** — it connects strictly on `127.0.0.1` using a random 256-bit local token.

### Xbox 360 Virtual Gamepad Driver (Windows)
- Only needed if you use the **Gamepad** tab.
- Download and install Microsoft-signed **ViGEmBus v1.22.0**: https://github.com/nefarius/ViGEmBus/releases/tag/v1.22.0
- Note: ViGEmBus is archived upstream (no future driver updates), but remains Microsoft-signed and works on Windows 10/11. Touch Deck never bundles or silently installs system drivers.
- After installing, open **Touch Deck PC → Gamepad Tester** (or **Settings → Check driver**).

---

## Troubleshooting & Connection Doctor

If your phone cannot connect, tap **Run Connection Doctor** right inside the error banner on your phone, or open **Settings → Connection Doctor** on your PC. Both checks are read-only and never share passwords, tokens, keys, or typed text.

Common causes and fixes:
- **Phone on mobile data or different Wi-Fi:** Join both devices to the same home router (avoid Guest Wi-Fi).
- **Windows “Public” Wi-Fi / Firewall blocking UDP 47830:** Re-run the Touch Deck v2.0.0 installer or allow inbound UDP port `47830` on `LocalSubnet` in Windows Defender Firewall.
- **Guest, hotel, or college Wi-Fi:** Many public routers block devices from talking directly (AP/client isolation). Turn on a **phone hotspot** and connect your PC to it as a fallback.
- **Multiple network adapters (WSL / VPN / USB tethering):** Open PC **Settings → Local Wi-Fi server** and make sure the Wi-Fi adapter IPv4 address is selected.

---

## Known Limits & Privacy

- **Cannot control admin/UAC/lock screen:** Running as a normal-permission app means Touch Deck cannot interact with elevated administrator windows, UAC prompts, or the Windows lock screen.
- **Anti-cheat games:** Competitive multiplayer games with anti-cheat systems may reject virtual controllers. Touch Deck never bypasses anti-cheat checks.
- **Stuck-key safety:** Heartbeats run every `500 ms`. After `1.5 s` of silence, Pause (`Ctrl + Alt + Shift + P`), Disconnect, or Revoke, all held keys, mouse buttons, virtual pen contact, and gamepad controls are released immediately.
- **Privacy:** Typed text, clipboard contents, drawing coordinates, and pressed keys are never logged or sent anywhere. Private keys are protected by Windows DPAPI (PC) and AndroidKeyStore AES-256-GCM (phone).

---

## Repository Layout

| Folder | Purpose |
|---|---|
| `crates/protocol` | Shared message types, binary codec, running-total tracker, and protocol versioning |
| `crates/net` | Shared QUIC mTLS networking, pairing, trust store, deck store, Blender bridge, and PC Connection Doctor |
| `crates/input` | Input backend trait, Windows `SendInput` & `PT_PEN` pen backends, ViGEmBus gamepad adapter, and fake test backends |
| `crates/mobile-ffi` | `flutter_rust_bridge` API shared with Android |
| `community-decks/` | Curated static JSON decks (OBS Studio, DaVinci Resolve, Premiere Pro, VS Code, Spotify / Media, Figma) validated in CI |
| `desktop/` | Windows PC app (Tauri 2 + React + TypeScript + NSIS installer hooks) |
| `mobile/` | Android phone app (Flutter, Android 10+ / ARM64) |
| `blender-addon/` | Blender 5.2 LTS Python extension (`GPL-3.0-or-later`) |
| `design/` | `tokens.json`, token generator, icon generator, and approved mockups |
| `docs/` | Plain-English milestone guides, architecture decisions, and real-device test checklists |

---

## Building from Source

```powershell
# 1. Design tokens
node design/generate_tokens.mjs --check

# 2. Package bundled Blender extension zip (required by Tauri bundle resources)
python blender-addon/build_zip.py

# 3. Rust workspace (Windows with virtual gamepad backend)
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --features touch-deck-input/vigem -- -D warnings
cargo test --workspace --features touch-deck-input/vigem

# 4. Desktop frontend & NSIS installer
cd desktop
npm ci
npm run typecheck
npm run build
npm run tauri build -- --bundles nsis

# 5. Android ARM64 native library & signed release APK
#    First copy mobile/android/key.properties.example -> mobile/android/key.properties
#    and point storeFile at your private upload keystore (kept outside git).
cd ..
cargo ndk -t arm64-v8a -o mobile/android/app/src/main/jniLibs build -p touch-deck-mobile-ffi --release
cd mobile
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm64
```

---

## License

MIT License — Copyright (c) 2026 Dhruv Gondaliya.

See [LICENSE](LICENSE) for full terms. The separate Blender extension inside `blender-addon/` is licensed under **GPL-3.0-or-later**.
