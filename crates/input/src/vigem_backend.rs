//! Windows virtual Xbox 360 backend powered by `vigem-rust` (ViGEmBus v1.22.0).
//!
//! Lazily connects to the ViGEmBus driver on first active gamepad input so no
//! phantom controller appears while only Trackpad/Decks/Blender are used.
//! Unplugs cleanly on `reset()` or drop so buttons never stay stuck.

use crate::gamepad::{GamepadBackend, GamepadDriverStatus, GamepadState, RumbleState, gp_btn};
use std::time::{Duration, Instant};
use vigem_rust::{
    Client, ClientError, NotificationReceiver, Ready, TargetHandle, X360Button, X360Notification,
    X360Report, Xbox360,
};

const RETRY_COOLDOWN: Duration = Duration::from_secs(3);

/// Adapter over the Microsoft-signed ViGEmBus v1.22.0 driver.
pub struct VigemGamepadBackend {
    client: Option<Client>,
    target: Option<TargetHandle<Xbox360, Ready>>,
    rumble_rx: Option<NotificationReceiver<X360Notification>>,
    status: GamepadDriverStatus,
    last_connect_attempt: Option<Instant>,
}

impl Default for VigemGamepadBackend {
    fn default() -> Self {
        Self::new()
    }
}

impl VigemGamepadBackend {
    pub fn new() -> Self {
        let mut me = Self {
            client: None,
            target: None,
            rumble_rx: None,
            status: GamepadDriverStatus::Standby,
            last_connect_attempt: None,
        };
        me.probe_driver();
        me
    }

    fn probe_driver(&mut self) {
        self.last_connect_attempt = Some(Instant::now());
        match Client::connect() {
            Ok(client) => {
                self.client = Some(client);
                self.status = GamepadDriverStatus::Standby;
            }
            Err(err) => {
                self.client = None;
                self.target = None;
                self.rumble_rx = None;
                self.status = classify_error(&err);
            }
        }
    }

    fn ensure_plugged(&mut self) -> bool {
        if self.target.is_some() {
            return true;
        }
        if self.client.is_none() {
            let cooldown_ok = self
                .last_connect_attempt
                .map(|t| t.elapsed() >= RETRY_COOLDOWN)
                .unwrap_or(true);
            if !cooldown_ok {
                return false;
            }
            self.probe_driver();
        }
        let Some(ref client) = self.client else {
            return false;
        };
        match client
            .new_x360_target()
            .plug()
            .and_then(|pending| pending.wait_for_ready())
        {
            Ok(pad) => {
                self.rumble_rx = pad.register_notification().ok();
                self.target = Some(pad);
                self.status = GamepadDriverStatus::Ready;
                true
            }
            Err(err) => {
                self.target = None;
                self.rumble_rx = None;
                self.status = classify_error(&err);
                false
            }
        }
    }
}

fn classify_error(err: &ClientError) -> GamepadDriverStatus {
    let msg = err.to_string();
    let lower = msg.to_ascii_lowercase();
    if lower.contains("not found")
        || lower.contains("bus not found")
        || lower.contains("missing")
        || lower.contains("unavailable")
        || lower.contains("no such file")
    {
        GamepadDriverStatus::DriverMissing
    } else {
        GamepadDriverStatus::Error(msg)
    }
}

fn to_x360_report(state: GamepadState) -> X360Report {
    let mut buttons = X360Button::empty();
    let map = [
        (gp_btn::DPAD_UP, X360Button::DPAD_UP),
        (gp_btn::DPAD_DOWN, X360Button::DPAD_DOWN),
        (gp_btn::DPAD_LEFT, X360Button::DPAD_LEFT),
        (gp_btn::DPAD_RIGHT, X360Button::DPAD_RIGHT),
        (gp_btn::START, X360Button::START),
        (gp_btn::BACK, X360Button::BACK),
        (gp_btn::LEFT_THUMB, X360Button::LEFT_THUMB),
        (gp_btn::RIGHT_THUMB, X360Button::RIGHT_THUMB),
        (gp_btn::LEFT_SHOULDER, X360Button::LEFT_SHOULDER),
        (gp_btn::RIGHT_SHOULDER, X360Button::RIGHT_SHOULDER),
        (gp_btn::GUIDE, X360Button::GUIDE),
        (gp_btn::A, X360Button::A),
        (gp_btn::B, X360Button::B),
        (gp_btn::X, X360Button::X),
        (gp_btn::Y, X360Button::Y),
    ];
    for (mask, flag) in map {
        if (state.buttons & mask) != 0 {
            buttons.insert(flag);
        }
    }
    X360Report {
        buttons,
        left_trigger: state.left_trigger,
        right_trigger: state.right_trigger,
        thumb_lx: state.left_x,
        thumb_ly: state.left_y,
        thumb_rx: state.right_x,
        thumb_ry: state.right_y,
    }
}

impl GamepadBackend for VigemGamepadBackend {
    fn driver_name(&self) -> &'static str {
        "ViGEmBus v1.22 (Xbox 360)"
    }

    fn status(&self) -> GamepadDriverStatus {
        self.status.clone()
    }

    fn is_active(&self) -> bool {
        self.target.is_some()
    }

    fn set_state(&mut self, state: GamepadState) {
        if state.is_neutral() && self.target.is_none() {
            return;
        }
        if !self.ensure_plugged() {
            return;
        }
        if let Some(ref pad) = self.target
            && let Err(err) = pad.update(&to_x360_report(state))
        {
            self.status = classify_error(&err);
            self.rumble_rx = None;
            self.target = None;
        }
    }

    fn poll_rumble(&mut self) -> Option<RumbleState> {
        let rx = self.rumble_rx.as_ref()?;
        let mut latest = None;
        while let Ok(note) = rx.try_recv() {
            latest = Some(RumbleState {
                large_motor: note.large_motor,
                small_motor: note.small_motor,
            });
        }
        latest
    }

    fn reset(&mut self) {
        if let Some(pad) = self.target.take() {
            let _ = pad.update(&X360Report::default());
            drop(pad);
        }
        self.rumble_rx = None;
        if self.client.is_some() {
            self.status = GamepadDriverStatus::Standby;
        }
    }

    fn refresh_status(&mut self) -> GamepadDriverStatus {
        if self.target.is_some() {
            return GamepadDriverStatus::Ready;
        }
        self.probe_driver();
        self.status.clone()
    }
}

impl Drop for VigemGamepadBackend {
    fn drop(&mut self) {
        self.reset();
    }
}
