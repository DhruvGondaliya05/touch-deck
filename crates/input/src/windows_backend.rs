//! Windows `SendInput` backend.
//!
//! Tracks held mouse buttons and held keyboard keys so `release_all()`
//! guarantees nothing stays stuck when a connection drops, times out, or is
//! paused. Never logs typed text or keys.

use crate::{InputBackend, InputKey, InputMediaKey, InputMouseButton};
use std::collections::HashSet;
use windows::Win32::UI::Input::KeyboardAndMouse::{
    INPUT, INPUT_0, INPUT_KEYBOARD, INPUT_MOUSE, KEYBDINPUT, KEYEVENTF_KEYUP, KEYEVENTF_UNICODE,
    MOUSE_EVENT_FLAGS, MOUSEEVENTF_HWHEEL, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP,
    MOUSEEVENTF_MOVE, MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_RIGHTUP, MOUSEEVENTF_WHEEL, MOUSEINPUT,
    SendInput, VIRTUAL_KEY, VK_BACK, VK_CONTROL, VK_DELETE, VK_DOWN, VK_END, VK_ESCAPE, VK_F1,
    VK_F2, VK_F3, VK_F4, VK_F5, VK_F6, VK_F7, VK_F8, VK_F9, VK_F10, VK_F11, VK_F12, VK_HOME,
    VK_LEFT, VK_LWIN, VK_MEDIA_NEXT_TRACK, VK_MEDIA_PLAY_PAUSE, VK_MEDIA_PREV_TRACK, VK_MENU,
    VK_NEXT, VK_OEM_1, VK_OEM_2, VK_OEM_3, VK_OEM_4, VK_OEM_5, VK_OEM_6, VK_OEM_7, VK_OEM_COMMA,
    VK_OEM_MINUS, VK_OEM_PERIOD, VK_OEM_PLUS, VK_PRIOR, VK_RETURN, VK_RIGHT, VK_SHIFT, VK_SPACE,
    VK_TAB, VK_UP, VK_VOLUME_DOWN, VK_VOLUME_MUTE, VK_VOLUME_UP,
};

#[derive(Debug, Default)]
pub struct WindowsInputBackend {
    held_left: bool,
    held_right: bool,
    held_keys: HashSet<InputKey>,
}

impl WindowsInputBackend {
    pub fn new() -> Self {
        Self::default()
    }

