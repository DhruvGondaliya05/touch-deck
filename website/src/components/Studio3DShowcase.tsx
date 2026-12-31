import { useEffect, useRef, useState } from "react";
import { THEME_LIST } from "../theme";

type ModeTab = "tablet" | "blender" | "trackpad" | "gamepad" | "decks" | "presentation";

const MODES: Array<{
  id: ModeTab;
  label: string;
  title: string;
  desc: string;
  specs: Array<[string, string]>;
}> = [
  {
    id: "tablet",
    label: "Drawing Tablet",
    title: "Zero-driver Windows Ink pen",
    desc: "Draw slow for thick ink and flick fast for tapers in Speed mode, or hold Heavy in Slider mode. Active styluses switch to real 0–1024 hardware pressure in Auto / Pen mode.",
    specs: [
      ["Inject speed", "134 µs avg"],
      ["Drivers", "None (Win 10/11)"],
      ["Aspect guide", "16:9 lock"],
      ["Stylus note", "Not yet hand-tested"],
    ],
  },
  {
    id: "blender",
    label: "Blender 5.2",
    title: "Direct viewport API control",
    desc: "One-finger orbit, two-finger pan, pinch zoom, and transform gestures committed as a single undo step over a token-authenticated localhost bridge.",
    specs: [
      ["Connection", "127.0.0.1 only"],
      ["Modes", "Object · Edit · Sculpt"],
      ["Auth", "256-bit local token"],
      ["Add-on license", "GPL-3.0-or-later"],
    ],
  },
  {
    id: "trackpad",
    label: "Trackpad & Keys",
    title: "Responsive daily cursor control",
    desc: "Relative running-total movement, double-tap-hold drag, two-finger scroll & right click, pinch zoom, Unicode typing, and media keys.",
    specs: [
      ["Touch rate", "113 Hz tested"],
      ["Packet size", "29 B datagram"],
      ["Left-handed", "Supported"],
      ["Key safety", "1.5 s auto-release"],
    ],
  },
  {
    id: "gamepad",
    label: "Gamepad",
    title: "Xbox 360 layout & tilt steering",
    desc: "Landscape grip with multitouch sticks, triggers, D-pad, game vibration (rumble), horizon tilt calibration, and a built-in PC Gamepad Tester.",
    specs: [
      ["Driver", "ViGEmBus v1.22.0"],
      ["Install", "Optional, manual"],
      ["Tilt sensor", "Calibrated"],
      ["Anti-cheat", "May reject virtual"],
    ],
  },
  {
    id: "decks",
    label: "Custom Decks",
    title: "Shortcuts that follow your app",
    desc: "Build button grids, rotary dials, and faders in the PC drag-and-drop editor. Long-press any key to peek its shortcut with the non-overlapping Show me strip.",
    specs: [
      ["Format", "JSON import/export"],
      ["Auto-switch", "By active app"],
      ["Launch actions", "Approval required"],
      ["Key recorder", "App-window only"],
    ],
  },
  {
    id: "presentation",
    label: "Presentation",
    title: "Confident stage control",
    desc: "Blind-usable Next and Previous slide pads, black/white screen toggles, session timer with gentle haptic cues, and a spotlight pointer pad.",
    specs: [
      ["Works with", "PowerPoint / Web"],
      ["Screen modes", "Black & White"],
      ["Timer cue", "Haptic vibration"],
      ["Setup", "Zero extra apps"],
    ],
  },
];

