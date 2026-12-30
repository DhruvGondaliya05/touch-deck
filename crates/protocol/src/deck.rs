//! Versioned deck schema, validation, security approval rules, and sanitized
//! phone sync payloads for Touch Deck (Milestone 5).
//!
//! Security rule: `exe_path` and `url` live strictly on the PC and are NEVER
//! sent over the wire to the phone.

use crate::codec::{MediaAction, VirtualKey};
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

pub const DECK_SCHEMA_VERSION: u16 = 1;
pub const DECK_GRID_COLS: u8 = 4;
pub const DECK_GRID_ROWS: u8 = 3;
pub const MAX_DECKS: usize = 24;
pub const MAX_CONTROLS_PER_DECK: usize = 32;
pub const MAX_SEQUENCE_STEPS: usize = 16;
pub const MAX_STEP_DELAY_MS: u16 = 500;
pub const MAX_DECK_SYNC_BYTES: usize = 64 * 1024;
pub const MAX_ID_LEN: usize = 32;
pub const MAX_LABEL_CHARS: usize = 32;
pub const MAX_DESC_CHARS: usize = 120;
pub const MAX_APP_MATCH_LEN: usize = 64;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ControlKind {
    Button,
    Toggle,
    Dial,
    Slider,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SequenceStep {
    #[serde(default)]
    pub mods: Vec<VirtualKey>,
    pub key: VirtualKey,
    #[serde(default)]
    pub delay_ms: u16,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "mode", rename_all = "snake_case")]
