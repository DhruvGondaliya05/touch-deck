# Milestone 4 — Real-Device Test Checklist (v0.1)

## 1. Update & launch both apps
- [ ] Run the new Windows PC app (`target\debug\touch-deck-desktop.exe`). *(If Windows Firewall asks or blocks after rebuilding, verify your existing `"Touch Deck (M1 Test)"` rule points to `D:\Dhruv\Projects\touch-deck\target\debug\touch-deck-desktop.exe`.)*
- [ ] Copy and install the new Android APK (`mobile\build\app\outputs\flutter-apk\app-debug.apk`).
- [ ] Confirm your phone **reconnects without scanning a new QR code** (if paired in Milestone 2).

## 2. Live 6-theme UI (PC & phone)
- [ ] On the PC app, switch between **Dark** and **Light** mode and click all 6 themes (**Field Studio**, **Monolith**, **Atelier Stone**, **Amber Console**, **Copper Workshop**, **Ultraviolet Lab**).
- [ ] Close and reopen the PC app — confirm your chosen theme is remembered.
- [ ] On the phone, tap **Themes** (or the sliders icon on the Trackpad), switch themes and **Dark / Light** mode, and verify every screen updates immediately with crisp text and unique trackpad motifs.

## 3. Trackpad daily comfort
- [ ] Slide 1 finger — verify smooth cursor motion; adjust speed & toggle **Pointer acceleration**.
- [ ] Tap — left-clicks cleanly.
- [ ] **Double-tap and hold** on a window title bar or text — drags smoothly and releases when you lift your finger.
- [ ] **Two-finger tap** — opens right-click context menu.
- [ ] **Two-finger scroll** up/down and left/right — scrolls smoothly in a browser or document.
- [ ] Drag the **edge scroll rail** — scrolls smoothly. Toggle **Natural scrolling** to confirm direction flips.
- [ ] **Pinch** in/out in a browser or image viewer — zooms smoothly (`Ctrl` does **not** stay stuck afterward).
- [ ] Toggle **Left-handed layout** — confirms scroll rail moves to the left and `Left click` / `Right click` swap.

## 4. Keyboard, shortcuts & Unicode
- [ ] Open **Keys**, type normal English text, accented text (like `café`), and an emoji — confirms they appear live in Notepad.
- [ ] Tap `Backspace`, `Enter`, `Tab`, `Esc`, and Arrow keys.
- [ ] Test **Copy** (`Ctrl+C`), **Paste** (`Ctrl+V`), **Undo** (`Ctrl+Z`), and **Select All** (`Ctrl+A`).
- [ ] Toggle **Ctrl** ON (lights up in theme color), then press **`Ctrl + Alt + Shift + P`** on the PC (or tap Disconnect on phone) — confirm `Ctrl` is **released** and your PC does not act stuck.

## 5. Media & volume
- [ ] Test `Vol −`, `Mute`, `Vol +` from the bar under the trackpad.
- [ ] Open **Media** and test `Play / Pause`, `Next`, and `Prev` with music or YouTube.

## 6. Delay sanity check
- [ ] Tap the small green latency pill (e.g., `8.1 ms`) at the top of the Trackpad to confirm RTT stays close to the Milestone 1 baseline (`~8 ms` median, `~13 ms` p95 on 5 GHz Wi-Fi).
