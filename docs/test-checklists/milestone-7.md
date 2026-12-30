# Milestone 7 — Real-Device Test Checklist (v0.4)

## Step 1 — Install the virtual controller driver (one-time, Microsoft-signed)
- [ ] Download **`ViGEmBus_1.22.0_x64_x86_arm64.exe`** from the official Nefarius GitHub Releases page:  
      `https://github.com/nefarius/ViGEmBus/releases/tag/v1.22.0`
- [ ] Double-click it, accept the Windows admin prompt (UAC), and finish the installer.
- [ ] Open Touch Deck on your PC → **Settings → Virtual Gamepad (Xbox 360)** → click **Check driver**. Confirm it turns green and says **Ready**.

## Step 2 — Update phone app & verify Windows sees Xbox 360 controller
- [ ] Install the rebuilt `mobile/build/app/outputs/flutter-apk/app-debug.apk` over your existing app.
- [ ] Connect your phone to your PC and tap the new **`Gamepad`** tab in the navigation bar.
- [ ] Tap **Rotate** to switch into full-width **Landscape** (confirm **Tabs** pill opens the switcher sheet and Portrait view still works cleanly too).
- [ ] On Windows, press **`Win + R`**, type **`joy.cpl`**, hit Enter, and open **Controller (XBOX 360 For Windows) → Properties**. *(Or open `https://hardwaretester.com/gamepad` in Chrome/Edge.)*
- [ ] Press **`A / B / X / Y`**, **`LT / LB / RB / RT`**, **D-pad** (including diagonals), **`L3 / R3`**, **`View / Menu`**, and move both **`LS`** and **`RS`**.
- [ ] **Multitouch check:** Hold **`RT`**, hold **`A`**, and move **`LS`** + **`RS`** at the same time — verify all four register together smoothly.

## Step 3 — Tilt steering & Editable layout
- [ ] Tap **`Tilt OFF`** / **`Tune`** → turn **Tilt steering** ON → choose **Upright (wheel)** or **Flat (tabletop)**.
- [ ] Hold phone comfortably and tap **`Recenter`** → confirm readout reads **`0.0°`**.
- [ ] Tilt gently left/right: confirm the **horizon gauge** moves smoothly, dead zone keeps small wobbles at `0`, and **Invert** reverses direction.
- [ ] Tap **`Edit`**, drag a cluster (e.g., `ABXY`), resize with the slider, tap **`Done`**, close/reopen the app, and confirm the custom layout persists. Tap **`Reset`** to restore defaults.

## Step 4 — Safety checks (must pass before gaming)
- [ ] Hold **`RT`** + push **`LS`** right, then press **`Ctrl + Alt + Shift + P`** on your PC → verify the Xbox 360 tester immediately snaps back to neutral **`0`**.
- [ ] Switch from **`Gamepad`** back to **`Trackpad`** (or lock the phone screen) → verify the virtual controller disappears/resets cleanly and vibration stops.

## Step 5 — Real-game verification (Milestone 7 Gate)
- [ ] **Game 1 — The Last of Us Part I:** Open controller settings → confirm Xbox 360 prompts appear. Test walking (`LS`), camera (`RS`), aim/shoot (`LT`/`RT`), crouch/sprint (`L3`/`R3`), and **rumble/vibration** during action.
- [ ] **Game 2 — The Forest:** Launch → enable controller in options if needed → verify movement, look, attack/interact, and inventory work smoothly.
- [ ] **Optional quick online browser games (free, no download):** Visit `https://hardwaretester.com/gamepad` (instant button + rumble test) or any controller-supported game on `https://poki.com` / `https://www.crazygames.com` in Chrome/Edge to confirm instant browser Gamepad API detection.
- [ ] *(Note: **Minecraft Java Edition** does not support controllers out of the box without a mod like **Controlify** — Bedrock Edition works natively.)*
