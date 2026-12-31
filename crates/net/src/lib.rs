//! Shared QUIC mTLS networking, QR pairing, DPAPI identity, trust store, and mDNS.

pub mod auth;
pub mod blender_bridge;
pub mod client;
pub mod deck_store;
pub mod doctor;
pub mod identity;
pub mod mdns;
pub mod net_info;
pub mod pairing;
pub mod server;
pub mod tls;
pub mod transfer;
pub mod trust_store;

pub use blender_bridge::{BlenderBridge, DEFAULT_BLENDER_BRIDGE_PORT};
pub use client::{
    BlenderClientState, ClientMetrics, DeckSyncClientState, GamepadRumbleClientState, PairedPcInfo,
    TouchDeckClient,
};
pub use deck_store::{
    CommunityDeckIndex, CommunityDeckMeta, DeckApprovalSummary, DeckGalleryEntry, DeckStore,
    ImportDecksResult, deck_gallery, preset_decks, starter_deck_bundle,
};
pub use doctor::{
    ConnectionDoctorReport, DoctorCheck, DoctorContext, DoctorStatus, run_pc_connection_doctor,
    same_subnet_24,
};
#[cfg(not(target_os = "android"))]
pub use identity::load_or_create_pc_identity;
pub use identity::{
    DeviceIdentity, compute_sas_code, compute_sha256_fp, deserialize_identity_blob,
    format_sas_code, format_short_fp, generate_identity, serialize_identity_blob,
};
#[cfg(not(target_os = "android"))]
pub use mdns::{MDNS_SERVICE_TYPE, MdnsAdvertiser};
pub use net_info::{candidate_bind_ips, list_local_ipv4s, preferred_local_ipv4};
pub use pairing::{PAIRING_TTL, PairingSession};
pub use server::{
    DEFAULT_PORT, LaunchHandler, LiveGamepadSnapshot, PairingQrInfo, PendingApproval,
    ServerMetrics, TouchDeckServer,
};
pub use transfer::{
    ClipboardReadHandler, ClipboardWriteHandler, OutgoingSource, STREAM_D_PRIORITY,
    STREAM_D_ROLE_BYTE, TransferDirection, TransferItem, TransferManager, TransferSnapshot,
    TransferStatus, unique_path_in_dir,
};
pub use trust_store::{PairedDevice, TrustStore};
