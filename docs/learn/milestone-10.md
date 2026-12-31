# Milestone 10 — Presentation Remote, OBS/Video Presets, Community Gallery & Gamepad Polish

Touch Deck now includes a full-screen **Presentation Remote**, ready-made **OBS Studio / DaVinci Resolve / Premiere Pro** presets, a serverless **`community-decks/`** gallery, and the requested **Gamepad Back button + Landscape prompt**.

## What changed

1. **Gamepad Back button & Landscape pop-up** (`mobile/lib/ui/gamepad_screen.dart`):
   - Clear **`< Back`** button in **both Portrait (with label)** and **Landscape (top-left circle)** — releases held buttons and returns straight to the Hub.
   - Opening Gamepad while holding the phone upright shows a friendly **“Best in landscape mode”** pop-up with a one-tap **Rotate to landscape** button (and **Stay in portrait** option). It auto-closes if you rotate manually.
2. **Presentation Remote** (`mobile/lib/ui/presentation_screen.dart`):
   - Giant blind-usable **Next slide (`→`)** and **Previous (`←`)** pads with haptic taps.
   - **Start (`F5`)**, **Exit (`Esc`)**, **Black Screen (`B`)**, and **White Screen (`W`)** controls.
   - Built-in **Session Timer** (`Free` stopwatch or `5m / 10m / 15m / 30m` countdown) with gentle vibration alerts at `1:00` remaining and `0:00`.
   - Toggleable **Spotlight / Pointer pad** sharing a monotonic gesture epoch (`mobile/lib/pointer_epochs.dart`) with Trackpad so switching modes never drops pointer moves.
   - Accessible from both **Home** and **Controllers → Everyday → Presentation Remote**.
3. **Serverless `community-decks/` Gallery** (`community-decks/` + `crates/net/src/deck_store.rs`):
   - 6 verified, zero-risk starter decks in `community-decks/index.json`: **OBS Studio** (`obs64.exe`), **DaVinci Resolve** (`Resolve.exe`), **Premiere Pro** (`Adobe Premiere Pro.exe`), **VS Code** (`code.exe`), **Spotify / Media** (`spotify.exe`), and **Figma** (`figma.exe`).
   - Rust embeds those exact files as the single source of truth — **100% offline with zero extra dependencies or tracking**, and CI validates every single JSON file with `validate_deck_definition()`.
4. **PC Deck Editor → Templates & Community** (`desktop/src/DeckEditor.tsx`, PC app bumped to **`v1.1.0`**):
   - One-click **Add deck** modal with filters (*All*, *OBS & Video*, *Coding, Media & Design*), explicit **Browse `community-decks/` on GitHub** link, and **Import downloaded `.json`…**.
   - Every added deck still goes through `import_decks_json()` (so unique IDs, validation, and PC safety approval remain enforced).
   - Phone **Controllers → Decks** rows (*OBS & Video Presets*, *Community Gallery*) open a helpful summary sheet listing all 6 decks with a shortcut to **My Decks**.

## How it fits together

```mermaid
flowchart LR
    Repo["community-decks/<br/>index.json + 6 .json files"] -->|"Validated in CI &<br/>embedded offline"| PC["PC Deck Editor (v1.1.0)<br/>Templates & Community"]
    PC -->|"Add deck (1 click)"| Store["DeckStore (decks.json)"]
    Store -->|"QUIC Stream C sync"| PhoneDecks["Phone My Custom Decks"]
    PhoneHub["Phone Hub"] --> Pres["Presentation Remote<br/>(slides · timer · spotlight)"]
    PhoneHub --> GP["Gamepad<br/>(Back btn + Landscape prompt)"]
```

## Known limits (honest)

- **OBS Studio** uses keyboard hotkeys (`Ctrl+Shift+F9/F10/F11/R/M/D/T/Space`, `Ctrl+Alt+1..4`) so there is no password or WebSocket setup — bind those matching shortcuts once inside **OBS → Settings → Hotkeys**.
- **Community Gallery** loads its 6 curated decks **offline** and never phones home automatically. To grab future community files, click **Browse `community-decks/` on GitHub** and use **Import downloaded `.json`…**.
- **Share** (Milestone 11) and **Drawing Tablet** (Milestone 12) remain honestly badged until built.
