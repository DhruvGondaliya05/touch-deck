//! Versioned Stream D framing for direct encrypted file & clipboard sharing
//! (Milestone 11). Uses raw binary frames for 64 KiB file chunks so multi-GB
//! transfers avoid JSON/Base64 overhead and keep RAM flat.

use serde::{Deserialize, Serialize};

pub const TRANSFER_FRAME_CTRL: u8 = 0x01;
pub const TRANSFER_FRAME_CHUNK: u8 = 0x02;

pub const TRANSFER_ID_LEN: usize = 16;
pub const TRANSFER_CHUNK_MAX: usize = 64 * 1024;
pub const TRANSFER_CHUNK_HEADER_LEN: usize = TRANSFER_ID_LEN + 8 + 4; // 28
pub const MAX_TRANSFER_CTRL_BYTES: usize = 256 * 1024;
pub const MAX_CLIPBOARD_BYTES: usize = 128 * 1024;
pub const MAX_FILENAME_CHARS: usize = 120;

/// Control messages carried on Stream D with frame kind `0x01`.
///
/// Privacy rule: NEVER log `ClipboardSet` or `ClipboardData` contents.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum TransferCtrlMsg {
    ClipboardSet {
        text: String,
    },
    ClipboardRequest,
    ClipboardData {
        text: String,
        #[serde(default)]
        empty: bool,
    },
    FileOffer {
        transfer_id: String,
        file_name: String,
        size_bytes: u64,
        #[serde(default)]
        mime: String,
    },
    FileDecision {
        transfer_id: String,
        accepted: bool,
        #[serde(default)]
        reason: String,
    },
    FileDone {
        transfer_id: String,
        sha256_hex: String,
    },
    FileCancel {
        transfer_id: String,
        #[serde(default)]
        reason: String,
    },
    FileError {
        transfer_id: String,
        message: String,
    },
}

/// Raw binary chunk frame carried on Stream D with frame kind `0x02`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TransferChunkFrame {
    pub transfer_id: [u8; TRANSFER_ID_LEN],
    pub offset: u64,
    pub data: Vec<u8>,
}

/// Errors encountered while encoding/decoding Stream D frames.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TransferFrameError {
    Oversized,
    Truncated,
    UnknownKind(u8),
    InvalidPayload,
}

/// Encode a JSON control message with the 5-byte Stream D header.
pub fn encode_transfer_ctrl(msg: &TransferCtrlMsg) -> Result<Vec<u8>, TransferFrameError> {
    if let TransferCtrlMsg::ClipboardSet { text } | TransferCtrlMsg::ClipboardData { text, .. } =
        msg
        && text.len() > MAX_CLIPBOARD_BYTES
    {
        return Err(TransferFrameError::Oversized);
    }
    let payload = serde_json::to_vec(msg).map_err(|_| TransferFrameError::InvalidPayload)?;
    if payload.is_empty() || payload.len() > MAX_TRANSFER_CTRL_BYTES {
        return Err(TransferFrameError::Oversized);
    }
    let mut out = Vec::with_capacity(5 + payload.len());
    out.push(TRANSFER_FRAME_CTRL);
    out.extend_from_slice(&(payload.len() as u32).to_le_bytes());
    out.extend_from_slice(&payload);
    Ok(out)
}

/// Encode a raw 64 KiB (max) binary file chunk frame.
pub fn encode_transfer_chunk(
    transfer_id: [u8; TRANSFER_ID_LEN],
    offset: u64,
    data: &[u8],
) -> Result<Vec<u8>, TransferFrameError> {
    if data.is_empty() || data.len() > TRANSFER_CHUNK_MAX {
        return Err(TransferFrameError::InvalidPayload);
    }
    let payload_len = TRANSFER_CHUNK_HEADER_LEN + data.len();
    let mut out = Vec::with_capacity(5 + payload_len);
    out.push(TRANSFER_FRAME_CHUNK);
    out.extend_from_slice(&(payload_len as u32).to_le_bytes());
    out.extend_from_slice(&transfer_id);
    out.extend_from_slice(&offset.to_le_bytes());
    out.extend_from_slice(&(data.len() as u32).to_le_bytes());
    out.extend_from_slice(data);
    Ok(out)
}

