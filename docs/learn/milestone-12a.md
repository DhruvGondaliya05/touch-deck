# Milestone 12a — Drawing Tablet Pressure Experiment Gate

Before building the full Landscape Drawing Tablet (**Phase 12b**), Phase 12a adds two lightweight diagnostic probes to measure real hardware behavior on **your Android phone** and **Windows 11 PC** — with zero new Rust crates, zero new Flutter plugins, zero wire protocol changes, and zero FFI `.so` regeneration.

## What changed

1. **Windows Ink Synthetic Pen Backend (`PT_PEN`)** (`crates/input/src/pen.rs`):
   - Uses official Windows 10/11 `CreateSyntheticPointerDevice(PT_PEN, 1, POINTER_FEEDBACK_DEFAULT)` + `InjectSyntheticPointerInput` (`Win32_UI_Input_Pointer` + `Win32_UI_Controls`). **No kernel driver needed.**
   - Clamps pressure to `0..=1024` and tilt to `-90..=90`, always sends `POINTER_FLAG_UP` before destroying the handle, and is unit-tested with `FakePenBackend`.
   - Adds **Settings → Drawing Tablet Pressure Probe (M12a)** on Windows (**`v1.2.1`**) with a 3-second countdown so you can click into **Windows Paint (Calligraphy / Watercolor brush)**, **Krita**, or **Blender Sculpt** and watch a real tapered stroke (`pressure: 100 → 1024 → 100`, ~60 frames) draw automatically.
2. **Android Pressure Readout Probe** (`MainActivity.kt` + `mobile/lib/ui/pen_probe_screen.dart`):
   - Opt-in `penProbeEnabled` flag (default `false` — **zero overhead** during normal Trackpad/Gamepad use!).
   - Records `toolType`, `pressure` (min/max/distinct levels), contact `size` (min/max/distinct levels), `AXIS_TILT`, and sample rate (`Hz`) including historical points.
   - Accessible **offline** (no PC pairing required) via **Controllers → Everyday → Drawing Tablet**.
   - Shows a live stroke preview toggling between `Width: pressure` and `Width: size`, an honest automatic verdict badge, and a **Copy report** button.

## Why this gate exists

```mermaid
flowchart LR
    Phone["Phone Probe (12a)<br/>Finger / Stylus MotionEvent"] --> Results["Share Both Results"]
    PC["PC Probe (12a)<br/>PT_PEN Tapered Stroke"] --> Results
    Results --> Design["Phase 12b Design<br/>(True pressure vs. size/speed fallback)"]
```

## Known limits (honest)

- No phone-to-PC drawing strokes yet — Phase 12a is strictly the hardware measurement gate before Phase 12b.
- Windows 11 **Paint's plain Pencil tool** uses fixed width; pick **Brush → Calligraphy** or **Crayon / Watercolor** (or **Krita / Blender Sculpt**) to see pressure tapering.
- Finger-only phones vary widely: some report smooth contact-size/pressure levels while others always report `1.0`. Phase 12b will handle whichever your phone reports cleanly.
