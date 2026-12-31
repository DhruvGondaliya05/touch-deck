# Milestone 12b — Drawing Tablet Mode (`v2.0.0`)

Milestone 12b turns the proven **Milestone 12a** probes into a complete, zero-driver **Drawing Tablet** built around what your real hardware measured:

- **Your Android phone (`113 Hz`, `8.8 ms` avg):** reports constant `pressure = 1.000` and only `3` coarse contact-size levels (`0.020–0.051`), with no tilt.
- **Your Windows 11 PC:** `Windows Ink Synthetic Pen (PT_PEN)` accepted `61` frames cleanly at **`134 µs` (`0.13 ms`)** per frame with zero drivers.

## How it works

```mermaid
flowchart LR
    Phone["Android TabletScreen<br/>(Speed · Slider · Auto/Pen · Size)"] -->|"UDP (18 B) while dragging<br/>MsgTag::PenState = 25"| PC["Touch Deck PC (v2.0.0)"]
    Phone -->|"Reliable Stream B on lift / exit<br/>MsgTag::PenStateReliable = 26"| PC
    PC --> Map["Region Mapper<br/>(Primary / Full Desktop + Aspect Lock)"]
    Map --> Ink["WindowsPenBackend (PT_PEN)<br/>0..1024 pressure · ±90° tilt · eraser"]
```

## What was added

1. **Compact Wire Protocol (`crates/protocol/src/codec.rs`):**
   - `MsgTag::PenState = 25` (`18` bytes, loss-tolerant UDP datagram) and `MsgTag::PenStateReliable = 26` (Stream B lift/reset safety).
   - Strict validation on flags (`in_range`, `in_contact`, `barrel`, `eraser`), pressure (`0..=1024`), and tilt (`-90..=90`).
2. **Safe Region Mapping & Stuck-Pen Protection (`crates/input/src/pen.rs`, `crates/net/src/server.rs`):**
   - Choose **Primary Monitor** or **Full Virtual Desktop** with **Lock aspect ratio** so circles stay round on widescreen monitors.
   - `release_all()` (pause hotkey, `1.5 s` timeout, disconnect, shutdown) always forces `POINTER_FLAG_UP` so a pen can never stay stuck dragging.
3. **Landscape Drawing Tablet Screen (`mobile/lib/ui/tablet_screen.dart`):**
   - **4 Pressure Modes:**
     - **Speed *(default for bare fingers)*:** slow strokes press heavy/thick, fast flicks taper thin.
     - **Slider:** steady pressure (`10–100%`) plus momentary **Heavy** hold button (`100%`).
     - **Auto / Pen:** true hardware pressure & tilt for active styluses, with **Stylus palm rejection** and safe slider fallback for constant-pressure fingers.
     - **Size:** calibrated for Android finger contact area (`0.015–0.085`).
   - **Express Keys rail (Left/Right toggleable):** Undo, Redo, Brush `[` / `]`, Eraser toggle, Heavy hold, `Shift`, `Ctrl`, `Alt`, `Pan` (`Space`).
   - **16:9 guide frame** matches a widescreen PC monitor, plus **Hardware Pressure Probe (12a)** remains accessible from Tablet Settings.

## Known limits (honest)

- Bare fingers on constant-pressure phones cannot measure true physical force; **Speed** and **Slider + Heavy** provide natural thickness control instead.
- Like all Touch Deck input, normal-permission mode cannot draw inside administrator/UAC/lock screens.
- Does not mirror your PC screen onto the phone (by design — keeps latency low and avoids heavy video streaming).
