//! Shared QUIC networking, Milestone 1 experiment server/client, and auth.

pub mod auth;
pub mod client;
pub mod net_info;
pub mod server;
pub mod tls;

pub use auth::{format_secret_code, generate_secret_code, normalize_secret_code};
pub use client::{ClientMetrics, ExperimentClient};
pub use net_info::{candidate_bind_ips, preferred_local_ipv4};
pub use server::{ExperimentServer, ServerMetrics};
pub use tls::format_fp_prefix;
