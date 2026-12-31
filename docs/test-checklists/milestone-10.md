# Milestone 10 Test Checklist (Real PC & Android Phone)

## 1. Install updates
- [ ] Run the rebuilt Windows installer (`target/release/bundle/nsis/Touch Deck_1.1.0_x64-setup.exe`) on your PC (replaces `v1.0.1` cleanly; check tray tooltip reads `Touch Deck v1.1.0`).
- [ ] Update your phone with the signed `mobile/build/app/outputs/flutter-apk/app-release.apk` (same signing key — installs over M9 without uninstalling).

## 2. Gamepad fixes (Phone)
- [ ] Hold your phone **upright (Portrait)** and open **Gamepad** → confirm the **“Best in landscape mode”** pop-up appears with **Rotate to landscape** and **Stay in portrait**.
- [ ] Tap **Rotate to landscape** → confirm the phone rotates sideways cleanly and the pop-up closes.
- [ ] Confirm the circular **`←` Back** button at top-left in Landscape is obvious and takes you right back to the Hub.
- [ ] Re-open **Gamepad** in Portrait, tap **Stay in portrait**, and confirm the **`← Back`** button at top-left works there too.

## 3. Presentation Remote (Phone + PC)
- [ ] Open a PowerPoint, Google Slides, or PDF presentation on your PC (keep that window focused).
- [ ] On your phone, open **Presentation Remote** from **Home** or **Controllers**.
- [ ] Tap **Start (`F5`)**, **Next slide**, **Previous**, **Black (`B`)**, **White (`W`)**, and **Exit (`Esc`)** — confirm your slides respond immediately.
- [ ] Switch timer to **`5m`**, tap **Start**, verify countdown ticks (`05:00` → `04:59`), then **Pause** and **Reset**.
- [ ] Tap **Show spotlight pad** and drag — confirm the PC cursor moves smoothly; switch back to **Trackpad** and confirm cursor still moves smoothly.
- [ ] Rotate the phone to **Landscape** and confirm the 2-column presenter layout fits comfortably.

## 4. Presets & Community Gallery (PC → Phone)
- [ ] On Windows, open **Deck Editor → Templates & Community**.
- [ ] Filter **OBS & Video** and click **Add deck** on **DaVinci Resolve** (or **OBS Studio** / **Premiere Pro**).
- [ ] Confirm it appears immediately inside **My Custom Decks** on your phone!
- [ ] Click **Browse `community-decks/` on GitHub** to confirm the repo folder link opens in your browser.
- [ ] On your phone, open **Controllers** → tap **OBS & Video Presets** or **Community Gallery** → verify the clean 6-deck list sheet opens with **Open My Decks**.
