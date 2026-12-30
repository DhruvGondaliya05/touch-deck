# Milestone 8 Test Checklist (v1.0 — Real Devices)

Run these checks like a first-time user who has never seen the source code.

## 1. Windows Installer & Tray
- [ ] Run `Touch Deck_1.0.0_x64-setup.exe` (click **More info → Run anyway** on the unsigned SmartScreen notice, approve UAC).
- [ ] Verify the new **Touch Deck** dark rotary-dial icon appears on the Desktop / Start Menu and taskbar.
- [ ] Confirm Touch Deck launches straight into **Home & Pairing** on your Wi-Fi IPv4 address.
- [ ] Open **Settings → Blender 5.2 Bridge → Open add-on folder** and verify `touch_deck_blender-0.3.0.zip` opens from the installed app folder (not the repo).
- [ ] Click the window **X** button: verify Touch Deck hides to the **system tray** and stays connected.
- [ ] Right-click the tray icon → **Pause / Resume input**, then **Quit Touch Deck** (confirm held keys release and process exits).

## 2. Signed Android Release APK
- [ ] Uninstall the old debug Touch Deck app from your phone once (debug keys and release keys cannot overwrite each other).
- [ ] Copy `mobile/build/app/outputs/flutter-apk/app-release.apk` to your phone and install it.
- [ ] Verify the new **Touch Deck** dark rotary-dial adaptive icon appears on the Android home screen (not the old Flutter logo).
- [ ] Confirm camera QR scanning, AndroidKeyStore pairing save, Trackpad, Decks, Blender 5.2, Gamepad, Tilt Steering, and Rumble all work cleanly in the R8-shrunk release build (no crashes).

## 3. Connection Doctor (Both Devices)
- [ ] On **PC** (**Settings → Connection Doctor → Run checks**): confirm server, local IPv4, network profile, Windows Firewall rule `Touch Deck (UDP 47830)`, mDNS, pause hotkey, Blender bridge, and ViGEmBus status all report cleanly in plain English.
- [ ] On **PC**: click **Copy safe report** and confirm it contains NO tokens, keys, certificates, or typed text.
- [ ] On **Phone**: turn off Wi-Fi temporarily and tap **Connect** (or **Run Connection Doctor**). Confirm it clearly says **Phone is not connected to Wi-Fi** with the fix.
- [ ] On **Phone**: turn Wi-Fi back on, enter a wrong manual IP (like `192.168.1.99:47830`), try to connect, tap **Run Connection Doctor**, and confirm it clearly flags **different networks** or **PC unreachable**.

## 4. Uninstall Cleanup (Optional)
- [ ] If testing on a second PC or after finishing testing, uninstall Touch Deck via Windows **Settings → Apps** and confirm the `Touch Deck (UDP 47830)` firewall rule is removed cleanly.

## 5. Keystore Backup
- [ ] Copy `C:\Users\HP\.touch-deck-signing\upload-keystore.jks` and `mobile\android\key.properties` to a safe private offline backup (never upload them to GitHub).