    #[inline]
    fn mouse_input(dx: i32, dy: i32, mouse_data: i32, flags: MOUSE_EVENT_FLAGS) -> INPUT {
        INPUT {
            r#type: INPUT_MOUSE,
            Anonymous: INPUT_0 {
                mi: MOUSEINPUT {
                    dx,
                    dy,
                    mouseData: mouse_data as u32,
                    dwFlags: flags,
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        }
    }

    #[inline]
    fn vk_input(vk: VIRTUAL_KEY, down: bool) -> INPUT {
        let flags = if down {
            Default::default()
        } else {
            KEYEVENTF_KEYUP
        };
        INPUT {
            r#type: INPUT_KEYBOARD,
            Anonymous: INPUT_0 {
                ki: KEYBDINPUT {
                    wVk: vk,
                    wScan: 0,
                    dwFlags: flags,
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        }
    }

    #[inline]
    fn unicode_input(unit: u16, down: bool) -> INPUT {
        let flags = if down {
            KEYEVENTF_UNICODE
        } else {
            KEYEVENTF_UNICODE | KEYEVENTF_KEYUP
        };
        INPUT {
            r#type: INPUT_KEYBOARD,
            Anonymous: INPUT_0 {
                ki: KEYBDINPUT {
                    wVk: VIRTUAL_KEY(0),
                    wScan: unit,
                    dwFlags: flags,
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        }
    }

    #[inline]
    fn send_batch(inputs: &[INPUT]) {
        if inputs.is_empty() {
            return;
        }
        // SAFETY: `inputs` is a valid slice of initialized `INPUT` structs
        // whose `r#type` matches the initialized union field.
        unsafe {
            let _ = SendInput(inputs, std::mem::size_of::<INPUT>() as i32);
        }
    }

    fn map_vk(key: InputKey) -> VIRTUAL_KEY {
        match key {
            InputKey::Ctrl => VK_CONTROL,
            InputKey::Shift => VK_SHIFT,
            InputKey::Alt => VK_MENU,
            InputKey::Win => VK_LWIN,
            InputKey::Enter => VK_RETURN,
            InputKey::Backspace => VK_BACK,
            InputKey::Tab => VK_TAB,
            InputKey::Escape => VK_ESCAPE,
            InputKey::Delete => VK_DELETE,
            InputKey::Space => VK_SPACE,
            InputKey::Home => VK_HOME,
            InputKey::End => VK_END,
            InputKey::PageUp => VK_PRIOR,
            InputKey::PageDown => VK_NEXT,
            InputKey::ArrowLeft => VK_LEFT,
            InputKey::ArrowRight => VK_RIGHT,
            InputKey::ArrowUp => VK_UP,
            InputKey::ArrowDown => VK_DOWN,
            InputKey::KeyA => VIRTUAL_KEY(0x41),
            InputKey::KeyB => VIRTUAL_KEY(0x42),
            InputKey::KeyC => VIRTUAL_KEY(0x43),
            InputKey::KeyD => VIRTUAL_KEY(0x44),
            InputKey::KeyE => VIRTUAL_KEY(0x45),
            InputKey::KeyF => VIRTUAL_KEY(0x46),
            InputKey::KeyG => VIRTUAL_KEY(0x47),
            InputKey::KeyH => VIRTUAL_KEY(0x48),
            InputKey::KeyI => VIRTUAL_KEY(0x49),
            InputKey::KeyJ => VIRTUAL_KEY(0x4A),
            InputKey::KeyK => VIRTUAL_KEY(0x4B),
            InputKey::KeyL => VIRTUAL_KEY(0x4C),
            InputKey::KeyM => VIRTUAL_KEY(0x4D),
            InputKey::KeyN => VIRTUAL_KEY(0x4E),
            InputKey::KeyO => VIRTUAL_KEY(0x4F),
            InputKey::KeyP => VIRTUAL_KEY(0x50),
            InputKey::KeyQ => VIRTUAL_KEY(0x51),
            InputKey::KeyR => VIRTUAL_KEY(0x52),
            InputKey::KeyS => VIRTUAL_KEY(0x53),
            InputKey::KeyT => VIRTUAL_KEY(0x54),
            InputKey::KeyU => VIRTUAL_KEY(0x55),
            InputKey::KeyV => VIRTUAL_KEY(0x56),
            InputKey::KeyW => VIRTUAL_KEY(0x57),
            InputKey::KeyX => VIRTUAL_KEY(0x58),
            InputKey::KeyY => VIRTUAL_KEY(0x59),
            InputKey::KeyZ => VIRTUAL_KEY(0x5A),
            InputKey::Digit0 => VIRTUAL_KEY(0x30),
            InputKey::Digit1 => VIRTUAL_KEY(0x31),
            InputKey::Digit2 => VIRTUAL_KEY(0x32),
            InputKey::Digit3 => VIRTUAL_KEY(0x33),
            InputKey::Digit4 => VIRTUAL_KEY(0x34),
            InputKey::Digit5 => VIRTUAL_KEY(0x35),
            InputKey::Digit6 => VIRTUAL_KEY(0x36),
            InputKey::Digit7 => VIRTUAL_KEY(0x37),
            InputKey::Digit8 => VIRTUAL_KEY(0x38),
            InputKey::Digit9 => VIRTUAL_KEY(0x39),
            InputKey::F1 => VK_F1,
            InputKey::F2 => VK_F2,
            InputKey::F3 => VK_F3,
            InputKey::F4 => VK_F4,
            InputKey::F5 => VK_F5,
            InputKey::F6 => VK_F6,
            InputKey::F7 => VK_F7,
            InputKey::F8 => VK_F8,
            InputKey::F9 => VK_F9,
            InputKey::F10 => VK_F10,
            InputKey::F11 => VK_F11,
            InputKey::F12 => VK_F12,
            InputKey::Minus => VK_OEM_MINUS,
            InputKey::Equal => VK_OEM_PLUS,
            InputKey::BracketLeft => VK_OEM_4,
            InputKey::BracketRight => VK_OEM_6,
            InputKey::Backslash => VK_OEM_5,
            InputKey::Semicolon => VK_OEM_1,
            InputKey::Quote => VK_OEM_7,
            InputKey::Comma => VK_OEM_COMMA,
            InputKey::Period => VK_OEM_PERIOD,
            InputKey::Slash => VK_OEM_2,
            InputKey::Backquote => VK_OEM_3,
        }
    }
}

impl InputBackend for WindowsInputBackend {
    #[inline]
    fn move_pointer(&mut self, dx: i32, dy: i32) {
        if dx == 0 && dy == 0 {
            return;
        }
        Self::send_batch(&[Self::mouse_input(dx, dy, 0, MOUSEEVENTF_MOVE)]);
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
        Self::send_batch(&[Self::mouse_input(0, 0, 0, flags)]);
    }

    #[inline]
    fn scroll(&mut self, dx: i32, dy: i32) {
        let mut batch = [Self::mouse_input(0, 0, 0, MOUSEEVENTF_WHEEL); 2];
        let mut len = 0;
        if dy != 0 {
            batch[len] = Self::mouse_input(0, 0, dy, MOUSEEVENTF_WHEEL);
            len += 1;
        }
        if dx != 0 {
            batch[len] = Self::mouse_input(0, 0, dx, MOUSEEVENTF_HWHEEL);
            len += 1;
        }
        Self::send_batch(&batch[..len]);
    }

    fn zoom(&mut self, delta: i16) {
        if delta == 0 {
            return;
        }
        let ctrl_already_held = self.held_keys.contains(&InputKey::Ctrl);
        if ctrl_already_held {
            Self::send_batch(&[Self::mouse_input(0, 0, i32::from(delta), MOUSEEVENTF_WHEEL)]);
        } else {
            Self::send_batch(&[
                Self::vk_input(VK_CONTROL, true),
                Self::mouse_input(0, 0, i32::from(delta), MOUSEEVENTF_WHEEL),
                Self::vk_input(VK_CONTROL, false),
            ]);
        }
    }

    fn set_key(&mut self, key: InputKey, down: bool) {
        if down {
            self.held_keys.insert(key);
        } else {
            self.held_keys.remove(&key);
        }
        Self::send_batch(&[Self::vk_input(Self::map_vk(key), down)]);
    }

    fn type_unicode(&mut self, text: &str) {
        let mut batch = Vec::with_capacity(text.len() * 2);
        for ch in text.chars() {
            if ch == '\r' {
                continue;
            }
            if ch == '\n' {
                batch.push(Self::vk_input(VK_RETURN, true));
                batch.push(Self::vk_input(VK_RETURN, false));
                continue;
            }
            let mut utf16 = [0u16; 2];
            for &mut unit in ch.encode_utf16(&mut utf16) {
                batch.push(Self::unicode_input(unit, true));
                batch.push(Self::unicode_input(unit, false));
            }
        }
        Self::send_batch(&batch);
    }

    fn media_key(&mut self, action: InputMediaKey) {
        let vk = match action {
            InputMediaKey::PlayPause => VK_MEDIA_PLAY_PAUSE,
            InputMediaKey::Next => VK_MEDIA_NEXT_TRACK,
            InputMediaKey::Previous => VK_MEDIA_PREV_TRACK,
            InputMediaKey::VolumeDown => VK_VOLUME_DOWN,
            InputMediaKey::VolumeUp => VK_VOLUME_UP,
            InputMediaKey::Mute => VK_VOLUME_MUTE,
        };
        Self::send_batch(&[Self::vk_input(vk, true), Self::vk_input(vk, false)]);
    }

    fn release_all(&mut self) {
        let mut batch = Vec::new();
        if self.held_left {
            self.held_left = false;
            batch.push(Self::mouse_input(0, 0, 0, MOUSEEVENTF_LEFTUP));
        }
        if self.held_right {
            self.held_right = false;
            batch.push(Self::mouse_input(0, 0, 0, MOUSEEVENTF_RIGHTUP));
        }
        let mut keys: Vec<InputKey> = self.held_keys.drain().collect();
        // Release regular keys before modifiers (Ctrl/Shift/Alt/Win) so shortcuts exit cleanly.
        keys.sort_by_key(|k| {
            matches!(
                k,
                InputKey::Ctrl | InputKey::Shift | InputKey::Alt | InputKey::Win
            )
        });
        for k in keys {
            batch.push(Self::vk_input(Self::map_vk(k), false));
        }
        Self::send_batch(&batch);
    }
}

impl Drop for WindowsInputBackend {
    fn drop(&mut self) {
        self.release_all();
    }
}
