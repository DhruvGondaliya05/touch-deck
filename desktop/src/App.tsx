import { useEffect, useState } from "react";
import { invoke } from "@tauri-apps/api/core";
import "./App.css";

interface DesktopStatus {
  running: boolean;
  paused: boolean;
  connected: boolean;
  bindAddr: string;
  secretCode: string;
  fpPrefix: string;
  clientAddr: string | null;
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
}

const EMPTY_STATUS: DesktopStatus = {
  running: false,
  paused: false,
  connected: false,
  bindAddr: "",
  secretCode: "",
  fpPrefix: "",
  clientAddr: null,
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
};

function fmtUs(us: number): string {
  return us === 0 ? "—" : `${us} µs (${(us / 1000).toFixed(2)} ms)`;
}

function App() {
  const [ips, setIps] = useState<string[]>([]);
  const [selectedIp, setSelectedIp] = useState("");
  const [status, setStatus] = useState<DesktopStatus>(EMPTY_STATUS);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    invoke<string[]>("list_local_ips")
      .then((list) => {
        setIps(list);
        if (list.length > 0) setSelectedIp(list[0]);
      })
      .catch((e) => setError(String(e)));

    const timer = window.setInterval(() => {
      invoke<DesktopStatus>("get_status")
        .then(setStatus)
        .catch(() => {});
    }, 300);
    return () => window.clearInterval(timer);
  }, []);

  async function onStart() {
    setError(null);
    try {
      setStatus(await invoke<DesktopStatus>("start_experiment", { bindIp: selectedIp }));
    } catch (e) {
      setError(String(e));
    }
  }

  async function onStop() {
    setError(null);
    setStatus(await invoke<DesktopStatus>("stop_experiment"));
  }

  async function onDisconnect() {
    setStatus(await invoke<DesktopStatus>("disconnect_client"));
  }

  async function onTogglePause() {
    setStatus(await invoke<DesktopStatus>("set_paused", { paused: !status.paused }));
  }

  const badgeText = !status.running
    ? "Stopped"
    : status.paused
      ? "Paused (input frozen)"
      : status.connected
        ? "Phone connected"
        : "Waiting for phone";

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
          <h1>Touch Deck — Milestone 1</h1>
          <p className="sub">Latency experiment (runs only while started)</p>
        </div>
        <span className={badgeClass}>{badgeText}</span>
      </header>

      {status.hotkeyError && <p className="warn">{status.hotkeyError}</p>}
      {error && <p className="warn">{error}</p>}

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
          <button className="primary" onClick={onStart} disabled={!selectedIp}>
            Start Experiment
          </button>
        ) : (
          <>
            <button onClick={onTogglePause}>
              {status.paused ? "Resume input" : "Pause input (Ctrl+Alt+Shift+P)"}
            </button>
            <button onClick={onDisconnect} disabled={!status.connected}>
              Disconnect phone
            </button>
            <button className="danger" onClick={onStop}>
              Stop Experiment
            </button>
          </>
        )}
      </section>

      {status.running && (
        <section className="card credentials">
          <div>
            <span className="label">Enter on phone — Address</span>
            <strong className="mono big">{status.bindAddr}</strong>
          </div>
          <div>
            <span className="label">Secret code</span>
            <strong className="mono big accent">{status.secretCode}</strong>
          </div>
          <div>
            <span className="label">Fingerprint prefix (verify matches phone)</span>
            <strong className="mono big">{status.fpPrefix}</strong>
          </div>
        </section>
      )}

      <section className="card">
        <h2>PC Measurements</h2>
        <table>
          <tbody>
            <tr>
              <td>Connected phone</td>
              <td className="mono">{status.clientAddr ?? "—"}</td>
            </tr>
            <tr>
              <td>Move packets received</td>
              <td className="mono">{status.packetsReceived}</td>
            </tr>
            <tr>
              <td>Sequence gaps (lost packets recovered by next total)</td>
              <td className="mono">{status.gapCount}</td>
            </tr>
            <tr>
              <td>Stale / late packets ignored</td>
              <td className="mono">{status.ignoredStale}</td>
            </tr>
            <tr>
              <td>Malformed / oversized dropped</td>
              <td className="mono">{status.malformedDropped}</td>
            </tr>
            <tr>
              <td>Failed codes / rate-limited tries</td>
              <td className="mono">
                {status.authFailures} / {status.rateLimitedCount}
              </td>
            </tr>
            <tr>
              <td>Safety release-all calls</td>
              <td className="mono">{status.releaseAllCalls}</td>
            </tr>
            <tr>
              <td>PC receive → SendInput (min / median / p95 / max)</td>
              <td className="mono">
                {status.inputCount === 0
                  ? "No moves yet"
                  : `${fmtUs(status.inputMinUs)} | ${fmtUs(status.inputMedianUs)} | ${fmtUs(status.inputP95Us)} | ${fmtUs(status.inputMaxUs)}`}
              </td>
            </tr>
          </tbody>
        </table>
      </section>

      <p className="hint">
        If the phone times out connecting, switch your PC Wi-Fi from <strong>Public</strong> to{" "}
        <strong>Private</strong> in Windows Settings (or allow this app through Windows Firewall).
        RTT and one-way delay (±RTT/2) plus touch-batching stats appear on your phone screen.
      </p>
    </main>
  );
}

export default App;
