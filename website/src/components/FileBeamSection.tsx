import { useEffect, useState } from "react";
import { IconCheck, IconShield } from "./Icons";

const STAGES = [
  { label: "Send", pct: 0, note: "Waiting for PC to accept incoming file." },
  { label: "Accepted", pct: 18, note: "Saving safely into Downloads/Touch Deck." },
  { label: "Transferring", pct: 74, note: "Encrypted chunks flying directly over Wi-Fi — mouse stays smooth." },
  { label: "Complete", pct: 100, note: "File verified with SHA-256 checksum. Ready to open." },
];

export function FileBeamSection() {
  const [stage, setStage] = useState(2);
  const [auto, setAuto] = useState(true);
  const [clipSent, setClipSent] = useState(false);

  useEffect(() => {
    if (!auto) return;
    const id = window.setInterval(() => {
      setStage((s) => (s + 1) % STAGES.length);
    }, 2400);
    return () => window.clearInterval(id);
  }, [auto]);

  const current = STAGES[stage];

  return (
    <section id="beam" className="beam-band">
      <div className="wrap">
        <div className="beam-head">
          <h2 className="display-lg">Drop files and links straight across your room.</h2>
          <p>
            No cables, no email-to-yourself, no cloud limits. Share photos, videos, or
            text directly from your phone&apos;s Share menu into{" "}
            <span className="mono">Downloads/Touch Deck</span>.
          </p>
        </div>

        {/* Visual Phone ↔ Beam ↔ PC Transfer Stage */}
        <div className="beam-scene">
          {/* Phone Side */}
          <div className="beam-device beam-phone">
            <div className="bd-tag">Android Phone</div>
            <div className="bd-file-chip">
              <div className="bd-file-icon">MP4</div>
              <div>
                <strong>vacation-4k.mp4</strong>
                <span className="mono">248.6 MB</span>
              </div>
            </div>
            <button
              type="button"
              className="pill-btn pill-btn-accent pill-btn-sm"
              style={{ width: "100%" }}
              onClick={() => {
                setAuto(false);
                setClipSent(true);
                window.setTimeout(() => setClipSent(false), 1800);
              }}
            >
              {clipSent ? "Link sent to PC" : "Send clipboard link"}
            </button>
          </div>

          {/* Animated Wireless Beam */}
          <div className="beam-bridge" aria-hidden="true">
            <div className="beam-wire">
              <span className={`beam-packet p1 ${stage === 2 ? "fly" : stage === 1 ? "fly-slow" : ""}`} />
              <span className={`beam-packet p2 ${stage === 2 ? "fly" : stage === 1 ? "fly-slow" : ""}`} />
              <span className={`beam-packet p3 ${stage === 2 ? "fly" : stage === 1 ? "fly-slow" : ""}`} />
            </div>
            <span className="beam-pill mono">
              {stage === 3 ? "Verified ✓" : `${current.pct}% · Encrypted`}
            </span>
          </div>

          {/* PC Side */}
          <div className="beam-device beam-pc">
            <div className="bd-tag">Windows PC · Downloads/Touch Deck</div>
            <div className="bd-pc-box">
              <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 8 }}>
                <strong>{current.label}</strong>
                <span className="mono" style={{ color: stage === 3 ? "var(--ok-bright)" : "var(--accent-bright)", fontSize: 12.5 }}>
                  {current.pct}%
                </span>
              </div>
              <div className="beam-bar">
                <div
                  style={{
                    width: `${current.pct}%`,
                    background: stage === 3 ? "var(--ok-bright)" : "var(--accent-bright)",
                  }}
                />
              </div>
              <span className="bd-note">
                {clipSent ? "Clipboard link pasted onto Windows clipboard!" : current.note}
              </span>
            </div>

            <div className="beam-controls">
              {STAGES.map((s, i) => (
                <button
                  key={s.label}
                  type="button"
                  className={stage === i ? "active" : ""}
                  onClick={() => {
                    setAuto(false);
                    setStage(i);
                  }}
                >
                  {s.label}
                </button>
              ))}
            </div>
          </div>
        </div>

        <div className="beam-guarantees">
          <div>
            <IconShield size={18} />
            <span>Accept or decline every incoming file first.</span>
          </div>
          <div>
            <IconCheck size={18} />
            <span>Constant low RAM — handles multi-GB videos effortlessly.</span>
          </div>
          <div>
            <IconCheck size={18} />
            <span>Clipboard only sends when you tap — never in the background.</span>
          </div>
        </div>
      </div>
    </section>
  );
}
