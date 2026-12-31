# Milestone 12a Test Checklist (Pressure Experiment Gate)

## 1. Android Phone Pressure Probe (works offline!)
- [ ] Update your phone with `mobile/build/app/outputs/flutter-apk/app-release.apk`.
- [ ] Open **Controllers → Everyday → Drawing Tablet** (`Pressure Probe (12a)`).
- [ ] Draw 3–4 slow **light-to-heavy** strokes with your finger (try pressing gently with fingertip, then flatter/firmer with thumb pad).
- [ ] Toggle **Width: pressure** vs **Width: size** and notice whether the line thickness changes.
- [ ] Tap **Copy report** and paste the exact readout back into chat!

## 2. Windows 11 `PT_PEN` Tapered Stroke Probe
- [ ] Run the Windows installer (`target/release/bundle/nsis/Touch Deck_1.2.1_x64-setup.exe`) — tray tooltip reads `Touch Deck v1.2.1`.
- [ ] Open **Windows Paint** on a blank canvas and pick a **Calligraphy** or **Watercolor** brush (plain Pencil stays fixed width). *(Or open Krita / Blender Sculpt if installed.)*
- [ ] In Touch Deck PC → **Settings → Drawing Tablet Pressure Probe (M12a)**, click **Test Pen Pressure (3s countdown)**.
- [ ] Immediately click onto the blank Paint canvas and wait 3 seconds.
- [ ] Tell me:
  1. Did a gentle **~260 px wavy horizontal stroke** appear?
  2. Was it **thinner at the ends and thicker in the middle** (or uniform width)?
  3. Copy the exact numbers shown (`API`, `Result`, `Frames sent`, `Avg inject time`).
