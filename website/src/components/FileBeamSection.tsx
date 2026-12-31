import { useState } from "react";
import { IconCheck, IconShield } from "./Icons";

const STAGES = [
  { label: "Offer", pct: 0, title: "project-cut.mp4 · 248.6 MB", note: "Waiting for Accept / Decline before writing to disk." },
  { label: "Accept", pct: 14, title: "Saving to Downloads/Touch Deck", note: "Filename sanitized. Writing safely to temporary .part file." },
  { label: "Stream", pct: 72, title: "64 KiB chunks over Stream D", note: "Priority -10 · 1 MiB cap · trackpad stayed at 1.46 ms med loopback." },
  { label: "Verified", pct: 100, title: "SHA-256 matched · Complete", note: "Atomic rename from .part. Cancel always deletes partial files." },
];

export function FileBeamSection() {
  const [idx, setIdx] = useState(2);
  const st = STAGES[idx];

  return (
    <section id="beam" className="beam-band">
      <div className="wrap beam-grid">
        <div>
          <h2 className="display-lg">Beam files and clipboard straight across your room.</h2>
          <ul className="beam-list">
            <li>
              <IconShield size={18} />
              <div>
                <strong>Accept or decline every incoming file</strong>
                <br />
                <span>Share photos, videos, or PDFs directly from the Android Share menu.</span>
              </div>
            </li>
            <li>
              <IconCheck size={18} />
              <div>
                <strong>Multi-gigabyte files without eating RAM</strong>
                <br />
                <span>Bounded 64 KiB streaming keeps memory flat and leaves your cursor smooth.</span>
              </div>
            </li>
            <li>
              <IconCheck size={18} />
              <div>
                <strong>Foreground-only clipboard sharing</strong>
                <br />
                <span>One-tap Send and Pull. Touch Deck never secretly reads your clipboard in the background.</span>
              </div>
            </li>
          </ul>
        </div>

        <div className="beam-console">
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
            <strong style={{ fontSize: 15 }}>Simulated Stream D transfer</strong>
            <span className="mono" style={{ fontSize: 13, color: "var(--accent-bright)" }}>{st.pct}%</span>
          </div>
          <div className="beam-stages">
            {STAGES.map((s, i) => (
              <button
                key={s.label}
                type="button"
                className={`beam-stage-btn ${idx === i ? "active" : ""}`}
                onClick={() => setIdx(i)}
              >
                {s.label}
              </button>
            ))}
          </div>
          <div>
            <strong style={{ display: "block", fontSize: 19, color: "#fff", marginBottom: 6 }}>
              {st.title}
            </strong>
            <span style={{ fontSize: 13.5, color: "var(--stage-muted)" }}>{st.note}</span>
          </div>
          <div className="beam-bar">
            <div style={{ width: `${st.pct}%` }} />
          </div>
        </div>
      </div>
    </section>
  );
}
