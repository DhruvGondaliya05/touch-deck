//! Atomic PC-side deck storage (`decks.json.tmp` -> `decks.json`), starter
//! decks, strict JSON import with approval gating, and app auto-switch matching.

use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use touch_deck_protocol::{
    ControlKind, DECK_SCHEMA_VERSION, DeckAction, DeckBundle, DeckControl, DeckDefinition,
    DialStepMode, MAX_DECK_SYNC_BYTES, MediaAction, VirtualKey, deck_approval_summary,
    deck_requires_approval, sanitize_app_match, validate_deck_bundle, validate_deck_definition,
};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DeckApprovalSummary {
    pub deck_id: String,
    pub deck_name: String,
    pub items: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImportDecksResult {
    pub imported_ids: Vec<String>,
    pub needs_approval: Vec<DeckApprovalSummary>,
    pub bundle: DeckBundle,
}

#[derive(Debug)]
pub struct DeckStore {
    path: Option<PathBuf>,
    bundle: DeckBundle,
}

impl DeckStore {
    pub fn in_memory() -> Self {
        Self {
            path: None,
            bundle: starter_deck_bundle(),
        }
    }

    pub fn load_or_create(path: PathBuf) -> Result<Self, String> {
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("Failed to create deck directory: {e}"))?;
        }
        let bundle = if path.exists() {
            let text = std::fs::read_to_string(&path)
                .map_err(|e| format!("Failed to read decks.json: {e}"))?;
            let parsed: DeckBundle =
                serde_json::from_str(&text).map_err(|e| format!("Corrupted decks.json: {e}"))?;
            validate_deck_bundle(&parsed)?;
            parsed
        } else {
            let starter = starter_deck_bundle();
            save_bundle_atomic(&path, &starter)?;
            starter
        };
        Ok(Self {
            path: Some(path),
            bundle,
        })
    }

    pub fn bundle(&self) -> &DeckBundle {
        &self.bundle
    }

    pub fn bundle_cloned(&self) -> DeckBundle {
        self.bundle.clone()
    }

    pub fn find_control(&self, deck_id: &str, control_id: &str) -> Option<(bool, DeckControl)> {
        let deck = self.bundle.decks.iter().find(|d| d.id == deck_id)?;
        let approved = deck.approved || !deck_requires_approval(deck);
        let ctl = deck.controls.iter().find(|c| c.id == control_id)?;
        Some((approved, ctl.clone()))
    }

    pub fn match_deck_for_app(&self, exe_name: Option<&str>) -> String {
        if let Some(raw) = exe_name
            && let Some(clean) = sanitize_app_match(raw)
            && let Some(found) = self.bundle.decks.iter().find(|d| {
                d.auto_switch
                    && d.app_match
                        .as_deref()
                        .and_then(sanitize_app_match)
                        .as_deref()
                        == Some(clean.as_str())
            })
        {
            return found.id.clone();
        }
        self.bundle.default_deck_id.clone()
    }

    pub fn replace_bundle(&mut self, mut next: DeckBundle) -> Result<DeckBundle, String> {
        for deck in &mut next.decks {
            if let Some(ref raw) = deck.app_match {
                deck.app_match = sanitize_app_match(raw);
            }
            if !deck_requires_approval(deck) {
                deck.approved = true;
            }
        }
        validate_deck_bundle(&next)?;
        if let Some(ref path) = self.path {
            save_bundle_atomic(path, &next)?;
        }
        self.bundle = next.clone();
        Ok(next)
    }

    pub fn approve_deck(&mut self, deck_id: &str) -> Result<bool, String> {
        let Some(deck) = self.bundle.decks.iter_mut().find(|d| d.id == deck_id) else {
            return Ok(false);
        };
        deck.approved = true;
        if let Some(ref path) = self.path {
            save_bundle_atomic(path, &self.bundle)?;
        }
        Ok(true)
    }

    /// Import either a single `DeckDefinition` JSON or a full `DeckBundle` JSON.
    /// Any imported deck containing launch or multi-step sequence actions is
    /// ALWAYS forced to `approved = false` regardless of what the file claims.
    pub fn import_json(&mut self, raw_json: &str) -> Result<ImportDecksResult, String> {
        if raw_json.len() > MAX_DECK_SYNC_BYTES {
            return Err(format!(
                "Import file exceeds {} KB limit.",
                MAX_DECK_SYNC_BYTES / 1024
            ));
        }

        let incoming_decks: Vec<DeckDefinition> =
            if let Ok(bundle) = serde_json::from_str::<DeckBundle>(raw_json) {
                validate_deck_bundle(&bundle)?;
                bundle.decks
            } else if let Ok(single) = serde_json::from_str::<DeckDefinition>(raw_json) {
                validate_deck_definition(&single)?;
                vec![single]
            } else {
                return Err("File is not a valid Touch Deck JSON export.".to_string());
            };

        let mut next = self.bundle.clone();
        let mut imported_ids = Vec::new();
        let mut needs_approval = Vec::new();

        for mut deck in incoming_decks {
            if let Some(ref raw_app) = deck.app_match {
                deck.app_match = sanitize_app_match(raw_app);
            }
            let risky = deck_requires_approval(&deck);
            deck.approved = !risky;

            // Ensure unique deck id on import instead of silently overwriting.
            let base_id = deck.id.clone();
            let mut suffix = 2u32;
            while next.decks.iter().any(|d| d.id == deck.id) {
                let candidate = format!("{base_id}-{suffix}");
                deck.id = candidate.chars().take(32).collect();
                suffix += 1;
            }

            if risky {
                needs_approval.push(DeckApprovalSummary {
                    deck_id: deck.id.clone(),
                    deck_name: deck.name.clone(),
                    items: deck_approval_summary(&deck),
                });
            }
            imported_ids.push(deck.id.clone());
            next.decks.push(deck);
        }

        validate_deck_bundle(&next)?;
        if let Some(ref path) = self.path {
            save_bundle_atomic(path, &next)?;
        }
        self.bundle = next.clone();

        Ok(ImportDecksResult {
            imported_ids,
            needs_approval,
            bundle: next,
        })
    }

    pub fn export_json(&self, deck_id: Option<&str>) -> Result<String, String> {
        if let Some(id) = deck_id {
            let deck = self
                .bundle
                .decks
                .iter()
                .find(|d| d.id == id)
                .ok_or_else(|| "Selected deck not found.".to_string())?;
            serde_json::to_string_pretty(deck).map_err(|e| format!("Export failed: {e}"))
        } else {
            serde_json::to_string_pretty(&self.bundle).map_err(|e| format!("Export failed: {e}"))
        }
    }
}

