//! Safe Win32 clipboard (UTF-16 `CF_UNICODETEXT`), native multi-file picker
//! (`IFileOpenDialog` returning real disk paths so multi-GB sends stream
//! directly from disk with < 2 MB RAM), and `Downloads\Touch Deck` folder helper.
//!
//! Privacy rule: NEVER log clipboard text.

use std::path::PathBuf;
use std::time::Duration;
use touch_deck_protocol::MAX_CLIPBOARD_BYTES;
use windows::Win32::Foundation::{GlobalFree, HANDLE, HGLOBAL, HWND};
use windows::Win32::System::Com::{
    CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx,
    CoTaskMemFree, CoUninitialize,
};
use windows::Win32::System::DataExchange::{
    CloseClipboard, EmptyClipboard, GetClipboardData, OpenClipboard, SetClipboardData,
};
use windows::Win32::System::Memory::{
    GMEM_MOVEABLE, GlobalAlloc, GlobalLock, GlobalSize, GlobalUnlock,
};
use windows::Win32::UI::Shell::{
    FOS_ALLOWMULTISELECT, FOS_FILEMUSTEXIST, FileOpenDialog, IFileOpenDialog, SIGDN_FILESYSPATH,
};

const CF_UNICODETEXT: u32 = 13;

pub fn downloads_touch_deck_dir() -> PathBuf {
    let base = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("."));
    base.join("Downloads").join("Touch Deck")
}

fn open_clipboard_retry() -> Result<(), String> {
    for _ in 0..6 {
        let ok = unsafe { OpenClipboard(Some(HWND::default())) };
        if ok.is_ok() {
            return Ok(());
        }
        std::thread::sleep(Duration::from_millis(12));
    }
    Err("Windows clipboard is busy right now. Try again in a moment.".to_string())
}

/// Read UTF-16 text from the Windows clipboard (capped at 128 KiB UTF-8; never logged).
pub fn read_clipboard_text() -> Result<Option<String>, String> {
    open_clipboard_retry()?;
    struct Guard;
    impl Drop for Guard {
        fn drop(&mut self) {
            unsafe {
                let _ = CloseClipboard();
            }
        }
    }
    let _guard = Guard;

    let handle = unsafe { GetClipboardData(CF_UNICODETEXT) };
    let Ok(raw_handle) = handle else {
        return Ok(None);
    };
    let hglobal = HGLOBAL(raw_handle.0);
    let ptr = unsafe { GlobalLock(hglobal) } as *const u16;
    if ptr.is_null() {
        return Ok(None);
    }
    let byte_len = unsafe { GlobalSize(hglobal) };
    let max_u16 = (byte_len / 2).min(MAX_CLIPBOARD_BYTES * 2);
    let slice = unsafe { std::slice::from_raw_parts(ptr, max_u16) };
    let nul_pos = slice.iter().position(|&c| c == 0).unwrap_or(slice.len());
    let text = String::from_utf16_lossy(&slice[..nul_pos]);
    unsafe {
        let _ = GlobalUnlock(hglobal);
    }
    if text.is_empty() {
        return Ok(None);
    }
    if text.len() > MAX_CLIPBOARD_BYTES {
        return Err(format!(
            "Clipboard text exceeds {} KB limit.",
            MAX_CLIPBOARD_BYTES / 1024
        ));
    }
    Ok(Some(text))
}

