# Milestone 7 — What We Built (Gamepad & Tilt Steering, v0.4)

## In plain English

In Milestone 7, Touch Deck turns your Android phone into a **virtual Xbox 360 controller** over encrypted local Wi-Fi — with multitouch buttons, dual analog thumbsticks, diagonal D-pad, tilt steering from the phone's motion sensor, game vibration (rumble) sent back to your phone, and an editable layout.

```
Android Phone (GamepadScreen — Full-width Landscape + Portrait)
   │  • Native SensorManager (TYPE_GAME_ROTATION_VECTOR, upright/flat)
   │  • Native VibratorManager / Vibrator (rumble + 350 ms safety cutoff)
   │  • Encrypted QUIC over local Wi-Fi:
   │      22B GamepadState datagrams (full current state + seq ordering)
   │      22B Stream B GamepadStateReliable (button release / neutral reset)
   │      Stream C GamepadRumble (PC → phone vibration updates, throttled)
   ▼
Windows Touch Deck PC App (crates/input/src/gamepad.rs)
   │  • GamepadBackend trait (Fake for tests, Noop fallback, Vigem adapter)
   │  • Stuck-input safety: resets to neutral on disconnect, 1.5 s timeout,
   │    Ctrl+Alt+Shift+P pause, or switching away from Gamepad
   ▼
Microsoft-signed ViGEmBus v1.22.0 Driver (vigem-rust v0.2.2)
   └─► Windows XInput / DirectInput / Steam / Epic / Emulators / Browsers
```

## Key design choices

1. **Best virtual gamepad driver today:** **`ViGEmBus v1.22.0`** via the maintained **`vigem-rust v0.2.2`** crate (`MIT OR Apache-2.0`). Although ViGEmBus is archived (due to a trademark dispute, not a Windows bug), its final release is **Microsoft production-signed** and works with Windows 11 Secure Boot and Memory Integrity **ON** without installing a self-signed Root certificate. Everything sits behind a clean **`GamepadBackend` trait** so another signed driver can be swapped in later.
2. **No phantom controller:** Touch Deck connects lazily to ViGEmBus only when you press a gamepad control on your phone, and unplugs/resets cleanly when you leave Gamepad, pause, or disconnect.
3. **True multitouch & full-width Landscape:** Every control uses independent pointer IDs (`Listener`), so you can hold **`RT` + `A` + steer `LS` + pan `RS`** simultaneously. Landscape uses the full width of the screen with a compact **`Tabs`** button; Portrait keeps the normal bottom `ControllerNavBar` with a manual **Rotate** button (no forced rotation).
4. **Tilt steering without gimbal lock:** Android's `TYPE_GAME_ROTATION_VECTOR` projects gravity onto the screen plane (handling both `ROTATION_90` and `ROTATION_270` upside-down landscape, plus **Upright wheel** and **Flat tabletop** postures), with **Recenter**, **Dead zone**, **Max angle**, **Sensitivity**, and **Invert**.
5. **Safe vibration (rumble):** Game vibration travels PC → phone over Stream C and drives Android's vibration motor with a **350 ms automatic safety cutoff** so your phone can never get stuck vibrating if Wi-Fi drops mid-action.
6. **Honest game compatibility:** Works automatically in almost every PC game with controller support (like **The Last of Us Part I**, **The Forest**, Steam/Epic games, and browser gamepad games). Some competitive multiplayer games with strict anti-cheat systems reject virtual controllers — Touch Deck shows this limit clearly and never bypasses anti-cheat.
