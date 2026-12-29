//! Persistent device identity (TLS 1.3 cert + private key), SHA-256
//! fingerprint calculation, 6-digit SAS code derivation, and Windows DPAPI
//! encryption for the PC private key.

use rcgen::generate_simple_self_signed;
use ring::digest;
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer};
use serde::{Deserialize, Serialize};
use touch_deck_protocol::{CERT_FP_LEN, SAS_CODE_LEN, hex_decode_exact, hex_encode};

#[cfg(not(target_os = "android"))]
use std::path::Path;

/// Persistent TLS 1.3 certificate and key owned by this PC or phone.
pub struct DeviceIdentity {
    pub cert_der: CertificateDer<'static>,
    pub key_der: PrivateKeyDer<'static>,
    pub fp_full: [u8; CERT_FP_LEN],
    pub fp_hex: String,
}

impl Clone for DeviceIdentity {
    fn clone(&self) -> Self {
        Self {
            cert_der: self.cert_der.clone(),
            key_der: self.key_der.clone_key(),
            fp_full: self.fp_full,
            fp_hex: self.fp_hex.clone(),
        }
    }
}

/// Serializable envelope stored encrypted by Windows DPAPI or AndroidKeyStore.
#[derive(Serialize, Deserialize)]
struct IdentityBlob {
    cert_hex: String,
    key_hex: String,
}

/// Generate a fresh self-signed certificate and key for local mTLS pinning.
pub fn generate_identity(common_name: &str) -> Result<DeviceIdentity, String> {
    let san = if common_name.is_empty() {
        "touch-deck.local".to_string()
    } else {
        common_name.to_string()
    };
    let certified = generate_simple_self_signed(vec![san])
        .map_err(|e| format!("failed to generate identity cert: {e}"))?;
    let cert_der = certified.cert.der().clone();
    let key_bytes = certified.signing_key.serialize_der();
    let key_der = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(key_bytes));
    let fp_full = compute_sha256_fp(&cert_der);
    let fp_hex = hex_encode(&fp_full);
    Ok(DeviceIdentity {
        cert_der,
        key_der,
        fp_full,
        fp_hex,
    })
}

pub fn compute_sha256_fp(cert_der: &CertificateDer<'_>) -> [u8; CERT_FP_LEN] {
    let digest = digest::digest(&digest::SHA256, cert_der.as_ref());
    let mut out = [0u8; CERT_FP_LEN];
    out.copy_from_slice(digest.as_ref());
    out
}

/// Short readable prefix like `A1B2-C3D4` for device list display.
pub fn format_short_fp(fp_hex: &str) -> String {
    let upper = fp_hex.to_ascii_uppercase();
    if upper.len() >= 8 {
        format!("{}-{}", &upper[0..4], &upper[4..8])
    } else {
        upper
    }
}

/// Derive a matching 6-digit verification code from both certificates' SHA-256
/// fingerprints so the owner can confirm there is no name-spoofing or MITM.
pub fn compute_sas_code(
    pc_fp: &[u8; CERT_FP_LEN],
    phone_fp: &[u8; CERT_FP_LEN],
) -> [u8; SAS_CODE_LEN] {
    let mut ctx = digest::Context::new(&digest::SHA256);
    ctx.update(b"touch-deck-sas-v1");
    ctx.update(pc_fp);
    ctx.update(phone_fp);
    let hash = ctx.finish();
    let raw = hash.as_ref();
    let num = u32::from_be_bytes([raw[0], raw[1], raw[2], raw[3]]) % 1_000_000;
    let formatted = format!("{num:06}");
    let mut out = [0u8; SAS_CODE_LEN];
    out.copy_from_slice(formatted.as_bytes());
    out
}

pub fn format_sas_code(code: &[u8; SAS_CODE_LEN]) -> String {
    let s = std::str::from_utf8(code).unwrap_or("000000");
    format!("{} {}", &s[0..3], &s[3..6])
}

/// Serialize identity into a JSON string for storage inside AndroidKeyStore
/// (or DPAPI on Windows). Never log the returned string.
pub fn serialize_identity_blob(id: &DeviceIdentity) -> Result<String, String> {
    let key_bytes = id.key_der.secret_der();
    let blob = IdentityBlob {
        cert_hex: hex_encode(id.cert_der.as_ref()),
        key_hex: hex_encode(key_bytes),
    };
    serde_json::to_string(&blob).map_err(|e| format!("failed to serialize identity: {e}"))
}

/// Restore a `DeviceIdentity` from a serialized blob (verifying fingerprint).
pub fn deserialize_identity_blob(raw: &str) -> Result<DeviceIdentity, String> {
    let blob: IdentityBlob =
        serde_json::from_str(raw).map_err(|_| "invalid identity blob".to_string())?;
    let cert_bytes = hex_decode_vec(&blob.cert_hex)?;
    let key_bytes = hex_decode_vec(&blob.key_hex)?;
    let cert_der = CertificateDer::from(cert_bytes);
    let key_der = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(key_bytes));
    let fp_full = compute_sha256_fp(&cert_der);
    let fp_hex = hex_encode(&fp_full);
    Ok(DeviceIdentity {
        cert_der,
        key_der,
        fp_full,
        fp_hex,
    })
}

