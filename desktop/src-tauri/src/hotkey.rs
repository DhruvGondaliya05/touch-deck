//! Dedicated Windows thread owning the global `Ctrl+Alt+Shift+P` pause hotkey.

use std::sync::{Arc, Mutex, mpsc};
use windows::Win32::System::Threading::GetCurrentThreadId;
use windows::Win32::UI::Input::KeyboardAndMouse::{
    MOD_ALT, MOD_CONTROL, MOD_NOREPEAT, MOD_SHIFT, RegisterHotKey, UnregisterHotKey,
};
use windows::Win32::UI::WindowsAndMessaging::{
    GetMessageW, MSG, PostThreadMessageW, WM_HOTKEY, WM_QUIT,
};

const HOTKEY_ID: i32 = 1;
const VK_P: u32 = 0x50;

pub struct HotkeyHandle {
    thread_id: u32,
    pub registered: bool,
    pub error: Option<String>,
    thread: Mutex<Option<std::thread::JoinHandle<()>>>,
}

impl HotkeyHandle {
    pub fn start(on_trigger: Arc<dyn Fn() + Send + Sync>) -> Self {
        let (tx, rx) = mpsc::channel::<(u32, Result<(), String>)>();

        let join = std::thread::Builder::new()
            .name("touch-deck-hotkey".to_string())
            .spawn(move || {
                // SAFETY: Calling Win32 thread ID + hotkey registration on this thread.
                let tid = unsafe { GetCurrentThreadId() };
                let reg = unsafe {
                    RegisterHotKey(
                        None,
                        HOTKEY_ID,
                        MOD_CONTROL | MOD_ALT | MOD_SHIFT | MOD_NOREPEAT,
                        VK_P,
                    )
                };
                if let Err(err) = reg {
                    let _ = tx.send((
                        tid,
                        Err(format!(
                            "Could not register Ctrl+Alt+Shift+P (another app may be using it): {err}"
                        )),
                    ));
                    return;
                }
                let _ = tx.send((tid, Ok(())));

                let mut msg = MSG::default();
                loop {
                    // SAFETY: Standard Win32 message pump for this thread's hotkey queue.
                    let ret = unsafe { GetMessageW(&mut msg, None, 0, 0) };
                    if ret.0 <= 0 {
                        break;
                    }
                    if msg.message == WM_HOTKEY && msg.wParam.0 == HOTKEY_ID as usize {
                        on_trigger();
                    }
                }
                unsafe {
                    let _ = UnregisterHotKey(None, HOTKEY_ID);
                }
            })
            .expect("failed to spawn hotkey thread");

        let (thread_id, result) = rx
            .recv()
            .unwrap_or((0, Err("Hotkey thread failed to start".to_string())));

        match result {
            Ok(()) => Self {
                thread_id,
                registered: true,
                error: None,
                thread: Mutex::new(Some(join)),
            },
            Err(e) => {
                let _ = join.join();
                Self {
                    thread_id: 0,
                    registered: false,
                    error: Some(e),
                    thread: Mutex::new(None),
                }
            }
        }
    }

    pub fn stop(&self) {
        if self.thread_id != 0 {
            // SAFETY: Posting WM_QUIT to our own hotkey thread shuts down GetMessageW.
            unsafe {
                let _ = PostThreadMessageW(
                    self.thread_id,
                    WM_QUIT,
                    windows::Win32::Foundation::WPARAM(0),
                    windows::Win32::Foundation::LPARAM(0),
                );
            }
        }
        if let Ok(mut guard) = self.thread.lock()
            && let Some(join) = guard.take()
        {
            let _ = join.join();
        }
    }
}

impl Drop for HotkeyHandle {
    fn drop(&mut self) {
        self.stop();
    }
}
