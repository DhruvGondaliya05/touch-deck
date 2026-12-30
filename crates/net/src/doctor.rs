//! Read-only PC Connection Doctor checks (`SPEC.md` §6).
//!
//! Never changes firewall or network settings and never includes secrets,
//! tokens, certificates, or typed text in reports.

use crate::net_info::list_local_ipv4s;
use serde::{Deserialize, Serialize};
use std::net::Ipv4Addr;
use touch_deck_protocol::PROTOCOL_VERSION;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum DoctorStatus {
    Ok,
    Warn,
    Fail,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DoctorCheck {
    pub id: String,
    pub title: String,
    pub status: DoctorStatus,
    pub detail: String,
    pub fix: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectionDoctorReport {
    pub protocol_version: u16,
    pub local_ips: Vec<String>,
    pub checks: Vec<DoctorCheck>,
    pub summary_text: String,
}

#[derive(Debug, Clone)]
pub struct DoctorContext {
    pub server_running: bool,
    pub bind_addr: String,
    pub client_connected: bool,
    pub mdns_active: bool,
    pub mdns_error: Option<String>,
    pub hotkey_registered: bool,
    pub blender_connected: bool,
    pub blender_port: u16,
    pub gamepad_driver_status: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct NetworkProfileInfo {
    pub name: String,
    pub category: String,
}

/// Simple `/24` same-subnet check used to flag different networks or mobile data.
pub fn same_subnet_24(a: Ipv4Addr, b: Ipv4Addr) -> bool {
    let oa = a.octets();
    let ob = b.octets();
    oa[0] == ob[0] && oa[1] == ob[1] && oa[2] == ob[2]
}

/// Parse read-only PowerShell probe output containing `PROFILE|` and `FW|` lines.
pub fn parse_windows_probe(output: &str) -> (Vec<NetworkProfileInfo>, Vec<String>) {
    let mut profiles = Vec::new();
    let mut fw_rules = Vec::new();
    for raw in output.lines() {
        let line = raw.trim();
        if let Some(rest) = line.strip_prefix("PROFILE|")
            && let Some((name, category)) = rest.split_once('|')
        {
            profiles.push(NetworkProfileInfo {
                name: name.trim().to_string(),
                category: category.trim().to_string(),
            });
        } else if let Some(rule) = line.strip_prefix("FW|") {
            let trimmed = rule.trim();
            if !trimmed.is_empty() {
                fw_rules.push(trimmed.to_string());
            }
        }
    }
    (profiles, fw_rules)
}

#[cfg(windows)]
fn query_windows_net_and_firewall() -> Option<(Vec<NetworkProfileInfo>, Vec<String>)> {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    let script = concat!(
        "$ErrorActionPreference='SilentlyContinue'; ",
        "Get-NetConnectionProfile | ForEach-Object { Write-Output ('PROFILE|' + $_.Name + '|' + $_.NetworkCategory) }; ",
        "Get-NetFirewallRule -Direction Inbound -Enabled True -Action Allow | ",
        "Where-Object { $_.DisplayName -like '*Touch Deck*' } | ",
        "ForEach-Object { Write-Output ('FW|' + $_.DisplayName) }"
    );
    let out = std::process::Command::new("powershell")
        .args(["-NoProfile", "-NonInteractive", "-Command", script])
        .creation_flags(CREATE_NO_WINDOW)
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    Some(parse_windows_probe(&String::from_utf8_lossy(&out.stdout)))
}

#[cfg(not(windows))]
fn query_windows_net_and_firewall() -> Option<(Vec<NetworkProfileInfo>, Vec<String>)> {
    None
}

/// Run read-only diagnostics on the PC and build a safe shareable summary.
pub fn run_pc_connection_doctor(ctx: &DoctorContext) -> ConnectionDoctorReport {
    let local_ips: Vec<Ipv4Addr> = list_local_ipv4s();
    let local_ip_strs: Vec<String> = local_ips.iter().map(|ip| ip.to_string()).collect();
    let bound_ip: Option<Ipv4Addr> = ctx
        .bind_addr
        .split(':')
        .next()
        .and_then(|s| s.parse::<Ipv4Addr>().ok());

    let mut checks = Vec::new();

    // 1. Server status
    if ctx.server_running {
        let on_loopback = bound_ip.map(|ip| ip.is_loopback()).unwrap_or(false);
        let bound_port: Option<u16> = ctx
            .bind_addr
            .rsplit(':')
            .next()
            .and_then(|s| s.parse::<u16>().ok());
        let wrong_port = bound_port
            .map(|p| p != crate::server::DEFAULT_PORT)
            .unwrap_or(false);
        let (status, detail, fix) = if on_loopback {
            (
                DoctorStatus::Warn,
                format!("Listening on {} (UDP, protocol v{PROTOCOL_VERSION}).", ctx.bind_addr),
                "Server is bound to 127.0.0.1 (this PC only). In Settings, select your Wi-Fi IP address and restart the server.".into(),
            )
        } else if wrong_port {
            (
                DoctorStatus::Fail,
                format!(
                    "Listening on {} instead of default UDP port {} (protocol v{PROTOCOL_VERSION}).",
                    ctx.bind_addr,
                    crate::server::DEFAULT_PORT
                ),
                format!(
                    "Windows Firewall only allows UDP port {}. Another Touch Deck copy (in the system tray) or app is holding port {}. Quit any extra Touch Deck icons in the tray, then restart Touch Deck.",
                    crate::server::DEFAULT_PORT,
                    crate::server::DEFAULT_PORT
                ),
            )
        } else {
            (
                DoctorStatus::Ok,
                format!(
                    "Listening on {} (UDP, protocol v{PROTOCOL_VERSION}).",
                    ctx.bind_addr
                ),
                String::new(),
            )
        };
        checks.push(DoctorCheck {
            id: "server".into(),
            title: "Touch Deck PC server".into(),
            status,
            detail,
            fix,
        });
    } else {
        checks.push(DoctorCheck {
            id: "server".into(),
            title: "Touch Deck PC server".into(),
            status: DoctorStatus::Fail,
            detail: "The local Wi-Fi server is stopped.".into(),
            fix: "Open Settings, pick your home Wi-Fi IPv4 address, and click Start Server.".into(),
        });
    }

    // 2. Network adapters & multi-adapter mismatch hint
    if local_ips.len() > 1 {
        checks.push(DoctorCheck {
            id: "adapters".into(),
            title: "Multiple network adapters found".into(),
            status: DoctorStatus::Warn,
            detail: format!("Detected IPv4 addresses: {}.", local_ip_strs.join(", ")),
            fix: "Make sure Settings uses the IP address of the Wi-Fi your phone is connected to (not USB tethering or a virtual WSL/VPN adapter).".into(),
        });
    } else {
        checks.push(DoctorCheck {
            id: "adapters".into(),
            title: "Local Wi-Fi address".into(),
            status: if local_ips.iter().any(|ip| ip.is_loopback()) {
                DoctorStatus::Fail
            } else {
                DoctorStatus::Ok
            },
            detail: format!("PC IPv4: {}.", local_ip_strs.join(", ")),
            fix: if local_ips.iter().any(|ip| ip.is_loopback()) {
                "Connect this PC to your Wi-Fi router or a phone hotspot, then restart the server."
                    .into()
            } else {
                String::new()
            },
        });
    }

    // 3. Read-only Windows network profile & firewall check
    match query_windows_net_and_firewall() {
        Some((profiles, fw_rules)) => {
            let has_public = profiles
                .iter()
                .any(|p| p.category.eq_ignore_ascii_case("Public"));
            let has_fw = !fw_rules.is_empty();

            let profile_summary = if profiles.is_empty() {
                "No active network profile reported.".to_string()
            } else {
                profiles
                    .iter()
                    .map(|p| format!("{} ({})", p.name, p.category))
                    .collect::<Vec<_>>()
                    .join(", ")
            };

            checks.push(DoctorCheck {
                id: "profile".into(),
                title: "Network profile".into(),
                status: if has_public && !has_fw {
                    DoctorStatus::Warn
                } else {
                    DoctorStatus::Ok
                },
                detail: profile_summary,
                fix: if has_public && !has_fw {
                    "Windows treats Public networks as untrusted and blocks local UDP ports. Reinstall with the Touch Deck installer or switch your home Wi-Fi to Private in Windows Settings.".into()
                } else if has_public {
                    "Public profile detected, but a scoped Touch Deck firewall rule is present.".into()
                } else {
                    String::new()
                },
            });

            checks.push(DoctorCheck {
                id: "firewall".into(),
                title: "Windows Firewall rule".into(),
                status: if has_fw {
                    DoctorStatus::Ok
                } else {
                    DoctorStatus::Warn
                },
                detail: if has_fw {
                    format!("Found inbound allow rule(s): {}.", fw_rules.join(", "))
                } else {
                    "No Touch Deck inbound firewall rule found.".into()
                },
                fix: if has_fw {
                    String::new()
                } else {
                    "Run the Touch Deck v1.0 installer to add a scoped LocalSubnet UDP 47830 firewall rule automatically, or allow UDP 47830 on your local subnet in Windows Defender Firewall.".into()
                },
            });
        }
        None => {
            checks.push(DoctorCheck {
                id: "firewall".into(),
                title: "Windows Firewall & profile".into(),
                status: DoctorStatus::Warn,
                detail: "Could not read Windows Firewall status automatically.".into(),
                fix: "If connecting times out, check that Touch Deck UDP port 47830 is allowed on your LocalSubnet in Windows Defender Firewall.".into(),
            });
        }
    }

    // 4. mDNS auto-discovery
    checks.push(DoctorCheck {
        id: "mdns".into(),
        title: "Automatic discovery (mDNS)".into(),
        status: if ctx.mdns_active {
            DoctorStatus::Ok
        } else {
            DoctorStatus::Warn
        },
        detail: if ctx.mdns_active {
            "Advertising _touchdeck._udp on local Wi-Fi.".into()
        } else {
            ctx.mdns_error
                .clone()
                .unwrap_or_else(|| "mDNS advertiser is unavailable.".into())
        },
        fix: if ctx.mdns_active {
            String::new()
        } else {
            "Phones can still connect using the saved IP or manual address entry.".into()
        },
    });

    // 5. Global pause safety hotkey
    checks.push(DoctorCheck {
        id: "hotkey".into(),
        title: "Emergency pause hotkey".into(),
        status: if ctx.hotkey_registered {
            DoctorStatus::Ok
        } else {
            DoctorStatus::Warn
        },
        detail: if ctx.hotkey_registered {
            "Ctrl + Alt + Shift + P is active.".into()
        } else {
            "Ctrl + Alt + Shift + P could not be registered (another app may use it).".into()
        },
        fix: if ctx.hotkey_registered {
            String::new()
        } else {
            "You can still click Pause all input in the sidebar or system tray anytime.".into()
        },
    });

    // 6. Optional extras (Blender + Virtual Gamepad)
    checks.push(DoctorCheck {
        id: "blender".into(),
        title: "Blender 5.2 bridge (optional)".into(),
        status: DoctorStatus::Ok,
        detail: if ctx.blender_connected {
            format!("Connected on 127.0.0.1:{}.", ctx.blender_port)
        } else {
            format!(
                "Listening on 127.0.0.1:{} (waiting for Blender add-on).",
                ctx.blender_port
            )
        },
        fix: if ctx.blender_connected {
            String::new()
        } else {
            "Only needed for Blender mode. Install touch_deck_blender-0.3.0.zip inside Blender."
                .into()
        },
    });

    let gp_ok = ctx.gamepad_driver_status == "ready" || ctx.gamepad_driver_status == "standby";
    checks.push(DoctorCheck {
        id: "gamepad".into(),
        title: "Xbox 360 gamepad driver (optional)".into(),
        status: if gp_ok {
            DoctorStatus::Ok
        } else {
            DoctorStatus::Warn
        },
        detail: if gp_ok {
            "ViGEmBus v1.22.0 ready.".into()
        } else {
            "ViGEmBus v1.22.0 is not installed.".into()
        },
        fix: if gp_ok {
            String::new()
        } else {
            "Only needed for Gamepad mode. Download Microsoft-signed ViGEmBus v1.22.0 from github.com/nefarius/ViGEmBus/releases/tag/v1.22.0.".into()
        },
    });

    let mut summary = String::new();
    summary.push_str(&format!(
        "Touch Deck PC Connection Doctor (protocol v{PROTOCOL_VERSION})\n"
    ));
    summary.push_str(&format!("Connected phone: {}\n", ctx.client_connected));
    for c in &checks {
        let tag = match c.status {
            DoctorStatus::Ok => "OK",
            DoctorStatus::Warn => "CHECK",
            DoctorStatus::Fail => "FIX",
        };
        summary.push_str(&format!("[{tag}] {}: {}\n", c.title, c.detail));
        if !c.fix.is_empty() {
            summary.push_str(&format!("       Fix: {}\n", c.fix));
        }
    }

    ConnectionDoctorReport {
        protocol_version: PROTOCOL_VERSION,
        local_ips: local_ip_strs,
        checks,
        summary_text: summary.trim_end().to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_profile_and_firewall_lines() {
        let raw = "\
PROFILE|Airtel_5G|Public
PROFILE|HomeNet|Private
FW|Touch Deck (UDP 47830)
noise line
";
        let (profiles, fw) = parse_windows_probe(raw);
        assert_eq!(profiles.len(), 2);
        assert_eq!(profiles[0].name, "Airtel_5G");
        assert_eq!(profiles[0].category, "Public");
        assert_eq!(fw, vec!["Touch Deck (UDP 47830)"]);
    }

    #[test]
    fn subnet_helper_catches_mismatch() {
        assert!(same_subnet_24(
            Ipv4Addr::new(192, 168, 29, 150),
            Ipv4Addr::new(192, 168, 29, 44)
        ));
        assert!(!same_subnet_24(
            Ipv4Addr::new(192, 168, 1, 10),
            Ipv4Addr::new(192, 168, 29, 150)
        ));
    }

    #[test]
    fn flags_non_default_port_blocked_by_firewall() {
        let report = run_pc_connection_doctor(&DoctorContext {
            server_running: true,
            bind_addr: "192.168.29.150:62729".into(),
            client_connected: false,
            mdns_active: true,
            mdns_error: None,
            hotkey_registered: false,
            blender_connected: false,
            blender_port: 47831,
            gamepad_driver_status: "standby".into(),
        });
        let server = report.checks.iter().find(|c| c.id == "server").unwrap();
        assert_eq!(server.status, DoctorStatus::Fail);
        assert!(server.fix.contains("47830"));
    }
}
