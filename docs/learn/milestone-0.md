# Milestone 0 — Plain-English Guide

## What we built

Milestone 0 sets up the **workshop, toolbox, and empty starter apps** before any real remote-control or networking code is written.

Right now:
- The **PC app** opens a blank dark window titled **"Touch Deck"** saying **"Milestone 0 ready"**.
- The **phone app** opens a matching dark screen saying **"Touch Deck"** / **"Milestone 0 ready"**.
- Three small **Rust engine folders** (`protocol`, `net`, `input`) are wired up as one workspace with starter unit tests (using a fake input backend so tests never touch your real mouse).
- **GitHub Actions CI** is configured to automatically check formatting, lint, tests, and builds whenever code is pushed to `main`.

## How the pieces fit together

```mermaid
flowchart TD
    Phone["Android Phone App (mobile/ — Flutter)"]
    PC["Windows PC App (desktop/ — Tauri 2 + React)"]
    Proto["crates/protocol (Shared message format)"]
    Net["crates/net (Shared Wi-Fi networking)"]
    Input["crates/input (Fake test backend now; Windows input later)"]
    Blender["blender-addon/ (Placeholder for Milestone 6)"]

    Phone -.->|"Planned in Milestone 1 (QUIC over Wi-Fi)"| Net
    PC --> Proto
    PC --> Net
    PC --> Input
    Net --> Proto
    PC -.->|"Planned in Milestone 6 (localhost only)"| Blender
```

## Tools installed on your PC

| Tool | Purpose | Version / Status |
|---|---|---|
| Rust (`rustup`, `rustc`, `cargo`) | Core engine and Windows app backend | `1.101.0` (`rustfmt`, `clippy`, Windows + Android ARM64 targets) |
| LLVM / Clang | Needed to generate the Flutter↔Rust bridge later | `23.1.7` |
| `cargo-ndk` | Compiles Rust code into Android libraries | `4.1.2` |
| `flutter_rust_bridge_codegen` | Connects Flutter UI to shared Rust code | `2.13.0` |
| Android SDK & NDK | Builds Android apps and talks to your phone via `adb` | Reused Unity's SDK (`android-36`, build-tools `36.0.0`, NDK `28.2.13676358` auto-installed by Gradle) |
| Gradle | Android build engine | `9.3.1` (downloaded, SHA-256 verified, cached locally) |
| Flutter & Dart | Android phone app framework | Flutter `3.47.1` / Dart `3.13.1` (all `flutter doctor` checks green) |
| Node.js, npm, VS 2022 MSVC, WebView2 | Windows desktop UI and compiler | Already installed |
| Blender | For Milestone 6 add-on | `5.2.0 LTS` (already installed) |

## What stays off GitHub

Your `.gitignore` keeps these strictly on your PC:
- `AGENTS.md` and `SPEC.md` (your local rules and spec)
- All secrets, certificates, signing keys, and `.env` files
- Local build outputs (`target/`, `node_modules/`, `mobile/build/`)
- Local third-party design skills (`.agent/`, `.agents/`, `.impeccable/`, `skills-lock.json` — ~118 MB of downloaded third-party assets)

## Measured results from Milestone 0

- **Rust workspace:** `cargo fmt` clean, `cargo clippy -- -D warnings` clean, `cargo test` passed (`3 passed, 0 failed`).
- **Desktop frontend:** `npm install` (27 packages, 0 vulnerabilities), `tsc --noEmit` clean, `vite build` in `243 ms`.
- **Desktop Windows app:** `target/debug/touch-deck-desktop.exe` built cleanly (`12.05 MB`); smoke launch stayed alive for 3 seconds with window title `Touch Deck`.
- **Mobile Flutter app:** `dart format` clean, `flutter analyze` no issues, `flutter test` passed (`1 passed, 0 failed`), debug APK built at `mobile/build/app/outputs/flutter-apk/app-debug.apk` (`147.8 MB` — normal unoptimized debug size containing debug symbols and multiple CPU architectures).

## Known limits / things to watch

- **No Android phone was plugged in** during setup, so installing and opening the app on your real phone still needs your quick check (steps in `docs/test-checklists/milestone-0.md`).
- **PC Wi-Fi is set to "Public":** fine for Milestone 0, but before Milestone 1 Wi-Fi tests you should switch it to **Private** (or approve a firewall rule) so Windows Firewall does not block your phone.
- **Reusing Unity's Android SDK:** saves disk space now, but uninstalling Unity `6000.3.7f1` later would remove that SDK folder.
- **Java `PATH` quirk:** `java` in a bare terminal resolves to Oracle Java 8, while Flutter/Gradle automatically use Android Studio's OpenJDK 21 (`D:\Android Studio\jbr`).
- **Desktop linter:** TypeScript strict checking (`tsc --noEmit`) is active now; ESLint/formatting will be added when the PC UI grows in Milestone 3+.
- **Gradle IPv4 tip:** Gradle's first wrapper download timed out until downloaded directly (cached now), and subsequent builds ran cleanly with `GRADLE_OPTS=-Djava.net.preferIPv4Stack=true`.
