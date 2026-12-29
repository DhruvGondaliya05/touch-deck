//! Windows `SendInput` backend.
//!
//! Tracks held mouse buttons so `release_all()` guarantees no button stays
//! stuck when a connection drops, times out, or is paused. Never logs input.

use crate::{InputBackend, InputMouseButton};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    INPUT, INPUT_0, INPUT_MOUSE, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP, MOUSEEVENTF_MOVE,
    MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP, MOUSEINPUT, SendInput,
};

#[derive(Debug, Default)]
pub struct WindowsInputBackend {
    held_left: bool,
    held_right: bool,
}

impl WindowsInputBackend {
    pub fn new() -> Self {
        Self::default()
    }

    #[inline]
    fn send_mouse(
        dx: i32,
        dy: i32,
        flags: windows::Win32::UI::Input::KeyboardAndMouse::MOUSE_EVENT_FLAGS,
    ) {
        let input = [INPUT {
            r#type: INPUT_MOUSE,
            Anonymous: INPUT_0 {
                mi: MOUSEINPUT {
                    dx,
                    dy,
                    mouseData: 0,
                    dwFlags: flags,
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        }];
        // SAFETY: `input` is a valid single-element slice of properly initialized
        // `INPUT` structs with `r#type == INPUT_MOUSE` matching union arm `mi`.
        unsafe {
            let _ = SendInput(&input, std::mem::size_of::<INPUT>() as i32);
        }
    }
}

impl InputBackend for WindowsInputBackend {
    #[inline]
    fn move_pointer(&mut self, dx: i32, dy: i32) {
        if dx == 0 && dy == 0 {
            return;
        }
        Self::send_mouse(dx, dy, MOUSEEVENTF_MOVE);
    }

    fn set_mouse_button(&mut self, button: InputMouseButton, down: bool) {
        let flags = match (button, down) {
            (InputMouseButton::Left, true) => {
                self.held_left = true;
                MOUSEEVENTF_LEFTDOWN
            }
            (InputMouseButton::Left, false) => {
                self.held_left = false;
                MOUSEEVENTF_LEFTUP
            }
            (InputMouseButton::Right, true) => {
                self.held_right = true;
                MOUSEEVENTF_RIGHTDOWN
            }
            (InputMouseButton::Right, false) => {
                self.held_right = false;
                MOUSEEVENTF_RIGHTUP
            }
        };
        Self::send_mouse(0, 0, flags);
    }

    fn release_all(&mut self) {
        if self.held_left {
            self.held_left = false;
            Self::send_mouse(0, 0, MOUSEEVENTF_LEFTUP);
        }
        if self.held_right {
            self.held_right = false;
            Self::send_mouse(0, 0, MOUSEEVENTF_RIGHTUP);
        }
    }
}

impl Drop for WindowsInputBackend {
    fn drop(&mut self) {
        self.release_all();
    }
}