fn save_bundle_atomic(path: &Path, bundle: &DeckBundle) -> Result<(), String> {
    let text = serde_json::to_string_pretty(bundle)
        .map_err(|e| format!("Failed to serialize decks: {e}"))?;
    let mut os = path.as_os_str().to_os_string();
    os.push(".tmp");
    let tmp = PathBuf::from(os);
    std::fs::write(&tmp, text).map_err(|e| format!("Failed to write decks.json.tmp: {e}"))?;
    std::fs::rename(&tmp, path).map_err(|e| format!("Failed to commit decks.json: {e}"))?;
    Ok(())
}

fn btn(
    id: &str,
    label: &str,
    desc: &str,
    col: u8,
    row: u8,
    mods: Vec<VirtualKey>,
    key: VirtualKey,
) -> DeckControl {
    DeckControl {
        id: id.to_string(),
        label: label.to_string(),
        description: desc.to_string(),
        kind: ControlKind::Button,
        col,
        row,
        col_span: 1,
        row_span: 1,
        action: DeckAction::KeyCombo { mods, key },
    }
}

fn media_btn(
    id: &str,
    label: &str,
    desc: &str,
    col: u8,
    row: u8,
    kind: ControlKind,
    action: MediaAction,
) -> DeckControl {
    DeckControl {
        id: id.to_string(),
        label: label.to_string(),
        description: desc.to_string(),
        kind,
        col,
        row,
        col_span: 1,
        row_span: 1,
        action: DeckAction::Media { action },
    }
}

