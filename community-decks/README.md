# Touch Deck Community Decks

A serverless, static JSON gallery of ready-to-use Touch Deck layouts — **zero accounts, zero cloud backend, zero tracking.**

## Included starter gallery
- **OBS Studio** (`obs-studio.json`) — Stream, Record, Pause, Replay Buffer, Mic/Desktop Mute, Studio Mode, Transition & Scenes 1–4.
  - *Tip:* Bind matching hotkeys inside OBS → **Settings → Hotkeys**.
- **DaVinci Resolve** (`davinci-resolve.json`) — J/K/L shuttle, Mark In/Out, Blade Cut, Ripple Delete, Undo/Redo, Play/Pause & Timeline Zoom dial.
- **Premiere Pro** (`premiere-pro.json`) — J/K/L shuttle, Mark In/Out, Razor Cut, Ripple Delete, Undo/Redo, Play/Pause & Timeline Zoom dial.
- **VS Code** (`vs-code.json`) — Command Palette, Quick Open, Find, Save, Toggle Comment, Terminal, Sidebar, Run/Debug & Zoom dial.
- **Spotify / Media** (`spotify-media.json`) — Play/Pause, Prev/Next, Mute, Shuffle, Repeat, Search & tall Volume dial.
- **Figma** (`figma.json`) — Move, Frame, Text, Hand, Comment, Auto Layout, Group, Fit View, Undo/Redo & Canvas Zoom dial.

## How to add a deck
Open **Touch Deck on Windows → Deck Editor → Templates & Community** and click **Add deck** on any entry (works offline!). You can also download any `.json` file here and click **Import JSON**.

Every file in `community-decks/` is automatically validated in CI with `validate_deck_definition()`. Any imported deck containing app launches, URLs, or multi-step key sequences always stays blocked until you review and approve it on your PC.
