import { useEffect, useState } from "react";
import { invoke } from "@tauri-apps/api/core";
import { BrandMark } from "./BrandMark";
import { ConnectionDoctor } from "./ConnectionDoctor";
import { DeckEditor } from "./DeckEditor";
import { GamepadTester } from "./GamepadTester";
import { SharePanel } from "./SharePanel";
import {
  THEME_PACKS,
  type ThemeMode,
  type ThemePackId,
  applyAndSaveTheme,
  loadSavedTheme,
} from "./theme";

interface PendingApproval {
  phoneName: string;
  phoneFpShort: string;
  sasCode: string;
  peerAddr: string;
}

interface PairedDevice {
  id: string;
  name: string;
  fpShort: string;
  pairedAtUnix: number;
  lastSeenUnix: number;
}

interface PairingQr {
  qrSvg: string;
  qrJson: string;
  expiresInSecs: number;
}

interface DesktopStatus {
  running: boolean;
  paused: boolean;
  connected: boolean;
  bindAddr: string;
  pcName: string;
  pcFpShort: string;
  clientName: string | null;
  clientAddr: string | null;
  clientFpShort: string | null;
  pairingActive: boolean;
  pairingRemainingSecs: number;
  pendingApproval: PendingApproval | null;
  packetsReceived: number;
  gapCount: number;
  ignoredStale: number;
  malformedDropped: number;
  authFailures: number;
  rateLimitedCount: number;
  releaseAllCalls: number;
  inputCount: number;
  inputMinUs: number;
  inputMedianUs: number;
  inputP95Us: number;
  inputMaxUs: number;
  hotkeyRegistered: boolean;
  hotkeyError: string | null;
  mdnsActive: boolean;
  mdnsError: string | null;
  activeDeckId: string;
  launchError: string | null;
  blenderConnected: boolean;
  blenderVersion: string;
  blenderMode: string;
  blenderWorkspace: string;
  blenderPort: number;
  blenderAuthFailures: number;
  gamepadDriverName: string;
  gamepadDriverStatus: string;
  gamepadActive: boolean;
  gamepadError: string | null;
  penActive: boolean;
  penRegionMode: string;
  penAspectLock: boolean;
  devices: PairedDevice[];
}

type NavTab = "home" | "editor" | "gamepad" | "share" | "devices" | "settings";

const EMPTY_STATUS: DesktopStatus = {
  running: false,
  paused: false,
  connected: false,
  bindAddr: "",
  pcName: "",
  pcFpShort: "",
  clientName: null,
  clientAddr: null,
  clientFpShort: null,
  pairingActive: false,
  pairingRemainingSecs: 0,
  pendingApproval: null,
  packetsReceived: 0,
  gapCount: 0,
  ignoredStale: 0,
  malformedDropped: 0,
  authFailures: 0,
  rateLimitedCount: 0,
  releaseAllCalls: 0,
  inputCount: 0,
  inputMinUs: 0,
  inputMedianUs: 0,
  inputP95Us: 0,
  inputMaxUs: 0,
  hotkeyRegistered: true,
  hotkeyError: null,
  mdnsActive: false,
  mdnsError: null,
  activeDeckId: "desktop",
  launchError: null,
  blenderConnected: false,
  blenderVersion: "",
  blenderMode: "",
  blenderWorkspace: "",
  blenderPort: 47831,
  blenderAuthFailures: 0,
  gamepadDriverName: "ViGEmBus v1.22 (Xbox 360)",
  gamepadDriverStatus: "missing",
  gamepadActive: false,
  gamepadError: null,
  penActive: false,
  penRegionMode: "primaryMonitor",
  penAspectLock: true,
  devices: [],
};

function fmtCountdown(secs: number): string {
  const m = Math.floor(secs / 60);
  const s = secs % 60;
  return `${String(m).padStart(2, "0")}:${String(s).padStart(2, "0")}`;
}

function fmtUs(us: number): string {
  return us === 0 ? "—" : `${(us / 1000).toFixed(2)} ms`;
}

function fmtTime(unixSec: number): string {
  if (!unixSec) return "—";
  return new Date(unixSec * 1000).toLocaleString();
}

