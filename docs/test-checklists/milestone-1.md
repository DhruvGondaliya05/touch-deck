# Milestone 1 — Owner Test Checklist

Follow these steps to verify the Milestone 1 latency experiment on your real Windows PC and Android phone.

## Step 1 — Allow local Wi-Fi traffic (one-time setup)

Your PC's Wi-Fi (`192.168.29.150`) was detected as **Public**. Windows Firewall blocks incoming phone connections on Public networks.

1. Open **Windows Settings → Network & internet → Wi-Fi**.
2. Click your connected Wi-Fi network's **properties**.
3. Under **Network profile type**, select **Private network**. *(Prefer not to change that? Manually allow `D:\Dhruv\Projects\touch-deck\target\debug\touch-deck-desktop.exe` for UDP in Windows Defender Firewall instead.)*
4. Make sure both your PC and phone are on the **same 5 GHz Wi-Fi** in the same room.

## Step 2 — Install the updated Android app

1. Send `D:\Dhruv\Projects\touch-deck\mobile\build\app\outputs\flutter-apk\app-debug.apk` to your phone (LocalSend or USB).
2. Tap it to install over the Milestone 0 app.
3. Open **Touch Deck**. You should see **PC Address**, **Secret code**, and **Connect**.

## Step 3 — Start the PC experiment

1. Open `D:\Dhruv\Projects\touch-deck\target\debug\touch-deck-desktop.exe`.
2. Confirm your Wi-Fi IP (`192.168.29.150`) is selected and click **Start Experiment**.
3. Note the three values shown on the PC:
   - **Address** (example: `192.168.29.150:54321`)
   - **Secret code** (8 characters like `ABCD-2345`)
   - **Fingerprint prefix** (like `A1B2-C3D4`)

## Step 4 — Security checks (wrong code & rate limit)

1. On your phone, enter the **Address**, type a **wrong code** like `ZZZZ-9999`, and tap **Connect**.
   - **Expected:** Rejected with *"Wrong secret code."* PC counter **Failed codes** increments to `1`.
2. *(Optional)* Tap **Connect** 4 more times with the wrong code.
   - **Expected:** On the 5th try it says *"Too many wrong attempts. Wait 30 seconds and try again."*

## Step 5 — Real cursor & latency test

1. Wait 30 s if you triggered the lockout, then enter the **real Secret code** from your PC and tap **Connect**.
2. Confirm:
   - Both PC and phone say **Connected** / **Phone connected**.
   - The **Fingerprint prefix** (`XXXX-XXXX`) matches on both screens.
3. Slide one finger across the dark pad on your phone for 10–15 seconds (try slow circles and fast swipes), then tap once to left-click.
   - **Expected:** The Windows cursor tracks your finger immediately; tapping left-clicks.
4. Read and write down these measured numbers from both screens (send them back to me!):
   - **Phone — RTT (min / median / p95 / max)** *(target: median ≤ 10 ms, p95 ≤ 25 ms)*
   - **Phone — Est. one-way ± uncertainty**
   - **Phone — Flutter touch gap (min / med / p95)**
   - **Phone — Android MotionEvent (`moves`, `batched`, `hist`, `gap`)**
   - **PC — PC receive → SendInput (min / median / p95 / max)**
   - **PC — Move packets received / Sequence gaps / Stale ignored / Malformed dropped**

## Step 6 — Safety checks

1. While sliding your finger, press **`Ctrl+Alt+Shift+P`** on your PC keyboard.
   - **Expected:** PC badge turns red (**Paused**), cursor stops moving immediately. Press it again to resume.
2. Disconnect by either turning off Wi-Fi on your phone or swiping the app away.
   - **Expected:** Within **~2 seconds**, the PC badge changes to **Waiting for phone** and **Safety release-all calls** increases.
3. Click **Stop Experiment** on the PC (or close the window).
   - **Expected:** The PC stops listening immediately.

## Step 7 — Slow-motion end-to-end check (recommended)

1. Hold your phone in front of your PC monitor (showing the cursor).
2. Record a 5-second **slow-motion video** (120 or 240 fps) while flicking your finger cleanly across the pad.
3. Check how many slow-motion frames pass between your finger starting to move and the cursor starting to move (at 240 fps, 1 frame ≈ 4.2 ms; at 120 fps, 1 frame ≈ 8.3 ms).
4. Tell me whether it **feels instant, okay, or laggy**, along with the numbers from Step 5!

## Sign-off checklist

- [ ] PC Wi-Fi switched to Private (or firewall allowed)
- [ ] Wrong secret code rejected
- [ ] Finger moves PC cursor smoothly; tap left-clicks
- [ ] Fingerprint prefix matches on phone & PC
- [ ] `Ctrl+Alt+Shift+P` freezes input immediately
- [ ] Closing phone app disconnects PC within ~2 s
- [ ] Delay numbers recorded & shared back for the Milestone 1 gate decision
