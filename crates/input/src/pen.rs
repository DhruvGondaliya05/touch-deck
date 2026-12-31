//! Platform-independent synthetic pen (Windows Ink `PT_PEN`) backend for
//! Touch Deck Drawing Tablet (Milestone 12a experiment gate).
//!
//! Automated tests always use [`FakePenBackend`] so they never inject real
//! pointer strokes into the desktop.

use serde::{Deserialize, Serialize};

pub const PEN_MAX_PRESSURE: u32 = 1024;
pub const PEN_MIN_TILT: i32 = -90;
pub const PEN_MAX_TILT: i32 = 90;

/// Normalized single-pen state (clamped before reaching any OS backend).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct PenState {
    pub in_range: bool,
    pub in_contact: bool,
    pub barrel: bool,
    pub eraser: bool,
    pub x_px: i32,
    pub y_px: i32,
    pub pressure: u16,
    pub tilt_x: i8,
    pub tilt_y: i8,
}

impl PenState {
    /// Returns a safe clamped copy enforcing Win32 `POINTER_PEN_INFO` bounds.
    pub fn clamped(self) -> Self {
        Self {
            in_range: self.in_range || self.in_contact,
            in_contact: self.in_contact,
            barrel: self.barrel,
            eraser: self.eraser,
            x_px: self.x_px,
            y_px: self.y_px,
            pressure: self.pressure.min(PEN_MAX_PRESSURE as u16),
            tilt_x: self.tilt_x.clamp(PEN_MIN_TILT as i8, PEN_MAX_TILT as i8),
            tilt_y: self.tilt_y.clamp(PEN_MIN_TILT as i8, PEN_MAX_TILT as i8),
        }
    }
}

/// Which screen region the phone drawing surface maps onto.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PenRegionMode {
    #[default]
    PrimaryMonitor,
    FullDesktop,
}

impl PenRegionMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::PrimaryMonitor => "primaryMonitor",
            Self::FullDesktop => "fullDesktop",
        }
    }

    pub fn from_code(s: &str) -> Self {
        match s {
            "fullDesktop" => Self::FullDesktop,
            _ => Self::PrimaryMonitor,
        }
    }
}

/// Screen pixel bounds for mapping normalized pen coordinates.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ScreenRect {
    pub left: i32,
    pub top: i32,
    pub width: i32,
    pub height: i32,
}

impl ScreenRect {
    pub fn aspect(self) -> f32 {
        (self.width.max(1) as f32) / (self.height.max(1) as f32)
    }
}

/// Maps normalized `(0..=65535)` pen coordinates into screen pixel coordinates.
/// When `lock_aspect` is true and `canvas_aspect` differs from the target
/// monitor aspect ratio, coordinates fit inside the centered inscribed rect so
/// circles stay round (no horizontal/vertical stretching).
pub fn map_pen_to_pixels(
    x_u16: u16,
    y_u16: u16,
    region: ScreenRect,
    canvas_aspect: f32,
    lock_aspect: bool,
) -> (i32, i32) {
    let w = region.width.max(1);
    let h = region.height.max(1);
    let nx = f32::from(x_u16) / 65535.0;
    let ny = f32::from(y_u16) / 65535.0;

    if !lock_aspect || canvas_aspect <= 0.1 {
        let px = region.left + (nx * (w - 1) as f32).round() as i32;
        let py = region.top + (ny * (h - 1) as f32).round() as i32;
        return (
            px.clamp(region.left, region.left + w - 1),
            py.clamp(region.top, region.top + h - 1),
        );
    }

    let target_aspect = region.aspect();
    let (draw_w, draw_h, off_x, off_y) = if canvas_aspect > target_aspect {
        // Canvas is wider than monitor: fit full height, pillarbox horizontally.
        let inner_w = target_aspect / canvas_aspect;
        (inner_w, 1.0, (1.0 - inner_w) * 0.5, 0.0)
    } else {
        // Canvas is taller than monitor: fit full width, letterbox vertically.
        let inner_h = canvas_aspect / target_aspect;
        (1.0, inner_h, 0.0, (1.0 - inner_h) * 0.5)
    };

    let ux = ((nx - off_x) / draw_w).clamp(0.0, 1.0);
    let uy = ((ny - off_y) / draw_h).clamp(0.0, 1.0);
    let px = region.left + (ux * (w - 1) as f32).round() as i32;
    let py = region.top + (uy * (h - 1) as f32).round() as i32;
    (
        px.clamp(region.left, region.left + w - 1),
        py.clamp(region.top, region.top + h - 1),
    )
}

