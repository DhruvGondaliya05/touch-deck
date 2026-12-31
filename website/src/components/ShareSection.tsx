import { useState } from "react";
import { IconCheck, IconShield } from "./Icons";

const STEPS = [
  {
    id: "offer",
    label: "1. Offer",
    pct: 0,
    title: "Incoming file from Android Phone",
    detail: "project-footage.mp4 · 248.6 MB · Encrypted QUIC Stream D",
    status: "Waiting for your decision before writing to disk",
  },
  {
    id: "accept",
    label: "2. Accept",
    pct: 12,
    title: "Accepted into Downloads/Touch Deck",
    detail: "Filename sanitized · Unique path chosen so nothing overwrites",
    status: "Streaming directly to .part file (under 2 MB RAM used)",
  },
  {
    id: "stream",
    label: "3. Stream",
    pct: 68,
    title: "Sending 64 KiB binary chunks",
    detail: "Priority -10 · Trackpad stayed at 1.46 ms median loopback RTT",
    status: "Rolling SHA-256 updating per chunk",
  },
  {
    id: "done",
    label: "4. Verified",
    pct: 100,
    title: "Transfer complete & hash matched",
    detail: "project-footage.mp4 renamed atomically from .part",
    status: "Cancel or disconnect always deletes incomplete .part files",
  },
];

export function ShareSection() {
  const [stepIdx, setStepIdx] = useState(1);
  const step = STEPS[stepIdx];

  return (
    <section className="band band-surface">
      <div className="container share-layout">
        <div>
          <h2 className="section-heading">
            Send any file or link straight across your room.
          </h2>
          <p className="section-lead">
            Built directly on top of your existing encrypted pairing—no cloud upload, no
            browser tabs, and no extra ports. Share photos, videos, PDFs, or text right
            from the Android Share menu into <span className="mono">Downloads/Touch Deck</span>.
          </p>

          <ul className="plain-list">
            <li>
              <IconShield size={18} />
              <div>
                <strong>Accept or decline every transfer</strong>
                <br />
                <span>Incoming files show sender name, safe filename, and exact size first.</span>
              </div>
            </li>
            <li>
              <IconCheck size={18} />
              <div>
                <strong>Constant low memory for large videos</strong>
                <br />
                <span>Bounded 64 KiB chunks stay under a 1 MiB send buffer—even on multi-GB files.</span>
              </div>
            </li>
            <li>
              <IconCheck size={18} />
              <div>
                <strong>Honest clipboard privacy</strong>
                <br />
                <span>One-tap Send and Pull in the foreground. Never secretly reads your Android clipboard.</span>
              </div>
            </li>
          </ul>
        </div>

        <div className="surface-panel share-console">
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 12 }}>
            <strong style={{ fontSize: 15 }}>Simulated Stream D transfer</strong>
            <span className="mono" style={{ fontSize: 12, color: "var(--td-muted)" }}>
              {step.pct}%
            </span>
          </div>

          <div className="share-steps" role="group" aria-label="Transfer stages">
            {STEPS.map((s, i) => (
              <button
                key={s.id}
                type="button"
                className={`share-step-btn ${stepIdx === i ? "active" : ""}`}
                onClick={() => setStepIdx(i)}
              >
                {s.label}
              </button>
            ))}
          </div>

          <div className="share-card">
            <strong style={{ fontSize: 16 }}>{step.title}</strong>
            <span style={{ fontSize: 13.5, color: "var(--td-muted)" }}>{step.detail}</span>
            <div className="progress-track" aria-hidden="true">
              <div className="progress-fill" style={{ width: `${step.pct}%` }} />
            </div>
            <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 10, flexWrap: "wrap" }}>
              <span className="status-inline">
                <span className={`dot ${stepIdx === 3 ? "dot-ok" : "dot-signal"}`} />
                <span style={{ fontSize: 12.5 }}>{step.status}</span>
              </span>
              {stepIdx === 0 && (
                <button
                  type="button"
                  className="btn btn-signal btn-sm"
                  onClick={() => setStepIdx(1)}
                >
                  Accept file
                </button>
              )}
              {stepIdx === 3 && (
                <button
                  type="button"
                  className="btn btn-outline btn-sm"
                  onClick={() => setStepIdx(0)}
                >
                  Replay
                </button>
              )}
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
