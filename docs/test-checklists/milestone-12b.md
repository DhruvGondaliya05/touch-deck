# Milestone 12b Test Checklist — Drawing Tablet (`v2.0.0`)

## Install
- [ ] Install Windows app: `target/release/bundle/nsis/Touch Deck_2.0.0_x64-setup.exe` (tray tooltip reads `Touch Deck v2.0.0`).
- [ ] Install signed Android APK: `mobile/build/app/outputs/flutter-apk/app-release.apk`.

## Drawing Tests
- [ ] Connect phone to PC and open **Controllers → Everyday → Drawing Tablet**.
- [ ] In Portrait, confirm the **"Best in landscape mode"** pop-up appears and **Rotate to landscape** works.
- [ ] Open **Windows Paint** on a blank canvas and pick **Brushes → Calligraphy** or **Watercolor** *(or Krita / Blender Sculpt)*.
- [ ] In **Speed** mode *(default)*, draw slow strokes then fast flicks → confirm lines go **thick (slow) → thin (fast)**.
- [ ] Draw a circle inside the `16:9` corner-bracket guide → confirm it looks **round** (not stretched) on your PC monitor.
- [ ] Tap the settings icon (`tune`) → try **Slider** mode + hold **Heavy** while drawing → confirm width jumps cleanly to `100%`.
- [ ] Toggle **Express Keys on right side** → confirm the rail flips cleanly from Left to Right.
- [ ] Test **Undo**, **Redo**, **Size − / +**, and **Eraser** Express Keys.

## Safety Tests
- [ ] While dragging a stroke on your phone, press **Back** (or turn off Wi-Fi) → confirm the PC pen **lifts immediately** and never keeps drawing.
- [ ] On PC **Settings → Drawing Tablet (Windows Ink PT_PEN)**, test **Primary Monitor**, **Full Virtual Desktop**, **Lock aspect ratio**, and **Release pen**.
- [ ] Check that **Trackpad**, **Share**, and **Gamepad** still feel smooth and connect without any error.