/// Abstract synthetic pen injection interface.
pub trait PenBackend: Send {
    fn backend_name(&self) -> &'static str;
    fn region_rect(&self, mode: PenRegionMode) -> ScreenRect;
    fn apply(&mut self, state: PenState) -> Result<(), String>;
    fn reset(&mut self);
}

/// Safe no-op backend for non-Windows targets or disabled mode.
#[derive(Debug, Default)]
pub struct NoopPenBackend;

impl PenBackend for NoopPenBackend {
    fn backend_name(&self) -> &'static str {
        "NoopPenBackend"
    }

    fn region_rect(&self, _mode: PenRegionMode) -> ScreenRect {
        ScreenRect {
            left: 0,
            top: 0,
            width: 1920,
            height: 1080,
        }
    }

    fn apply(&mut self, _state: PenState) -> Result<(), String> {
        Ok(())
    }

    fn reset(&mut self) {}
}

/// Measured result returned by the Phase 12a Windows Ink `PT_PEN` self-test.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PenTestReport {
    pub ok: bool,
    pub api_name: String,
    pub frames_sent: usize,
    pub avg_inject_us: u64,
    pub start_pressure: u32,
    pub peak_pressure: u32,
    pub end_pressure: u32,
    pub screen_width: i32,
    pub screen_height: i32,
    pub error: Option<String>,
}

/// Pure in-memory backend verifying contact-up safety and clamping in tests.
#[derive(Debug, Default)]
pub struct FakePenBackend {
    pub states: Vec<PenState>,
    pub was_in_contact: bool,
    pub reset_count: usize,
    pub forced_up_on_reset: usize,
}

impl PenBackend for FakePenBackend {
    fn backend_name(&self) -> &'static str {
        "FakePenBackend"
    }

    fn region_rect(&self, mode: PenRegionMode) -> ScreenRect {
        match mode {
            PenRegionMode::PrimaryMonitor => ScreenRect {
                left: 0,
                top: 0,
                width: 1920,
                height: 1080,
            },
            PenRegionMode::FullDesktop => ScreenRect {
                left: -1920,
                top: 0,
                width: 3840,
                height: 1080,
            },
        }
    }

    fn apply(&mut self, state: PenState) -> Result<(), String> {
        let s = state.clamped();
        self.was_in_contact = s.in_contact;
        self.states.push(s);
        Ok(())
    }

    fn reset(&mut self) {
        self.reset_count += 1;
        if self.was_in_contact {
            self.forced_up_on_reset += 1;
            let last = self.states.last().copied().unwrap_or_default();
            self.states.push(PenState {
                in_range: false,
                in_contact: false,
                pressure: 0,
                ..last
            });
            self.was_in_contact = false;
        }
    }
}

#[cfg(windows)]
mod win_impl {
    use super::{PenBackend, PenState, PenTestReport};
    use std::time::{Duration, Instant};
    use windows::Win32::Foundation::POINT;
    use windows::Win32::UI::Controls::{
        CreateSyntheticPointerDevice, DestroySyntheticPointerDevice, HSYNTHETICPOINTERDEVICE,
        POINTER_FEEDBACK_DEFAULT, POINTER_TYPE_INFO, POINTER_TYPE_INFO_0,
    };
    use windows::Win32::UI::Input::Pointer::{
        InjectSyntheticPointerInput, POINTER_FLAG_DOWN, POINTER_FLAG_INCONTACT,
        POINTER_FLAG_INRANGE, POINTER_FLAG_PRIMARY, POINTER_FLAG_UP, POINTER_FLAG_UPDATE,
        POINTER_INFO, POINTER_PEN_INFO,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        GetSystemMetrics, PT_PEN, SM_CXSCREEN, SM_CXVIRTUALSCREEN, SM_CYSCREEN, SM_CYVIRTUALSCREEN,
        SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN,
    };

