//! Local IPv4 address discovery without extra dependencies.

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

/// Extract valid non-loopback, non-link-local IPv4 addresses from `ipconfig` output.
pub fn parse_ipconfig_ipv4s(output: &str) -> Vec<Ipv4Addr> {
    let mut found = Vec::new();
    for line in output.lines() {
        let lower = line.to_ascii_lowercase();
        if !lower.contains("ipv4") {
            continue;
        }
        let Some((_, rhs)) = line.split_once(':') else {
            continue;
        };
        let cleaned = rhs.trim().trim_end_matches("(Preferred)").trim();
        if let Ok(ip) = cleaned.parse::<Ipv4Addr>()
            && !ip.is_loopback()
            && !ip.is_unspecified()
            && !ip.is_link_local()
            && !found.contains(&ip)
        {
            found.push(ip);
        }
    }
    found
}

/// Return all active local IPv4 addresses, with `preferred_local_ipv4()` first.
pub fn list_local_ipv4s() -> Vec<Ipv4Addr> {
    let primary = preferred_local_ipv4();
    let mut ips = Vec::new();
    if !primary.is_loopback() && !primary.is_unspecified() {
        ips.push(primary);
    }

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        if let Ok(out) = std::process::Command::new("ipconfig")
            .creation_flags(CREATE_NO_WINDOW)
            .output()
            && out.status.success()
        {
            let text = String::from_utf8_lossy(&out.stdout);
            for ip in parse_ipconfig_ipv4s(&text) {
                if !ips.contains(&ip) {
                    ips.push(ip);
                }
            }
        }
    }

    if ips.is_empty() {
        ips.push(primary);
    }
    ips
}

/// Returns candidate IPv4 bind addresses for the PC Settings dropdown.
pub fn candidate_bind_ips() -> Vec<String> {
    let mut list: Vec<String> = list_local_ipv4s()
        .into_iter()
        .map(|ip| ip.to_string())
        .collect();
    let loopback = Ipv4Addr::LOCALHOST.to_string();
    if !list.contains(&loopback) {
        list.push(loopback);
    }
    list
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_windows_ipconfig_and_skips_link_local() {
        let sample = "\
Wireless LAN adapter Wi-Fi:
   IPv4 Address. . . . . . . . . . . : 192.168.29.150(Preferred)
Ethernet adapter vEthernet (WSL):
   IPv4 Address. . . . . . . . . . . : 172.24.16.1
Ethernet adapter Broken:
   Autoconfiguration IPv4 Address. . : 169.254.12.34
Loopback Pseudo-Interface 1:
   IPv4 Address. . . . . . . . . . . : 127.0.0.1
";
        let ips = parse_ipconfig_ipv4s(sample);
        assert_eq!(
            ips,
            vec![
                Ipv4Addr::new(192, 168, 29, 150),
                Ipv4Addr::new(172, 24, 16, 1),
            ]
        );
    }
}
