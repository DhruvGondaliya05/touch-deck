//! PC-side mDNS advertiser (`_touchdeck._udp.local.`) so previously paired
//! phones automatically discover the PC when its Wi-Fi IP address changes.
//!
//! Advertises only the PC name, port, protocol version, and public certificate
//! fingerprint — never tokens or secrets.

#[cfg(not(target_os = "android"))]
mod inner {
    use mdns_sd::{ServiceDaemon, ServiceInfo};
    use std::net::Ipv4Addr;

    pub const MDNS_SERVICE_TYPE: &str = "_touchdeck._udp.local.";

    pub struct MdnsAdvertiser {
        daemon: ServiceDaemon,
        fullname: String,
    }

    impl MdnsAdvertiser {
        pub fn start(pc_name: &str, ip: Ipv4Addr, port: u16, fp_hex: &str) -> Result<Self, String> {
            let daemon =
                ServiceDaemon::new().map_err(|e| format!("failed to start mDNS daemon: {e}"))?;
            let instance = sanitize_label(pc_name);
            let host = format!("{instance}.local.");
            let props = [("v", "1"), ("fp", fp_hex)];
            let service = ServiceInfo::new(
                MDNS_SERVICE_TYPE,
                &instance,
                &host,
                std::net::IpAddr::V4(ip),
                port,
                &props[..],
            )
            .map_err(|e| format!("failed to create mDNS service info: {e}"))?;
            let fullname = service.get_fullname().to_string();
            daemon
                .register(service)
                .map_err(|e| format!("failed to register mDNS service: {e}"))?;
            Ok(Self { daemon, fullname })
        }

        pub fn stop(self) {
            let _ = self.daemon.unregister(&self.fullname);
            let _ = self.daemon.shutdown();
        }
    }

    fn sanitize_label(raw: &str) -> String {
        let mut s: String = raw
            .chars()
            .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == ' ')
            .collect();
        s = s.trim().replace(' ', "-");
        if s.is_empty() {
            "Touch-Deck-PC".to_string()
        } else {
            s
        }
    }
}

#[cfg(not(target_os = "android"))]
pub use inner::{MDNS_SERVICE_TYPE, MdnsAdvertiser};
