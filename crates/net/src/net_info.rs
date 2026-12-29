//! Minimal local IPv4 address detection without extra dependencies.

use std::net::{Ipv4Addr, UdpSocket};

/// Best-effort primary LAN IPv4 address (no packet is actually sent).
pub fn preferred_local_ipv4() -> Ipv4Addr {
    let probe = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0));
    if let Ok(sock) = probe
        && sock.connect(("192.0.2.1", 80)).is_ok()
        && let Ok(addr) = sock.local_addr()
        && let std::net::IpAddr::V4(ip) = addr.ip()
        && !ip.is_loopback()
        && !ip.is_unspecified()
    {
        return ip;
    }
    Ipv4Addr::LOCALHOST
}

/// Returns candidate IPv4 bind addresses for the PC experiment window.
pub fn candidate_bind_ips() -> Vec<String> {
    let primary = preferred_local_ipv4();
    let mut list = vec![primary.to_string()];
    if primary != Ipv4Addr::LOCALHOST {
        list.push(Ipv4Addr::LOCALHOST.to_string());
    }
    list
}