    const PEN_FLAG_BARREL: u32 = 0x0001;
    const PEN_FLAG_INVERTED: u32 = 0x0002;
    const PEN_FLAG_ERASER: u32 = 0x0004;
    const PEN_MASK_PRESSURE: u32 = 0x0001;
    const PEN_MASK_TILT_X: u32 = 0x0004;
    const PEN_MASK_TILT_Y: u32 = 0x0008;

    /// Synthetic Windows Ink pen device (`PT_PEN`, zero kernel driver required
    /// on Windows 10/11). Always emits `POINTER_FLAG_UP` before destroying.
    pub struct WindowsPenBackend {
        handle: Option<HSYNTHETICPOINTERDEVICE>,
        was_in_range: bool,
        was_in_contact: bool,
        last_x: i32,
        last_y: i32,
    }

    // Win32 synthetic pointer handles are safe to move across threads when
    // serialized through `&mut self` (e.g., behind a Mutex).
    unsafe impl Send for WindowsPenBackend {}

    impl Default for WindowsPenBackend {
        fn default() -> Self {
            Self::new()
        }
    }

    impl WindowsPenBackend {
        pub fn new() -> Self {
            Self {
                handle: None,
                was_in_range: false,
                was_in_contact: false,
                last_x: 0,
                last_y: 0,
            }
        }

        fn ensure_device(&mut self) -> Result<HSYNTHETICPOINTERDEVICE, String> {
            if let Some(h) = self.handle {
                return Ok(h);
            }
            let h = unsafe { CreateSyntheticPointerDevice(PT_PEN, 1, POINTER_FEEDBACK_DEFAULT) }
                .map_err(|e| format!("CreateSyntheticPointerDevice(PT_PEN) failed: {e}"))?;
            self.handle = Some(h);
            Ok(h)
        }

        fn inject_raw(
            &self,
            handle: HSYNTHETICPOINTERDEVICE,
            info: POINTER_PEN_INFO,
        ) -> Result<(), String> {
            let pti = POINTER_TYPE_INFO {
                r#type: PT_PEN,
                Anonymous: POINTER_TYPE_INFO_0 { penInfo: info },
            };
            unsafe { InjectSyntheticPointerInput(handle, &[pti]) }
                .map_err(|e| format!("InjectSyntheticPointerInput failed: {e}"))
        }

        fn build_pen_info(
            &self,
            s: PenState,
            pointer_flags: windows::Win32::UI::Input::Pointer::POINTER_FLAGS,
        ) -> POINTER_PEN_INFO {
            let mut pen_flags = 0u32;
            if s.barrel {
                pen_flags |= PEN_FLAG_BARREL;
            }
            if s.eraser {
                pen_flags |= PEN_FLAG_INVERTED | PEN_FLAG_ERASER;
            }
            POINTER_PEN_INFO {
                pointerInfo: POINTER_INFO {
                    pointerType: PT_PEN,
                    pointerId: 1,
                    pointerFlags: pointer_flags,
                    ptPixelLocation: POINT {
                        x: s.x_px,
                        y: s.y_px,
                    },
                    ..Default::default()
                },
                penFlags: pen_flags,
                penMask: PEN_MASK_PRESSURE | PEN_MASK_TILT_X | PEN_MASK_TILT_Y,
                pressure: u32::from(s.pressure),
                rotation: 0,
                tiltX: i32::from(s.tilt_x),
                tiltY: i32::from(s.tilt_y),
            }
        }
    }

    impl PenBackend for WindowsPenBackend {
        fn backend_name(&self) -> &'static str {
            "Windows Ink Synthetic Pen (PT_PEN)"
        }

        fn region_rect(&self, mode: super::PenRegionMode) -> super::ScreenRect {
            match mode {
                super::PenRegionMode::PrimaryMonitor => super::ScreenRect {
                    left: 0,
                    top: 0,
                    width: unsafe { GetSystemMetrics(SM_CXSCREEN) }.max(1),
                    height: unsafe { GetSystemMetrics(SM_CYSCREEN) }.max(1),
                },
                super::PenRegionMode::FullDesktop => super::ScreenRect {
                    left: unsafe { GetSystemMetrics(SM_XVIRTUALSCREEN) },
                    top: unsafe { GetSystemMetrics(SM_YVIRTUALSCREEN) },
                    width: unsafe { GetSystemMetrics(SM_CXVIRTUALSCREEN) }.max(1),
                    height: unsafe { GetSystemMetrics(SM_CYVIRTUALSCREEN) }.max(1),
                },
            }
        }

