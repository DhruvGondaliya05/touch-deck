import { useEffect, useState } from "react";
import { invoke } from "@tauri-apps/api/core";
import "./App.css";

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
  devices: PairedDevice[];
}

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
  devices: [],
};

function fmtUs(us: number): string {
  return us === 0 ? "—" : `${us} µs (${(us / 1000).toFixed(2)} ms)`;
}

function fmtTime(unixSec: number): string {
  if (!unixSec) return "—";
  return new Date(unixSec * 1000).toLocaleString();
}

function App() {
  const [ips, setIps] = useState<string[]>([]);
  const [selectedIp, setSelectedIp] = useState("");
  const [status, setStatus] = useState<DesktopStatus>(EMPTY_STATUS);
  const [qr, setQr] = useState<PairingQr | null>(null);
  const [copied, setCopied] = useState(false);
  const [error, setError] = useState<string | null>(null);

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
    const timer = window.setInterval(poll, 300);
    return () => window.clearInterval(timer);
  }, []);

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

  async function onRename(dev: PairedDevice) {
    const next = window.prompt("New name for this phone:", dev.name);
    if (!next || next.trim() === "" || next.trim() === dev.name) return;
    setError(null);
    try {
      setStatus(await invoke<DesktopStatus>("rename_device", { id: dev.id, newName: next.trim() }));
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

  const badgeText = !status.running
    ? "Stopped"
    : status.paused
      ? "Paused (input frozen)"
      : status.connected
        ? `Phone connected: ${status.clientName ?? "Unknown"}`
        : "Waiting for paired phone";

  const badgeClass = !status.running
    ? "badge stopped"
    : status.paused
      ? "badge paused"
      : status.connected
        ? "badge connected"
        : "badge waiting";

  return (
    <main className="panel">
      <header className="top">
        <div>
          <h1>Touch Deck</h1>
          <p className="sub">
            {status.pcName || "PC"} {status.bindAddr ? `• ${status.bindAddr}` : ""}{" "}
            {status.mdnsActive ? "• mDNS on" : ""}
          </p>
        </div>
        <span className={badgeClass}>{badgeText}</span>
      </header>

      {status.hotkeyError && <p className="warn">{status.hotkeyError}</p>}
      {status.mdnsError && <p className="hint">mDNS note: {status.mdnsError} (last-known IP fallback still works.)</p>}
      {error && <p className="warn">{error}</p>}

      {status.pendingApproval && (
        <section className="card approval">
          <h2>Allow “{status.pendingApproval.phoneName}”?</h2>
          <p className="sub">
            Confirm this 6-digit code matches the phone screen before clicking Allow:
          </p>
          <div className="sas mono">{status.pendingApproval.sasCode}</div>
          <p className="hint">
            From {status.pendingApproval.peerAddr} • Fingerprint {status.pendingApproval.phoneFpShort}
          </p>
          <div className="row">
            <button className="primary" onClick={() => onRespond(true)}>
              Allow device
            </button>
            <button className="danger" onClick={() => onRespond(false)}>
              Deny
            </button>
          </div>
        </section>
      )}

      <section className="card controls">
        <label>
          <span>Wi-Fi / Local IP</span>
          <select
            value={selectedIp}
            onChange={(e) => setSelectedIp(e.target.value)}
            disabled={status.running}
          >
            {ips.map((ip) => (
              <option key={ip} value={ip}>
                {ip}
              </option>
            ))}
          </select>
        </label>

        {!status.running ? (
          <button className="primary" onClick={onStartServer} disabled={!selectedIp}>
            Start Server
          </button>
        ) : (
          <>
            <button className="primary" onClick={onAddDevice} disabled={status.pairingActive || !!status.pendingApproval}>
              Add device
            </button>
            <button onClick={onTogglePause}>
              {status.paused ? "Resume input" : "Pause (Ctrl+Alt+Shift+P)"}
            </button>
            <button onClick={onDisconnect} disabled={!status.connected}>
              Disconnect
            </button>
            <button className="danger" onClick={onStopServer}>
              Stop Server
            </button>
          </>
        )}
      </section>

      {qr && status.pairingActive && !status.pendingApproval && (
        <section className="card qr-card">
          <img
            className="qr-img"
            src={`data:image/svg+xml;utf8,${encodeURIComponent(qr.qrSvg)}`}
            alt="One-time pairing QR code"
          />
          <div className="qr-meta">
            <h2>Scan with Touch Deck on Android</h2>
            <p className="sub">
              One-time code expires in <strong className="mono">{status.pairingRemainingSecs}s</strong>.
              Nothing is trusted until you click Allow.
            </p>
            <div className="row">
              <button onClick={onCopyFallback}>
                {copied ? "Copied!" : "Copy pairing text (fallback)"}
              </button>
              <button onClick={onCancelPairing}>Cancel</button>
            </div>
          </div>
        </section>
      )}

      <section className="card">
        <h2>Paired Devices ({status.devices.length})</h2>
        {status.devices.length === 0 ? (
          <p className="sub">No paired phones yet. Click <strong>Add device</strong> to show a QR code.</p>
        ) : (
          <table>
            <thead>
              <tr>
                <th>Device</th>
                <th>Fingerprint</th>
                <th>Last seen</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {status.devices.map((dev) => (
                <tr key={dev.id}>
                  <td>{dev.name}</td>
                  <td className="mono">{dev.fpShort}</td>
                  <td>{fmtTime(dev.lastSeenUnix)}</td>
                  <td className="actions">
                    <button onClick={() => onRename(dev)}>Rename</button>
                    <button className="danger" onClick={() => onRevoke(dev)}>
                      Remove
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </section>

      <section className="card">
        <h2>PC Measurements</h2>
        <table>
          <tbody>
            <tr>
              <td>PC fingerprint prefix</td>
              <td className="mono">{status.pcFpShort || "—"}</td>
            </tr>
            <tr>
              <td>Connected phone</td>
              <td className="mono">
                {status.clientAddr ? `${status.clientName ?? ""} (${status.clientAddr})` : "—"}
              </td>
            </tr>
            <tr>
              <td>Move packets / gaps / stale / malformed</td>
              <td className="mono">
                {status.packetsReceived} / {status.gapCount} / {status.ignoredStale} / {status.malformedDropped}
              </td>
            </tr>
            <tr>
              <td>Auth failures / rate-limited / release-all</td>
              <td className="mono">
                {status.authFailures} / {status.rateLimitedCount} / {status.releaseAllCalls}
              </td>
            </tr>
            <tr>
              <td>PC receive → SendInput (min / med / p95 / max)</td>
              <td className="mono">
                {status.inputCount === 0
                  ? "No moves yet"
                  : `${fmtUs(status.inputMinUs)} | ${fmtUs(status.inputMedianUs)} | ${fmtUs(status.inputP95Us)} | ${fmtUs(status.inputMaxUs)}`}
              </td>
            </tr>
          </tbody>
        </table>
      </section>
    </main>
  );
}

export default App;