/// Write UTF-8 text to the Windows clipboard as `CF_UNICODETEXT` (never logged).
pub fn write_clipboard_text(text: &str) -> Result<(), String> {
    if text.len() > MAX_CLIPBOARD_BYTES {
        return Err(format!(
            "Clipboard text exceeds {} KB limit.",
            MAX_CLIPBOARD_BYTES / 1024
        ));
    }
    open_clipboard_retry()?;
    struct Guard;
    impl Drop for Guard {
        fn drop(&mut self) {
            unsafe {
                let _ = CloseClipboard();
            }
        }
    }
    let _guard = Guard;

    unsafe { EmptyClipboard() }.map_err(|_| "Could not clear Windows clipboard.".to_string())?;
    let mut wide: Vec<u16> = text.encode_utf16().collect();
    wide.push(0);
    let byte_len = wide.len() * std::mem::size_of::<u16>();

    let hmem = unsafe { GlobalAlloc(GMEM_MOVEABLE, byte_len) }
        .map_err(|_| "Could not allocate clipboard buffer.".to_string())?;
    let dst = unsafe { GlobalLock(hmem) } as *mut u16;
    if dst.is_null() {
        unsafe {
            let _ = GlobalFree(Some(hmem));
        }
        return Err("Could not lock clipboard buffer.".to_string());
    }
    unsafe {
        std::ptr::copy_nonoverlapping(wide.as_ptr(), dst, wide.len());
        let _ = GlobalUnlock(hmem);
    }

    // On success Windows takes ownership of `hmem`; only free on failure.
    if unsafe { SetClipboardData(CF_UNICODETEXT, Some(HANDLE(hmem.0))) }.is_err() {
        unsafe {
            let _ = GlobalFree(Some(hmem));
        }
        return Err("Could not write text to Windows clipboard.".to_string());
    }
    Ok(())
}

/// Open the native Windows multi-file picker dialog returning real disk paths.
pub fn pick_files_native() -> Result<Vec<PathBuf>, String> {
    unsafe {
        let co_hr = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        let should_uninit = co_hr.is_ok();
        struct ComGuard(bool);
        impl Drop for ComGuard {
            fn drop(&mut self) {
                if self.0 {
                    unsafe { CoUninitialize() };
                }
            }
        }
        let _com = ComGuard(should_uninit);

        let dialog: IFileOpenDialog = CoCreateInstance(&FileOpenDialog, None, CLSCTX_INPROC_SERVER)
            .map_err(|e| format!("Could not open file picker: {e}"))?;
        let opts = dialog
            .GetOptions()
            .map_err(|e| format!("Picker options error: {e}"))?;
        let _ = dialog.SetOptions(opts | FOS_ALLOWMULTISELECT | FOS_FILEMUSTEXIST);
        let _ = dialog.SetTitle(windows::core::w!("Send files to paired phone"));

        if dialog.Show(None).is_err() {
            // User cancelled dialog cleanly.
            return Ok(Vec::new());
        }

        let results = dialog
            .GetResults()
            .map_err(|e| format!("Could not read selected files: {e}"))?;
        let count = results.GetCount().unwrap_or(0);
        let mut out = Vec::with_capacity(count as usize);
        for i in 0..count {
            if let Ok(item) = results.GetItemAt(i)
                && let Ok(pwstr) = item.GetDisplayName(SIGDN_FILESYSPATH)
            {
                let path_str = pwstr.to_string().unwrap_or_default();
                CoTaskMemFree(Some(pwstr.0 as *const core::ffi::c_void));
                if !path_str.is_empty() {
                    out.push(PathBuf::from(path_str));
                }
            }
        }
        Ok(out)
    }
}

/// Simple MIME guess for common local transfers (safe fallback: octet-stream).
pub fn guess_mime(path: &std::path::Path) -> &'static str {
    let ext = path
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.to_ascii_lowercase());
    match ext.as_deref() {
        Some("jpg" | "jpeg") => "image/jpeg",
        Some("png") => "image/png",
        Some("webp") => "image/webp",
        Some("gif") => "image/gif",
        Some("mp4") => "video/mp4",
        Some("mov") => "video/quicktime",
        Some("mkv") => "video/x-matroska",
        Some("mp3") => "audio/mpeg",
        Some("wav") => "audio/wav",
        Some("pdf") => "application/pdf",
        Some("txt" | "md") => "text/plain",
        Some("zip") => "application/zip",
        Some("json") => "application/json",
        _ => "application/octet-stream",
    }
}
