import { useEffect, useRef, useState } from "react";
import { THEME_LIST } from "../theme";

type ModeTab = "tablet" | "blender" | "trackpad" | "gamepad" | "decks" | "presentation";

const MODES: Array<{ id: ModeTab; label: string; blurb: string; badge: string }> = [
  { id: "tablet", label: "Drawing Tablet", blurb: "Draw slow for thick ink, fast for tapers — zero drivers on Windows 10/11.", badge: "134 µs PT_PEN" },
  { id: "blender", label: "Blender 5.2", blurb: "Orbit, switch Object/Edit/Sculpt, and commit transforms as one undo step.", badge: "127.0.0.1 bridge" },
  { id: "trackpad", label: "Trackpad & Keys", blurb: "Glide on the phone to move your real PC cursor, tap modifiers, or play media.", badge: "113 Hz touch" },
  { id: "gamepad", label: "Gamepad", blurb: "Xbox 360 layout with sticks, triggers, vibration, and tilt steering (ViGEmBus).", badge: "Optional driver" },
  { id: "decks", label: "Custom Decks", blurb: "Buttons and dials that switch automatically with your active Windows app.", badge: "JSON · Auto-switch" },
  { id: "presentation", label: "Presentation", blurb: "Flip slides, black out the screen, and watch your timer from anywhere in the room.", badge: "Haptic cues" },
];

