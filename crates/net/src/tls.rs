//! Strict TLS 1.3 mutual-TLS (mTLS) configuration for Touch Deck.
//!
//! - Phone ALWAYS pins the PC's exact 32-byte SHA-256 certificate fingerprint.
//! - PC ALWAYS requires a valid client certificate (mTLS). Unknown phones are
//!   rejected inside the TLS handshake unless an active QR pairing session is
//!   open (in which case Stream A must still present the valid one-time token
//!   before anything is shown to the owner).

use crate::auth::constant_time_eq;
use crate::identity::{DeviceIdentity, compute_sha256_fp};
use crate::trust_store::TrustStore;
use rustls::client::danger::{HandshakeSignatureValid, ServerCertVerified, ServerCertVerifier};
use rustls::pki_types::{CertificateDer, ServerName, UnixTime};
use rustls::server::danger::{ClientCertVerified, ClientCertVerifier};
use rustls::{
    CertificateError, ClientConfig, DigitallySignedStruct, DistinguishedName, Error, ServerConfig,
    SignatureScheme,
};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use touch_deck_protocol::CERT_FP_LEN;

/// ALPN identifier separating Touch Deck v1 traffic from everything else.
pub const TOUCH_DECK_ALPN: &[u8] = b"touch-deck-v1";

/// `ring` is chosen over `aws-lc-rs` for reliable Windows-to-Android NDK
/// cross-compilation without requiring NASM or CMake on the host.
#[allow(deprecated)]
fn crypto_provider() -> Arc<rustls::crypto::CryptoProvider> {
    Arc::new(rustls::crypto::ring::default_provider())
}

/// Client-side verifier that strictly pins the PC's exact SHA-256 fingerprint.
#[derive(Debug)]
struct PinnedServerCertVerifier {
    expected_fp: [u8; CERT_FP_LEN],
    provider: Arc<rustls::crypto::CryptoProvider>,
}

impl ServerCertVerifier for PinnedServerCertVerifier {
    fn verify_server_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _server_name: &ServerName<'_>,
        _ocsp: &[u8],
        _now: UnixTime,
    ) -> Result<ServerCertVerified, Error> {
        let actual = compute_sha256_fp(end_entity);
        if constant_time_eq(&actual, &self.expected_fp) {
            Ok(ServerCertVerified::assertion())
        } else {
            Err(Error::InvalidCertificate(CertificateError::BadSignature))
        }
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

/// Server-side mTLS verifier requiring a client certificate on every connection.
///
/// If the fingerprint is in the approved trust store, the handshake proceeds.
/// Otherwise, it is rejected immediately UNLESS a QR pairing session is open
/// (and Stream A still verifies the one-time token before any approval popup).
#[derive(Debug)]
struct TouchDeckClientCertVerifier {
    provider: Arc<rustls::crypto::CryptoProvider>,
    trust_store: Arc<Mutex<TrustStore>>,
    pairing_open: Arc<AtomicBool>,
}

impl ClientCertVerifier for TouchDeckClientCertVerifier {
    fn root_hint_subjects(&self) -> &[DistinguishedName] {
        &[]
    }

    fn offer_client_auth(&self) -> bool {
        true
    }

    fn client_auth_mandatory(&self) -> bool {
        true
    }

    fn verify_client_cert(
        &self,
        end_entity: &CertificateDer<'_>,
        _intermediates: &[CertificateDer<'_>],
        _now: UnixTime,
    ) -> Result<ClientCertVerified, Error> {
        let fp = compute_sha256_fp(end_entity);
        let approved = self
            .trust_store
            .lock()
            .map(|store| store.contains_fp(&fp))
            .unwrap_or(false);
        if approved || self.pairing_open.load(Ordering::SeqCst) {
            Ok(ClientCertVerified::assertion())
        } else {
            Err(Error::InvalidCertificate(CertificateError::UnknownIssuer))
        }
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

pub fn build_server_config(
    identity: &DeviceIdentity,
    trust_store: Arc<Mutex<TrustStore>>,
    pairing_open: Arc<AtomicBool>,
) -> Result<quinn::ServerConfig, String> {
    let provider = crypto_provider();
    let client_verifier = Arc::new(TouchDeckClientCertVerifier {
        provider: Arc::clone(&provider),
        trust_store,
        pairing_open,
    });
    let mut tls = ServerConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(|e| format!("TLS 1.3 server config failed: {e}"))?
        .with_client_cert_verifier(client_verifier)
        .with_single_cert(
            vec![identity.cert_der.clone()],
            identity.key_der.clone_key(),
        )
        .map_err(|e| format!("server identity setup failed: {e}"))?;
    tls.alpn_protocols = vec![TOUCH_DECK_ALPN.to_vec()];

    let quic_crypto = quinn::crypto::rustls::QuicServerConfig::try_from(tls)
        .map_err(|e| format!("QUIC server crypto failed: {e}"))?;
    let mut server_config = quinn::ServerConfig::with_crypto(Arc::new(quic_crypto));
    server_config.transport_config(Arc::new(low_latency_transport()));
    Ok(server_config)
}

pub fn build_client_config(
    identity: &DeviceIdentity,
    expected_pc_fp: [u8; CERT_FP_LEN],
) -> Result<quinn::ClientConfig, String> {
    let provider = crypto_provider();
    let server_verifier = Arc::new(PinnedServerCertVerifier {
        expected_fp: expected_pc_fp,
        provider: Arc::clone(&provider),
    });
    let mut tls = ClientConfig::builder_with_provider(provider)
        .with_protocol_versions(&[&rustls::version::TLS13])
        .map_err(|e| format!("TLS 1.3 client config failed: {e}"))?
        .dangerous()
        .with_custom_certificate_verifier(server_verifier)
        .with_client_auth_cert(
            vec![identity.cert_der.clone()],
            identity.key_der.clone_key(),
        )
        .map_err(|e| format!("client identity setup failed: {e}"))?;
    tls.alpn_protocols = vec![TOUCH_DECK_ALPN.to_vec()];

    let quic_crypto = quinn::crypto::rustls::QuicClientConfig::try_from(tls)
        .map_err(|e| format!("QUIC client crypto failed: {e}"))?;
    let mut client_config = quinn::ClientConfig::new(Arc::new(quic_crypto));
    client_config.transport_config(Arc::new(low_latency_transport()));
    Ok(client_config)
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