function ThemePicker({
  pack,
  mode,
  onSelectPack,
  onSelectMode,
  compact = false,
}: {
  pack: ThemePackId;
  mode: ThemeMode;
  onSelectPack: (id: ThemePackId) => void;
  onSelectMode: (m: ThemeMode) => void;
  compact?: boolean;
}) {
  return (
    <section className="panel" aria-label="Appearance theme picker">
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 8 }}>
        <strong style={{ fontSize: 13.5 }}>Appearance</strong>
        <div className="mode-seg" role="group" aria-label="Theme mode">
          <button
            type="button"
            className={mode === "dark" ? "active" : ""}
            onClick={() => onSelectMode("dark")}
          >
            Dark
          </button>
          <button
            type="button"
            className={mode === "light" ? "active" : ""}
            onClick={() => onSelectMode("light")}
          >
            Light
          </button>
        </div>
      </div>

      <div className="swatches">
        {THEME_PACKS.map((t) => (
          <button
            key={t.id}
            type="button"
            className={`swatch-btn ${pack === t.id ? "active" : ""}`}
            onClick={() => onSelectPack(t.id)}
          >
            <span
              className="swatch-dot"
              style={{ background: mode === "dark" ? t.swatchDark : t.swatchLight }}
            />
            <span>{compact ? t.shortName : t.name}</span>
          </button>
        ))}
      </div>

      <p style={{ margin: 0, fontSize: 12, color: "var(--td-muted)" }}>
        Saved locally on this PC. Button positions stay locked across every theme.
      </p>
    </section>
  );
}

