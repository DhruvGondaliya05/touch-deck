import { useEffect, useState } from 'react';
import { Check, ShieldCheck } from 'lucide-react';

const STAGES = [
  { label: 'Send', pct: 0, note: 'Waiting for PC to accept incoming file.' },
  { label: 'Accepted', pct: 18, note: 'Saving safely into Downloads/Touch Deck.' },
  { label: 'Transferring', pct: 74, note: 'Encrypted chunks flying directly over Wi-Fi — mouse stays smooth.' },
  { label: 'Complete', pct: 100, note: 'File verified with SHA-256 checksum. Ready to open.' },
];

export function FileTransferSection() {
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
    <section id="transfer" className="mm-section">
      <div className="mm-inner">
        <div className="ft-head">
          <h2>
            Drop files and links
            <br />
            straight across your room.
          </h2>
          <p>
            No cables, no email-to-yourself, no cloud limits. Share photos, videos, or text directly from your phone&apos;s Share menu into{' '}
            <code className="mm-mono">Downloads/Touch Deck</code>.
          </p>
        </div>

        <div className="ft-bridge">
          {/* Left: Android Phone Card */}
          <div className="ft-device">
            <span className="ft-label mm-mono">Android Phone</span>
            <div className="ft-file-row">
              <div className="ft-file-icon">MP4</div>
              <div>
                <strong>vacation-4k.mp4</strong>
                <small className="mm-mono">248.6 MB</small>
              </div>
            </div>
            <button
              type="button"
              className="ft-send-btn"
              onClick={() => {
                setAuto(false);
                setClipSent(true);
                window.setTimeout(() => setClipSent(false), 1800);
              }}
            >
              {clipSent ? 'Link sent to PC' : 'Send clipboard link'}
            </button>
          </div>

          {/* Center: Animated Wireless Beam */}
          <div className="ft-beam-mid" aria-hidden="true">
            <div className={`ft-dots ${stage === 2 || stage === 1 ? 'is-moving' : ''}`} />
            <span className="ft-verified mm-mono">
              {stage === 3 ? 'Verified ✓' : `${current.pct}% · Encrypted`}
            </span>
          </div>

          {/* Right: Windows PC Card */}
          <div className="ft-device ft-pc">
            <span className="ft-label mm-mono">Windows PC · Downloads/Touch Deck</span>
            <div className="ft-status-box">
              <div className="ft-status-top">
                <strong>{current.label}</strong>
                <span className="mm-mono" style={{ color: stage === 3 ? '#34d399' : '#5B9DFF' }}>
                  {current.pct}%
                </span>
              </div>
              <div className="ft-bar">
                <div
                  className="ft-bar-fill"
                  style={{
                    width: `${current.pct}%`,
                    background: stage === 3 ? '#34d399' : '#5B9DFF',
                  }}
                />
              </div>
              <p>
                {clipSent
                  ? 'Clipboard link pasted onto Windows clipboard!'
                  : current.note}
              </p>
            </div>
            <div className="ft-stage-pills">
              {STAGES.map((s, i) => (
                <button
                  key={s.label}
                  type="button"
                  className={`ft-stage-pill ${stage === i ? 'is-active' : ''}`}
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

        <div className="ft-trust">
          <span>
            <ShieldCheck size={14} /> Accept or decline every incoming file first.
          </span>
          <span>
            <Check size={14} /> Constant low RAM — handles multi-GB videos effortlessly.
          </span>
          <span>
            <Check size={14} /> Clipboard only sends when you tap — never in the background.
          </span>
        </div>
      </div>
    </section>
  );
}