        fn apply(&mut self, state: PenState) -> Result<(), String> {
            let s = state.clamped();
            let handle = self.ensure_device()?;

            let mut flags = POINTER_FLAG_PRIMARY;
            if s.in_contact {
                flags |= POINTER_FLAG_INRANGE | POINTER_FLAG_INCONTACT;
                if !self.was_in_contact {
                    flags |= POINTER_FLAG_DOWN;
                } else {
                    flags |= POINTER_FLAG_UPDATE;
                }
            } else if self.was_in_contact {
                flags |= POINTER_FLAG_UP;
                if s.in_range {
                    flags |= POINTER_FLAG_INRANGE;
                }
            } else if s.in_range {
                flags |= POINTER_FLAG_INRANGE | POINTER_FLAG_UPDATE;
            } else if self.was_in_range {
                flags |= POINTER_FLAG_UPDATE;
            } else {
                return Ok(());
            }

            let info = self.build_pen_info(s, flags);
            self.inject_raw(handle, info)?;
            self.was_in_range = s.in_range;
            self.was_in_contact = s.in_contact;
            self.last_x = s.x_px;
            self.last_y = s.y_px;
            Ok(())
        }

        fn reset(&mut self) {
            if let Some(handle) = self.handle.take() {
                if self.was_in_contact || self.was_in_range {
                    let lift = PenState {
                        in_range: false,
                        in_contact: false,
                        x_px: self.last_x,
                        y_px: self.last_y,
                        pressure: 0,
                        ..Default::default()
                    };
                    let flags = if self.was_in_contact {
                        POINTER_FLAG_PRIMARY | POINTER_FLAG_UP
                    } else {
                        POINTER_FLAG_PRIMARY | POINTER_FLAG_UPDATE
                    };
                    let info = self.build_pen_info(lift, flags);
                    let _ = self.inject_raw(handle, info);
                }
                unsafe {
                    DestroySyntheticPointerDevice(handle);
                }
            }
            self.was_in_range = false;
            self.was_in_contact = false;
        }
    }

    impl Drop for WindowsPenBackend {
        fn drop(&mut self) {
            self.reset();
        }
    }

    /// Draws a smooth ~260 px horizontal tapered wave centered on the primary
    /// display (`pressure: 100 → 1024 → 100`) to test Windows Paint / Krita /
    /// Blender Sculpt pressure response in Phase 12a.
    pub fn run_tapered_pen_test() -> PenTestReport {
        let w = unsafe { GetSystemMetrics(SM_CXSCREEN) }.max(800);
        let h = unsafe { GetSystemMetrics(SM_CYSCREEN) }.max(600);
        let mut backend = WindowsPenBackend::new();

        let steps: usize = 60;
        let start_x = w / 2 - 130;
        let base_y = h / 2;
        let mut total_us = 0u64;
        let mut frames = 0usize;

        let hover = PenState {
            in_range: true,
            in_contact: false,
            x_px: start_x,
            y_px: base_y,
            pressure: 0,
            ..Default::default()
        };
        if let Err(err) = backend.apply(hover) {
            return PenTestReport {
                ok: false,
                api_name: backend.backend_name().to_string(),
                frames_sent: 0,
                avg_inject_us: 0,
                start_pressure: 100,
                peak_pressure: 1024,
                end_pressure: 100,
                screen_width: w,
                screen_height: h,
                error: Some(err),
            };
        }

        for i in 0..=steps {
            let t = i as f32 / steps as f32;
            let x = start_x + (t * 260.0).round() as i32;
            let y = base_y + ((t * std::f32::consts::TAU).sin() * 24.0).round() as i32;
            // Smooth bell taper: 100 → 1024 → 100
            let bell = (t * std::f32::consts::PI).sin();
            let pressure = (100.0 + bell * 924.0).round().clamp(100.0, 1024.0) as u16;
            let t0 = Instant::now();
            if let Err(err) = backend.apply(PenState {
                in_range: true,
                in_contact: true,
                x_px: x,
                y_px: y,
                pressure,
                tilt_x: 0,
                tilt_y: 0,
                ..Default::default()
            }) {
                backend.reset();
                return PenTestReport {
                    ok: false,
                    api_name: backend.backend_name().to_string(),
                    frames_sent: frames,
                    avg_inject_us: if frames > 0 {
                        total_us / frames as u64
                    } else {
                        0
                    },
                    start_pressure: 100,
                    peak_pressure: 1024,
                    end_pressure: 100,
                    screen_width: w,
                    screen_height: h,
                    error: Some(err),
                };
            }
            total_us += t0.elapsed().as_micros() as u64;
            frames += 1;
            std::thread::sleep(Duration::from_millis(8));
        }

        let lift_res = backend.apply(PenState {
            in_range: false,
            in_contact: false,
            x_px: start_x + 260,
            y_px: base_y,
            pressure: 0,
            ..Default::default()
        });
        backend.reset();

        PenTestReport {
            ok: lift_res.is_ok(),
            api_name: backend.backend_name().to_string(),
            frames_sent: frames,
            avg_inject_us: if frames > 0 {
                total_us / frames as u64
            } else {
                0
            },
            start_pressure: 100,
            peak_pressure: 1024,
            end_pressure: 100,
            screen_width: w,
            screen_height: h,
            error: lift_res.err(),
        }
    }
}