pub enum DialStepMode {
    ScrollVertical,
    Zoom,
    Volume,
    KeyPair {
        dec_mods: Vec<VirtualKey>,
        dec_key: VirtualKey,
        inc_mods: Vec<VirtualKey>,
        inc_key: VirtualKey,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum DeckAction {
    KeyCombo {
        #[serde(default)]
        mods: Vec<VirtualKey>,
        key: VirtualKey,
    },
    KeySequence {
        steps: Vec<SequenceStep>,
    },
    Media {
        action: MediaAction,
    },
    DialStep {
        step: DialStepMode,
        #[serde(default)]
        unit: String,
    },
    OpenApp {
        exe_path: String,
        display_name: String,
    },
    OpenUrl {
        url: String,
        display_name: String,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeckControl {
    pub id: String,
    pub label: String,
    #[serde(default)]
    pub description: String,
    pub kind: ControlKind,
    pub col: u8,
    pub row: u8,
    #[serde(default = "default_one")]
    pub col_span: u8,
    #[serde(default = "default_one")]
    pub row_span: u8,
    pub action: DeckAction,
}

fn default_one() -> u8 {
    1
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeckDefinition {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub app_match: Option<String>,
    #[serde(default)]
    pub auto_switch: bool,
    #[serde(default = "default_true")]
    pub approved: bool,
    pub controls: Vec<DeckControl>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeckBundle {
    pub schema_version: u16,
    pub default_deck_id: String,
    pub decks: Vec<DeckDefinition>,
}

/// Safe PC-side launch target executed only after owner approval.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum LaunchTarget {
    App { exe_path: String },
    Url { url: String },
}

/// Sanitized deck control sent to the phone over Stream C (never includes paths or URLs).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PhoneDeckControl {
    pub id: String,
    pub label: String,
    pub description: String,
    pub shortcut_label: String,
    pub action_kind: String,
    pub kind: ControlKind,
    pub col: u8,
    pub row: u8,
    pub col_span: u8,
    pub row_span: u8,
    pub unit: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PhoneDeckDefinition {
    pub id: String,
    pub name: String,
    pub app_match: Option<String>,
    pub auto_switch: bool,
    pub approved: bool,
    pub controls: Vec<PhoneDeckControl>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PhoneDeckBundle {
    pub schema_version: u16,
    pub default_deck_id: String,
    pub decks: Vec<PhoneDeckDefinition>,
}

/// Live state reported by the Blender 5.2 LTS add-on over the localhost bridge.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
pub struct BlenderStateInfo {
    pub connected: bool,
    #[serde(default)]
    pub version: String,
    #[serde(default)]
    pub mode: String,
    #[serde(default)]
    pub workspace: String,
    #[serde(default)]
    pub brush_size: i32,
    #[serde(default)]
    pub brush_strength: f32,
    #[serde(default)]
    pub symmetry_x: bool,
    #[serde(default)]
    pub frame: i32,
    #[serde(default)]
    pub frame_start: i32,
    #[serde(default)]
    pub frame_end: i32,
    #[serde(default)]
    pub playing: bool,
    #[serde(default)]
    pub active_object: String,
    #[serde(default)]
    pub selected_count: i32,
    #[serde(default)]
    pub transform_kind: String,
    #[serde(default)]
    pub axis_lock: String,
    #[serde(default)]
    pub saved_views_mask: u8,
}

/// Messages pushed PC -> Phone over dedicated server-initiated Stream C.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum PhoneDeckSyncMsg {
    Snapshot {
        bundle: PhoneDeckBundle,
        active_deck_id: String,
        active_app: Option<String>,
    },
    ActiveDeckChanged {
        deck_id: String,
        active_app: Option<String>,
    },
    BlenderState {
        state: BlenderStateInfo,
    },
    GamepadRumble {
        large_motor: u8,
        small_motor: u8,
    },
}

pub fn is_valid_slug(s: &str) -> bool {
    !s.is_empty()
        && s.len() <= MAX_ID_LEN
        && s.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'-' || b == b'_')
}

pub fn sanitize_app_match(raw: &str) -> Option<String> {
    let trimmed = raw.trim().to_ascii_lowercase();
    if trimmed.is_empty() || trimmed.len() > MAX_APP_MATCH_LEN {
        return None;
    }
    if trimmed.contains('/') || trimmed.contains('\\') || trimmed.contains("..") {
        return None;
    }
    if !trimmed.ends_with(".exe") {
        return None;
    }
    if !trimmed.bytes().all(|b| {
        b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'.' | b'_' | b'-' | b' ')
    }) {
        return None;
    }
    Some(trimmed)
}

pub fn validate_exe_path(path: &str) -> Result<(), String> {
    let trimmed = path.trim();
    if trimmed.is_empty() || trimmed.len() > 260 {
        return Err("App path must be between 1 and 260 characters.".to_string());
    }
    if trimmed
        .chars()
        .any(|c| c.is_control() || matches!(c, '"' | '<' | '>' | '|' | '&' | ';' | '`' | '$'))
    {
        return Err("App path contains unsupported characters.".to_string());
    }
    let bytes = trimmed.as_bytes();
    let has_drive = bytes.len() >= 7
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'\\' || bytes[2] == b'/');
    if !has_drive {
        return Err("App path must be a full Windows path like C:\\Path\\app.exe.".to_string());
    }
    if !trimmed.to_ascii_lowercase().ends_with(".exe") {
        return Err("Only .exe applications are allowed (no scripts or commands).".to_string());
    }
    Ok(())
}

pub fn validate_url(url: &str) -> Result<(), String> {
    let trimmed = url.trim();
    if trimmed.is_empty() || trimmed.len() > 512 {
        return Err("URL must be between 1 and 512 characters.".to_string());
    }
    if trimmed.chars().any(|c| c.is_control() || c.is_whitespace()) {
        return Err("URL cannot contain spaces or control characters.".to_string());
    }
    let lower = trimmed.to_ascii_lowercase();
    let rest = if let Some(r) = lower.strip_prefix("https://") {
        r
    } else if let Some(r) = lower.strip_prefix("http://") {
        r
    } else {
        return Err("Only http:// and https:// URLs are allowed.".to_string());
    };
    let host = rest.split(['/', '?', '#']).next().unwrap_or("");
    if host.is_empty() || host.starts_with('.') {
        return Err("URL must include a valid website host name.".to_string());
    }
    Ok(())
}

/// Returns `true` if a control requires explicit owner approval when imported.
pub fn action_requires_approval(action: &DeckAction) -> bool {
    matches!(
        action,
        DeckAction::OpenApp { .. } | DeckAction::OpenUrl { .. } | DeckAction::KeySequence { .. }
    )
}

pub fn deck_requires_approval(deck: &DeckDefinition) -> bool {
    deck.controls
        .iter()
        .any(|c| action_requires_approval(&c.action))
}

/// Plain-English descriptions of actions requiring approval in a deck.
pub fn deck_approval_summary(deck: &DeckDefinition) -> Vec<String> {
    let mut out = Vec::new();
    for c in &deck.controls {
        match &c.action {
            DeckAction::OpenApp {
                exe_path,
                display_name,
            } => out.push(format!(
                "{} — Opens app: {} ({})",
                c.label, display_name, exe_path
            )),
            DeckAction::OpenUrl { url, display_name } => out.push(format!(
                "{} — Opens website: {} ({})",
                c.label, display_name, url
            )),
            DeckAction::KeySequence { steps } => out.push(format!(
                "{} — Runs {} key steps: {}",
                c.label,
                steps.len(),
                format_shortcut_label(&c.action)
            )),
            _ => {}
        }
    }
    out
}

pub fn format_combo(mods: &[VirtualKey], key: VirtualKey) -> String {
    let mut parts: Vec<&str> = mods.iter().map(|m| m.display_name()).collect();
    parts.push(key.display_name());
    parts.join("+")
}

pub fn format_shortcut_label(action: &DeckAction) -> String {
    match action {
        DeckAction::KeyCombo { mods, key } => format_combo(mods, *key),
        DeckAction::KeySequence { steps } => {
            if steps.len() <= 3 {
                steps
                    .iter()
                    .map(|s| format_combo(&s.mods, s.key))
                    .collect::<Vec<_>>()
                    .join(" → ")
            } else {
                format!("{} steps", steps.len())
            }
        }
        DeckAction::Media { action } => match action {
            MediaAction::PlayPause => "Play / Pause".to_string(),
            MediaAction::Next => "Next track".to_string(),
            MediaAction::Previous => "Prev track".to_string(),
            MediaAction::VolumeDown => "Vol −".to_string(),
            MediaAction::VolumeUp => "Vol +".to_string(),
            MediaAction::Mute => "Mute".to_string(),
        },
        DeckAction::DialStep { step, .. } => match step {
            DialStepMode::ScrollVertical => "Scroll".to_string(),
            DialStepMode::Zoom => "Ctrl+Wheel".to_string(),
            DialStepMode::Volume => "Volume".to_string(),
            DialStepMode::KeyPair {
                dec_mods,
                dec_key,
                inc_mods,
                inc_key,
            } => format!(
                "{} / {}",
                format_combo(dec_mods, *dec_key),
                format_combo(inc_mods, *inc_key)
            ),
        },
        DeckAction::OpenApp { display_name, .. } => {
            if display_name.is_empty() {
                "Open app".to_string()
            } else {
                format!("App: {display_name}")
            }
        }
        DeckAction::OpenUrl { display_name, .. } => {
            if display_name.is_empty() {
                "Open URL".to_string()
            } else {
                format!("URL: {display_name}")
            }
        }
    }
}

pub fn action_kind_name(action: &DeckAction) -> &'static str {
    match action {
        DeckAction::KeyCombo { .. } => "key",
        DeckAction::KeySequence { .. } => "sequence",
        DeckAction::Media { .. } => "media",
        DeckAction::DialStep { .. } => "dial",
        DeckAction::OpenApp { .. } => "app",
        DeckAction::OpenUrl { .. } => "url",
    }
}

pub fn validate_deck_definition(deck: &DeckDefinition) -> Result<(), String> {
    if !is_valid_slug(&deck.id) {
        return Err(format!("Invalid deck id '{}'.", deck.id));
    }
    let name_trim = deck.name.trim();
    if name_trim.is_empty() || name_trim.chars().count() > MAX_LABEL_CHARS {
        return Err(format!("Deck name must be 1–{MAX_LABEL_CHARS} characters."));
    }
    if let Some(ref app) = deck.app_match
        && !app.trim().is_empty()
        && sanitize_app_match(app).is_none()
    {
        return Err(format!(
            "Auto-switch app '{app}' must be an executable name like blender.exe."
        ));
    }
    if deck.controls.len() > MAX_CONTROLS_PER_DECK {
        return Err(format!(
            "Deck '{}' exceeds {MAX_CONTROLS_PER_DECK} controls.",
            deck.name
        ));
    }

    let mut seen_ids = HashSet::new();
    let mut occupied = [[false; DECK_GRID_COLS as usize]; DECK_GRID_ROWS as usize];

    for c in &deck.controls {
        if !is_valid_slug(&c.id) {
            return Err(format!("Invalid control id '{}'.", c.id));
        }
        if !seen_ids.insert(&c.id) {
            return Err(format!(
                "Duplicate control id '{}' in deck '{}'.",
                c.id, deck.name
            ));
        }
        let lbl = c.label.trim();
        if lbl.is_empty() || lbl.chars().count() > MAX_LABEL_CHARS {
            return Err(format!(
                "Control label in '{}' must be 1–{MAX_LABEL_CHARS} characters.",
                deck.name
            ));
        }
        if c.description.chars().count() > MAX_DESC_CHARS {
            return Err(format!(
                "Description for '{}' exceeds {MAX_DESC_CHARS} characters.",
                c.label
            ));
        }
        if c.col_span == 0 || c.col_span > 2 || c.row_span == 0 || c.row_span > 3 {
            return Err(format!("Control '{}' has an invalid grid span.", c.label));
        }
        if c.col + c.col_span > DECK_GRID_COLS || c.row + c.row_span > DECK_GRID_ROWS {
            return Err(format!(
                "Control '{}' extends outside the {DECK_GRID_COLS}×{DECK_GRID_ROWS} grid.",
                c.label
            ));
        }
        for r in c.row..c.row + c.row_span {
            for col in c.col..c.col + c.col_span {
                if occupied[r as usize][col as usize] {
                    return Err(format!(
                        "Control '{}' overlaps another tile in '{}'.",
                        c.label, deck.name
                    ));
                }
                occupied[r as usize][col as usize] = true;
            }
        }
        validate_action(&c.action, &c.label)?;
    }

    Ok(())
}

fn validate_action(action: &DeckAction, label: &str) -> Result<(), String> {
    match action {
        DeckAction::KeyCombo { mods, .. } => {
            if mods.len() > 4 {
                return Err(format!("'{label}' has too many modifier keys (max 4)."));
            }
        }
        DeckAction::KeySequence { steps } => {
            if steps.is_empty() || steps.len() > MAX_SEQUENCE_STEPS {
                return Err(format!(
                    "'{label}' sequence must have 1–{MAX_SEQUENCE_STEPS} steps."
                ));
            }
            for step in steps {
                if step.mods.len() > 4 {
                    return Err(format!(
                        "A step in '{label}' has too many modifiers (max 4)."
                    ));
                }
                if step.delay_ms > MAX_STEP_DELAY_MS {
                    return Err(format!(
                        "Step delay in '{label}' exceeds {MAX_STEP_DELAY_MS} ms."
                    ));
                }
            }
        }
        DeckAction::Media { .. } => {}
        DeckAction::DialStep { step, unit } => {
            if unit.chars().count() > 8 {
                return Err(format!("Unit on '{label}' must be at most 8 characters."));
            }
            if let DialStepMode::KeyPair {
                dec_mods, inc_mods, ..
            } = step
                && (dec_mods.len() > 4 || inc_mods.len() > 4)
            {
                return Err(format!("Dial '{label}' has too many modifier keys."));
            }
        }
        DeckAction::OpenApp {
            exe_path,
            display_name,
        } => {
            validate_exe_path(exe_path)?;
            if display_name.chars().count() > MAX_LABEL_CHARS {
                return Err(format!("Display name on '{label}' is too long."));
            }
        }
        DeckAction::OpenUrl { url, display_name } => {
            validate_url(url)?;
            if display_name.chars().count() > MAX_LABEL_CHARS {
                return Err(format!("Display name on '{label}' is too long."));
            }
        }
    }
    Ok(())
}

pub fn validate_deck_bundle(bundle: &DeckBundle) -> Result<(), String> {
    if bundle.schema_version != DECK_SCHEMA_VERSION {
        return Err(format!(
            "Unsupported deck file version {} (expected {DECK_SCHEMA_VERSION}).",
            bundle.schema_version
        ));
    }
    if bundle.decks.is_empty() || bundle.decks.len() > MAX_DECKS {
        return Err(format!("Deck collection must contain 1–{MAX_DECKS} decks."));
    }
    let mut seen_decks = HashSet::new();
    for d in &bundle.decks {
        validate_deck_definition(d)?;
        if !seen_decks.insert(&d.id) {
            return Err(format!("Duplicate deck id '{}'.", d.id));
        }
    }
    if !seen_decks.contains(&bundle.default_deck_id) {
        return Err("Default deck ID does not exist in deck list.".to_string());
    }
    let phone_json = serde_json::to_vec(&to_phone_bundle(bundle))
        .map_err(|e| format!("Failed to encode phone deck sync: {e}"))?;
    if phone_json.len() > MAX_DECK_SYNC_BYTES {
        return Err(format!(
            "Synced decks exceed the {} KB limit.",
            MAX_DECK_SYNC_BYTES / 1024
        ));
    }
    Ok(())
}

/// Strips sensitive PC paths and URLs before sending decks to Android.
pub fn to_phone_bundle(bundle: &DeckBundle) -> PhoneDeckBundle {
    PhoneDeckBundle {
        schema_version: bundle.schema_version,
        default_deck_id: bundle.default_deck_id.clone(),
        decks: bundle
            .decks
            .iter()
            .map(|d| PhoneDeckDefinition {
                id: d.id.clone(),
                name: d.name.clone(),
                app_match: d.app_match.clone(),
                auto_switch: d.auto_switch,
                approved: d.approved || !deck_requires_approval(d),
                controls: d
                    .controls
                    .iter()
                    .map(|c| {
                        let unit = match &c.action {
                            DeckAction::DialStep { unit, .. } => unit.clone(),
                            _ => String::new(),
                        };
                        PhoneDeckControl {
                            id: c.id.clone(),
                            label: c.label.clone(),
                            description: c.description.clone(),
                            shortcut_label: format_shortcut_label(&c.action),
                            action_kind: action_kind_name(&c.action).to_string(),
                            kind: c.kind,
                            col: c.col,
                            row: c.row,
                            col_span: c.col_span,
                            row_span: c.row_span,
                            unit,
                        }
                    })
                    .collect(),
            })
            .collect(),
    }
}

/// Encode a `u32` LE length-prefixed JSON frame for Stream C (PC -> Phone).
pub fn encode_deck_sync_msg(msg: &PhoneDeckSyncMsg) -> Result<Vec<u8>, String> {
    let payload =
        serde_json::to_vec(msg).map_err(|e| format!("Failed to serialize deck sync: {e}"))?;
    if payload.is_empty() || payload.len() > MAX_DECK_SYNC_BYTES {
        return Err("Deck sync payload exceeds size limit.".to_string());
    }
    let mut out = Vec::with_capacity(4 + payload.len());
    out.extend_from_slice(&(payload.len() as u32).to_le_bytes());
    out.extend_from_slice(&payload);
    Ok(out)
}

/// Validate and decode a raw Stream C payload length header.
pub fn parse_deck_sync_len(len_bytes: [u8; 4]) -> Result<usize, String> {
    let len = u32::from_le_bytes(len_bytes) as usize;
    if len == 0 || len > MAX_DECK_SYNC_BYTES {
        return Err("Invalid or oversized deck sync frame.".to_string());
    }
    Ok(len)
}
