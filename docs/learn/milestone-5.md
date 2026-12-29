# Milestone 5 — What We Built (Custom Decks & Editor, v0.2)

## In plain English

In Milestone 5, Touch Deck gained **custom button, dial, slider, and toggle decks** that you design on your Windows PC and use in wide landscape mode on your Android phone — plus **automatic deck switching** when you change apps on your PC.

```
PC Deck Editor (drag & drop, Record a button, Import/Export JSON)
        │  saves safely to decks.json (atomic write)
        ▼
Windows Touch Deck Server  ◄──  Active App Watcher (350 ms, exe name only)
   │  Stream C (PC → Phone): sanitized deck list + active deck updates
   │  Stream B (Phone → PC): small button/dial ID triggers ONLY
   ▼
Android Landscape Deck Screen (6-theme dials, sliders, Lock deck, "Show me" bar)
```

## Key pieces

1. **Safety first (no arbitrary commands):** Your phone never sends Windows file paths, website URLs, or key macros. All actions live on your PC inside `decks.json`, and your phone only sends a short ID (`deck_id`, `control_id`, step count). Launching apps only allows full `.exe` paths with no command-line arguments, and URLs only allow `http://` or `https://`.
2. **Import approval gate:** If you import a deck JSON containing **Open App**, **Open URL**, or a **multi-step key sequence**, it arrives **disabled (`approved: false`)**. The PC refuses to run it until you review every item in plain English and click **Approve & enable**.
3. **Safe "Record a button":** Clicking inside the editor's capture box records shortcuts and sequences strictly inside that focused box — never a system-wide key logger, and recorded keys are never logged.
4. **Live deck sync & zero latency impact:** Deck data travels on a new server-initiated QUIC stream (**Stream C**), leaving the 29-byte pointer/scroll hot path and existing `PROTOCOL_VERSION = 1` pairing untouched.
5. **Auto-switching with a Lock button:** Windows polls the active app's executable filename (like `blender.exe` or `code.exe`) every `350 ms` — never reading window titles. Your phone automatically switches decks when unlocked; tap **Lock deck** on the phone to stay on one deck.
6. **4 starter decks:** `Desktop`, `Media`, `Editing` (`code.exe`), and `Blender · Edit` (`blender.exe` keyboard shortcuts preview before Milestone 6 adds Blender's direct Python API).
7. **All 6 curated themes:** Every dial style (`encoder-ring`, `aperture-ticks`, `detent-bead`, `vu-arc`, `knurled-caliper`, `dual-orbit`) renders cleanly in both the PC editor and the Android landscape controller.

## Safety & limits reminder

- Normal-permission mode cannot control administrator windows, UAC prompts, or the Windows lock screen.
- Pressing `Ctrl+Alt+Shift+P` (Pause) or disconnecting cancels any running multi-step key sequence immediately and releases all held keys.
- Tests use `FakeInputBackend` and a fake launch recorder so automated checks never move your real mouse or open real apps.