#[cfg(windows)]
pub use win_impl::{WindowsPenBackend, run_tapered_pen_test};

#[cfg(not(windows))]
pub fn run_tapered_pen_test() -> PenTestReport {
    PenTestReport {
        ok: false,
        api_name: "Unsupported OS".to_string(),
        frames_sent: 0,
        avg_inject_us: 0,
        start_pressure: 0,
        peak_pressure: 0,
        end_pressure: 0,
        screen_width: 0,
        screen_height: 0,
        error: Some("Synthetic pen injection is Windows-only.".to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fake_pen_clamps_values_and_lifts_on_reset() {
        let mut pen = FakePenBackend::default();
        pen.apply(PenState {
            in_range: false,
            in_contact: true,
            x_px: 100,
            y_px: 200,
            pressure: 5000,
            tilt_x: 120,
            tilt_y: -120,
            ..Default::default()
        })
        .unwrap();
        assert_eq!(pen.states.len(), 1);
        assert!(pen.states[0].in_range);
        assert_eq!(pen.states[0].pressure, 1024);
        assert_eq!(pen.states[0].tilt_x, 90);
        assert_eq!(pen.states[0].tilt_y, -90);

        pen.reset();
        assert_eq!(pen.reset_count, 1);
        assert_eq!(pen.forced_up_on_reset, 1);
        assert!(!pen.states.last().unwrap().in_contact);
        assert_eq!(pen.states.last().unwrap().pressure, 0);
    }

    #[test]
    fn region_mapping_respects_virtual_desktop_and_aspect_lock() {
        let primary = ScreenRect {
            left: 0,
            top: 0,
            width: 1920,
            height: 1080,
        };
        assert_eq!(map_pen_to_pixels(0, 0, primary, 16.0 / 9.0, true), (0, 0));
        assert_eq!(
            map_pen_to_pixels(65535, 65535, primary, 16.0 / 9.0, true),
            (1919, 1079)
        );
        // Wider phone canvas (20:9 vs 16:9) pillarboxes left/right symmetrically.
        let (left_edge_x, _) = map_pen_to_pixels(0, 32768, primary, 20.0 / 9.0, true);
        let (center_x, center_y) = map_pen_to_pixels(32768, 32768, primary, 20.0 / 9.0, true);
        assert_eq!(left_edge_x, 0);
        assert!((center_x - 960).abs() <= 1);
        assert!((center_y - 540).abs() <= 1);

        let dual = ScreenRect {
            left: -1920,
            top: 0,
            width: 3840,
            height: 1080,
        };
        assert_eq!(map_pen_to_pixels(0, 0, dual, 2.0, false), (-1920, 0));
        assert_eq!(
            map_pen_to_pixels(65535, 65535, dual, 2.0, false),
            (1919, 1079)
        );
    }
}
