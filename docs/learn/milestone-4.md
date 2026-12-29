# Milestone 4 — Trackpad, Keyboard, Media & Live 6-Theme UI (Plain-English Guide)

## What we built (v0.1)
Milestone 4 upgrades Touch Deck from a pairing & pointer test into a **daily-use remote controller** — and brings the **6 curated themes** from Milestone 3 live into **both** the Windows PC app and the Android phone app!

- **Full trackpad gestures (Android):**
  - One-finger move with optional pointer acceleration and adjustable speed (`0.6×–3.0×`).
  - Tap to left-click; **double-tap and hold** to drag windows or select text.
  - **Two-finger tap** to right-click.
  - **Two-finger scroll** (vertical + horizontal) plus a dedicated **scroll rail** on the edge.
  - **Pinch to zoom** (`Ctrl + wheel` sent safely in one atomic step so `Ctrl` never gets stuck).
  - **Natural scrolling** and **Left-handed layout** (flips the scroll rail to the left and swaps `Left click` / `Right click`).
- **Keyboard, shortcuts & Unicode:**
  - Live **Unicode typing** box using your Android keyboard (supports English, accented text, and emoji — **never logged**).
  - One-tap shortcuts (`Copy`, `Paste`, `Cut`, `Undo`, `Redo`, `Select All`, `Save`, `Find`) plus `Esc`, `Tab`, `Enter`, `Backspace`, `Delete`, `Home`, `End`, and arrow keys.
  - Sticky modifier row (`Ctrl`, `Shift`, `Alt`, `Win`) that lights up while held.
- **Media & volume:** Quick `Vol −`, `Mute`, `Vol +` buttons right below the trackpad, plus a **Media** sheet with `Prev`, `Play / Pause`, and `Next`.
- **Live 6-theme UI on both PC and phone:**
  - **Field Studio** *(default)*, **Monolith**, **Atelier Stone**, **Amber Console**, **Copper Workshop**, and **Ultraviolet Lab**, each in **Dark** and **Light** mode.
  - Offline self-hosted fonts are bundled inside both apps (`367 KB` on PC, `1.76 MB` on Android).
  - Button positions stay identical across every theme so muscle memory never breaks.
  - Saved locally on each device (PC uses `localStorage`, Android uses `SharedPreferences` — zero new packages!).

## How it works under the hood

```mermaid
flowchart LR
    P["Android Flutter UI<br/>(6 themes, Trackpad,<br/>Keys, Media)"] --> F["Shared Rust Bridge<br/>(crates/mobile-ffi + net)"]
    F -- "Fast Datagrams:<br/>PointerMove (29B), ScrollMove" --> S["Windows Rust Server<br/>(QUIC mTLS + Watchdog)"]
    F -- "Reliable Stream:<br/>Clicks, Keys, Text, Media, Zoom" --> S
    S -- "Pause / 1.5s timeout / Drop<br/>→ release_all()" --> W["Windows SendInput<br/>(Tracks held buttons & keys)"]
```

- **No speed loss:** `PointerMove` stayed at **29 bytes** with zero extra heap allocation on the hot path.
- **No stuck keys:** The PC now remembers every held mouse button **and** every held keyboard key (`Ctrl`, `Shift`, `Alt`, `Win`). If you press **`Ctrl + Alt + Shift + P`**, disconnect, or walk out of Wi-Fi range for `1.5 s`, every held key and button is released automatically.
- **Zero privacy leaks:** Typed text and key presses are never written to logs, files, or anywhere on the internet.
- **Stays paired:** Protocol version stayed `1`, so phones paired in Milestone 2 keep working without scanning a new QR code.
