import { useEffect, useRef, useState } from 'react';
import { MousePointer2, Pause, Play, Volume2, Wifi } from 'lucide-react';

const DESK_TILES = [
  { id: 'timeline', title: 'DaVinci Timeline', desc: 'Split · Ripple · Scrub' },
  { id: 'blender', title: 'Blender 5.2 LTS', desc: '1-finger viewport orbit' },
  { id: 'tablet', title: 'Windows Ink PT_PEN', desc: 'Speed taper canvas' },
  { id: 'share', title: 'Downloads/Touch Deck', desc: 'Stream D · 64 KiB' },
];

export function HeroPlayground() {
  const rigRef = useRef<HTMLDivElement>(null);
  const canvasRef = useRef<HTMLDivElement>(null);
  const padRef = useRef<HTMLDivElement>(null);
  const cursorElRef = useRef<HTMLDivElement>(null);
  const dotElRef = useRef<HTMLSpanElement>(null);
  const coordRef = useRef<HTMLSpanElement>(null);

  const targetRef = useRef({ x: 0.72, y: 0.68 });
  const currentRef = useRef({ x: 0.72, y: 0.68 });
  const hotRef = useRef(3);

  const [hotIdx, setHotIdx] = useState(3);
  const [audioOn, setAudioOn] = useState(true);
  const [status, setStatus] = useState('Slide on the phone pad to steer');
  const [pulseCount, setPulseCount] = useState(0);

  // Silky 120Hz rAF exponential lerp driving GPU translate3d directly (zero React drag!)
  useEffect(() => {
    let rafId = 0;
    const tick = () => {
      rafId = requestAnimationFrame(tick);
      const cur = currentRef.current;
      const tgt = targetRef.current;
      cur.x += (tgt.x - cur.x) * 0.24;
      cur.y += (tgt.y - cur.y) * 0.24;

      const cv = canvasRef.current;
      const cursorEl = cursorElRef.current;
      if (cv && cursorEl) {
        const w = cv.clientWidth || 500;
        const h = cv.clientHeight || 224;
        const px = cur.x * (w - 26);
        const py = cur.y * (h - 26);
        cursorEl.style.transform = `translate3d(${px}px, ${py}px, 0)`;
      }

      const pad = padRef.current;
      const dot = dotElRef.current;
      if (pad && dot) {
        const pw = pad.clientWidth || 220;
        const ph = pad.clientHeight || 186;
        dot.style.transform = `translate3d(${cur.x * pw - 8}px, ${cur.y * ph - 8}px, 0)`;
      }

      if (coordRef.current) {
        coordRef.current.textContent = `${Math.round(cur.x * 1920)}, ${Math.round(cur.y * 1080)} px`;
      }
    };
    rafId = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(rafId);
  }, []);

  const handleRigTilt = (e: React.PointerEvent<HTMLDivElement>) => {
    const el = rigRef.current;
    if (!el) return;
    const r = el.getBoundingClientRect();
    const px = (e.clientX - r.left) / r.width - 0.5;
    const py = (e.clientY - r.top) / r.height - 0.5;
    el.style.transform = `perspective(1400px) rotateY(${px * 5}deg) rotateX(${-py * 3.5}deg)`;
  };

  const resetRig = () => {
    if (rigRef.current) {
      rigRef.current.style.transform = 'perspective(1400px) rotateY(0deg) rotateX(0deg)';
    }
  };

  const movePad = (clientX: number, clientY: number) => {
    const rect = padRef.current?.getBoundingClientRect();
    if (!rect || rect.width === 0 || rect.height === 0) return;
    const nx = Math.max(0.04, Math.min(0.94, (clientX - rect.left) / rect.width));
    const ny = Math.max(0.05, Math.min(0.93, (clientY - rect.top) / rect.height));
    targetRef.current = { x: nx, y: ny };
    const nextIdx = (ny > 0.5 ? 1 : 0) * 2 + (nx > 0.5 ? 1 : 0);
    if (nextIdx !== hotRef.current) {
      hotRef.current = nextIdx;
      setHotIdx(nextIdx);
    }
  };

  const tapPad = (e: React.PointerEvent<HTMLDivElement>) => {
    movePad(e.clientX, e.clientY);
    setPulseCount((p) => p + 1);
    setStatus(`Tapped ${DESK_TILES[hotRef.current].title}`);
  };

  return (
    <div
      className="mm-rig-wrap"
      onPointerMove={handleRigTilt}
      onPointerLeave={resetRig}
    >
      <div ref={rigRef} className="mm-rig">
        {/* Simulated Windows 11 Desktop Window */}
        <div className="mm-desktop-win" aria-label="Simulated Windows 11 desktop">
          <div className="mm-win-bar">
            <div className="mm-win-dots" aria-hidden="true">
              <span />
              <span />
              <span />
            </div>
            <div className="mm-win-pill">
              <Wifi size={12} />
              <span>Windows 11 · UDP 47830 · mTLS</span>
            </div>
            <span className="mm-win-badge">{audioOn ? 'Audio on' : 'Paused'}</span>
          </div>

          <div ref={canvasRef} className="mm-win-canvas">
            {DESK_TILES.map((tile, i) => (
              <div key={tile.id} className={`mm-win-tile ${hotIdx === i ? 'is-hot' : ''}`}>
                <strong>{tile.title}</strong>
                <span>{tile.desc}</span>
              </div>
            ))}
            <div ref={cursorElRef} className="mm-cursor-smooth" aria-hidden="true">
              <MousePointer2 size={20} fill="currentColor" strokeWidth={1.6} />
            </div>
          </div>

          <div className="mm-win-foot">
            <span>{status}</span>
            <span className="mm-mono">
              <span ref={coordRef}>1382, 734 px</span> · {pulseCount} taps
            </span>
          </div>
        </div>

        {/* Android Phone Trackpad Controller */}
        <div className="mm-phone-dock" aria-label="Interactive phone trackpad">
          <div className="mm-phone-notch" aria-hidden="true" />
          <div
            ref={padRef}
            className="mm-phone-pad"
            onPointerMove={(e) => movePad(e.clientX, e.clientY)}
            onPointerDown={tapPad}
          >
            <div className="mm-pad-hint">
              <strong>Trackpad</strong>
              <span>Move or tap here</span>
            </div>
            <span ref={dotElRef} className="mm-pad-dot-smooth" />
          </div>

          <div className="mm-phone-keys">
            <button
              type="button"
              className="mm-phone-key"
              onClick={() => {
                setAudioOn((v) => !v);
                setStatus(audioOn ? 'Media paused' : 'Media playing');
              }}
            >
              {audioOn ? <Pause size={13} /> : <Play size={13} />}
              <span>{audioOn ? 'Pause' : 'Play'}</span>
            </button>
            <button
              type="button"
              className="mm-phone-key"
              onClick={() => {
                setStatus('Volume step +2%');
                setPulseCount((p) => p + 1);
              }}
            >
              <Volume2 size={13} />
              <span>Vol +</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
