import { useEffect, useState } from "react";
import { invoke } from "@tauri-apps/api/core";

type TransferDirection = "sending" | "receiving";
type TransferStatus =
  | "offered"
  | "waiting_decision"
  | "active"
  | "verifying"
  | "completed"
  | "declined"
  | "cancelled"
  | "failed";

interface TransferItem {
  transferId: string;
  direction: TransferDirection;
  fileName: string;
  sizeBytes: number;
  bytesDone: number;
  speedBps: number;
  status: TransferStatus;
  mime: string;
  savedPath: string | null;
  verifiedSha256: boolean;
  needsAndroidCommit: boolean;
  error: string | null;
}

interface TransferSnapshot {
  version: number;
  streamReady: boolean;
  autoAccept: boolean;
  receiveDir: string | null;
  items: TransferItem[];
  incomingClipboardVersion: number;
  lastError: string | null;
}

const EMPTY_SHARE: TransferSnapshot = {
  version: 0,
  streamReady: false,
  autoAccept: false,
  receiveDir: null,
  items: [],
  incomingClipboardVersion: 0,
  lastError: null,
};

function fmtBytes(n: number): string {
  if (n < 1024) return `${n} B`;
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
  if (n < 1024 * 1024 * 1024) return `${(n / (1024 * 1024)).toFixed(1)} MB`;
  return `${(n / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

function fmtSpeed(bps: number): string {
  if (bps <= 0) return "—";
  return `${fmtBytes(bps)}/s`;
}

export function SharePanel({
  clientConnected,
  clientName,
  onError,
}: {
  clientConnected: boolean;
  clientName: string | null;
  onError: (msg: string | null) => void;
}) {
  const [snap, setSnap] = useState<TransferSnapshot>(EMPTY_SHARE);
  const [notice, setNotice] = useState<string | null>(null);
  const [lastClipVer, setLastClipVer] = useState(0);

  useEffect(() => {
    const poll = () => {
      invoke<TransferSnapshot>("get_share_state")
        .then((next) => {
          setSnap(next);
          if (next.incomingClipboardVersion > lastClipVer && lastClipVer > 0) {
            setNotice(`Clipboard updated from ${clientName ?? "phone"}.`);
          }
          if (next.incomingClipboardVersion !== lastClipVer) {
            setLastClipVer(next.incomingClipboardVersion);
          }
        })
        .catch(() => {});
    };
    poll();
    const t = window.setInterval(poll, 300);
    return () => window.clearInterval(t);
  }, [clientName, lastClipVer]);

  const ready = clientConnected && snap.streamReady;
  const pendingIncoming = snap.items.filter((i) => i.status === "waiting_decision");

  async function onSendClipboard() {
    onError(null);
    setNotice(null);
    try {
      const chars = await invoke<number>("send_pc_clipboard");
      setNotice(`Sent ${chars} characters from PC clipboard to ${clientName ?? "phone"}.`);
    } catch (e) {
      onError(String(e));
    }
  }

  async function onPullClipboard() {
    onError(null);
    setNotice(null);
    try {
      await invoke<void>("pull_phone_clipboard");
      setNotice("Requested clipboard from phone (Android requires Touch Deck open on screen).");
    } catch (e) {
      onError(String(e));
    }
  }

  async function onPickFiles() {
    onError(null);
    setNotice(null);
    try {
      const count = await invoke<number>("pick_and_send_files");
      if (count > 0) {
        setNotice(`Offered ${count} file(s) to ${clientName ?? "phone"}.`);
      }
    } catch (e) {
      onError(String(e));
    }
  }

  async function onRespond(id: string, accepted: boolean) {
    onError(null);
    try {
      await invoke<void>("respond_file_offer", { transferId: id, accepted });
    } catch (e) {
      onError(String(e));
    }
  }

  async function onCancel(id: string) {
    await invoke<void>("cancel_file_transfer", { transferId: id }).catch(() => {});
  }

  async function onToggleAutoAccept(next: boolean) {
    await invoke<void>("set_auto_accept_files", { enabled: next }).catch(() => {});
  }

  async function onOpenFolder() {
    onError(null);
    try {
      await invoke<string>("open_downloads_folder");
    } catch (e) {
      onError(String(e));
    }
  }

  return (
    <div className="stack" style={{ maxWidth: 920 }}>
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 12, flexWrap: "wrap" }}>
        <div>
          <h2 className="section-title">File &amp; Clipboard Share</h2>
          <p className="section-sub">
            Encrypted local Wi-Fi transfer (Stream D, low priority) — trackpad stays responsive even during large videos.
          </p>
        </div>
        <span className="pill">
          <span className={`dot ${ready ? "dot-ok" : "dot-muted"}`} />
          <span>{ready ? `Ready with ${clientName ?? "phone"}` : "Waiting for paired phone"}</span>
        </span>
      </div>

      {notice && <div className="share-notice">{notice}</div>}
      {snap.lastError && <div className="alert-banner">{snap.lastError}</div>}

      {pendingIncoming.map((item) => (
        <section key={item.transferId} className="approve-banner" aria-label="Incoming file offer">
          <div>
            <div style={{ fontSize: 14.5, fontWeight: 600 }}>
              Receive “{item.fileName}” from {clientName ?? "phone"}?
            </div>
            <div className="mono" style={{ fontSize: 12, color: "var(--td-muted)", marginTop: 3 }}>
              {fmtBytes(item.sizeBytes)} · Saves to Downloads\Touch Deck
            </div>
          </div>
          <div style={{ display: "flex", gap: 8, flexShrink: 0 }}>
            <button
              className="btn btn-outline"
              type="button"
              onClick={() => void onRespond(item.transferId, false)}
            >
              Decline
            </button>
            <button
              className="btn btn-signal"
              type="button"
              onClick={() => void onRespond(item.transferId, true)}
            >
              Accept
            </button>
          </div>
        </section>
      ))}

      <div className="share-grid">
        <section className="panel">
          <div>
            <h3 className="section-title" style={{ fontSize: 16 }}>Clipboard Sync</h3>
            <p className="section-sub">
              Explicit 1-tap text &amp; link sharing (max 128 KB). Never logged or saved to disk.
            </p>
          </div>
          <div style={{ display: "flex", gap: 10, flexWrap: "wrap" }}>
            <button
              className="btn btn-signal"
              type="button"
              disabled={!ready}
              onClick={() => void onSendClipboard()}
            >
              Send PC clipboard → Phone
            </button>
            <button
              className="btn btn-outline"
              type="button"
              disabled={!ready}
              onClick={() => void onPullClipboard()}
            >
              Pull Phone clipboard
            </button>
          </div>
          <p className="section-sub" style={{ fontSize: 12 }}>
            Android 10+ only lets apps read the clipboard while open on screen, so pulling works when Touch Deck is visible on your phone.
          </p>
        </section>

        <section className="panel">
          <div>
            <h3 className="section-title" style={{ fontSize: 16 }}>Send Files (Any Size)</h3>
            <p className="section-sub">
              Drop photos, videos, PDFs, ZIPs, or .blend files anywhere onto this window — streams straight from disk in 64 KB chunks.
            </p>
          </div>
          <div className="share-dropzone">
            <strong>Drag &amp; drop files onto Touch Deck</strong>
            <span className="section-sub">Or pick multiple files using the native Windows dialog</span>
            <div style={{ display: "flex", gap: 8, marginTop: 6, flexWrap: "wrap", justifyContent: "center" }}>
              <button
                className="btn btn-signal btn-sm"
                type="button"
                disabled={!ready}
                onClick={() => void onPickFiles()}
              >
                Pick files…
              </button>
              <button
                className="btn btn-outline btn-sm"
                type="button"
                onClick={() => void onOpenFolder()}
              >
                Open Downloads\Touch Deck
              </button>
            </div>
          </div>
          <label className="check-pill" style={{ alignSelf: "flex-start" }}>
            <input
              type="checkbox"
              checked={snap.autoAccept}
              onChange={(e) => void onToggleAutoAccept(e.target.checked)}
            />
            Auto-accept files from paired phone
          </label>
        </section>
      </div>

      <section className="panel">
        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
          <h3 className="section-title" style={{ fontSize: 16 }}>Transfers</h3>
          <span className="mono" style={{ fontSize: 12, color: "var(--td-muted)" }}>
            {snap.items.length} recent
          </span>
        </div>

        {snap.items.length === 0 ? (
          <p className="section-sub">No transfers in this session yet.</p>
        ) : (
          <div className="share-list">
            {snap.items.map((item) => {
              const pct =
                item.sizeBytes > 0
                  ? Math.min(100, Math.round((item.bytesDone / item.sizeBytes) * 100))
                  : item.status === "completed"
                    ? 100
                    : 0;
              const active =
                item.status === "active" ||
                item.status === "offered" ||
                item.status === "waiting_decision" ||
                item.status === "verifying";
              return (
                <div key={item.transferId} className="share-row">
                  <div style={{ display: "flex", justifyContent: "space-between", gap: 10, alignItems: "center" }}>
                    <div style={{ minWidth: 0 }}>
                      <strong className="share-name">
                        {item.direction === "sending" ? "↑ " : "↓ "}
                        {item.fileName}
                      </strong>
                      <div className="mono" style={{ fontSize: 11.5, color: "var(--td-muted)" }}>
                        {fmtBytes(item.bytesDone)} / {fmtBytes(item.sizeBytes)}
                        {item.status === "active" ? ` · ${fmtSpeed(item.speedBps)}` : ""}
                        {item.status === "completed" && item.verifiedSha256 ? " · SHA-256 verified" : ""}
                        {item.status === "completed" ? "" : ` · ${item.status.replace("_", " ")}`}
                      </div>
                      {item.error && (
                        <div style={{ fontSize: 11.5, color: "var(--td-danger)", marginTop: 2 }}>
                          {item.error}
                        </div>
                      )}
                    </div>
                    {active && (
                      <button
                        className="btn btn-outline btn-sm"
                        type="button"
                        onClick={() => void onCancel(item.transferId)}
                      >
                        Cancel
                      </button>
                    )}
                  </div>
                  {(active || item.status === "completed") && (
                    <div className="share-bar-track">
                      <div
                        className={`share-bar-fill ${item.status === "completed" ? "done" : ""}`}
                        style={{ width: `${pct}%` }}
                      />
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </section>
    </div>
  );
}