export function Studio3DShowcase() {
  const [tab, setTab] = useState<ModeTab>("tablet");
  const [faceThemeIdx, setFaceThemeIdx] = useState(0);
  const surfaceRef = useRef<HTMLDivElement>(null);

  // Tablet canvas
  const cvRef = useRef<HTMLCanvasElement>(null);
  const drawRef = useRef({ active: false, x: 0, y: 0, t: 0, smooth: 0.6 });
  const [pressure, setPressure] = useState(0);

  // Blender 3D orbit
  const [rot, setRot] = useState({ x: 0.45, y: 0.65 });
  const orbitRef = useRef<{ x: number; y: number; rx: number; ry: number } | null>(null);
  const [blMode, setBlMode] = useState<"Object" | "Edit" | "Sculpt">("Object");

  // Trackpad modifiers
  const [mods, setMods] = useState<string[]>([]);

  // Gamepad
  const [stick, setStick] = useState({ x: 0, y: 0 });
  const stickRef = useRef<{ cx: number; cy: number } | null>(null);
  const [btn, setBtn] = useState("");

  // Decks
  const [deckHint, setDeckHint] = useState("Tap any tile to see its PC shortcut.");

  // Presentation
  const [slide, setSlide] = useState(4);
  const [blackout, setBlackout] = useState(false);
  const [sec, setSec] = useState(125);
  const [runTimer, setRunTimer] = useState(false);

  useEffect(() => {
    if (!runTimer) return;
    const id = window.setInterval(() => setSec((s) => s + 1), 1000);
    return () => window.clearInterval(id);
  }, [runTimer]);

  const activeMode = MODES.find((m) => m.id === tab) ?? MODES[0];
  const faceTheme = THEME_LIST[faceThemeIdx] ?? THEME_LIST[0];

  const tiltSurface = (e: React.PointerEvent<HTMLDivElement>) => {
    if (tab === "tablet" || tab === "blender" || tab === "gamepad") return;
    const el = surfaceRef.current;
    if (!el) return;
    const r = el.getBoundingClientRect();
    const px = (e.clientX - r.left) / r.width - 0.5;
    const py = (e.clientY - r.top) / r.height - 0.5;
    el.style.transform = `rotateY(${px * 6}deg) rotateX(${-py * 4}deg)`;
  };

  const resetTilt = () => {
    if (surfaceRef.current) surfaceRef.current.style.transform = "rotateY(0deg) rotateX(0deg)";
  };

  const drawMove = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (!drawRef.current.active) return;
    const cv = cvRef.current;
    const ctx = cv?.getContext("2d");
    if (!cv || !ctx) return;
    const r = cv.getBoundingClientRect();
    const x = ((e.clientX - r.left) / r.width) * cv.width;
    const y = ((e.clientY - r.top) / r.height) * cv.height;
    const now = performance.now();
    const dt = Math.max(4, now - drawRef.current.t) / 1000;
    const spd = Math.hypot(x - drawRef.current.x, y - drawRef.current.y) / dt;
    const norm = 1 - Math.max(0, Math.min(1, (spd - 80) / 900)) * 0.85;
    const sm = drawRef.current.smooth + (norm - drawRef.current.smooth) * 0.28;

    ctx.strokeStyle = faceTheme.darkSwatch;
    ctx.lineCap = "round";
    ctx.lineWidth = 2 + sm * 11;
    ctx.beginPath();
    ctx.moveTo(drawRef.current.x, drawRef.current.y);
    ctx.lineTo(x, y);
    ctx.stroke();

    drawRef.current = { active: true, x, y, t: now, smooth: sm };
    setPressure(Math.round(sm * 1024));
  };

  // Blender 3D wireframe cube projection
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
    const s = 175 / (z2 + 4.1);
    return [140 + x1 * s, 118 + y2 * s];
  };

  return (
    <section id="studio" className="studio-band">
      <div className="wrap">
        <div className="studio-top">
          <div>
            <h2 className="display-lg">Play with every mode right here.</h2>
          </div>
          <span className="mono" style={{ fontSize: 12.5, color: "var(--ink-muted)" }}>
            Interactive simulations · drag, tap, or draw
          </span>
        </div>

        <div className="studio-tabs" role="tablist" aria-label="Controller demos">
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

        <div className="studio-stage">
          <div
            className="studio-3d-frame"
            style={{ "--face-signal": faceTheme.darkSwatch } as React.CSSProperties}
            onPointerMove={tiltSurface}
            onPointerLeave={resetTilt}
          >
            <div className="studio-device-bar">
              <strong style={{ color: "#fff" }}>{activeMode.label}</strong>
              <span className="mono">In-app theme: {faceTheme.name}</span>
            </div>

            <div ref={surfaceRef} className="studio-surface">
              {tab === "tablet" && (
                <>
                  <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: 10 }}>
                    <span className="mono" style={{ fontSize: 12, color: "#9ba5b8" }}>
                      Speed mode · {pressure} / 1024
                    </span>
                    <button
                      type="button"
                      className="pill-btn pill-btn-ghost-light pill-btn-sm"
                      onClick={() => {
                        const cv = cvRef.current;
                        cv?.getContext("2d")?.clearRect(0, 0, cv.width, cv.height);
                        setPressure(0);
                      }}
                    >
                      Clear canvas
                    </button>
                  </div>
                  <canvas
                    ref={cvRef}
                    className="st-tablet-cv"
                    width={640}
                    height={260}
                    aria-label="Interactive Speed-mode drawing canvas"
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
                    onPointerMove={drawMove}
                    onPointerUp={() => {
                      drawRef.current.active = false;
                      setPressure(0);
                    }}
                  />
                </>
              )}

              {tab === "blender" && (
                <>
                  <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
                    {(["Object", "Edit", "Sculpt"] as const).map((m) => (
                      <button
                        key={m}
                        type="button"
                        className={`st-key ${blMode === m ? "active" : ""}`}
                        style={{ minHeight: 38, padding: "0 14px" }}
                        onClick={() => setBlMode(m)}
                      >
                        {m}
                      </button>
                    ))}
                  </div>
                  <div
                    className="st-blender-box"
                    role="img"
                    aria-label="Drag to orbit wireframe cube"
                    onPointerDown={(e) => {
                      e.currentTarget.setPointerCapture(e.pointerId);
                      orbitRef.current = { x: e.clientX, y: e.clientY, rx: rot.x, ry: rot.y };
                    }}
                    onPointerMove={(e) => {
                      const o = orbitRef.current;
                      if (!o) return;
                      setRot({ x: o.rx + (e.clientY - o.y) * 0.012, y: o.ry + (e.clientX - o.x) * 0.012 });
                    }}
                    onPointerUp={() => { orbitRef.current = null; }}
                  >
                    <svg viewBox="0 0 280 236" width="280" height="236" aria-hidden="true">
                      {edges.map(([a, b], i) => {
                        const [x1, y1] = project(verts[a]);
                        const [x2, y2] = project(verts[b]);
                        return (
                          <line
                            key={i}
                            x1={x1}
                            y1={y1}
                            x2={x2}
                            y2={y2}
                            stroke={blMode === "Sculpt" ? faceTheme.darkSwatch : "#edf1fa"}
                            strokeWidth={blMode === "Edit" ? 2.2 : 1.7}
                            strokeLinecap="round"
                          />
                        );
                      })}
                      {blMode === "Edit" &&
                        verts.map((v, i) => {
                          const [vx, vy] = project(v);
                          return <circle key={i} cx={vx} cy={vy} r="4" fill={faceTheme.darkSwatch} />;
                        })}
                    </svg>
                    <span className="mono" style={{ position: "absolute", bottom: 10, left: 14, fontSize: 11, color: "#8d97ab" }}>
                      Drag to orbit · {blMode} mode
                    </span>
                  </div>
                </>
              )}

              {tab === "trackpad" && (
                <>
                  <div
                    style={{
                      flex: 1,
                      minHeight: 190,
                      borderRadius: 14,
                      background: "#080a0f",
                      backgroundImage: `radial-gradient(${faceTheme.darkSwatch}44 1.2px, transparent 1.2px)`,
                      backgroundSize: "18px 18px",
                      border: "1px solid rgba(255,255,255,0.1)",
                      display: "flex",
                      alignItems: "center",
                      justifyContent: "center",
                      padding: 16,
                      color: "#9ba5b8",
                      fontSize: 13,
                      textAlign: "center",
                    }}
                  >
                    {mods.length > 0
                      ? `Held modifiers: ${mods.join(" + ")}`
                      : "Recessed pad · scroll rail · pinch zoom · Unicode keyboard"}
                  </div>
                  <div style={{ display: "grid", gridTemplateColumns: "repeat(4, 1fr)", gap: 8 }}>
                    {["Ctrl", "Shift", "Alt", "Win"].map((m) => (
                      <button
                        key={m}
                        type="button"
                        className={`st-key ${mods.includes(m) ? "active" : ""}`}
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
                <div style={{ flex: 1, display: "grid", gridTemplateColumns: "1fr auto 1fr", gap: 16, alignItems: "center" }}>
                  <div style={{ textAlign: "center" }}>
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
                    <span className="mono" style={{ display: "inline-block", marginTop: 8, fontSize: 11.5, color: "#9ba5b8" }}>
                      LS {stick.x}, {-stick.y}
                    </span>
                  </div>
                  <span style={{ fontSize: 12, color: "#9ba5b8", textAlign: "center" }}>
                    {btn ? `${btn} pressed` : "Drag stick"}
                  </span>
                  <div className="st-abxy">
                    <span />
                    <button type="button" className={`st-key ${btn === "Y" ? "active" : ""}`} onClick={() => setBtn("Y")}>Y</button>
                    <span />
                    <button type="button" className={`st-key ${btn === "X" ? "active" : ""}`} onClick={() => setBtn("X")}>X</button>
                    <span />
                    <button type="button" className={`st-key ${btn === "B" ? "active" : ""}`} onClick={() => setBtn("B")}>B</button>
                    <span />
                    <button type="button" className={`st-key ${btn === "A" ? "active" : ""}`} onClick={() => setBtn("A")}>A</button>
                    <span />
                  </div>
                </div>
              )}

              {tab === "decks" && (
                <>
                  <div style={{ display: "grid", gridTemplateColumns: "repeat(2, 1fr)", gap: 10, flex: 1 }}>
                    {[
                      ["Start Stream", "OBS", "Starts or stops live broadcast."],
                      ["Blade Cut", "Ctrl+B", "Splits the timeline clip at playhead."],
                      ["Mute Mic", "Ctrl+M", "Toggles your microphone immediately."],
                      ["Undo", "Ctrl+Z", "Reverts the previous edit cleanly."],
                    ].map(([label, sub, hint]) => (
                      <button
                        key={label}
                        type="button"
                        className="st-key"
                        style={{ minHeight: 82 }}
                        onClick={() => setDeckHint(`${sub} — ${hint}`)}
                      >
                        {label}
                        <small>{sub}</small>
                      </button>
                    ))}
                  </div>
                  <div style={{ padding: "10px 14px", borderRadius: 12, background: "#141822", border: "1px solid rgba(255,255,255,0.1)", fontSize: 12.5, color: "#cfd6e4" }}>
                    Show me: {deckHint}
                  </div>
                </>
              )}

              {tab === "presentation" && (
                <>
                  <div
                    style={{
                      padding: "20px",
                      borderRadius: 14,
                      background: blackout ? "#000" : "#141822",
                      border: "1px solid rgba(255,255,255,0.1)",
                      display: "flex",
                      justifyContent: "space-between",
                      alignItems: "center",
                      gap: 12,
                      flexWrap: "wrap",
                    }}
                  >
                    <div>
                      <strong style={{ fontSize: 17 }}>
                        {blackout ? "Screen blacked out" : `Slide ${slide} of 12`}
                      </strong>
                      <div className="mono" style={{ fontSize: 12.5, color: "#9ba5b8" }}>
                        {String(Math.floor(sec / 60)).padStart(2, "0")}:{String(sec % 60).padStart(2, "0")}
                      </div>
                    </div>
                    <div style={{ display: "flex", gap: 8 }}>
                      <button type="button" className="pill-btn pill-btn-ghost-light pill-btn-sm" onClick={() => setRunTimer((v) => !v)}>
                        {runTimer ? "Pause" : "Timer"}
                      </button>
                      <button type="button" className="pill-btn pill-btn-ghost-light pill-btn-sm" onClick={() => setBlackout((v) => !v)}>
                        {blackout ? "Resume" : "Black"}
                      </button>
                    </div>
                  </div>
                  <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 10, flex: 1 }}>
                    <button type="button" className="st-key" style={{ minHeight: 120, fontSize: 16 }} onClick={() => setSlide((s) => Math.max(1, s - 1))}>
                      Previous
                      <small>ArrowLeft</small>
                    </button>
                    <button type="button" className="st-key active" style={{ minHeight: 120, fontSize: 16 }} onClick={() => setSlide((s) => Math.min(12, s + 1))}>
                      Next slide
                      <small>ArrowRight</small>
                    </button>
                  </div>
                </>
              )}
            </div>

            <div className="app-theme-strip">
              <span>Preview 6 built-in app themes on this screen</span>
              <div className="app-theme-dots" role="group" aria-label="In-app theme finishes">
                {THEME_LIST.map((t, i) => (
                  <button
                    key={t.id}
                    type="button"
                    className={`app-dot-btn ${faceThemeIdx === i ? "active" : ""}`}
                    aria-label={`${t.name} app theme`}
                    title={t.name}
                    onClick={() => setFaceThemeIdx(i)}
                  >
                    <i style={{ background: t.darkSwatch }} />
                  </button>
                ))}
              </div>
            </div>
          </div>

          <aside className="studio-aside">
            <div>
              <h3>{activeMode.title}</h3>
              <p>{activeMode.desc}</p>
            </div>
            <ul className="studio-spec">
              {activeMode.specs.map(([k, v]) => (
                <li key={k}>
                  <span>{k}</span>
                  <span className="mono">{v}</span>
                </li>
              ))}
            </ul>
          </aside>
        </div>
      </div>
    </section>
  );
}