export function Studio3DShowcase() {
  const [tab, setTab] = useState<ModeTab>("tablet");
  const [faceIdx, setFaceIdx] = useState(0);
  const faceTheme = THEME_LIST[faceIdx] ?? THEME_LIST[0];
  const activeMode = MODES.find((m) => m.id === tab) ?? MODES[0];

  // Shared Drawing Tablet canvases (Phone draws → mirrors LIVE onto Monitor!)
  const phoneCvRef = useRef<HTMLCanvasElement>(null);
  const monCvRef = useRef<HTMLCanvasElement>(null);
  const drawRef = useRef({ active: false, x: 0, y: 0, t: 0, smooth: 0.62 });
  const [pressure, setPressure] = useState(0);

  // Blender live orbit mirrored to Monitor
  const [rot, setRot] = useState({ x: 0.48, y: 0.68 });
  const orbitRef = useRef<{ x: number; y: number; rx: number; ry: number } | null>(null);
  const [blMode, setBlMode] = useState<"Object" | "Edit" | "Sculpt">("Object");

  // Trackpad mirrored to Monitor
  const padRef = useRef<HTMLDivElement>(null);
  const [cursor, setCursor] = useState({ x: 0.45, y: 0.48 });
  const [mods, setMods] = useState<string[]>([]);
  const [tpNote, setTpNote] = useState("Move on phone pad");

  // Gamepad mirrored to Monitor arena
  const [stick, setStick] = useState({ x: 0, y: 0 });
  const stickRef = useRef<{ cx: number; cy: number } | null>(null);
  const [gpBtn, setGpBtn] = useState("");

  // Custom Decks mirrored to Monitor broadcast state
  const [streaming, setStreaming] = useState(false);
  const [micMuted, setMicMuted] = useState(false);
  const [cutCount, setCutCount] = useState(3);
  const [deckHint, setDeckHint] = useState("Tap a key on the phone");

  // Presentation mirrored to Monitor slide projector
  const [slide, setSlide] = useState(2);
  const [blackout, setBlackout] = useState(false);
  const [sec, setSec] = useState(74);
  const [timerOn, setTimerOn] = useState(false);

  useEffect(() => {
    if (!timerOn) return;
    const id = window.setInterval(() => setSec((s) => s + 1), 1000);
    return () => window.clearInterval(id);
  }, [timerOn]);

  const clearBothCanvases = () => {
    [phoneCvRef.current, monCvRef.current].forEach((cv) => {
      cv?.getContext("2d")?.clearRect(0, 0, cv.width, cv.height);
    });
    setPressure(0);
  };

  const handleDrawMove = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (!drawRef.current.active) return;
    const pCv = phoneCvRef.current;
    const mCv = monCvRef.current;
    if (!pCv || !mCv) return;
    const r = pCv.getBoundingClientRect();
    const nx = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width));
    const ny = Math.max(0, Math.min(1, (e.clientY - r.top) / r.height));
    const x = nx * pCv.width;
    const y = ny * pCv.height;

    const now = performance.now();
    const dt = Math.max(4, now - drawRef.current.t) / 1000;
    const spd = Math.hypot(x - drawRef.current.x, y - drawRef.current.y) / dt;
    const norm = 1 - Math.max(0, Math.min(1, (spd - 70) / 860)) * 0.84;
    const sm = drawRef.current.smooth + (norm - drawRef.current.smooth) * 0.28;

    const pCtx = pCv.getContext("2d");
    const mCtx = mCv.getContext("2d");
    const pxPrev = drawRef.current.x / pCv.width;
    const pyPrev = drawRef.current.y / pCv.height;

    if (pCtx) {
      pCtx.strokeStyle = faceTheme.darkSwatch;
      pCtx.lineCap = "round";
      pCtx.lineWidth = 2 + sm * 9;
      pCtx.beginPath();
      pCtx.moveTo(drawRef.current.x, drawRef.current.y);
      pCtx.lineTo(x, y);
      pCtx.stroke();
    }
    if (mCtx) {
      mCtx.strokeStyle = faceTheme.darkSwatch;
      mCtx.lineCap = "round";
      mCtx.lineWidth = 2.5 + sm * 14;
      mCtx.beginPath();
      mCtx.moveTo(pxPrev * mCv.width, pyPrev * mCv.height);
      mCtx.lineTo(nx * mCv.width, ny * mCv.height);
      mCtx.stroke();
    }

    drawRef.current = { active: true, x, y, t: now, smooth: sm };
    setPressure(Math.round(sm * 1024));
  };

  // Blender cube projection for Monitor
  const verts = [
    [-1, -1, -1], [1, -1, -1], [1, 1, -1], [-1, 1, -1],
    [-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1],
  ];
  const edges = [
    [0, 1], [1, 2], [2, 3], [3, 0],
    [4, 5], [5, 6], [6, 7], [7, 4],
    [0, 4], [1, 5], [2, 6], [3, 7],
  ];
  const proj = (v: number[]) => {
    const cy = Math.cos(rot.y);
    const sy = Math.sin(rot.y);
    const cx = Math.cos(rot.x);
    const sx = Math.sin(rot.x);
    const x1 = v[0] * cy - v[2] * sy;
    const z1 = v[0] * sy + v[2] * cy;
    const y2 = v[1] * cx - z1 * sx;
    const z2 = v[1] * sx + z1 * cx;
    const s = 210 / (z2 + 4.1);
    return [210 + x1 * s, 130 + y2 * s];
  };

  const slideTitles = [
    "Touch Deck v2.0",
    "Why Wi-Fi feels wired",
    "Live hardware demo",
    "Six studio controllers",
    "Direct file sharing",
    "Questions & download",
  ];

  return (
    <section
      id="studio"
      className="studio-band"
      style={{ "--face-signal": faceTheme.darkSwatch } as React.CSSProperties}
    >
      <div className="wrap">
        <div className="studio-tabs-row">
          <div className="studio-tabs" role="tablist" aria-label="Interactive modes">
            {MODES.map((m) => (
              <button
                key={m.id}
                type="button"
                role="tab"
                aria-selected={tab === m.id}
                className={`studio-tab ${tab === m.id ? "active" : ""}`}
                onClick={() => setTab(m.id)}
              >
                {m.label}
              </button>
            ))}
          </div>
          <span className="mono studio-badge">{activeMode.badge}</span>
        </div>

        <p className="studio-blurb">{activeMode.blurb}</p>

        {/* DUAL-SCREEN MIRROR RIG: Windows Monitor (left) + Interactive Android Phone (right) */}
        <div className="dual-rig">
          {/* LEFT: Windows Monitor */}
          <div className="dual-monitor-wrap">
            <div className="dual-monitor">
              <div className="dm-bar">
                <span>Windows PC Monitor</span>
                <span className="mono">{activeMode.label}</span>
              </div>

              <div className="dm-screen">
                {tab === "tablet" && (
                  <div className="dm-paint-wrap">
                    <canvas
                      ref={monCvRef}
                      className="dm-paint-canvas"
                      width={640}
                      height={360}
                      aria-label="Mirrored Windows Paint canvas"
                    />
                    {pressure === 0 && (
                      <span className="dm-watermark">Draw on the phone → ink appears here live</span>
                    )}
                  </div>
                )}

                {tab === "blender" && (
                  <div className="dm-center">
                    <svg viewBox="0 0 420 260" width="100%" height="100%" aria-hidden="true">
                      {/* Floor grid */}
                      <line x1="60" y1="210" x2="360" y2="210" stroke="rgba(255,255,255,0.08)" />
                      <line x1="210" y1="20" x2="210" y2="240" stroke="rgba(255,255,255,0.08)" />
                      {edges.map(([a, b], i) => {
                        const [x1, y1] = proj(verts[a]);
                        const [x2, y2] = proj(verts[b]);
                        return (
                          <line
                            key={i}
                            x1={x1}
                            y1={y1}
                            x2={x2}
                            y2={y2}
                            stroke={blMode === "Sculpt" ? faceTheme.darkSwatch : "#edf2fa"}
                            strokeWidth={blMode === "Edit" ? 2.4 : 1.9}
                            strokeLinecap="round"
                          />
                        );
                      })}
                      {blMode === "Edit" &&
                        verts.map((v, i) => {
                          const [vx, vy] = proj(v);
                          return <circle key={i} cx={vx} cy={vy} r="4.5" fill={faceTheme.darkSwatch} />;
                        })}
                    </svg>
                    <span className="dm-corner-tag mono">Blender 5.2 · {blMode} Mode</span>
                  </div>
                )}

                {tab === "trackpad" && (
                  <div className="dm-desktop-mirror">
                    <div className="dm-desk-grid">
                      {["Browser", "Editor", "Blender", "Downloads"].map((app, i) => {
                        const isHot = (cursor.y > 0.5 ? 1 : 0) * 2 + (cursor.x > 0.5 ? 1 : 0) === i;
                        return (
                          <div key={app} className={`dm-win-tile ${isHot ? "hot" : ""}`}>
                            <strong>{app}</strong>
                            <span>{mods.length > 0 && isHot ? `${mods.join("+")} held` : "Ready"}</span>
                          </div>
                        );
                      })}
                    </div>
                    <svg
                      className="dm-cursor"
                      style={{ left: `${cursor.x * 90}%`, top: `${cursor.y * 84}%` }}
                      viewBox="0 0 24 24"
                      aria-hidden="true"
                    >
                      <path d="M5 3l14 8-6.4 1.6L10.2 19 5 3z" fill="#fff" stroke="#0b0d11" strokeWidth="1.8" strokeLinejoin="round" />
                    </svg>
                    <span className="dm-corner-tag mono">{tpNote}</span>
                  </div>
                )}

                {tab === "gamepad" && (
                  <div className="dm-arena">
                    <div className="dm-arena-ring" />
                    <div
                      className="dm-player-dot"
                      style={{ transform: `translate(${stick.x * 2.1}px, ${stick.y * 1.4}px)` }}
                    />
                    <span className="dm-corner-tag mono">
                      LS ({stick.x}, {-stick.y}) {gpBtn ? `· ${gpBtn} pressed` : ""}
                    </span>
                  </div>
                )}

                {tab === "decks" && (
                  <div className="dm-deck-mon">
                    <div className="dm-status-row">
                      <div className={`dm-stat-pill ${streaming ? "live" : ""}`}>
                        <i />
                        <span>{streaming ? "OBS LIVE" : "OBS Offline"}</span>
                      </div>
                      <div className={`dm-stat-pill ${micMuted ? "warn" : ""}`}>
                        <i />
                        <span>{micMuted ? "Mic Muted" : "Mic On"}</span>
                      </div>
                    </div>
                    <div className="dm-timeline-bars">
                      {Array.from({ length: Math.min(8, cutCount) }).map((_, i) => (
                        <span key={i} style={{ width: `${14 + (i % 3) * 10}%` }} />
                      ))}
                    </div>
                    <span className="dm-corner-tag mono">Clips: {cutCount} · {deckHint}</span>
                  </div>
                )}

                {tab === "presentation" && (
                  <div className={`dm-slide-view ${blackout ? "is-black" : ""}`}>
                    {blackout ? (
                      <span className="mono" style={{ color: "#555d6e" }}>Projector blacked out</span>
                    ) : (
                      <>
                        <span className="mono dm-slide-count">Slide {slide + 1} / {slideTitles.length}</span>
                        <strong>{slideTitles[slide]}</strong>
                        <span className="mono" style={{ color: faceTheme.darkSwatch }}>
                          {String(Math.floor(sec / 60)).padStart(2, "0")}:{String(sec % 60).padStart(2, "0")}
                        </span>
                      </>
                    )}
                  </div>
                )}
              </div>
            </div>
            <div className="dual-monitor-neck" aria-hidden="true" />
            <div className="dual-monitor-base" aria-hidden="true" />
          </div>

          {/* Live Link Connector */}
          <div className="dual-link-bridge" aria-hidden="true">
            <span />
            <small className="mono">Wi-Fi</small>
            <span />
          </div>

          {/* RIGHT: Interactive Sculpted Phone */}
          <div className="dual-phone-shell">
            <div className="dual-phone">
              <div className="phone-notch" aria-hidden="true" />
              <div className="dp-bar">
                <span>Touch Deck</span>
                <span className="mono" style={{ color: faceTheme.darkSwatch }}>Live</span>
              </div>

              <div className="dp-body">
                {tab === "tablet" && (
                  <>
                    <canvas
                      ref={phoneCvRef}
                      className="dp-canvas"
                      width={320}
                      height={220}
                      aria-label="Draw here with finger or mouse to mirror on the monitor"
                      onPointerDown={(e) => {
                        e.currentTarget.setPointerCapture(e.pointerId);
                        const r = e.currentTarget.getBoundingClientRect();
                        drawRef.current = {
                          active: true,
                          x: ((e.clientX - r.left) / r.width) * e.currentTarget.width,
                          y: ((e.clientY - r.top) / r.height) * e.currentTarget.height,
                          t: performance.now(),
                          smooth: 0.65,
                        };
                      }}
                      onPointerMove={handleDrawMove}
                      onPointerUp={() => {
                        drawRef.current.active = false;
                      }}
                    />
                    <div className="dp-row">
                      <span className="mono" style={{ fontSize: 11, color: "#9ba5b8" }}>
                        Pressure {pressure}
                      </span>
                      <button type="button" className="st-mini-btn" onClick={clearBothCanvases}>
                        Clear
                      </button>
                    </div>
                  </>
                )}

                {tab === "blender" && (
                  <>
                    <div
                      className="dp-orbit-pad"
                      onPointerDown={(e) => {
                        e.currentTarget.setPointerCapture(e.pointerId);
                        orbitRef.current = { x: e.clientX, y: e.clientY, rx: rot.x, ry: rot.y };
                      }}
                      onPointerMove={(e) => {
                        const o = orbitRef.current;
                        if (!o) return;
                        setRot({ x: o.rx + (e.clientY - o.y) * 0.015, y: o.ry + (e.clientX - o.x) * 0.015 });
                      }}
                      onPointerUp={() => { orbitRef.current = null; }}
                    >
                      Drag here to spin the 3D cube on the monitor
                    </div>
                    <div className="dp-modes-row">
                      {(["Object", "Edit", "Sculpt"] as const).map((m) => (
                        <button
                          key={m}
                          type="button"
                          className={`st-key ${blMode === m ? "active" : ""}`}
                          style={{ minHeight: 38, fontSize: 12 }}
                          onClick={() => setBlMode(m)}
                        >
                          {m}
                        </button>
                      ))}
                    </div>
                  </>
                )}

                {tab === "trackpad" && (
                  <>
                    <div
                      ref={padRef}
                      className="dp-trackpad"
                      onPointerMove={(e) => {
                        const r = padRef.current?.getBoundingClientRect();
                        if (!r) return;
                        setCursor({
                          x: Math.max(0.05, Math.min(0.95, (e.clientX - r.left) / r.width)),
                          y: Math.max(0.06, Math.min(0.92, (e.clientY - r.top) / r.height)),
                        });
                      }}
                      onPointerDown={() => setTpNote("Tapped PC screen")}
                    >
                      Slide finger here
                    </div>
                    <div className="dp-mods-grid">
                      {["Ctrl", "Shift", "Alt", "Win"].map((m) => (
                        <button
                          key={m}
                          type="button"
                          className={`st-key ${mods.includes(m) ? "active" : ""}`}
                          style={{ minHeight: 36, fontSize: 11.5 }}
                          onClick={() =>
                            setMods((prev) =>
                              prev.includes(m) ? prev.filter((x) => x !== m) : [...prev, m]
                            )
                          }
                        >
                          {m}
                        </button>
                      ))}
                    </div>
                  </>
                )}

                {tab === "gamepad" && (
                  <>
                    <div
                      className="st-gp-well"
                      onPointerDown={(e) => {
                        e.currentTarget.setPointerCapture(e.pointerId);
                        const r = e.currentTarget.getBoundingClientRect();
                        stickRef.current = { cx: r.left + r.width / 2, cy: r.top + r.height / 2 };
                      }}
                      onPointerMove={(e) => {
                        const d = stickRef.current;
                        if (!d) return;
                        const dx = e.clientX - d.cx;
                        const dy = e.clientY - d.cy;
                        const len = Math.hypot(dx, dy);
                        const max = 28;
                        const k = len > max ? max / len : 1;
                        setStick({ x: Math.round(dx * k), y: Math.round(dy * k) });
                      }}
                      onPointerUp={() => {
                        stickRef.current = null;
                        setStick({ x: 0, y: 0 });
                      }}
                    >
                      <div className="st-gp-cap" style={{ transform: `translate(${stick.x}px, ${stick.y}px)` }} />
                    </div>
                    <div className="dp-mods-grid">
                      {["A", "B", "X", "Y"].map((k) => (
                        <button
                          key={k}
                          type="button"
                          className={`st-key ${gpBtn === k ? "active" : ""}`}
                          style={{ minHeight: 36, borderRadius: 999 }}
                          onClick={() => setGpBtn(k)}
                        >
                          {k}
                        </button>
                      ))}
                    </div>
                  </>
                )}

                {tab === "decks" && (
                  <div className="dp-deck-grid">
                    <button
                      type="button"
                      className={`st-key ${streaming ? "active" : ""}`}
                      onClick={() => { setStreaming((v) => !v); setDeckHint("OBS Stream toggled"); }}
                    >
                      {streaming ? "Stop Stream" : "Go Live"}
                    </button>
                    <button
                      type="button"
                      className={`st-key ${micMuted ? "active" : ""}`}
                      onClick={() => { setMicMuted((v) => !v); setDeckHint("Mic Mute toggled"); }}
                    >
                      {micMuted ? "Unmute" : "Mute Mic"}
                    </button>
                    <button
                      type="button"
                      className="st-key"
                      onClick={() => { setCutCount((n) => Math.min(8, n + 1)); setDeckHint("Split clip (Ctrl+B)"); }}
                    >
                      Blade Cut
                    </button>
                    <button
                      type="button"
                      className="st-key"
                      onClick={() => { setCutCount((n) => Math.max(1, n - 1)); setDeckHint("Undo (Ctrl+Z)"); }}
                    >
                      Undo
                    </button>
                  </div>
                )}

                {tab === "presentation" && (
                  <>
                    <div className="dp-row">
                      <button type="button" className="st-mini-btn" onClick={() => setTimerOn((v) => !v)}>
                        {timerOn ? "Pause" : "Start Timer"}
                      </button>
                      <button type="button" className={`st-mini-btn ${blackout ? "active" : ""}`} onClick={() => setBlackout((v) => !v)}>
                        {blackout ? "Show Slide" : "Black Screen"}
                      </button>
                    </div>
                    <div className="dp-deck-grid" style={{ flex: 1 }}>
                      <button type="button" className="st-key" onClick={() => setSlide((s) => Math.max(0, s - 1))}>
                        Previous
                      </button>
                      <button type="button" className="st-key active" onClick={() => setSlide((s) => Math.min(slideTitles.length - 1, s + 1))}>
                        Next Slide
                      </button>
                    </div>
                  </>
                )}
              </div>

              <div className="dp-theme-dots">
                {THEME_LIST.map((t, i) => (
                  <button
                    key={t.id}
                    type="button"
                    className={`app-dot-btn ${faceIdx === i ? "active" : ""}`}
                    aria-label={`${t.name} theme`}
                    title={t.name}
                    onClick={() => setFaceIdx(i)}
                  >
                    <i style={{ background: t.darkSwatch }} />
                  </button>
                ))}
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