/// Validate a 5-byte Stream D frame header (`kind + payload_len`).
pub fn parse_transfer_header(header: [u8; 5]) -> Result<(u8, usize), TransferFrameError> {
    let kind = header[0];
    let len = u32::from_le_bytes([header[1], header[2], header[3], header[4]]) as usize;
    match kind {
        TRANSFER_FRAME_CTRL => {
            if len == 0 || len > MAX_TRANSFER_CTRL_BYTES {
                return Err(TransferFrameError::Oversized);
            }
            Ok((kind, len))
        }
        TRANSFER_FRAME_CHUNK => {
            let max_len = TRANSFER_CHUNK_HEADER_LEN + TRANSFER_CHUNK_MAX;
            if len <= TRANSFER_CHUNK_HEADER_LEN || len > max_len {
                return Err(TransferFrameError::Oversized);
            }
            Ok((kind, len))
        }
        other => Err(TransferFrameError::UnknownKind(other)),
    }
}

/// Parse the payload bytes of a `TRANSFER_FRAME_CTRL` frame.
pub fn decode_transfer_ctrl(payload: &[u8]) -> Result<TransferCtrlMsg, TransferFrameError> {
    if payload.is_empty() || payload.len() > MAX_TRANSFER_CTRL_BYTES {
        return Err(TransferFrameError::Oversized);
    }
    let msg: TransferCtrlMsg =
        serde_json::from_slice(payload).map_err(|_| TransferFrameError::InvalidPayload)?;
    if let TransferCtrlMsg::ClipboardSet { text } | TransferCtrlMsg::ClipboardData { text, .. } =
        &msg
        && text.len() > MAX_CLIPBOARD_BYTES
    {
        return Err(TransferFrameError::Oversized);
    }
    Ok(msg)
}

/// Parse the payload bytes of a `TRANSFER_FRAME_CHUNK` frame.
pub fn decode_transfer_chunk(payload: &[u8]) -> Result<TransferChunkFrame, TransferFrameError> {
    if payload.len() <= TRANSFER_CHUNK_HEADER_LEN {
        return Err(TransferFrameError::Truncated);
    }
    let mut transfer_id = [0u8; TRANSFER_ID_LEN];
    transfer_id.copy_from_slice(&payload[0..16]);
    let offset = u64::from_le_bytes([
        payload[16],
        payload[17],
        payload[18],
        payload[19],
        payload[20],
        payload[21],
        payload[22],
        payload[23],
    ]);
    let chunk_len =
        u32::from_le_bytes([payload[24], payload[25], payload[26], payload[27]]) as usize;
    if chunk_len == 0
        || chunk_len > TRANSFER_CHUNK_MAX
        || TRANSFER_CHUNK_HEADER_LEN + chunk_len != payload.len()
    {
        return Err(TransferFrameError::InvalidPayload);
    }
    Ok(TransferChunkFrame {
        transfer_id,
        offset,
        data: payload[28..].to_vec(),
    })
}

/// Strip directory traversal, control/illegal characters, trailing dots/spaces,
/// and Windows reserved device names while preserving the file extension.
pub fn sanitize_filename(raw: &str) -> String {
    let last_segment = raw
        .split(['/', '\\'])
        .rfind(|part| !part.trim().is_empty())
        .unwrap_or("");

    let mut cleaned = String::with_capacity(last_segment.len());
    for ch in last_segment.chars() {
        if ch.is_control() || matches!(ch, '<' | '>' | ':' | '"' | '/' | '\\' | '|' | '?' | '*') {
            cleaned.push('_');
        } else {
            cleaned.push(ch);
        }
    }

    let trimmed = cleaned.trim().trim_end_matches(['.', ' ']).to_string();
    if trimmed.is_empty() || trimmed == "." || trimmed == ".." {
        return "received-file".to_string();
    }

    // Preserve extension while capping length safely.
    let (mut stem, ext) = match trimmed.rfind('.') {
        Some(idx) if idx > 0 && trimmed.len() - idx <= 17 => {
            (trimmed[..idx].to_string(), trimmed[idx..].to_string())
        }
        _ => (trimmed, String::new()),
    };

    stem = stem.trim_end_matches(['.', ' ']).to_string();
    if stem.is_empty() {
        return "received-file".to_string();
    }

    // Guard Windows reserved device names (e.g., CON, NUL, COM1..9, LPT1..9).
    let upper_base = stem.split('.').next().unwrap_or(&stem).to_ascii_uppercase();
    if is_windows_reserved_name(&upper_base) {
        stem = format!("_{stem}");
    }

    let max_stem = MAX_FILENAME_CHARS
        .saturating_sub(ext.chars().count())
        .max(1);
    if stem.chars().count() > max_stem {
        stem = stem.chars().take(max_stem).collect();
        stem = stem.trim_end_matches(['.', ' ']).to_string();
        if stem.is_empty() {
            stem = "file".to_string();
        }
    }

    format!("{stem}{ext}")
}

