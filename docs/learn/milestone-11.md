# Milestone 11 — File & Clipboard Sharing (LocalSend-Style over Stream D)

Touch Deck now transfers **any file type and size** directly over your encrypted local Wi-Fi connection and adds **1-tap bidirectional clipboard sharing** — with **zero extra firewall ports, zero cloud servers, zero new Rust crates, and zero regression to trackpad responsiveness.**

## What changed

1. **Stream D Transfer Framing & Filename Safety** (`crates/protocol/src/transfer.rs`):
   - `0x01` JSON control frames (`ClipboardSet`, `ClipboardRequest`, `ClipboardData`, `FileOffer`, `FileDecision`, `FileDone`, `FileCancel`, `FileError`) capped at `128 KiB` for clipboard text.
   - `0x02` raw binary chunk frames (`64 KiB` max per chunk — zero JSON/Base64 bloat!).
   - Strict `sanitize_filename()` strips `..`, `/`, `\`, illegal Windows chars, trailing dots/spaces, and reserved names (`CON`, `NUL`, `COM1`–`COM9`, `LPT1`–`LPT9`).
2. **Shared Chunked Streaming Engine** (`crates/net/src/transfer.rs`):
   - Dedicated Quinn **Stream D** opened with `STREAM_D_ROLE_BYTE = 0xD4` and **`set_priority(-10)`** so real-time Trackpad, Keyboard, Blender, and Gamepad traffic (`priority 0`) always goes first!
   - Outgoing channel is bounded to **`16 × 64 KiB` (`1 MiB` max RAM buffer)** — sending a multi-GB video keeps memory flat.
   - Rolling **SHA-256** verification via existing `ring::digest::Context` before finalizing; `.part` temp files are automatically deleted on cancel, decline, mismatch, or disconnect.
   - Duplicate filenames become `photo (2).jpg` instead of overwriting.
3. **Windows PC Backend & UI** (`desktop/src-tauri/src/clipboard.rs`, `desktop/src/SharePanel.tsx`, **`v1.2.0`**):
   - Safe Win32 `CF_UNICODETEXT` clipboard read/write (`Win32_System_DataExchange`, never logged).
   - Native Windows multi-file picker (`IFileOpenDialog`) + built-in Tauri `DragDrop` event providing real disk paths (no browser RAM buffering!).
   - Saves verified incoming files to `%USERPROFILE%\Downloads\Touch Deck\`.
   - New **File & Clipboard** sidebar tab with **Accept / Decline** banner, optional auto-accept toggle, progress bar, speed (`MB/s`), Cancel button, and **Open Downloads\Touch Deck**.
4. **Android Native Share Sheet, Scoped Storage & Phone Share UI** (`MainActivity.kt`, `AndroidManifest.xml`, `mobile/lib/ui/share_screen.dart`):
   - Added `ACTION_SEND` and `ACTION_SEND_MULTIPLE` intent filters so Touch Deck appears in Android's **Share → Touch Deck** menu (both cold-start and while already open).
   - Uses detached FD streaming (`ParcelFileDescriptor.detachFd()`) for local files when size is known (no double disk usage for huge videos!), with `cacheDir` fallback for virtual cloud providers.
   - Saves verified incoming files safely into **`Downloads/Touch Deck`** via `MediaStore.Downloads` (`IS_PENDING = 1 -> 0`) — no broad storage permission needed and no partial files ever appear in Downloads!
   - Explicit foreground **Send clip / Pull from PC** buttons honoring Android 10+ clipboard privacy rules.

## How Stream D stays out of the trackpad's way

```mermaid
flowchart LR
    subgraph Phone["Android Phone"]
        TP["Trackpad / Keys / Gamepad"]
        SH["Share Tab / Android Share Sheet"]
    end
    subgraph Wire["Paired mTLS QUIC (UDP 47830)"]
        Hot["Datagrams + Streams A, B, C<br/>Priority 0 (Always first)"]
        SD["Stream D · 64 KiB Chunks<br/>Priority -10 · 1 MiB Buffer"]
    end
    subgraph PC["Windows PC (v1.2.0)"]
        IN["SendInput / ViGEmBus"]
        DL["Downloads\\Touch Deck\\<br/>(.part → SHA-256 → rename)"]
    end
    TP --> Hot --> IN
    SH <--> SD <--> DL
```

## Known limits (honest)

- **Android 10+ clipboard privacy:** Android blocks background apps from silently reading the clipboard — **Pull Phone clipboard** from Windows only returns text when Touch Deck is open on your phone's screen.
- **No folder transfer yet:** Zip folders before sending (single & multi-file transfers of any file type work).
- **In-memory transfer history:** Shows the latest 20 transfers from the current session without writing file lists to disk logs.
- **Drawing Tablet** (Milestone 12) remains honestly badged until built.
