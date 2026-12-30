# Milestone 8 — Packaging, Signed APK, Connection Doctor & v1.0 Guide

Touch Deck **v1.0.0** is now packaged so a new user can install, pair, and troubleshoot without developer tools or editing source code.

## What was built

1. **Custom Touch Deck icons (PC & Android):** Replaced the default Tauri and Flutter icons with Touch Deck's matte slate Field Studio rotary encoder mark (`#14181f` ground, crisp ring, Cobalt center dot) across Windows `.ico`/PNGs and Android adaptive launcher icons.
2. **Windows NSIS Installer (`Touch Deck_1.0.0_x64-setup.exe`):**
   - Per-machine setup with Start Menu and Desktop shortcuts.
   - Bundles `touch_deck_blender-0.3.0.zip` right inside the installed app so **Open add-on folder** works without a source repo.
   - Adds one scoped inbound Windows Firewall rule (`Touch Deck (UDP 47830)`, `LocalSubnet` only) during install and deletes it cleanly on uninstall.
3. **System Tray:** Closing the PC window hides it to the system tray instead of killing your connection. Right-click the tray icon for **Show Touch Deck**, **Pause / Resume input**, or **Quit Touch Deck** (which releases all held keys).
4. **Connection Doctor (PC & Phone):** Read-only diagnostics on both devices catch Wi-Fi off / mobile data, different subnets, stopped PC server, multiple adapters (VPN/WSL/USB tethering), Windows Public Wi-Fi / Firewall rule status, mDNS discovery issues, version mismatch, revoked devices, certificate changes, expired QR codes, and rate-limit pauses — with plain-English fixes and a safe copyable report (no keys, tokens, or typed text).
5. **Signed Android ARM64 Release APK (`app-release.apk`):**
   - Signed using a private RSA-2048 release keystore stored **outside git** (`%USERPROFILE%\.touch-deck-signing\upload-keystore.jks`) referenced by gitignored `mobile/android/key.properties`.
   - R8 code and resource shrinking enabled with keep rules for `flutter_rust_bridge` and `mobile_scanner`.
6. **MIT License & Stranger-Ready `README.md`:** Added root `LICENSE` (`MIT License — Copyright (c) 2026 Dhruv Gondaliya.`), kept `blender-addon/` as `GPL-3.0-or-later`, updated `README.md`, and upgraded GitHub CI.

## How v1.0 works together

```mermaid
flowchart LR
    Icon["Touch Deck Icon"] --> PC["Touch Deck_1.0.0_x64-setup.exe<br/>(Tray + Firewall Hook + Blender zip)"]
    Icon --> APK["app-release.apk (ARM64)<br/>(Signed + R8 Shrunk)"]
    PC -->|"LocalSubnet UDP 47830"| FW["Windows Firewall"]
    PC -->|"Multi-IP QR + 1-time token"| Pair["mTLS Session"]
    APK -->|"Pins PC cert + 6-digit code"| Pair
    APK -.->|"On error"| PDoc["Phone Connection Doctor"]
    PC -.->|"Read-only check"| PCDoc["PC Connection Doctor"]
```

## Known limits kept honest

- The Windows installer is **unsigned** (no commercial code-signing certificate yet), so SmartScreen warns *"Windows protected your PC"* → click **More info → Run anyway**.
- **ViGEmBus v1.22.0** is not bundled or auto-installed; users only install it if they want Xbox 360 gamepad mode.
- Cannot control elevated admin windows, UAC prompts, or the Windows lock screen.
- Guest/college Wi-Fi may block device-to-device packets (phone hotspot is the fallback).
- Competitive anti-cheat games may reject virtual controllers.
- **Important:** Back up `C:\Users\HP\.touch-deck-signing\upload-keystore.jks` and `mobile\android\key.properties` offline — Android requires the same signing key for future APK updates.
