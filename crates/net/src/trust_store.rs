//! Persistent trust store of approved phone fingerprints.
//!
//! Writes atomically (`devices.json.tmp` -> `devices.json`) so crashes cannot
//! corrupt saved devices.

use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};
use touch_deck_protocol::{CERT_FP_LEN, hex_decode_exact, sanitize_device_name};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PairedDevice {
    pub id: String,
    pub name: String,
    pub fp_hex: String,
    pub paired_at_unix: u64,
    pub last_seen_unix: u64,
}

#[derive(Debug, Default, Serialize, Deserialize)]
struct StoreFile {
    devices: Vec<PairedDevice>,
}

/// Manages approved client certificate fingerprints on disk (or in memory for tests).
#[derive(Debug)]
pub struct TrustStore {
    path: Option<PathBuf>,
    devices: Vec<PairedDevice>,
}

fn now_unix() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

impl TrustStore {
    pub fn in_memory() -> Self {
        Self {
            path: None,
            devices: Vec::new(),
        }
    }

    pub fn load_or_create(path: PathBuf) -> Result<Self, String> {
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("failed to create trust store directory: {e}"))?;
        }
        let devices = if path.exists() {
            let text = std::fs::read_to_string(&path)
                .map_err(|e| format!("failed to read trust store: {e}"))?;
            let parsed: StoreFile = serde_json::from_str(&text)
                .map_err(|e| format!("corrupted trust store JSON: {e}"))?;
            parsed.devices
        } else {
            Vec::new()
        };
        Ok(Self {
            path: Some(path),
            devices,
        })
    }

    pub fn list(&self) -> Vec<PairedDevice> {
        self.devices.clone()
    }

    pub fn contains_fp(&self, fp: &[u8; CERT_FP_LEN]) -> bool {
        self.devices.iter().any(|d| {
            hex_decode_exact::<CERT_FP_LEN>(&d.fp_hex)
                .map(|stored| crate::auth::constant_time_eq(fp, &stored))
                .unwrap_or(false)
        })
    }

    pub fn device_name_for_fp(&self, fp_hex: &str) -> Option<String> {
        self.devices
            .iter()
            .find(|d| d.fp_hex.eq_ignore_ascii_case(fp_hex))
            .map(|d| d.name.clone())
    }

    pub fn add_or_update(&mut self, name: &str, fp_hex: &str) -> Result<PairedDevice, String> {
        let cleaned = sanitize_device_name(name);
        let final_name = if cleaned.is_empty() {
            "Android Phone".to_string()
        } else {
            cleaned
        };
        let ts = now_unix();
        if let Some(existing) = self
            .devices
            .iter_mut()
            .find(|d| d.fp_hex.eq_ignore_ascii_case(fp_hex))
        {
            existing.name = final_name;
            existing.last_seen_unix = ts;
            let copy = existing.clone();
            self.save()?;
            return Ok(copy);
        }

        let short_id = if fp_hex.len() >= 12 {
            fp_hex[..12].to_lowercase()
        } else {
            fp_hex.to_lowercase()
        };
        let device = PairedDevice {
            id: short_id,
            name: final_name,
            fp_hex: fp_hex.to_lowercase(),
            paired_at_unix: ts,
            last_seen_unix: ts,
        };
        self.devices.push(device.clone());
        self.save()?;
        Ok(device)
    }

    pub fn rename(&mut self, id: &str, new_name: &str) -> Result<bool, String> {
        let cleaned = sanitize_device_name(new_name);
        if cleaned.is_empty() {
            return Err("Device name cannot be empty.".to_string());
        }
        if let Some(dev) = self.devices.iter_mut().find(|d| d.id == id) {
            dev.name = cleaned;
            self.save()?;
            return Ok(true);
        }
        Ok(false)
    }

    /// Remove a paired device and return its fingerprint so active sessions can
    /// be disconnected immediately.
    pub fn remove(&mut self, id: &str) -> Result<Option<String>, String> {
        if let Some(pos) = self.devices.iter().position(|d| d.id == id) {
            let removed = self.devices.remove(pos);
            self.save()?;
            return Ok(Some(removed.fp_hex));
        }
        Ok(None)
    }

    pub fn touch_last_seen(&mut self, fp_hex: &str) {
        if let Some(dev) = self
            .devices
            .iter_mut()
            .find(|d| d.fp_hex.eq_ignore_ascii_case(fp_hex))
        {
            dev.last_seen_unix = now_unix();
            let _ = self.save();
        }
    }

    fn save(&self) -> Result<(), String> {
        let Some(ref path) = self.path else {
            return Ok(());
        };
        let content = serde_json::to_string_pretty(&StoreFile {
            devices: self.devices.clone(),
        })
        .map_err(|e| format!("failed to serialize trust store: {e}"))?;
        let tmp = tmp_path(path);
        std::fs::write(&tmp, content)
            .map_err(|e| format!("failed to write trust store temp file: {e}"))?;
        std::fs::rename(&tmp, path).map_err(|e| format!("failed to commit trust store: {e}"))?;
        Ok(())
    }
}

fn tmp_path(path: &Path) -> PathBuf {
    let mut os = path.as_os_str().to_os_string();
    os.push(".tmp");
    PathBuf::from(os)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn trust_store_add_rename_remove() {
        let mut store = TrustStore::in_memory();
        let fp = "aa".repeat(32);
        let dev = store.add_or_update("My Phone", &fp).unwrap();
        assert!(store.contains_fp(&[0xAA; 32]));
        assert!(store.rename(&dev.id, "Work Phone").unwrap());
        assert_eq!(
            store.device_name_for_fp(&fp),
            Some("Work Phone".to_string())
        );
        let removed = store.remove(&dev.id).unwrap();
        assert_eq!(removed, Some(fp));
        assert!(!store.contains_fp(&[0xAA; 32]));
    }
}