/// Clean default starter deck collection (zero risky actions — ready immediately).
pub fn starter_deck_bundle() -> DeckBundle {
    let desktop = DeckDefinition {
        id: "desktop".to_string(),
        name: "Desktop".to_string(),
        app_match: None,
        auto_switch: false,
        approved: true,
        controls: vec![
            btn(
                "copy",
                "Copy",
                "Copies selected text or files",
                0,
                0,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyC,
            ),
            btn(
                "paste",
                "Paste",
                "Pastes from the Windows clipboard",
                1,
                0,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyV,
            ),
            DeckControl {
                id: "vol_dial".to_string(),
                label: "Volume".to_string(),
                description: "Turn to raise or lower PC system volume".to_string(),
                kind: ControlKind::Dial,
                col: 2,
                row: 0,
                col_span: 1,
                row_span: 2,
                action: DeckAction::DialStep {
                    step: DialStepMode::Volume,
                    unit: "%".to_string(),
                },
            },
            DeckControl {
                id: "scroll_fader".to_string(),
                label: "Scroll".to_string(),
                description: "Slide to scroll the active PC window".to_string(),
                kind: ControlKind::Slider,
                col: 3,
                row: 0,
                col_span: 1,
                row_span: 2,
                action: DeckAction::DialStep {
                    step: DialStepMode::ScrollVertical,
                    unit: "%".to_string(),
                },
            },
            btn(
                "undo",
                "Undo",
                "Reverses the last action",
                0,
                1,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyZ,
            ),
            btn(
                "redo",
                "Redo",
                "Reapplies an undone action",
                1,
                1,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyY,
            ),
            btn(
                "select_all",
                "Select All",
                "Selects everything in the current window",
                0,
                2,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyA,
            ),
            btn(
                "find",
                "Find",
                "Opens the search box",
                1,
                2,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyF,
            ),
            media_btn(
                "mute",
                "Mute",
                "Toggles PC audio mute on or off",
                2,
                2,
                ControlKind::Toggle,
                MediaAction::Mute,
            ),
            btn(
                "snip",
                "Snip",
                "Opens Windows screenshot snipping tool",
                3,
                2,
                vec![VirtualKey::Win, VirtualKey::Shift],
                VirtualKey::KeyS,
            ),
        ],
    };

    let media = DeckDefinition {
        id: "media".to_string(),
        name: "Media".to_string(),
        app_match: None,
        auto_switch: false,
        approved: true,
        controls: vec![
            media_btn(
                "prev",
                "Prev",
                "Jumps to previous track or chapter",
                0,
                0,
                ControlKind::Button,
                MediaAction::Previous,
            ),
            media_btn(
                "play_pause",
                "Play / Pause",
                "Plays or pauses active media",
                1,
                0,
                ControlKind::Button,
                MediaAction::PlayPause,
            ),
            media_btn(
                "next",
                "Next",
                "Skips to the next track",
                2,
                0,
                ControlKind::Button,
                MediaAction::Next,
            ),
            DeckControl {
                id: "media_vol".to_string(),
                label: "Volume".to_string(),
                description: "Turn to adjust playback volume".to_string(),
                kind: ControlKind::Dial,
                col: 3,
                row: 0,
                col_span: 1,
                row_span: 3,
                action: DeckAction::DialStep {
                    step: DialStepMode::Volume,
                    unit: "%".to_string(),
                },
            },
            media_btn(
                "vol_down",
                "Vol −",
                "Lowers volume one step",
                0,
                1,
                ControlKind::Button,
                MediaAction::VolumeDown,
            ),
            media_btn(
                "media_mute",
                "Mute",
                "Mutes or unmutes PC sound",
                1,
                1,
                ControlKind::Toggle,
                MediaAction::Mute,
            ),
            media_btn(
                "vol_up",
                "Vol +",
                "Raises volume one step",
                2,
                1,
                ControlKind::Button,
                MediaAction::VolumeUp,
            ),
            btn(
                "fullscreen",
                "Fullscreen",
                "Toggles fullscreen video playback",
                0,
                2,
                vec![],
                VirtualKey::KeyF,
            ),
            btn(
                "space_play",
                "Space",
                "Pauses or resumes in video players",
                1,
                2,
                vec![],
                VirtualKey::Space,
            ),
            btn(
                "seek_fwd",
                "Skip Fwd",
                "Steps forward in most video players",
                2,
                2,
                vec![],
                VirtualKey::ArrowRight,
            ),
        ],
    };

    let editing = DeckDefinition {
        id: "editing".to_string(),
        name: "Editing".to_string(),
        app_match: Some("code.exe".to_string()),
        auto_switch: true,
        approved: true,
        controls: vec![
            btn(
                "save",
                "Save",
                "Saves the current file",
                0,
                0,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyS,
            ),
            btn(
                "find",
                "Find",
                "Finds text inside the file",
                1,
                0,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyF,
            ),
            DeckControl {
                id: "zoom_dial".to_string(),
                label: "Zoom".to_string(),
                description: "Turn to zoom text or canvas in and out".to_string(),
                kind: ControlKind::Dial,
                col: 2,
                row: 0,
                col_span: 1,
                row_span: 2,
                action: DeckAction::DialStep {
                    step: DialStepMode::Zoom,
                    unit: "%".to_string(),
                },
            },
            DeckControl {
                id: "scroll_bar".to_string(),
                label: "Scroll".to_string(),
                description: "Slide to scroll smoothly".to_string(),
                kind: ControlKind::Slider,
                col: 3,
                row: 0,
                col_span: 1,
                row_span: 2,
                action: DeckAction::DialStep {
                    step: DialStepMode::ScrollVertical,
                    unit: "%".to_string(),
                },
            },
            btn(
                "undo",
                "Undo",
                "Undoes the last edit",
                0,
                1,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyZ,
            ),
            btn(
                "redo",
                "Redo",
                "Redoes the undone edit",
                1,
                1,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyY,
            ),
            btn(
                "cut",
                "Cut",
                "Cuts selected lines or text",
                0,
                2,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyX,
            ),
            btn(
                "copy",
                "Copy",
                "Copies selection to clipboard",
                1,
                2,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyC,
            ),
            btn(
                "paste",
                "Paste",
                "Pastes clipboard contents",
                2,
                2,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyV,
            ),
            btn(
                "comment",
                "Comment",
                "Toggles line comment in editors",
                3,
                2,
                vec![VirtualKey::Ctrl],
                VirtualKey::Slash,
            ),
        ],
    };

    let blender = DeckDefinition {
        id: "blender-shortcuts".to_string(),
        name: "Blender · Edit".to_string(),
        app_match: Some("blender.exe".to_string()),
        auto_switch: true,
        approved: true,
        controls: vec![
            btn(
                "extrude",
                "Extrude",
                "Pulls new geometry out in Blender Edit Mode",
                0,
                0,
                vec![],
                VirtualKey::KeyE,
            ),
            btn(
                "grab",
                "Grab",
                "Moves selected object or vertices",
                1,
                0,
                vec![],
                VirtualKey::KeyG,
            ),
            DeckControl {
                id: "brush_size".to_string(),
                label: "Brush Size".to_string(),
                description: "Adjusts Blender brush radius using [ and ]".to_string(),
                kind: ControlKind::Dial,
                col: 2,
                row: 0,
                col_span: 1,
                row_span: 2,
                action: DeckAction::DialStep {
                    step: DialStepMode::KeyPair {
                        dec_mods: vec![],
                        dec_key: VirtualKey::BracketLeft,
                        inc_mods: vec![],
                        inc_key: VirtualKey::BracketRight,
                    },
                    unit: "px".to_string(),
                },
            },
            DeckControl {
                id: "view_zoom".to_string(),
                label: "Zoom".to_string(),
                description: "Zooms Blender viewport smoothly".to_string(),
                kind: ControlKind::Slider,
                col: 3,
                row: 0,
                col_span: 1,
                row_span: 2,
                action: DeckAction::DialStep {
                    step: DialStepMode::Zoom,
                    unit: "%".to_string(),
                },
            },
            btn(
                "bevel",
                "Bevel",
                "Rounds selected edges inside Blender Edit Mode",
                0,
                1,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyB,
            ),
            btn(
                "loop_cut",
                "Loop Cut",
                "Adds an edge loop cut across faces",
                1,
                1,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyR,
            ),
            btn(
                "inset",
                "Inset",
                "Creates an inset border inside selected faces",
                0,
                2,
                vec![],
                VirtualKey::KeyI,
            ),
            btn(
                "undo",
                "Undo",
                "Steps back one edit in Blender",
                1,
                2,
                vec![VirtualKey::Ctrl],
                VirtualKey::KeyZ,
            ),
            DeckControl {
                id: "xray".to_string(),
                label: "X-Ray".to_string(),
                description: "Toggles see-through X-Ray shading in Blender".to_string(),
                kind: ControlKind::Toggle,
                col: 2,
                row: 2,
                col_span: 1,
                row_span: 1,
                action: DeckAction::KeyCombo {
                    mods: vec![VirtualKey::Alt],
                    key: VirtualKey::KeyZ,
                },
            },
            btn(
                "rotate",
                "Rotate",
                "Rotates the active selection",
                3,
                2,
                vec![],
                VirtualKey::KeyR,
            ),
        ],
    };

    DeckBundle {
        schema_version: DECK_SCHEMA_VERSION,
        default_deck_id: "desktop".to_string(),
        decks: vec![desktop, media, editing, blender],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn starter_decks_are_valid_and_approved() {
        let store = DeckStore::in_memory();
        validate_deck_bundle(store.bundle()).unwrap();
        assert_eq!(
            store.match_deck_for_app(Some("BLENDER.EXE")),
            "blender-shortcuts"
        );
        assert_eq!(store.match_deck_for_app(Some("unknown.exe")), "desktop");
    }

    #[test]
    fn imported_risky_deck_forces_unapproved() {
        let mut store = DeckStore::in_memory();
        let raw = r#"{
            "id": "custom-launch",
            "name": "Custom",
            "approved": true,
            "controls": [
                {
                    "id": "open_docs",
                    "label": "Docs",
                    "description": "Opens website",
                    "kind": "button",
                    "col": 0,
                    "row": 0,
                    "action": {
                        "type": "open_url",
                        "url": "https://example.com",
                        "display_name": "Example"
                    }
                }
            ]
        }"#;
        let res = store.import_json(raw).unwrap();
        assert_eq!(res.needs_approval.len(), 1);
        let (approved, _) = store.find_control("custom-launch", "open_docs").unwrap();
        assert!(!approved);

        assert!(store.approve_deck("custom-launch").unwrap());
        let (approved_after, _) = store.find_control("custom-launch", "open_docs").unwrap();
        assert!(approved_after);
    }
}
