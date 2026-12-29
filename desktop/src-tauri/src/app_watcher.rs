//! Windows foreground executable watcher (basename only — NEVER reads or
//! logs window titles) and safe `ShellExecuteW` launcher for PC-approved
//! apps and URLs (zero shell, zero command-line arguments).

use std::collections::BTreeSet;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use touch_deck_protocol::{LaunchTarget, sanitize_app_match, validate_exe_path, validate_url};
use windows::Win32::Foundation::{CloseHandle, HWND, LPARAM};
use windows::Win32::System::Threading::{
    OpenProcess, PROCESS_NAME_WIN32, PROCESS_QUERY_LIMITED_INFORMATION, QueryFullProcessImageNameW,
};
use windows::Win32::UI::Shell::ShellExecuteW;
use windows::Win32::UI::WindowsAndMessaging::{
    EnumWindows, GetForegroundWindow, GetWindowThreadProcessId, IsWindowVisible, SW_SHOWNORMAL,
};
use windows::core::{BOOL, HSTRING, PWSTR, w};

fn process_exe_basename(hwnd: HWND) -> Option<String> {
    if hwnd.is_invalid() || hwnd.0.is_null() {
        return None;
    }
    let mut pid: u32 = 0;
    // SAFETY: `hwnd` came from Win32 `GetForegroundWindow` / `EnumWindows`.
    unsafe {
        GetWindowThreadProcessId(hwnd, Some(&mut pid));
    }
    if pid == 0 {
        return None;
    }
    // SAFETY: Minimal read-only query permission; handle is always closed.
    let handle = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).ok()? };
    let mut buf = vec![0u16; 512];
    let mut len = buf.len() as u32;
    let ok = unsafe {
        QueryFullProcessImageNameW(
            handle,
            PROCESS_NAME_WIN32,
            PWSTR(buf.as_mut_ptr()),
            &mut len,
        )
        .is_ok()
    };
    unsafe {
        let _ = CloseHandle(handle);
    }
    if !ok || len == 0 {
        return None;
    }
    let full = String::from_utf16_lossy(&buf[..len as usize]);
    let base = full.rsplit(['\\', '/']).next()?;
    sanitize_app_match(base)
}

/// Lists unique visible application executable names (e.g. `blender.exe`).
/// Never inspects or returns window titles.
pub fn list_visible_apps() -> Vec<String> {
    let mut names = BTreeSet::<String>::new();
    let ptr = &mut names as *mut BTreeSet<String>;

    unsafe extern "system" fn enum_proc(hwnd: HWND, lparam: LPARAM) -> BOOL {
        // SAFETY: `lparam` points to `names` on the stack for the duration of `EnumWindows`.
        unsafe {
            if IsWindowVisible(hwnd).as_bool()
                && let Some(exe) = process_exe_basename(hwnd)
            {
                let set = &mut *(lparam.0 as *mut BTreeSet<String>);
                set.insert(exe);
            }
        }
        BOOL(1)
    }

    // SAFETY: `ptr` remains alive throughout synchronous `EnumWindows`.
    unsafe {
        let _ = EnumWindows(Some(enum_proc), LPARAM(ptr as isize));
    }
    names.into_iter().collect()
}

/// Safely opens an owner-approved `.exe` (no args, no shell) or `http(s)://` URL.
pub fn safe_launch(target: &LaunchTarget) -> Result<(), String> {
    let wide_target = match target {
        LaunchTarget::App { exe_path } => {
            validate_exe_path(exe_path)?;
            let trimmed = exe_path.trim();
            if !Path::new(trimmed).is_file() {
                return Err("Saved application was not found at that path.".to_string());
            }
            HSTRING::from(trimmed)
        }
        LaunchTarget::Url { url } => {
            validate_url(url)?;
            HSTRING::from(url.trim())
        }
    };

    // SAFETY: Verb and target are valid null-terminated UTF-16 strings; no shell
    // command string or arbitrary arguments are passed.
    let res = unsafe { ShellExecuteW(None, w!("open"), &wide_target, None, None, SW_SHOWNORMAL) };
    if (res.0 as isize) > 32 {
        Ok(())
    } else {
        Err(format!(
            "Windows could not open that item (code {}).",
            res.0 as isize
        ))
    }
}

pub struct AppWatcherHandle {
    stop_flag: Arc<AtomicBool>,
    thread: Mutex<Option<std::thread::JoinHandle<()>>>,
}

impl AppWatcherHandle {
    pub fn start(on_change: Arc<dyn Fn(Option<String>) + Send + Sync>) -> Self {
        let stop_flag = Arc::new(AtomicBool::new(false));
        let flag = Arc::clone(&stop_flag);

        let join = std::thread::Builder::new()
            .name("touch-deck-app-watcher".to_string())
            .spawn(move || {
                let mut last: Option<String> = None;
                while !flag.load(Ordering::Relaxed) {
                    // SAFETY: Simple Win32 query returning foreground HWND.
                    let hwnd = unsafe { GetForegroundWindow() };
                    let current = process_exe_basename(hwnd);
                    if current != last {
                        last = current.clone();
                        on_change(current);
                    }
                    std::thread::sleep(Duration::from_millis(350));
                }
            })
            .expect("failed to spawn app watcher thread");

        Self {
            stop_flag,
            thread: Mutex::new(Some(join)),
        }
    }

    pub fn stop(&self) {
        self.stop_flag.store(true, Ordering::SeqCst);
        if let Ok(mut guard) = self.thread.lock()
            && let Some(join) = guard.take()
        {
            let _ = join.join();
        }
    }
}

impl Drop for AppWatcherHandle {
    fn drop(&mut self) {
        self.stop();
    }
}
