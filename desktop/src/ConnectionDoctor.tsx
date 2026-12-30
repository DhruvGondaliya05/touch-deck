import { useState } from "react";
import { invoke } from "@tauri-apps/api/core";

export interface DoctorCheck {
  id: string;
  title: string;
  status: "ok" | "warn" | "fail";
  detail: string;
  fix: string;
}

export interface ConnectionDoctorReport {
  protocolVersion: number;
  localIps: string[];
  checks: DoctorCheck[];
  summaryText: string;
}

export function ConnectionDoctor() {
  const [report, setReport] = useState<ConnectionDoctorReport | null>(null);
  const [busy, setBusy] = useState(false);
  const [copied, setCopied] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  async function runChecks() {
    setBusy(true);
    setErr(null);
    setCopied(false);
    try {
      const next = await invoke<ConnectionDoctorReport>("run_connection_doctor");
      setReport(next);
    } catch (e) {
      setErr(String(e));
    } finally {
      setBusy(false);
    }
  }

  async function copySummary() {
    if (!report) return;
    await navigator.clipboard.writeText(report.summaryText);
    setCopied(true);
    window.setTimeout(() => setCopied(false), 1600);
  }

  return (
    <section className="panel" aria-label="Connection Doctor">
      <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", gap: 12, flexWrap: "wrap" }}>
        <div>
          <h2 className="section-title" style={{ fontSize: 17 }}>Connection Doctor</h2>
          <p className="section-sub">
            Checks your server, Wi-Fi profile, firewall rule, mDNS discovery, pause hotkey, and optional add-ons. Read-only — changes nothing.
          </p>
        </div>
        <div style={{ display: "flex", gap: 8, flexShrink: 0 }}>
          {report && (
            <button className="btn btn-outline btn-sm" type="button" onClick={() => void copySummary()}>
              {copied ? "Copied!" : "Copy safe report"}
            </button>
          )}
          <button className="btn btn-signal btn-sm" type="button" onClick={() => void runChecks()} disabled={busy}>
            {busy ? "Checking…" : report ? "Run again" : "Run checks"}
          </button>
        </div>
      </div>

      {err && <div className="alert-banner">{err}</div>}

      {report && (
        <div style={{ display: "flex", flexDirection: "column", gap: 8 }}>
          {report.checks.map((chk) => {
            const dot = chk.status === "ok" ? "dot-ok" : chk.status === "warn" ? "dot-warn" : "dot-danger";
            const badge = chk.status === "ok" ? "OK" : chk.status === "warn" ? "Check" : "Fix needed";
            return (
              <div
                key={chk.id}
                style={{
                  padding: "10px 12px",
                  borderRadius: "var(--td-r-control)",
                  background: "var(--td-well)",
                  border: "1px solid var(--td-hairline)",
                  display: "flex",
                  flexDirection: "column",
                  gap: 4,
                }}
              >
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 10 }}>
                  <div style={{ display: "flex", alignItems: "center", gap: 8, fontWeight: 600, fontSize: 13 }}>
                    <span className={`dot ${dot}`} />
                    <span>{chk.title}</span>
                  </div>
                  <span className="mono" style={{ fontSize: 11.5, color: "var(--td-muted)" }}>
                    {badge}
                  </span>
                </div>
                <div style={{ fontSize: 12.5, color: "var(--td-muted)" }}>{chk.detail}</div>
                {chk.fix && (
                  <div style={{ fontSize: 12.5, color: chk.status === "fail" ? "var(--td-danger)" : "var(--td-text)" }}>
                    <strong>Fix:</strong> {chk.fix}
                  </div>
                )}
              </div>
            );
          })}
        </div>
      )}
    </section>
  );
}
