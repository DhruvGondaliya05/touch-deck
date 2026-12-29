//! QR pairing payload format and strict validation.
//!
//! Compact JSON schema (SPEC.md section 3):
//! `{"v":1,"name":"MY-PC","ips":["192.168.1.10"],"port":47830,"fp":"<64 hex>","tok":"<32 hex>"}`

use crate::codec::PROTOCOL_VERSION;
use serde::{Deserialize, Serialize};
use std::net::Ipv4Addr;

pub const MAX_QR_PAYLOAD_LEN: usize = 1024;
pub const MAX_DEVICE_NAME_LEN: usize = 64;
pub const PAIR_TOKEN_LEN: usize = 16;
pub const CERT_FP_LEN: usize = 32;

/// Validated data encoded inside the one-time pairing QR code.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QrPayload {
    pub v: u16,
    pub name: String,
    pub ips: Vec<String>,
    pub port: u16,
    pub fp: String,
    pub tok: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum QrValidationError {
    Oversized,
    InvalidJson,
    UnsupportedVersion(u16),
    EmptyName,
    NoValidIps,
    InvalidPort,
    InvalidFingerprint,
    InvalidToken,
}

/// Strip control characters and clamp UTF-8 byte length cleanly.
pub fn sanitize_device_name(raw: &str) -> String {
    let cleaned: String = raw
        .chars()
        .filter(|c| !c.is_control())
        .collect::<String>()
        .trim()
        .to_string();
    if cleaned.len() <= MAX_DEVICE_NAME_LEN {
        return cleaned;
    }
    let mut end = MAX_DEVICE_NAME_LEN;
    while !cleaned.is_char_boundary(end) {
        end -= 1;
    }
    cleaned[..end].trim().to_string()
}

/// Encode bytes to lowercase hex without extra dependencies.
pub fn hex_encode(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 0x0F) as usize] as char);
    }
    out
}

/// Decode exact-length hex string into a fixed byte array.
pub fn hex_decode_exact<const N: usize>(s: &str) -> Option<[u8; N]> {
    let trimmed = s.trim();
    if trimmed.len() != N * 2 {
        return None;
    }
    let bytes = trimmed.as_bytes();
    let mut out = [0u8; N];
    for i in 0..N {
        let hi = hex_nibble(bytes[i * 2])?;
        let lo = hex_nibble(bytes[i * 2 + 1])?;
        out[i] = (hi << 4) | lo;
    }
    Some(out)
}

#[inline]
fn hex_nibble(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

/// Parsed and validated QR payload alongside decoded binary fields.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ValidatedQr {
    pub payload: QrPayload,
    pub fp: [u8; CERT_FP_LEN],
    pub token: [u8; PAIR_TOKEN_LEN],
    pub ips: Vec<Ipv4Addr>,
}

impl QrPayload {
    pub fn to_json(&self) -> Result<String, String> {
        serde_json::to_string(self).map_err(|e| format!("QR encode failed: {e}"))
    }

    pub fn parse_and_validate(raw: &str) -> Result<ValidatedQr, QrValidationError> {
        if raw.len() > MAX_QR_PAYLOAD_LEN {
            return Err(QrValidationError::Oversized);
        }
        let mut parsed: QrPayload =
            serde_json::from_str(raw.trim()).map_err(|_| QrValidationError::InvalidJson)?;
        if parsed.v != PROTOCOL_VERSION {
            return Err(QrValidationError::UnsupportedVersion(parsed.v));
        }
        parsed.name = sanitize_device_name(&parsed.name);
        if parsed.name.is_empty() {
            return Err(QrValidationError::EmptyName);
        }
        if parsed.port == 0 {
            return Err(QrValidationError::InvalidPort);
        }
        let valid_ips: Vec<Ipv4Addr> = parsed
            .ips
            .iter()
            .filter_map(|s| s.trim().parse::<Ipv4Addr>().ok())
            .filter(|ip| !ip.is_unspecified())
            .collect();
        if valid_ips.is_empty() {
            return Err(QrValidationError::NoValidIps);
        }
        let fp = hex_decode_exact::<CERT_FP_LEN>(&parsed.fp)
            .ok_or(QrValidationError::InvalidFingerprint)?;
        let token = hex_decode_exact::<PAIR_TOKEN_LEN>(&parsed.tok)
            .ok_or(QrValidationError::InvalidToken)?;
        parsed.fp = hex_encode(&fp);
        parsed.tok = hex_encode(&token);
        parsed.ips = valid_ips.iter().map(ToString::to_string).collect();
        Ok(ValidatedQr {
            payload: parsed,
            fp,
            token,
            ips: valid_ips,
        })
    }
}
