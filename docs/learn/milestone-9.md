# Milestone 9 — Mobile App Shell & UI Redesign (v2.0 Foundation)

Touch Deck's Android app now opens as a calm, full-featured **4-tab studio application** instead of jumping straight into a cramped controller bar.

## What changed

1. **Persistent 4-tab App Shell** (`mobile/lib/ui/app_shell.dart` + `mobile/lib/ui/hub_tabs.dart`):
   - **Home:** PC connection card (live RTT, mDNS/last IP, Connect/Disconnect, manual IP, Connection Doctor), **Quick Launch** 2×2 grid (`Trackpad`, `Decks`, `Blender 5.2`, `Gamepad`), and Share status card.
   - **Controllers:** Grouped catalog — *Everyday* (`Trackpad & Keyboard`, `Presentation Remote` *M10*, `Drawing Tablet` *M12*), *Decks* (`My Custom Decks`, `OBS & Video Presets` *M10*, `Community Gallery` *M10*), *Pro & Play* (`Blender 5.2 Control`, `Gamepad & Tilt Steering`).
   - **Share:** Clean honest preview explaining 1-tap Clipboard Sync, chunked local Wi-Fi file sharing, and the Android Share Sheet arriving in Milestone 11 (zero fake dead toggles).
   - **Settings:** Inline Dark/Light switch, all **6 curated themes** live preview, Trackpad tuning (speed, acceleration, natural scroll, left-handed rail, haptics), Connection Doctor, Forget PC, and About. **Works even before pairing!**
2. **Full-screen Focus Mode:** Tapping any controller opens it edge-to-edge (bottom bar hidden so Trackpad, Decks, Blender, and Gamepad get maximum thumb/canvas space). Tapping `< PC Name` or pressing Android Back returns to the Hub **without disconnecting** your Wi-Fi session (and safely zeroes held Gamepad buttons).
3. **Responsive Portrait & Landscape:** Bottom bar (`minHeight: 68 dp`) in Portrait, slim `78 dp` left rail in Landscape, tested at `360×780`, `800×360`, and `1.3×` font scale across all 6 themes.
4. **Updated `DESIGN.md`:** Records the approved **Phone & PC** logo (`design/logo/`) and v2.0 App Shell rules.

## Navigation flow

```mermaid
flowchart LR
    subgraph Shell["App Shell (Always Accessible)"]
        Home["Home<br/>Connect · Quick Launch"]
        Ctl["Controllers<br/>Everyday · Decks · Pro"]
        Share["Share<br/>(M11)"]
        Set["Settings<br/>6 Themes · Feel · Doctor"]
    end
    Home --> Focus["Full-Screen Controller<br/>(Trackpad / Decks / Blender / Gamepad)"]
    Ctl --> Focus
    Focus -->|"< PC Name / Back<br/>(stays connected!)"| Home
```

## Known limits (honest)

- Upcoming M10 (`Presentation Remote`, `OBS & Video Presets`, `Community Gallery`), M11 (`Share`), and M12 (`Drawing Tablet`) rows show milestone badges and a brief notice until those milestones are built.
- Only the Android app changed in Milestone 9 — no PC installer update is required.