export default function App() {
  const initialTheme = loadSavedTheme();
  const [pack, setPack] = useState<ThemePackId>(initialTheme.pack);
  const [mode, setMode] = useState<ThemeMode>(initialTheme.mode);
  const [tab, setTab] = useState<NavTab>("home");

  const [ips, setIps] = useState<string[]>([]);
  const [selectedIp, setSelectedIp] = useState("");
  const [status, setStatus] = useState<DesktopStatus>(EMPTY_STATUS);
  const [qr, setQr] = useState<PairingQr | null>(null);
  const [copied, setCopied] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [renamingId, setRenamingId] = useState<string | null>(null);
  const [renameDraft, setRenameDraft] = useState("");
  const [penTesting, setPenTesting] = useState(false);
  const [penCountdown, setPenCountdown] = useState(0);
  const [penReport, setPenReport] = useState<{
    ok: boolean;
    apiName: string;
    framesSent: number;
    avgInjectUs: number;
    startPressure: number;
    peakPressure: number;
    endPressure: number;
    screenWidth: number;
    screenHeight: number;
    error: string | null;
  } | null>(null);

  async function onRunPenTest() {
    setError(null);
    setPenReport(null);
    setPenTesting(true);
    setPenCountdown(3);
    const tick = window.setInterval(() => {
      setPenCountdown((n) => (n > 0 ? n - 1 : 0));
    }, 1000);
    try {
      const report = await invoke<{
        ok: boolean;
        apiName: string;
        framesSent: number;
        avgInjectUs: number;
        startPressure: number;
        peakPressure: number;
        endPressure: number;
        screenWidth: number;
        screenHeight: number;
        error: string | null;
      }>("run_pen_self_test");
      setPenReport(report);
    } catch (e) {
      setError(String(e));
    } finally {
      window.clearInterval(tick);
      setPenCountdown(0);
      setPenTesting(false);
    }
  }

  useEffect(() => {
    invoke<string[]>("list_local_ips")
      .then((list) => {
        setIps(list);
        if (list.length > 0) setSelectedIp(list[0]);
      })
      .catch((e) => setError(String(e)));

    const poll = () => {
      invoke<DesktopStatus>("get_status")
        .then((s) => {
          setStatus(s);
          if (!s.pairingActive && !s.pendingApproval) {
            setQr(null);
          }
        })
        .catch(() => {});
    };
    poll();
    const timer = window.setInterval(poll, 350);
    return () => window.clearInterval(timer);
  }, []);

  function onSelectPack(next: ThemePackId) {
    setPack(next);
    applyAndSaveTheme(next, mode);
  }

  function onSelectMode(next: ThemeMode) {
    setMode(next);
    applyAndSaveTheme(pack, next);
  }

  async function onStartServer() {
    setError(null);
    try {
      setStatus(await invoke<DesktopStatus>("start_server", { bindIp: selectedIp }));
    } catch (e) {
      setError(String(e));
    }
  }

  async function onStopServer() {
    setError(null);
    setQr(null);
    setStatus(await invoke<DesktopStatus>("stop_server"));
  }

  async function onAddDevice() {
    setError(null);
    setCopied(false);
    try {
      const info = await invoke<PairingQr>("start_pairing");
      setQr(info);
    } catch (e) {
      setError(String(e));
    }
  }

  async function onCancelPairing() {
    setQr(null);
    setStatus(await invoke<DesktopStatus>("cancel_pairing"));
  }

  async function onRespond(allow: boolean) {
    setError(null);
    setQr(null);
    setStatus(await invoke<DesktopStatus>("respond_approval", { allow }));
  }

  async function onSaveRename(id: string) {
    const trimmed = renameDraft.trim();
    if (!trimmed) {
      setRenamingId(null);
      return;
    }
    setError(null);
    try {
      setStatus(await invoke<DesktopStatus>("rename_device", { id, newName: trimmed }));
      setRenamingId(null);
    } catch (e) {
      setError(String(e));
    }
  }

  async function onRevoke(dev: PairedDevice) {
    setError(null);
    try {
      setStatus(await invoke<DesktopStatus>("revoke_device", { id: dev.id }));
    } catch (e) {
      setError(String(e));
    }
  }

  async function onDisconnect() {
    setStatus(await invoke<DesktopStatus>("disconnect_client"));
  }

  async function onTogglePause() {
    setStatus(await invoke<DesktopStatus>("set_paused", { paused: !status.paused }));
  }

  async function onCopyFallback() {
    if (!qr) return;
    await navigator.clipboard.writeText(qr.qrJson);
    setCopied(true);
    window.setTimeout(() => setCopied(false), 1500);
  }

  const dotClass = !status.running
    ? "dot-muted"
    : status.paused
      ? "dot-warn"
      : status.connected
        ? "dot-ok"
        : "dot-muted";

  const pillText = !status.running
    ? "Server stopped"
    : status.paused
      ? "Paused · Input frozen"
      : status.connected
        ? `Connected · ${status.clientName ?? "Phone"}`
        : "Waiting for paired phone";

  const renderDevicesTable = () => (
    <section>
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "baseline", marginBottom: 10 }}>
        <div>
          <h2 className="section-title">Paired devices</h2>
          <p className="section-sub">Removing a phone disconnects it right away and releases any held keys.</p>
        </div>
        <span className="mono" style={{ fontSize: 12, color: "var(--td-muted)" }}>
          {status.devices.length} saved
        </span>
      </div>

      {status.devices.length === 0 ? (
        <div className="panel">
          <p className="section-sub">No paired phones yet. Click <strong>Add a device</strong> to show a one-time QR code.</p>
        </div>
      ) : (
        <table className="dev-table">
          <thead>
            <tr>
              <th>Device</th>
              <th>Status</th>
              <th>Last seen</th>
              <th style={{ textAlign: "right" }}>Actions</th>
            </tr>
          </thead>
          <tbody>
            {status.devices.map((dev) => {
              const isActive = status.connected && status.clientFpShort === dev.fpShort;
              const isEditing = renamingId === dev.id;
              return (
                <tr key={dev.id}>
                  <td>
                    {isEditing ? (
                      <div style={{ display: "flex", gap: 6, alignItems: "center" }}>
                        <input
                          className="input"
                          value={renameDraft}
                          onChange={(e) => setRenameDraft(e.target.value)}
                          onKeyDown={(e) => {
                            if (e.key === "Enter") void onSaveRename(dev.id);
                            if (e.key === "Escape") setRenamingId(null);
                          }}
                          autoFocus
                          aria-label="New device name"
                        />
                        <button className="btn btn-signal btn-sm" type="button" onClick={() => void onSaveRename(dev.id)}>
                          Save
                        </button>
                      </div>
                    ) : (
                      <>
                        <div style={{ fontWeight: 600 }}>{dev.name}</div>
                        <div className="mono" style={{ fontSize: 12, color: "var(--td-muted)" }}>
                          ID {dev.fpShort}
                        </div>
                      </>
                    )}
                  </td>
                  <td>
                    {isActive ? (
                      <span className="pill"><span className="dot dot-ok" />Connected</span>
                    ) : (
                      <span style={{ color: "var(--td-muted)", fontSize: 13 }}>Offline</span>
                    )}
                  </td>
                  <td style={{ color: "var(--td-muted)", fontSize: 13 }}>{fmtTime(dev.lastSeenUnix)}</td>
                  <td>
                    <div className="row-actions">
                      <button
                        className="btn btn-outline btn-sm"
                        type="button"
                        onClick={() => {
                          setRenamingId(dev.id);
                          setRenameDraft(dev.name);
                        }}
                      >
                        Rename
                      </button>
                      <button className="btn btn-danger btn-sm" type="button" onClick={() => void onRevoke(dev)}>
                        Remove
                      </button>
                    </div>
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      )}
    </section>
  );

  return (
    <div className="shell">
      <aside className="sidebar">
        <div className="brand">
          <BrandMark pack={pack} />
          <span>Touch Deck</span>
        </div>

        <nav className="nav" aria-label="Main navigation">
          <button
            type="button"
            className={`nav-btn ${tab === "home" ? "active" : ""}`}
            onClick={() => setTab("home")}
          >
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <path d="M3 10.5 12 3l9 7.5" /><path d="M5 10v10h14V10" />
            </svg>
            Home &amp; Pairing
          </button>

          <button
            type="button"
            className={`nav-btn ${tab === "editor" ? "active" : ""}`}
            onClick={() => setTab("editor")}
          >
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <rect x="3" y="3" width="7" height="7" rx="1.5" /><rect x="14" y="3" width="7" height="7" rx="1.5" />
              <rect x="3" y="14" width="7" height="7" rx="1.5" /><rect x="14" y="14" width="7" height="7" rx="1.5" />
            </svg>
            Deck Editor
          </button>

          <button
            type="button"
            className={`nav-btn ${tab === "gamepad" ? "active" : ""}`}
            onClick={() => setTab("gamepad")}
          >
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <rect x="2" y="7" width="20" height="10" rx="5" />
              <path d="M6 12h4M8 10v4" />
              <circle cx="15.5" cy="11" r=".8" fill="currentColor" />
              <circle cx="18" cy="13" r=".8" fill="currentColor" />
            </svg>
            Gamepad Tester
          </button>

          <button
            type="button"
            className={`nav-btn ${tab === "share" ? "active" : ""}`}
            onClick={() => setTab("share")}
          >
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <path d="M7 10l5-5 5 5" /><path d="M12 5v10" /><path d="M5 19h14" />
            </svg>
            File &amp; Clipboard
          </button>

          <button
            type="button"
            className={`nav-btn ${tab === "devices" ? "active" : ""}`}
            onClick={() => setTab("devices")}
          >
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <rect x="7" y="2" width="10" height="20" rx="2" /><path d="M11 18h2" />
            </svg>
            Paired Devices
          </button>

          <button
            type="button"
            className={`nav-btn ${tab === "settings" ? "active" : ""}`}
            onClick={() => setTab("settings")}
          >
            <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
              <circle cx="12" cy="12" r="3" />
              <path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z" />
            </svg>
            Settings
          </button>
        </nav>

        <div className="sidebar-foot">
          <button
            type="button"
            className={`btn pause-btn ${status.paused ? "paused" : ""}`}
            onClick={() => void onTogglePause()}
            disabled={!status.running}
          >
            <span>{status.paused ? "Resume input" : "Pause all input"}</span>
            <span className="mono" style={{ fontSize: 11, fontWeight: 500, opacity: 0.78 }}>
              Ctrl + Alt + Shift + P
            </span>
          </button>
          <p className="limit-note">
            v2.0.0 · Normal-permission mode: cannot control admin windows, UAC prompts, or the lock screen.
          </p>
        </div>
      </aside>

      <div className="main">
        <header className="topbar">
          <div className="topbar-left">
            <h1 className="display">{status.pcName || "Touch Deck PC"}</h1>
            <span className="pill">
              <span className={`dot ${dotClass}`} />
              <span>{pillText}</span>
            </span>
          </div>

          <div className="link-rail">
            <strong>{status.clientName || "Phone"}</strong>
            <i />
            <span>{status.mdnsActive ? "mDNS" : "LAN"}</span>
            <i />
            <strong>PC</strong>
          </div>

          <div style={{ display: "flex", gap: 10, alignItems: "center" }}>
            {status.connected && (
              <button className="btn btn-outline btn-sm" type="button" onClick={() => void onDisconnect()}>
                Disconnect
              </button>
            )}
          </div>
        </header>

        {tab === "editor" ? (
          <DeckEditor
            pack={pack}
            clientConnected={status.connected}
            clientName={status.clientName}
          />
        ) : (
        <main className="content">
          {error && <div className="alert-banner" style={{ marginBottom: 18 }}>{error}</div>}
          {status.running && status.bindAddr && !status.bindAddr.endsWith(":47830") && (
            <div className="alert-banner" style={{ marginBottom: 18 }}>
              Port 47830 was busy, so Touch Deck fell back to <span className="mono">{status.bindAddr}</span>. Windows Firewall only allows UDP port 47830 — quit any extra Touch Deck copy in the system tray and restart Touch Deck.
            </div>
          )}
          {status.hotkeyError && <div className="alert-banner" style={{ marginBottom: 18 }}>{status.hotkeyError}</div>}
          {status.launchError && <div className="alert-banner" style={{ marginBottom: 18 }}>{status.launchError}</div>}

          {tab === "home" && (
            <div className="home-grid">
              <div className="stack">
                {status.pendingApproval && (
                  <section className="approve-banner" aria-label="Incoming pairing request">
                    <div>
                      <div style={{ fontSize: 14.5, fontWeight: 600 }}>
                        Allow “{status.pendingApproval.phoneName}” to control this PC?
                      </div>
                      <div style={{ fontSize: 12.5, color: "var(--td-muted)", marginTop: 2 }}>
                        Confirm this 6-digit code matches your phone screen before clicking Allow.
                      </div>
                      <div className="sas-code">{status.pendingApproval.sasCode}</div>
                      <div className="mono" style={{ fontSize: 11.5, color: "var(--td-muted)", marginTop: 4 }}>
                        {status.pendingApproval.peerAddr} · ID {status.pendingApproval.phoneFpShort}
                      </div>
                    </div>
                    <div style={{ display: "flex", gap: 10, flexShrink: 0 }}>
                      <button className="btn btn-outline" type="button" onClick={() => void onRespond(false)}>
                        Deny
                      </button>
                      <button className="btn btn-signal" type="button" onClick={() => void onRespond(true)}>
                        Allow device
                      </button>
                    </div>
                  </section>
                )}

                {renderDevicesTable()}

                <section className="panel" aria-label="Connection status">
                  <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", gap: 12 }}>
                    <div>
                      <div style={{ display: "flex", alignItems: "center", gap: 8, fontWeight: 600, fontSize: 13.5 }}>
                        <span className={`dot ${status.running ? "dot-ok" : "dot-warn"}`} />
                        <span>
                          {status.running
                            ? "Ready on local Wi-Fi"
                            : "Server stopped — start it in Settings"}
                        </span>
                      </div>
                      <p className="section-sub" style={{ marginTop: 4 }}>
                        {status.running ? (
                          <>
                            Listening on <span className="mono">{status.bindAddr}</span> (UDP) ·{" "}
                            {status.mdnsActive ? (
                              <>mDNS <span className="mono">_touchdeck._udp</span> active</>
                            ) : (
                              "mDNS unavailable (last-known IP still works)"
                            )}
                          </>
                        ) : (
                          "Choose your Wi-Fi adapter in Settings to accept connections."
                        )}
                      </p>
                    </div>
                    <div style={{ display: "flex", gap: 6, flexShrink: 0 }}>
                      <button className="btn btn-outline btn-sm" type="button" onClick={() => setTab("settings")}>
                        Doctor
                      </button>
                      <button className="btn btn-outline btn-sm" type="button" onClick={() => setTab("settings")}>
                        Settings
                      </button>
                    </div>
                  </div>
                  {status.mdnsError && (
                    <p style={{ margin: 0, fontSize: 12, color: "var(--td-warn)" }}>
                      mDNS note: {status.mdnsError}
                    </p>
                  )}
                </section>
              </div>

              <div className="stack">
                <section className="panel" aria-label="Pair a new device">
                  <div>
                    <h2 className="section-title" style={{ fontSize: 17 }}>Add a device</h2>
                    <p className="section-sub">Single-use pairing code (2-minute limit). Scan from Touch Deck on Android.</p>
                  </div>

                  {qr && status.pairingActive && !status.pendingApproval ? (
                    <>
                      <div className="qr-well">
                        <img
                          className="qr-img"
                          src={`data:image/svg+xml;utf8,${encodeURIComponent(qr.qrSvg)}`}
                          alt="One-time pairing QR code"
                        />
                      </div>
                      <div className="qr-meta">
                        <span>Expires in <strong className="mono">{fmtCountdown(status.pairingRemainingSecs)}</strong></span>
                        <div style={{ display: "flex", gap: 6 }}>
                          <button className="btn btn-outline btn-sm" type="button" onClick={() => void onCopyFallback()}>
                            {copied ? "Copied!" : "Copy text"}
                          </button>
                          <button className="btn btn-outline btn-sm" type="button" onClick={() => void onCancelPairing()}>
                            Cancel
                          </button>
                        </div>
                      </div>
                    </>
                  ) : (
                    <button
                      className="btn btn-signal"
                      type="button"
                      onClick={() => void onAddDevice()}
                      disabled={!status.running || !!status.pendingApproval}
                      style={{ width: "100%" }}
                    >
                      Show pairing QR code
                    </button>
                  )}
                </section>

                <ThemePicker
                  pack={pack}
                  mode={mode}
                  onSelectPack={onSelectPack}
                  onSelectMode={onSelectMode}
                  compact
                />
              </div>
            </div>
          )}

          {tab === "gamepad" && (
            <GamepadTester
              driverName={status.gamepadDriverName}
              driverStatus={status.gamepadDriverStatus}
              gamepadActive={status.gamepadActive}
              clientConnected={status.connected}
              onRefreshDriver={() =>
                void invoke<DesktopStatus>("refresh_gamepad_driver")
                  .then(setStatus)
                  .catch((e) => setError(String(e)))
              }
              onResetGamepad={() =>
                void invoke<DesktopStatus>("reset_gamepad")
                  .then(setStatus)
                  .catch((e) => setError(String(e)))
              }
              onError={setError}
            />
          )}

          {tab === "share" && (
            <SharePanel
              clientConnected={status.connected}
              clientName={status.clientName}
              onError={setError}
            />
          )}

          {tab === "devices" && (
            <div className="stack" style={{ maxWidth: 860 }}>
              {renderDevicesTable()}

              <section className="panel">
                <h2 className="section-title" style={{ fontSize: 16 }}>Live session measurements</h2>
                <div className="diag-grid">
                  <div className="diag-row">
                    <span>PC key ID</span>
                    <span className="mono">{status.pcFpShort || "—"}</span>
                  </div>
                  <div className="diag-row">
                    <span>Active phone</span>
                    <span className="mono">{status.clientAddr || "—"}</span>
                  </div>
                  <div className="diag-row">
                    <span>Move packets / gaps / stale</span>
                    <span className="mono">
                      {status.packetsReceived} / {status.gapCount} / {status.ignoredStale}
                    </span>
                  </div>
                  <div className="diag-row">
                    <span>Dropped malformed</span>
                    <span className="mono">{status.malformedDropped}</span>
                  </div>
                  <div className="diag-row">
                    <span>Auth failures / rate-limited</span>
                    <span className="mono">
                      {status.authFailures} / {status.rateLimitedCount}
                    </span>
                  </div>
                  <div className="diag-row">
                    <span>Safety release-all calls</span>
                    <span className="mono">{status.releaseAllCalls}</span>
                  </div>
                  <div className="diag-row">
                    <span>PC receive → SendInput (med / p95)</span>
                    <span className="mono">
                      {status.inputCount === 0
                        ? "—"
                        : `${fmtUs(status.inputMedianUs)} / ${fmtUs(status.inputP95Us)}`}
                    </span>
                  </div>
                  <div className="diag-row">
                    <span>Global pause hotkey</span>
                    <span className="mono">{status.hotkeyRegistered ? "Active" : "Unavailable"}</span>
                  </div>
                </div>
              </section>
            </div>
          )}

          {tab === "settings" && (
            <div className="stack" style={{ maxWidth: 720 }}>
              <ThemePicker
                pack={pack}
                mode={mode}
                onSelectPack={onSelectPack}
                onSelectMode={onSelectMode}
              />

              <section className="panel">
                <div>
                  <h2 className="section-title" style={{ fontSize: 17 }}>Local Wi-Fi server</h2>
                  <p className="section-sub">Pick the network adapter connected to your home 5 GHz Wi-Fi.</p>
                </div>
                <div style={{ display: "flex", gap: 12, alignItems: "center", flexWrap: "wrap" }}>
                  <select
                    className="input mono"
                    value={selectedIp}
                    onChange={(e) => setSelectedIp(e.target.value)}
                    disabled={status.running}
                    style={{ minWidth: 220 }}
                    aria-label="Local IPv4 address"
                  >
                    {ips.map((ip) => (
                      <option key={ip} value={ip}>{ip}</option>
                    ))}
                  </select>
                  {!status.running ? (
                    <button className="btn btn-signal" type="button" onClick={() => void onStartServer()} disabled={!selectedIp}>
                      Start Server
                    </button>
                  ) : (
                    <button className="btn btn-danger" type="button" onClick={() => void onStopServer()}>
                      Stop Server
                    </button>
                  )}
                </div>
              </section>

              <section className="panel">
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", gap: 12 }}>
                  <div>
                    <h2 className="section-title" style={{ fontSize: 17 }}>Blender 5.2 Bridge</h2>
                    <p className="section-sub">
                      {status.blenderConnected
                        ? `Connected · Blender ${status.blenderVersion || "5.2"} (${status.blenderMode || "OBJECT"})`
                        : "Waiting for Blender on 127.0.0.1 (localhost only with secret token)."}
                    </p>
                  </div>
                  <span className="pill">
                    <span className={`dot ${status.blenderConnected ? "dot-ok" : "dot-muted"}`} />
                    <span className="mono">127.0.0.1:{status.blenderPort || 47831}</span>
                  </span>
                </div>
                <p style={{ margin: 0, fontSize: 12.5, color: "var(--td-muted)" }}>
                  In Blender 5.2 LTS: <strong>Edit → Preferences → Extensions → Install from Disk…</strong> → pick{" "}
                  <span className="mono">touch_deck_blender-0.3.0.zip</span>.
                </p>
                <div style={{ display: "flex", gap: 10, flexWrap: "wrap" }}>
                  <button
                    className="btn btn-outline btn-sm"
                    type="button"
                    onClick={() => void invoke("open_blender_addon_folder").catch((e) => setError(String(e)))}
                  >
                    Open add-on folder
                  </button>
                  <button
                    className="btn btn-outline btn-sm"
                    type="button"
                    onClick={() =>
                      void invoke<DesktopStatus>("rotate_blender_token")
                        .then(setStatus)
                        .catch((e) => setError(String(e)))
                    }
                  >
                    Reset secret token
                  </button>
                </div>
              </section>

              <section className="panel">
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", gap: 12 }}>
                  <div>
                    <h2 className="section-title" style={{ fontSize: 17 }}>Virtual Gamepad (Xbox 360)</h2>
                    <p className="section-sub">
                      {status.gamepadDriverStatus === "ready"
                        ? "Virtual Xbox 360 controller connected and active."
                        : status.gamepadDriverStatus === "standby"
                        ? `${status.gamepadDriverName || "ViGEmBus v1.22"} ready — spawns automatically when Gamepad opens on your phone.`
                        : status.gamepadDriverStatus === "missing"
                        ? "ViGEmBus v1.22.0 driver is not installed on this PC yet."
                        : status.gamepadError || "Virtual gamepad adapter is unavailable."}
                    </p>
                  </div>
                  <span className="pill">
                    <span
                      className={`dot ${
                        status.gamepadDriverStatus === "ready" || status.gamepadDriverStatus === "standby"
                          ? "dot-ok"
                          : status.gamepadDriverStatus === "missing"
                          ? "dot-warn"
                          : "dot-danger"
                      }`}
                    />
                    <span className="mono">
                      {status.gamepadDriverStatus === "ready"
                        ? "Active"
                        : status.gamepadDriverStatus === "standby"
                        ? "Ready"
                        : status.gamepadDriverStatus === "missing"
                        ? "Driver missing"
                        : "Check"}
                    </span>
                  </span>
                </div>
                <p style={{ margin: 0, fontSize: 12.5, color: "var(--td-muted)" }}>
                  {status.gamepadDriverStatus === "missing" ? (
                    <>
                      Install the Microsoft-signed <strong>ViGEmBus v1.22.0</strong> driver (
                      <span className="mono">github.com/nefarius/ViGEmBus/releases/tag/v1.22.0</span>), then click{" "}
                      <strong>Check driver</strong>. Note: ViGEmBus is archived (trademark rename) but remains Microsoft-signed for Windows 11.
                    </>
                  ) : (
                    <>
                      Works with XInput/Steam/standalone games like <strong>The Last of Us Part I</strong> and{" "}
                      <strong>The Forest</strong>. Sticks and triggers reset to neutral on pause or disconnect.
                    </>
                  )}
                </p>
                <div style={{ display: "flex", gap: 10, flexWrap: "wrap" }}>
                  <button
                    className="btn btn-outline btn-sm"
                    type="button"
                    onClick={() =>
                      void invoke<DesktopStatus>("refresh_gamepad_driver")
                        .then(setStatus)
                        .catch((e) => setError(String(e)))
                    }
                  >
                    Check driver
                  </button>
                  <button
                    className="btn btn-outline btn-sm"
                    type="button"
                    onClick={() =>
                      void invoke<DesktopStatus>("reset_gamepad")
                        .then(setStatus)
                        .catch((e) => setError(String(e)))
                    }
                    disabled={!status.gamepadActive}
                  >
                    Reset virtual controller
                  </button>
                </div>
              </section>

              <section className="panel">
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", gap: 12 }}>
                  <div>
                    <h2 className="section-title" style={{ fontSize: 17 }}>Drawing Tablet (Windows Ink PT_PEN)</h2>
                    <p className="section-sub">
                      Maps phone pen strokes onto your screen with zero driver install. Choose whether the pad covers your primary display or all monitors, and lock aspect ratio so circles stay round.
                    </p>
                  </div>
                  <span className="pill">
                    <span className={`dot ${status.penActive ? "dot-ok" : "dot-muted"}`} />
                    <span className="mono">{status.penActive ? "Pen active" : "Idle"}</span>
                  </span>
                </div>
                <div style={{ display: "flex", gap: 10, alignItems: "center", flexWrap: "wrap", marginTop: 10 }}>
                  <button
                    className={`btn btn-sm ${status.penRegionMode !== "fullDesktop" ? "btn-signal" : ""}`}
                    type="button"
                    onClick={() =>
                      void invoke<DesktopStatus>("set_pen_settings", {
                        regionMode: "primaryMonitor",
                        lockAspect: status.penAspectLock,
                      }).then(setStatus)
                    }
                  >
                    Primary Monitor
                  </button>
                  <button
                    className={`btn btn-sm ${status.penRegionMode === "fullDesktop" ? "btn-signal" : ""}`}
                    type="button"
                    onClick={() =>
                      void invoke<DesktopStatus>("set_pen_settings", {
                        regionMode: "fullDesktop",
                        lockAspect: status.penAspectLock,
                      }).then(setStatus)
                    }
                  >
                    Full Virtual Desktop
                  </button>
                  <label style={{ display: "inline-flex", alignItems: "center", gap: 6, fontSize: 13, cursor: "pointer" }}>
                    <input
                      type="checkbox"
                      checked={status.penAspectLock}
                      onChange={(e) =>
                        void invoke<DesktopStatus>("set_pen_settings", {
                          regionMode: status.penRegionMode,
                          lockAspect: e.target.checked,
                        }).then(setStatus)
                      }
                    />
                    Lock aspect ratio
                  </label>
                  <button
                    className="btn btn-sm"
                    type="button"
                    onClick={() => void invoke<DesktopStatus>("reset_pen").then(setStatus)}
                  >
                    Release pen
                  </button>
                </div>
                <div style={{ display: "flex", gap: 10, alignItems: "center", flexWrap: "wrap", marginTop: 12 }}>
                  <button
                    className="btn btn-sm"
                    type="button"
                    disabled={penTesting}
                    onClick={() => void onRunPenTest()}
                  >
                    {penTesting
                      ? penCountdown > 0
                        ? `Switch to Paint / Krita (${penCountdown}s)…`
                        : "Drawing tapered stroke…"
                      : "Test Pen Pressure (3s countdown)"}
                  </button>
                  <span className="section-sub" style={{ margin: 0 }}>
                    Diagnostics: Paint (Calligraphy / Watercolor), Krita, or Blender Sculpt.
                  </span>
                </div>
                {penReport && (
                  <div className="diag-grid" style={{ marginTop: 4 }}>
                    <div className="diag-row">
                      <span>API</span>
                      <span className="mono">{penReport.apiName}</span>
                    </div>
                    <div className="diag-row">
                      <span>Result</span>
                      <span className="mono">{penReport.ok ? "Injected cleanly" : penReport.error || "Failed"}</span>
                    </div>
                    <div className="diag-row">
                      <span>Frames sent</span>
                      <span className="mono">{penReport.framesSent}</span>
                    </div>
                    <div className="diag-row">
                      <span>Avg inject time</span>
                      <span className="mono">{penReport.avgInjectUs} µs</span>
                    </div>
                    <div className="diag-row">
                      <span>Pressure ramp</span>
                      <span className="mono">
                        {penReport.startPressure} → {penReport.peakPressure} → {penReport.endPressure}
                      </span>
                    </div>
                    <div className="diag-row">
                      <span>Primary display</span>
                      <span className="mono">{penReport.screenWidth} × {penReport.screenHeight}</span>
                    </div>
                  </div>
                )}
              </section>

              <ConnectionDoctor />

              <section className="panel">
                <h2 className="section-title" style={{ fontSize: 17 }}>Known limits</h2>
                <ul className="limits-list">
                  <li>Closing this window keeps Touch Deck running in the system tray. Right-click the tray icon → <strong>Quit Touch Deck</strong> to stop and release all held keys.</li>
                  <li>Cannot control administrator windows, the UAC prompt, or the Windows lock screen from a normal-permission app.</li>
                  <li>Some competitive multiplayer games with anti-cheat systems reject virtual controllers. Touch Deck never bypasses anti-cheat checks.</li>
                  <li>Windows Firewall blocks local connections on “Public” Wi-Fi unless Touch Deck UDP port 47830 is allowed on your local subnet.</li>
                  <li>Guest and college Wi-Fi networks sometimes block phones and PCs from talking directly (a phone hotspot works as a fallback).</li>
                  <li>Typed text and pressed keys are never logged or sent to any server.</li>
                </ul>
              </section>
            </div>
          )}
        </main>
        )}
      </div>
    </div>
  );
}
