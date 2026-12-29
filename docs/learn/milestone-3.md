# Milestone 3 — Design System & Mockups (Plain-English Guide)

## What we built
Milestone 3 locked in **how Touch Deck looks and feels on both your Windows PC and your Android phone** — before restyling the working Milestone 2 apps (which happens cleanly in Milestone 4).

Instead of one fixed color look, Touch Deck now has **6 curated, minimal studio-hardware themes**, each with matching **Dark** and **Light** modes (12 palettes total), with **Field Studio** as the default:

1. **Field Studio** *(Default — Titanium & Silver · Cobalt)* — stadium pills, dot-matrix trackpad, live link rail, encoder ring dial.
2. **Monolith** *(Obsidian & Alabaster · Vermilion)* — crisp squircles, corner brackets, 36-tick aperture dial.
3. **Atelier Stone** *(Mineral Charcoal & Porcelain · Jade)* — Newsreader serif titles, soft pillowed tiles, concentric ripple pad, bead dial.
4. **Amber Console** *(Warm Graphite & Cream · Amber)* — stepped synth keys, ruled pad, lit VU-arc dial.
5. **Copper Workshop** *(Bronze-Espresso & Sandstone · Copper)* — Archivo grotesk, drafting reticle pad, knurled caliper dial.
6. **Ultraviolet Lab** *(Slate-Plum & Cool Pearl · Iris)* — Sora geometric type, chamfered pad corners, dual-orbit phase dial.

## How one file drives BOTH PC and phone

```mermaid
flowchart LR
    T["design/tokens.json<br/>(6 themes × Dark & Light)"] --> G["design/generate_tokens.mjs<br/>(+ automatic contrast check)"]
    G --> CSS["desktop/src/tokens.css<br/>(Windows PC app)"]
    G --> DART["mobile/lib/design/tokens.dart<br/>(Android phone app)"]
    CSS --> M["design/mockups/<br/>6 interactive screens"]
```

- Every color, font name, corner radius, spacing step, and animation speed lives in **one single file** (`design/tokens.json`).
- Switching themes never slows the app down and **never moves a button** — so your fingers' muscle memory always stays intact.
- An automatic contrast checker guarantees every text label passes readability standards (`≥ 4.5:1`) and every control border/focus ring passes visibility standards (`≥ 3.0:1`) in all 12 palettes.

## Real-size screens created (`design/mockups/`)
- **Hub page:** `index.html` — switch themes & Dark/Light once, jump through every screen.
- **PC Home & Pairing (`1280×800`)** — connected status, 6-digit approval banner, QR pairing box, paired devices table, Connection Doctor, live Appearance picker.
- **PC Deck Editor (`1280×800`)** — drag-and-drop Blender deck grid, rotary dial, vertical fader, safe “Record a button” capture box.
- **Phone Home (`412×915`)** — Studio-PC reconnect card, quick modes, Connection Doctor Public Wi-Fi firewall tip.
- **Phone Trackpad (`412×915`)** — large recessed pad with theme-specific motif, scroll rail, Left/Right click zones, modifier row, quick media bar.
- **Phone Landscape Deck (`915×412`)** — Blender mode tabs, `≥ 48 dp` tiles, rotary dial, vertical fader, non-overlapping bottom “Show me” shortcut bar.
- **Phone Landscape Gamepad (`915×412`)** — Xbox 360 layout with sticks, D-pad, ABXY, bumpers/triggers, and tilt steering calibration strip.

## Key safety & accessibility notes
- Impeccable's static checker (`npx impeccable detect`) ran across all 7 Round 2 HTML pages and returned **0 warnings** on 6 of 7 pages (`pc-deck-editor.html` had 1 expected notice for the editable tiles inside the deck preview well). *Note: this checker inspects web HTML/CSS only, not Flutter Dart code.*
- Reduced-motion support is built into the generated CSS tokens (`0.01 ms` instant updates).
- Working Milestone 2 PC and phone apps were **not** modified visually — only `desktop/src/tokens.css` and `mobile/lib/design/tokens.dart` were generated and compile-checked.
- Fonts are stored locally inside `design/mockups/assets/fonts/` for mockups; bundling them into the real PC/phone apps happens in Milestone 4+.
