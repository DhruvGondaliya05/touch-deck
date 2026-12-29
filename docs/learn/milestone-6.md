# Milestone 6 — What We Built (Blender 5.2 LTS Live API Control, v0.3)

## In plain English

In Milestone 6, Touch Deck connects directly to **Blender 5.2.0 LTS** using Blender's real Python API — not fake mouse movements — so your phone works as a responsive 3D viewport controller, sculpting dial panel, timeline wheel, and saved-view switcher.

```
Android Phone (BlenderScreen — Portrait & Landscape)
        │  encrypted QUIC over local Wi-Fi
        │  • 22B BlenderNav datagrams (loss-tolerant running totals)
        │  • 9B Stream B BlenderCommand (allowlisted actions only)
        │  • Stream C BlenderState (mode, workspace, brush, frame, views)
        ▼
Windows Touch Deck PC App (crates/net/src/blender_bridge.rs)
        │  127.0.0.1:47831 ONLY (never exposed to Wi-Fi/internet)
        │  256-bit secret token checked in constant time
        ▼
Blender 5.2.0 LTS Extension (blender-addon/ — GPL-3.0-or-later)
        │  socket thread ──queue.Queue──► bpy.app.timers (~60 Hz main thread)
        └─► RegionView3D, TransformSession (1 undo step), Sculpt Brush, Timeline
```

## Key pieces

1. **Blender 5.2 Extension (`GPL-3.0-or-later`):** Lives isolated inside `blender-addon/`, packaged as `touch_deck_blender-0.3.0.zip` using Blender's modern `blender_manifest.toml` format. Zero `bl_info`.
2. **Strict localhost security:** Bridge binds strictly to `127.0.0.1:47831` with a random 256-bit secret token stored in `%APPDATA%\com.touchdeck.desktop\blender-bridge.json` (never committed, never logged). No Python strings are ever sent or executed over the wire.
3. **Thread safety & verified Blender 5.2 API:** Background socket code has zero `bpy` imports. All scene edits run on Blender's main thread inside `bpy.app.timers`. Verified empirically on `Blender 5.2.0 LTS` (`Python 3.13.13`) that unified sculpt settings live at `context.tool_settings.sculpt.unified_paint_settings`.
4. **One undo step per gesture:** `Move`, `Rotate`, and `Scale` snapshot the starting object positions (or Edit Mode mesh vertices via `bmesh`), apply live deltas with axis locks (`Free`/`X`/`Y`/`Z`) and a **Precision** slider (`0.1×`–`2.0×`), and push **exactly one undo step** when you lift your finger. Pressing **Pause (`Ctrl+Alt+Shift+P`)** or disconnecting cancels the gesture and restores the exact starting state.
5. **Mode & workspace auto-switching:** Phone tabs switch automatically between **`Object`**, **`Edit`**, **`Sculpt`**, and **`Anim`** (with a **`Lock`** button to keep one tab open).
6. **Portrait AND Landscape on phone:** Works comfortably in both orientations with no forced rotation, plus a manual **Rotate** button in the header.