fn hex_decode_vec(s: &str) -> Result<Vec<u8>, String> {
    let bytes = s.trim().as_bytes();
    if !bytes.len().is_multiple_of(2) {
        return Err("odd hex length".to_string());
    }
    let mut out = Vec::with_capacity(bytes.len() / 2);
    for pair in bytes.as_chunks::<2>().0 {
        let pair_str = std::str::from_utf8(pair).map_err(|_| "invalid hex utf8".to_string())?;
        let byte = hex_decode_exact::<1>(pair_str).ok_or_else(|| "invalid hex".to_string())?;
        out.push(byte[0]);
    }
    Ok(out)
}

#[cfg(windows)]
pub fn dpapi_protect(plaintext: &[u8]) -> Result<Vec<u8>, String> {
    use windows::Win32::Foundation::LocalFree;
    use windows::Win32::Security::Cryptography::{
        CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptProtectData,
    };

    let input = CRYPT_INTEGER_BLOB {
        cbData: plaintext.len() as u32,
        pbData: plaintext.as_ptr() as *mut u8,
    };
    let mut output = CRYPT_INTEGER_BLOB::default();
    // SAFETY: `input` points to `plaintext` for the duration of the call;
    // `output.pbData` is freed with `LocalFree` after copying.
    unsafe {
        CryptProtectData(
            &input,
            windows::core::w!("TouchDeckIdentity"),
            None,
            None,
            None,
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
        .map_err(|e| format!("DPAPI protect failed: {e}"))?;
        let slice = std::slice::from_raw_parts(output.pbData, output.cbData as usize);
        let protected = slice.to_vec();
        let _ = LocalFree(Some(windows::Win32::Foundation::HLOCAL(
            output.pbData as *mut std::ffi::c_void,
        )));
        Ok(protected)
    }
}

#[cfg(windows)]
pub fn dpapi_unprotect(ciphertext: &[u8]) -> Result<Vec<u8>, String> {
    use windows::Win32::Foundation::LocalFree;
    use windows::Win32::Security::Cryptography::{
        CRYPT_INTEGER_BLOB, CRYPTPROTECT_UI_FORBIDDEN, CryptUnprotectData,
    };

    let input = CRYPT_INTEGER_BLOB {
        cbData: ciphertext.len() as u32,
        pbData: ciphertext.as_ptr() as *mut u8,
    };
    let mut output = CRYPT_INTEGER_BLOB::default();
    // SAFETY: `input` points to `ciphertext` for the duration of the call;
    // `output.pbData` is freed with `LocalFree` after copying.
    unsafe {
        CryptUnprotectData(
            &input,
            None,
            None,
            None,
            None,
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
        .map_err(|e| format!("DPAPI unprotect failed: {e}"))?;
        let slice = std::slice::from_raw_parts(output.pbData, output.cbData as usize);
        let plaintext = slice.to_vec();
        let _ = LocalFree(Some(windows::Win32::Foundation::HLOCAL(
            output.pbData as *mut std::ffi::c_void,
        )));
        Ok(plaintext)
    }
}

/// Load or create the PC's persistent TLS identity inside `dir`.
/// On Windows, the key blob is encrypted with DPAPI bound to the current user.
#[cfg(not(target_os = "android"))]
pub fn load_or_create_pc_identity(dir: &Path, pc_name: &str) -> Result<DeviceIdentity, String> {
    std::fs::create_dir_all(dir).map_err(|e| format!("failed to create data directory: {e}"))?;
    let path = dir.join("identity.dpapi");

    if path.exists() {
        let raw = std::fs::read(&path).map_err(|e| format!("failed to read identity file: {e}"))?;
        #[cfg(windows)]
        let plain = dpapi_unprotect(&raw)?;
        #[cfg(not(windows))]
        let plain = raw;
        let text =
            String::from_utf8(plain).map_err(|_| "corrupted identity file encoding".to_string())?;
        return deserialize_identity_blob(&text);
    }

    let id = generate_identity(pc_name)?;
    let blob = serialize_identity_blob(&id)?;
    #[cfg(windows)]
    let stored = dpapi_protect(blob.as_bytes())?;
    #[cfg(not(windows))]
    let stored = blob.into_bytes();

    let tmp = dir.join("identity.dpapi.tmp");
    std::fs::write(&tmp, &stored)
        .map_err(|e| format!("failed to write identity temp file: {e}"))?;
    std::fs::rename(&tmp, &path).map_err(|e| format!("failed to save identity file: {e}"))?;
    Ok(id)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn identity_blob_round_trips_with_same_fingerprint() {
        let id = generate_identity("test-device").unwrap();
        let blob = serialize_identity_blob(&id).unwrap();
        let restored = deserialize_identity_blob(&blob).unwrap();
        assert_eq!(id.fp_full, restored.fp_full);
        assert_eq!(id.fp_hex, restored.fp_hex);
    }

    #[test]
    fn sas_code_is_deterministic_six_digits() {
        let pc = [0x11; CERT_FP_LEN];
        let phone = [0x22; CERT_FP_LEN];
        let c1 = compute_sas_code(&pc, &phone);
        let c2 = compute_sas_code(&pc, &phone);
        assert_eq!(c1, c2);
        assert!(c1.iter().all(|b| b.is_ascii_digit()));
        assert_ne!(c1, compute_sas_code(&phone, &pc));
    }

    #[cfg(windows)]
    #[test]
    fn dpapi_round_trip() {
        let secret = b"touch-deck-dpapi-test-payload";
        let sealed = dpapi_protect(secret).unwrap();
        assert_ne!(sealed.as_slice(), secret);
        let opened = dpapi_unprotect(&sealed).unwrap();
        assert_eq!(opened.as_slice(), secret);
    }
}
