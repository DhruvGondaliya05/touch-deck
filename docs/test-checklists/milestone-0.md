# Milestone 0 — Owner Test Checklist

Follow these steps on your Windows PC and Android phone to confirm Milestone 0 works on real hardware.

## 1. Check the Windows PC app

1. Open File Explorer and go to `D:\Dhruv\Projects\touch-deck\target\debug\`.
2. Double-click **`touch-deck-desktop.exe`**.
3. **Expected:** A dark window titled **Touch Deck** opens and shows:
   - `Touch Deck`
   - `Milestone 0 ready`
4. Close the window with the `X` button.

## 2. Install and check the Android phone app (Android 10+)

Choose **one** of these two methods:

### Option A — USB cable (recommended)
1. On your phone, open **Settings → About phone** and tap **Build number** 7 times to turn on Developer options.
2. Open **Settings → System → Developer options** (or search **USB debugging**) and turn **USB debugging** ON.
3. Plug your phone into the PC with a USB cable. Tap **Allow** on the phone popup ("Allow USB debugging?").
4. Open PowerShell on your PC and run:
   ```powershell
   & "D:\Unity\6000.3.7f1\Editor\Data\PlaybackEngines\AndroidPlayer\SDK\platform-tools\adb.exe" devices
   ```
   Confirm your phone appears with the word `device` (not `unauthorized`).
5. Install the APK by running:
   ```powershell
   & "D:\Unity\6000.3.7f1\Editor\Data\PlaybackEngines\AndroidPlayer\SDK\platform-tools\adb.exe" install -r "D:\Dhruv\Projects\touch-deck\mobile\build\app\outputs\flutter-apk\app-debug.apk"
   ```
6. Open the **Touch Deck** app from your phone's app drawer.

### Option B — Copy the APK manually
1. Copy `D:\Dhruv\Projects\touch-deck\mobile\build\app\outputs\flutter-apk\app-debug.apk` to your phone (USB file transfer or LocalSend).
2. Tap the file on your phone and allow installing from that source if Android asks.
3. Open **Touch Deck**.

- **Expected:** A dark screen opens and shows:
  - `Touch Deck`
  - `Milestone 0 ready`
- Note: The app asks for zero permissions right now and does not connect over Wi-Fi yet.

## 3. Check GitHub and privacy

1. Open `https://github.com/DhruvGondaliya05/touch-deck` in your browser.
2. Confirm:
   - Your project folders (`crates/`, `desktop/`, `mobile/`, `blender-addon/`, `design/`, `docs/`, `.github/`) are there.
   - `AGENTS.md` and `SPEC.md` are **NOT** on GitHub.
   - `.agent/`, `.agents/`, `.impeccable/`, and `skills-lock.json` are **NOT** on GitHub.
   - Click the **Actions** tab and confirm the **CI** workflow is green (let me know if either job fails).

## 4. Check design skills (already verified inside Antigravity)

- `impeccable` — installed in `.agent/skills/impeccable/` (telemetry **off**, no hooks)
- `ui-ux-pro-max` — installed in `.agents/skills/ui-ux-pro-max/` (Python stdlib scripts only, no hooks)
- `design-taste-frontend` — installed in `.agents/skills/design-taste-frontend/` (reserved for the post-v1.0 website; its Claude Code `Stop` hook is **not** registered in Antigravity)

## Checklist sign-off

- [ ] PC window opens cleanly and shows "Touch Deck / Milestone 0 ready"
- [ ] Phone app installs and shows "Touch Deck / Milestone 0 ready"
- [ ] GitHub repo looks right (no `AGENTS.md`, no `SPEC.md`, no keys/secrets)
- [ ] GitHub Actions CI passes
