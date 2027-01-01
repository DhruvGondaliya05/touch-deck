import { useEffect, useRef, useState } from 'react';
import { ChevronLeft, ChevronRight, Eraser, RotateCcw, Wifi } from 'lucide-react';

type StudioTab = 'tablet' | 'blender' | 'gamepad' | 'presentation';

const STUDIO_TABS: Array<{ id: StudioTab; label: string; spec: string }> = [
  { id: 'tablet', label: 'Drawing Tablet', spec: '134 µs PT_PEN' },
  { id: 'blender', label: 'Blender 5.2', spec: '127.0.0.1 bridge' },
  { id: 'gamepad', label: 'Gamepad', spec: 'ViGEmBus opt.' },
  { id: 'presentation', label: 'Presentation', spec: 'Haptic timer' },
];

const INK_COLORS = ['#5B9DFF', '#EF4444', '#22C55E', '#F59E0B', '#F97316', '#EEF3FA'];

export function PlaygroundSection() {
  const [tab, setTab] = useState<StudioTab>('tablet');

  // === Drawing Tablet: Draw on PHONE -> Live ink on PC MONITOR ===
  const pcCanvasRef = useRef<HTMLCanvasElement>(null);
  const phoneCanvasRef = useRef<HTMLCanvasElement>(null);
  const drawRef = useRef({ active: false, x: 0, y: 0, t: 0, smooth: 0.6 });
  const [inkColor, setInkColor] = useState(INK_COLORS[0]);
  const [pressure, setPressure] = useState(0);
  const [hasInk, setHasInk] = useState(false);

  const drawStart = (e: React.PointerEvent<HTMLCanvasElement>) => {
    const pCv = phoneCanvasRef.current;
    if (!pCv) return;
    pCv.setPointerCapture(e.pointerId);
    const r = pCv.getBoundingClientRect();
    const nx = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
    const ny = Math.max(0, Math.min(1, (e.clientY - r.top) / r.height));
    drawRef.current = { active: true, x: nx, y: ny, t: performance.now(), smooth: 0.62 };
    setHasInk(true);
  };

  const drawMove = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (!drawRef.current.active) return;
    const pCv = phoneCanvasRef.current;
    const mCv = pcCanvasRef.current;
    if (!pCv || !mCv) return;

    const r = pCv.getBoundingClientRect();
    const nx = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
    const ny = Math.max(0, Math.min(1, (e.clientY - r.top) / r.height));
    const now = performance.now();
    const dt = Math.max(4, now - drawRef.current.t) / 1000;
    const spd = Math.hypot((nx - drawRef.current.x) * 320, (ny - drawRef.current.y) * 260) / dt;
    const target = 1 - Math.max(0, Math.min(1, (spd - 80) / 860)) * 0.82;
    const sm = drawRef.current.smooth + (target - drawRef.current.smooth) * 0.28;

    const strokeOn = (cv: HTMLCanvasElement, scale: number) => {
      const ctx = cv.getContext('2d');
      if (!ctx) return;
      ctx.strokeStyle = inkColor;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.lineWidth = (1.8 + sm * 10) * scale;
      ctx.beginPath();
      ctx.moveTo(drawRef.current.x * cv.width, drawRef.current.y * cv.height);
      ctx.lineTo(nx * cv.width, ny * cv.height);
      ctx.stroke();
    };

    strokeOn(pCv, 1);
    strokeOn(mCv, 1.5);

    drawRef.current = { active: true, x: nx, y: ny, t: now, smooth: sm };
    setPressure(Math.round(sm * 1024));
  };

  const drawEnd = () => {
    drawRef.current.active = false;
  };

  const clearInk = () => {
    [phoneCanvasRef.current, pcCanvasRef.current].forEach((cv) => {
      const ctx = cv?.getContext('2d');
      if (cv && ctx) ctx.clearRect(0, 0, cv.width, cv.height);
    });
    setPressure(0);
    setHasInk(false);
  };

  // === Blender 5.2 ===
  const [rot, setRot] = useState({ x: 0.48, y: 0.68 });
  const [blMode, setBlMode] = useState<'Object' | 'Edit' | 'Sculpt'>('Object');
  const orbitRef = useRef<{ x: number; y: number; rx: number; ry: number } | null>(null);

  const verts = [
    [-1, -1, -1], [1, -1, -1], [1, 1, -1], [-1, 1, -1],
    [-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1],
  ];
  const edges = [
    [0, 1], [1, 2], [2, 3], [3, 0],
    [4, 5], [5, 6], [6, 7], [7, 4],
    [0, 4], [1, 5], [2, 6], [3, 7],
  ];
  const project = (v: number[]) => {
    const cy = Math.cos(rot.y);
    const sy = Math.sin(rot.y);
    const cx = Math.cos(rot.x);
    const sx = Math.sin(rot.x);
    const x1 = v[0] * cy - v[2] * sy;
    const z1 = v[0] * sy + v[2] * cy;
    const y2 = v[1] * cx - z1 * sx;
    const z2 = v[1] * sx + z1 * cx;
    const scale = 300 / (4.1 + z2);
    return [240 + x1 * scale, 165 + y2 * scale];
  };

  // === Gamepad ===
  const [stick, setStick] = useState({ x: 0, y: 0 });
  const [gpBtn, setGpBtn] = useState('Idle');
  const stickRef = useRef<HTMLDivElement>(null);
  const draggingStick = useRef(false);

  const moveStick = (clientX: number, clientY: number) => {
    const r = stickRef.current?.getBoundingClientRect();
    if (!r) return;
    const cx = r.left + r.width / 2;
    const cy = r.top + r.height / 2;
    const maxR = r.width * 0.34;
    let dx = clientX - cx;
    let dy = clientY - cy;
    const d = Math.hypot(dx, dy);
    if (d > maxR) {
      dx = (dx / d) * maxR;
      dy = (dy / d) * maxR;
    }
    setStick({ x: dx / maxR, y: dy / maxR });
  };

  // === Presentation ===
  const [slide, setSlide] = useState(4);
  const [blackout, setBlackout] = useState(false);
  const [seconds, setSeconds] = useState(142);
  const [timerOn, setTimerOn] = useState(false);

  useEffect(() => {
    if (!timerOn) return;
    const id = window.setInterval(() => setSeconds((s) => s + 1), 1000);
    return () => window.clearInterval(id);
  }, [timerOn]);

  const fmt = (s: number) =>
    `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;

  const activeMeta = STUDIO_TABS.find((t) => t.id === tab) ?? STUDIO_TABS[0];

  return (
    <section id="playground" className="mm-section">
      <div className="mm-inner">
        <div className="mm-sec-head">
          <h2>
            Interactive studio. <span>Control the PC live.</span>
          </h2>
          <p>
            Draw, orbit, steer, or advance slides on the phone on the right and watch the Windows monitor react instantly.
          </p>
        </div>

        <div className="ps-bar">
          <div className="ps-tabs" role="tablist" aria-label="Interactive controller modes">
            {STUDIO_TABS.map((t) => (
              <button
                key={t.id}
                type="button"
                role="tab"
                aria-selected={tab === t.id}
                className={`ps-tab ${tab === t.id ? 'is-active' : ''}`}
                onClick={() => setTab(t.id)}
              >
                {t.label}
              </button>
            ))}
          </div>
          <span className="ps-spec mm-mono">{activeMeta.spec}</span>
        </div>

        <div className="ps-rig">
          {/* LEFT: Windows PC Monitor */}
          <div className="ps-monitor-wrap">
            <div className="ps-monitor">
              <div className="ps-monitor-top">
                <span className="mm-mono">Windows PC Monitor</span>
                <span className="mm-mono" style={{ color: 'var(--accent)' }}>
                  {activeMeta.label}
                </span>
              </div>

              <div className="ps-monitor-screen">
                {tab === 'tablet' && (
                  <>
                    <canvas ref={pcCanvasRef} width={760} height={380} className="ps-pc-canvas" />
                    {!hasInk && (
                      <span className="ps-pc-empty">Draw on the phone → ink appears here live</span>
                    )}
                  </>
                )}

                {tab === 'blender' && (
                  <div className="ps-pc-center">
                    <svg viewBox="0 0 480 330" className="ps-blender-svg" aria-label="Live Blender 5.2 cube">
                      {edges.map(([a, b], i) => {
                        const p1 = project(verts[a]);
                        const p2 = project(verts[b]);
                        return (
                          <line
                            key={i}
                            x1={p1[0]}
                            y1={p1[1]}
                            x2={p2[0]}
                            y2={p2[1]}
                            stroke="var(--accent)"
                            strokeWidth={blMode === 'Sculpt' ? 3.5 : 2.3}
                            strokeLinecap="round"
                          />
                        );
                      })}
                      {blMode === 'Edit' &&
                        verts.map((v, i) => {
                          const p = project(v);
                          return <circle key={i} cx={p[0]} cy={p[1]} r={5} fill="#EEF3FA" />;
                        })}
                    </svg>
                    <span className="ps-pc-badge mm-mono">
                      {blMode} · X {Math.round((rot.x * 180) / Math.PI)}° · Y {Math.round((rot.y * 180) / Math.PI)}°
                    </span>
                  </div>
                )}

                {tab === 'gamepad' && (
                  <div className="ps-pc-gp">
                    <div className="ps-pc-radar">
                      <div className="ps-radar-cross" />
                      <span
                        className="ps-radar-dot"
                        style={{
                          transform: `translate(${stick.x * 58}px, ${stick.y * 58}px)`,
                        }}
                      />
                    </div>
                    <div className="ps-pc-gp-stats mm-mono">
                      <div><span>LEFT X</span><strong>{stick.x.toFixed(2)}</strong></div>
                      <div><span>LEFT Y</span><strong>{(-stick.y).toFixed(2)}</strong></div>
                      <div><span>BUTTON</span><strong>{gpBtn}</strong></div>
                    </div>
                  </div>
                )}

                {tab === 'presentation' && (
                  <div className={`ps-pc-slide ${blackout ? 'is-blackout' : ''}`}>
                    {blackout ? (
                      <span className="mm-mono">SCREEN BLACKED OUT</span>
                    ) : (
                      <>
                        <small className="mm-mono">TOUCH DECK KEYNOTE</small>
                        <strong>Slide {slide} / 18</strong>
                        <span className="mm-mono">Elapsed {fmt(seconds)}</span>
                      </>
                    )}
                  </div>
                )}
              </div>
            </div>
            <div className="ps-stand-neck" />
            <div className="ps-stand-base" />
          </div>

          {/* CENTER: Dashed Wi-Fi link */}
          <div className="ps-link" aria-hidden="true">
            <span className="ps-link-line" />
            <span className="ps-link-pill mm-mono">
              <Wifi size={11} /> Wi-Fi
            </span>
            <span className="ps-link-line" />
          </div>

          {/* RIGHT: Interactive Android Phone Controller */}
          <div className="ps-phone">
            <div className="ps-phone-notch" />
            <div className="ps-phone-head">
              <strong>Touch Deck</strong>
              <span className="mm-mono">Live</span>
            </div>

            {tab === 'tablet' && (
              <>
                <canvas
                  ref={phoneCanvasRef}
                  width={320}
                  height={320}
                  className="ps-phone-canvas"
                  onPointerDown={drawStart}
                  onPointerMove={drawMove}
                  onPointerUp={drawEnd}
                  onPointerCancel={drawEnd}
                />
                <div className="ps-phone-row">
                  <span className="mm-mono">Pressure {pressure}</span>
                  <button type="button" className="ps-mini-btn" onClick={clearInk}>
                    <Eraser size={11} /> Clear
                  </button>
                </div>
                <div className="ps-swatches">
                  {INK_COLORS.map((c) => (
                    <button
                      key={c}
                      type="button"
                      className={`ps-swatch ${inkColor === c ? 'is-active' : ''}`}
                      style={{ background: c }}
                      onClick={() => setInkColor(c)}
                      aria-label={`Select color ${c}`}
                    />
                  ))}
                </div>
              </>
            )}

            {tab === 'blender' && (
              <>
                <div
                  className="ps-phone-orbit"
                  onPointerDown={(e) => {
                    e.currentTarget.setPointerCapture(e.pointerId);
                    orbitRef.current = { x: e.clientX, y: e.clientY, rx: rot.x, ry: rot.y };
                  }}
                  onPointerMove={(e) => {
                    if (!orbitRef.current) return;
                    const dx = e.clientX - orbitRef.current.x;
                    const dy = e.clientY - orbitRef.current.y;
                    setRot({
                      x: orbitRef.current.rx + dy * 0.015,
                      y: orbitRef.current.ry + dx * 0.015,
                    });
                  }}
                  onPointerUp={() => {
                    orbitRef.current = null;
                  }}
                >
                  <span>Drag to orbit PC viewport</span>
                </div>
                <div className="ps-phone-modes">
                  {(['Object', 'Edit', 'Sculpt'] as const).map((m) => (
                    <button
                      key={m}
                      type="button"
                      className={`ps-mini-btn ${blMode === m ? 'is-active' : ''}`}
                      onClick={() => setBlMode(m)}
                    >
                      {m}
                    </button>
                  ))}
                </div>
                <button
                  type="button"
                  className="ps-mini-btn"
                  style={{ width: '100%' }}
                  onClick={() => setRot({ x: 0.48, y: 0.68 })}
                >
                  <RotateCcw size={12} /> Reset View
                </button>
              </>
            )}

            {tab === 'gamepad' && (
              <div className="ps-phone-gp">
                <div
                  ref={stickRef}
                  className="ps-stick-base"
                  onPointerDown={(e) => {
                    e.currentTarget.setPointerCapture(e.pointerId);
                    draggingStick.current = true;
                    moveStick(e.clientX, e.clientY);
                  }}
                  onPointerMove={(e) => {
                    if (!draggingStick.current) return;
                    moveStick(e.clientX, e.clientY);
                  }}
                  onPointerUp={() => {
                    draggingStick.current = false;
                    setStick({ x: 0, y: 0 });
                  }}
                >
                  <div
                    className="ps-stick-knob"
                    style={{ transform: `translate(${stick.x * 36}px, ${stick.y * 36}px)` }}
                  />
                </div>
                <div className="ps-abxy">
                  {['Y', 'B', 'X', 'A'].map((b) => (
                    <button
                      key={b}
                      type="button"
                      className="ps-abxy-btn"
                      onPointerDown={() => setGpBtn(b)}
                    >
                      {b}
                    </button>
                  ))}
                </div>
              </div>
            )}

            {tab === 'presentation' && (
              <div className="ps-phone-slides">
                <div className="ps-slide-pair">
                  <button
                    type="button"
                    className="ps-slide-big"
                    onClick={() => setSlide((s) => Math.max(1, s - 1))}
                  >
                    <ChevronLeft size={20} /> Prev
                  </button>
                  <button
                    type="button"
                    className="ps-slide-big is-primary"
                    onClick={() => setSlide((s) => Math.min(18, s + 1))}
                  >
                    Next <ChevronRight size={20} />
                  </button>
                </div>
                <button
                  type="button"
                  className={`ps-mini-btn ${blackout ? 'is-active' : ''}`}
                  style={{ width: '100%', padding: '12px' }}
                  onClick={() => setBlackout((v) => !v)}
                >
                  {blackout ? 'Show screen' : 'Blackout screen'}
                </button>
                <button
                  type="button"
                  className="ps-mini-btn"
                  style={{ width: '100%', padding: '12px' }}
                  onClick={() => setTimerOn((v) => !v)}
                >
                  {timerOn ? `Pause timer (${fmt(seconds)})` : `Start timer (${fmt(seconds)})`}
                </button>
              </div>
            )}
          </div>
        </div>
      </div>
    </section>
  );
}
