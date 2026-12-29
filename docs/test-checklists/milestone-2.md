# Milestone 2 — Owner Test Checklist

Follow these steps to verify QR pairing, matching verification code, automatic reconnect, rename, and immediate remove/revoke on your real Windows PC and Android phone.

## Step 1 — Install the updated Android app

1. Send `D:\Dhruv\Projects\touch-deck\mobile\build\app\outputs\flutter-apk\app-debug.apk` to your phone (LocalSend or USB) and install it over the previous app.
2. Open **Touch Deck**. You should see **Scan QR Code** and **Paste pairing text (fallback)**.

## Step 2 — Start the PC app & show the QR code

1. Double-click `D:\Dhruv\Projects\touch-deck\target\debug\touch-deck-desktop.exe`.
   - The server starts automatically on your Wi-Fi IP (`192.168.29.150:47830`, or another port if busy).
   - No QR code is shown yet.
2. Click **Add device**.
   - A black-on-white **QR code** appears with a live countdown (`120s → 0s`) and a **Copy pairing text (fallback)** button.

## Step 3 — Test Deny first (optional but recommended)

1. Tap **Scan QR Code** on your phone (allow Camera permission when Android asks) and point it at the QR code on your PC. *(Or use **Copy pairing text** + **Paste pairing text** if easier.)*
2. Check that the **6-digit code** shown on your phone matches the **6-digit code** shown in the yellow **"Allow `<phone name>`?"** box on your PC.
3. Click **Deny** on your PC.
   - **Expected:** Phone says pairing was denied; **Paired Devices** on PC stays at `0`.

## Step 4 — Pair for real & test cursor movement

1. Click **Add device** on your PC again (new QR, new token).
2. Scan it with your phone. Confirm the **6-digit code** matches on both screens.
3. Click **Allow device** on your PC.
   - **Expected:**
     - Phone switches straight into the touch pad.
     - Your phone appears in **Paired Devices** on the PC.
     - Sliding your finger moves the PC cursor smoothly — compare the **RTT** on the bottom box against your Milestone 1 baseline (`8.1 ms` median / `12.8 ms` p95) to verify zero slowdown!

## Step 5 — Test reconnect with NO QR and NO code

1. Close **both** the PC app and the Android app completely.
2. Reopen the PC app first, then reopen **Touch Deck** on your phone.
   - **Expected:** The phone remembers your PC (no QR screen!) and shows either **`Found on Wi-Fi: ...`** (if mDNS works on your network) or **`Saved address: ...`**.
3. Tap **Connect**.
   - **Expected:** Connects straight back to the touch pad with **no QR and no Allow popup**! *(If your router or Public firewall blocks mDNS, tap **Enter IP address manually** to confirm fallback works too.)*

## Step 6 — Test Rename and immediate Remove (revoke)

1. On your PC under **Paired Devices**, click **Rename**, enter a custom name (like `My Android`), and confirm it updates both in the table and in the green **Phone connected** badge.
2. While your phone is **still connected**, click **Remove** next to it.
   - **Expected:** Phone disconnects **immediately**, PC drops back to **Waiting for paired phone**, and **Safety release-all calls** increases.
3. On your phone, tap **Connect** again.
   - **Expected:** Rejected (cannot reconnect after removal).

## Sign-off checklist

- [ ] QR shows only after clicking **Add device**, with 2-minute countdown
- [ ] 6-digit code matches on both screens
- [ ] **Deny** saves nothing
- [ ] **Allow** pairs and moves cursor smoothly (latency still strong)
- [ ] Closing and reopening both apps reconnects with **no QR**
- [ ] **Rename** works
- [ ] **Remove** disconnects immediately and blocks reconnecting
- [ ] GitHub Actions CI is green
