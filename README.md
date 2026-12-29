# Touch Deck

Turn an Android phone into a low-delay wireless controller for a Windows PC over local Wi-Fi — trackpad, keyboard, media controls, custom decks, Blender controls, and gamepad with tilt steering.

No internet relay, no accounts, no cloud servers, no screen streaming, no analytics.

## Repository layout

| Folder | Purpose |
|---|---|
| `crates/protocol` | Shared message types, encoding, and protocol versioning |
| `crates/net` | Shared QUIC networking, pairing, and trust store |
| `crates/input` | Input backend trait, fake backend for tests, and future Windows backend |
| `desktop/` | Windows PC app (Tauri 2 + React + TypeScript + Rust) |
| `mobile/` | Android phone app (Flutter, Android 10+ / API 29+) |
| `blender-addon/` | Blender 5.2 LTS Python add-on (planned for Milestone 6, GPL-3.0-or-later) |
| `design/` | Design tokens and mockups (planned for Milestone 3) |
| `docs/` | Plain-English milestone guides, decisions, and test checklists |

## Current status

**Milestone 0 — Foundation:** Tools, design skills, repository layout, CI, and empty PC + Android apps.

See [docs/learn/milestone-0.md](docs/learn/milestone-0.md) for a plain-English overview and [docs/test-checklists/milestone-0.md](docs/test-checklists/milestone-0.md) for how to test Milestone 0 on your PC and phone.

## Quick checks

```powershell
# Rust workspace
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# Desktop (Tauri 2 frontend)
cd desktop
npm ci
npm run typecheck
npm run build

# Mobile (Flutter Android)
cd mobile
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
flutter build apk --debug
```

*License for the main Touch Deck project will be chosen before public release. The future `blender-addon/` will be licensed `GPL-3.0-or-later`.*