fn is_windows_reserved_name(upper: &str) -> bool {
    matches!(
        upper,
        "CON"
            | "PRN"
            | "AUX"
            | "NUL"
            | "COM1"
            | "COM2"
            | "COM3"
            | "COM4"
            | "COM5"
            | "COM6"
            | "COM7"
            | "COM8"
            | "COM9"
            | "LPT1"
            | "LPT2"
            | "LPT3"
            | "LPT4"
            | "LPT5"
            | "LPT6"
            | "LPT7"
            | "LPT8"
            | "LPT9"
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitize_filename_blocks_traversal_and_reserved_names() {
        assert_eq!(sanitize_filename("../../etc/passwd"), "passwd");
        assert_eq!(
            sanitize_filename(r"C:\Users\me\secret\clip.mp4"),
            "clip.mp4"
        );
        assert_eq!(sanitize_filename("CON.txt"), "_CON.txt");
        assert_eq!(sanitize_filename("nul"), "_nul");
        assert_eq!(sanitize_filename("com1.tar.gz"), "_com1.tar.gz");
        assert_eq!(sanitize_filename("bad<>name?.png...  "), "bad__name_.png");
        assert_eq!(sanitize_filename("..."), "received-file");
        assert_eq!(sanitize_filename(""), "received-file");
        assert_eq!(sanitize_filename("a/b/"), "b");

        let long_name = format!("{}.blend", "x".repeat(200));
        let san = sanitize_filename(&long_name);
        assert!(san.ends_with(".blend"));
        assert!(san.chars().count() <= MAX_FILENAME_CHARS);
    }

    #[test]
    fn transfer_ctrl_and_chunk_round_trip() {
        let ctrl = TransferCtrlMsg::FileOffer {
            transfer_id: "0102030405060708090a0b0c0d0e0f10".to_string(),
            file_name: "video.mp4".to_string(),
            size_bytes: 250_000_000,
            mime: "video/mp4".to_string(),
        };
        let encoded = encode_transfer_ctrl(&ctrl).unwrap();
        let hdr = [encoded[0], encoded[1], encoded[2], encoded[3], encoded[4]];
        let (kind, len) = parse_transfer_header(hdr).unwrap();
        assert_eq!(kind, TRANSFER_FRAME_CTRL);
        assert_eq!(len, encoded.len() - 5);
        assert_eq!(decode_transfer_ctrl(&encoded[5..]).unwrap(), ctrl);

        // Clipboard size cap check
        let huge = TransferCtrlMsg::ClipboardSet {
            text: "a".repeat(MAX_CLIPBOARD_BYTES + 1),
        };
        assert_eq!(
            encode_transfer_ctrl(&huge),
            Err(TransferFrameError::Oversized)
        );

        let id = [0x42u8; TRANSFER_ID_LEN];
        let payload = vec![7u8; 4096];
        let chunk_wire = encode_transfer_chunk(id, 8192, &payload).unwrap();
        let chdr = [
            chunk_wire[0],
            chunk_wire[1],
            chunk_wire[2],
            chunk_wire[3],
            chunk_wire[4],
        ];
        let (ckind, clen) = parse_transfer_header(chdr).unwrap();
        assert_eq!(ckind, TRANSFER_FRAME_CHUNK);
        assert_eq!(clen, chunk_wire.len() - 5);
        let decoded = decode_transfer_chunk(&chunk_wire[5..]).unwrap();
        assert_eq!(decoded.transfer_id, id);
        assert_eq!(decoded.offset, 8192);
        assert_eq!(decoded.data, payload);

        // Reject oversized chunk
        assert_eq!(
            encode_transfer_chunk(id, 0, &vec![0u8; TRANSFER_CHUNK_MAX + 1]),
            Err(TransferFrameError::InvalidPayload)
        );
    }
}
