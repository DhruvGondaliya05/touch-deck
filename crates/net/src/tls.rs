//! Ephemeral TLS 1.3 helpers for the Milestone 1 latency experiment.
//!
//! Certificates live in memory only and are never written to disk or committed.
//! Full persistent QR certificate pinning and mTLS arrive in Milestone 2.

use rcgen::generate_simple_self_signed;
use ring::digest;
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, PrivateKeyDer, PrivatePkcs8KeyDer, ServerName, UnixTime};
use rustls::{ClientConfig, DigitallySignedStruct, Error, ServerConfig, SignatureScheme};
use std::sync::{Arc, Mutex};
use touch_deck_protocol::FINGERPRINT_PREFIX_LEN;

/// ALPN identifier separating Touch Deck Milestone 1 traffic from anything else.
pub const EXPERIMENT_ALPN: &[u8] = b"touch-deck-exp-v1";

/// Generated in-memory certificate and its SHA-256 fingerprint prefix.
pub struct EphemeralCert {
    pub cert_der: CertificateDer<'static>,
    pub key_der: PrivateKeyDer<'static>,
    pub fp_full: [u8; 32],
    pub fp_prefix: [u8; FINGERPRINT_PREFIX_LEN],
}

pub fn format_fp_prefix(prefix: &[u8; FINGERPRINT_PREFIX_LEN]) -> String {
    format!(
        "{:02X}{:02X}-{:02X}{:02X}",
        prefix[0], prefix[1], prefix[2], prefix[3]
    )
}

pub fn generate_ephemeral_server_cert() -> Result<EphemeralCert, String> {
    let subject_alt_names = vec!["touch-deck.local".to_string(), "127.0.0.1".to_string()];
    let certified = generate_simple_self_signed(subject_alt_names)
        .map_err(|e| format!("failed to generate ephemeral cert: {e}"))?;
    let cert_der = certified.cert.der().clone();
    let key_der = PrivateKeyDer::Pkcs8(PrivatePkcs8KeyDer::from(
        certified.signing_key.serialize_der(),
    ));
    let hash = digest::digest(&digest::SHA256, cert_der.as_ref());
    let mut fp_full = [0u8; 32];
    fp_full.copy_from_slice(hash.as_ref());
    let mut fp_prefix = [0u8; FINGERPRINT_PREFIX_LEN];
    fp_prefix.copy_from_slice(&fp_full[..FINGERPRINT_PREFIX_LEN]);
    Ok(EphemeralCert {
        cert_der,
        key_der,
        fp_full,
        fp_prefix,
    })
}

/// `ring` is chosen over `aws-lc-rs` for reliable Windows-to-Android NDK
/// cross-compilation without requiring NASM or CMake on the host.
#[allow(deprecated)]
fn crypto_provider() -> Arc<rustls::crypto::CryptoProvider> {
    Arc::new(rustls::crypto::ring::default_provider())
}

pub fn build_server_config(cert: &EphemeralCert) -> Result<quinn::ServerConfig, String> {
    let provider = crypto_provider();
    let mut tls = ServerConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(|e| format!("TLS 1.3 config failed: {e}"))?
        .with_no_client_auth()
        .with_single_cert(vec![cert.cert_der.clone()], cert.key_der.clone_key())
        .map_err(|e| format!("server cert setup failed: {e}"))?;
    tls.alpn_protocols = vec![EXPERIMENT_ALPN.to_vec()];

    let quic_crypto = quinn::crypto::rustls::QuicServerConfig::try_from(tls)
        .map_err(|e| format!("QUIC server crypto failed: {e}"))?;
    let mut server_config = quinn::ServerConfig::with_crypto(Arc::new(quic_crypto));
    server_config.transport_config(Arc::new(low_latency_transport()));
    Ok(server_config)
}

/// Captures the peer certificate's fingerprint prefix during the Milestone 1
/// experiment so both screens can display it for visual verification alongside
/// the mandatory secret code check.
///
/// NOTE: Replaced by strict QR SHA-256 pinning + mTLS client certs in Milestone 2.
/// Shared slot capturing the server certificate fingerprint prefix during handshake.
pub type SeenFingerprint = Arc<Mutex<Option<[u8; FINGERPRINT_PREFIX_LEN]>>>;

#[derive(Debug)]
struct ExperimentCertVerifier {
    provider: Arc<rustls::crypto::CryptoProvider>,
    seen_prefix: SeenFingerprint,
}

impl ServerCertVerifier for ExperimentCertVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, Error> {
        let hash = digest::digest(&digest::SHA256, end_entity.as_ref());
        let mut prefix = [0u8; FINGERPRINT_PREFIX_LEN];
        prefix.copy_from_slice(&hash.as_ref()[..FINGERPRINT_PREFIX_LEN]);
        if let Ok(mut guard) = self.seen_prefix.lock() {
            *guard = Some(prefix);
        }
        Ok(ServerCertVerified::assertion())
    }

    fn verify_tls12_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, Error> {
        rustls::crypto::verify_tls12_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn verify_tls13_signature(
        &self,
        message: &[u8],
        cert: &CertificateDer<'_>,
        dss: &DigitallySignedStruct,
    ) -> Result<HandshakeSignatureValid, Error> {
        rustls::crypto::verify_tls13_signature(
            message,
            cert,
            dss,
            &self.provider.signature_verification_algorithms,
        )
    }

    fn supported_verify_schemes(&self) -> Vec<SignatureScheme> {
        self.provider
            .signature_verification_algorithms
            .supported_schemes()
    }
}

pub fn build_client_config() -> Result<(quinn::ClientConfig, SeenFingerprint), String> {
    let provider = crypto_provider();
    let seen_prefix = Arc::new(Mutex::new(None));
    let verifier = Arc::new(ExperimentCertVerifier {
        provider: Arc::clone(&provider),
        seen_prefix: Arc::clone(&seen_prefix),
    });

    let mut tls = ClientConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(|e| format!("TLS 1.3 client config failed: {e}"))?
        .dangerous()
        .with_custom_certificate_verifier(verifier)
        .with_no_client_auth();
    tls.alpn_protocols = vec![EXPERIMENT_ALPN.to_vec()];

    let quic_crypto = quinn::crypto::rustls::QuicClientConfig::try_from(tls)
        .map_err(|e| format!("QUIC client crypto failed: {e}"))?;
    let mut client_config = quinn::ClientConfig::new(Arc::new(quic_crypto));
    client_config.transport_config(Arc::new(low_latency_transport()));
    Ok((client_config, seen_prefix))
}

/// Shared QUIC transport tuning: small datagram buffers to avoid bufferbloat
/// and fast idle timeout paired with our 500 ms application heartbeat.
fn low_latency_transport() -> quinn::TransportConfig {
    let mut cfg = quinn::TransportConfig::default();
    if let Ok(timeout) = quinn::IdleTimeout::try_from(std::time::Duration::from_secs(5)) {
        cfg.max_idle_timeout(Some(timeout));
    }
    cfg.max_concurrent_bidi_streams(4u32.into());
    cfg.max_concurrent_uni_streams(0u32.into());
    cfg.datagram_receive_buffer_size(Some(64 * 1024));
    cfg.datagram_send_buffer_size(64 * 1024);
    cfg
}
