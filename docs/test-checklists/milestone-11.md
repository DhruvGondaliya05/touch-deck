# Milestone 11 Test Checklist (File & Clipboard Sharing — Real PC & Phone)

## 1. Install updates
- [ ] Run the Windows installer (`target/release/bundle/nsis/Touch Deck_1.2.0_x64-setup.exe`) — replaces `v1.1.0`; tray tooltip reads `Touch Deck v1.2.0`.
- [ ] Update your phone with the signed `mobile/build/app/outputs/flutter-apk/app-release.apk` (same signing key — installs over M10 without uninstalling).

## 2. Clipboard Sync (Both Ways)
- [ ] Copy a link or sentence on **Windows** → open **File & Clipboard** → click **Send PC clipboard → Phone** → paste on your phone to confirm it arrived.
- [ ] Copy a sentence on your **phone** → keep Touch Deck visible on screen → tap **Send clip** (or click **Pull Phone clipboard** on Windows) → press `Ctrl+V` on Windows to confirm it arrived.
- [ ] Copy a **non-ASCII emoji/accent** string and confirm it arrives intact.

## 3. File Transfer PC → Phone
- [ ] Drag & drop a **photo** onto the Touch Deck PC window (or click **Pick files…**).
- [ ] Confirm the **Accept / Decline** card appears on your phone with exact name & size.
- [ ] Tap **Accept** → verify progress bar, `SHA-256 ok`, and confirm the photo opens cleanly inside **`Downloads/Touch Deck`** in your phone's Files / Gallery app.
- [ ] Send a **200+ MB video** and **actively move the trackpad** during the transfer → verify cursor stays smooth and the video plays completely after finishing.

## 4. Android Share Sheet → PC
- [ ] Open your phone's **Gallery** or **Files** app → pick a photo or PDF → tap **Share → Touch Deck** *(test once with Touch Deck closed and once already open)*.
- [ ] Confirm Touch Deck jumps straight to the **Share** tab showing the queued file(s) → tap **Send to `<PC>`**.
- [ ] Click **Accept** on Windows → verify the file opens cleanly from **`Downloads\Touch Deck`**.

## 5. Safety & Cleanup
- [ ] Send a duplicate filename (`photo.jpg` twice) → confirm the second saves as `photo (2).jpg` (no overwrite).
- [ ] Start a large file transfer and tap **Cancel** mid-way → confirm no partial file appears in Downloads and **trackpad/keys stay connected**.
