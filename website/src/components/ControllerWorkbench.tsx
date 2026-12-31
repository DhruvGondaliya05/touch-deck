import { useEffect, useRef, useState } from "react";
import type { ThemePackId } from "../theme";
import { DialGlyph, PadMotifOverlay, dialForTheme, motifForTheme } from "./PadAndDial";

type WbTab = "trackpad" | "decks" | "blender" | "gamepad" | "tablet" | "presentation";

const TABS: Array<{ id: WbTab; label: string }> = [
  { id: "trackpad", label: "Trackpad & Keys" },
  { id: "decks", label: "Custom Decks" },
  { id: "blender", label: "Blender 5.2" },
  { id: "gamepad", label: "Xbox 360 Gamepad" },
  { id: "tablet", label: "Drawing Tablet" },
  { id: "presentation", label: "Presentation" },
];

const DECK_KEYS = [
  { id: "blade", label: "Split", sub: "Ctrl+B", hint: "Splits the selected timeline clip at the playhead." },
  { id: "undo", label: "Undo", sub: "Ctrl+Z", hint: "Steps back one edit cleanly." },
  { id: "mute", label: "Mute Mic", sub: "Ctrl+M", hint: "Toggles your microphone inside OBS Studio." },
  { id: "play", label: "Play", sub: "Space", hint: "Starts or pauses playback." },
];

export function ControllerWorkbench({ pack }: { pack: ThemePackId }) {
  const [tab, setTab] = useState<WbTab>("trackpad");
  const [mods, setMods] = useState<string[]>([]);
  const [dialVal, setDialVal] = useState(58);
  const [showMe, setShowMe] = useState("Hover or press any tile to preview its shortcut.");
  const [blMode, setBlMode] = useState<"Object" | "Edit" | "Sculpt">("Object");
  const [rot, setRot] = useState({ x: 0.45, y: 0.65 });
  const orbitRef = useRef<{ x: number; y: number; rx: number; ry: number } | null>(null);
  const [stick, setStick] = useState({ x: 0, y: 0 });
  const stickDragRef = useRef<{ cx: number; cy: number } | null>(null);
  const [gpPressed, setGpPressed] = useState<string>("");
  const [slide, setSlide] = useState(3);
  const [slideMode, setSlideMode] = useState<"normal" | "black" | "white">("normal");
  const [timerSec, setTimerSec] = useState(42);
  const [timerOn, setTimerOn] = useState(false);

  const canvasRef = useRef<HTMLCanvasElement>(null);
  const drawRef = useRef<{ active: boolean; x: number; y: number; t: number; smooth: number }>({
    active: false,
    x: 0,
    y: 0,
    t: 0,
    smooth: 0.6,
  });
  const [penSpeedReadout, setPenSpeedReadout] = useState(0);

  const motif = motifForTheme(pack);
  const dialKind = dialForTheme(pack);

  useEffect(() => {
    if (!timerOn) return;
    const id = window.setInterval(() => setTimerSec((s) => s + 1), 1000);
    return () => window.clearInterval(id);
  }, [timerOn]);

  const toggleMod = (m: string) =>
    setMods((prev) => (prev.includes(m) ? prev.filter((x) => x !== m) : [...prev, m]));

  // Simple 3D cube projection for live Blender orbit demo
  const cubeVerts = [
    [-1, -1, -1], [1, -1, -1], [1, 1, -1], [-1, 1, -1],
    [-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1],
  ];
  const cubeEdges = [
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
    const s = 175 / (z2 + 4.2);
    return [135 + x1 * s, 118 + y2 * s];
  };

  const clearTablet = () => {
    const cv = canvasRef.current;
    const ctx = cv?.getContext("2d");
    if (cv && ctx) ctx.clearRect(0, 0, cv.width, cv.height);
    setPenSpeedReadout(0);
  };

  const handleTabletMove = (e: React.PointerEvent<HTMLCanvasElement>) => {
    if (!drawRef.current.active) return;
    const cv = canvasRef.current;
    const ctx = cv?.getContext("2d");
    if (!cv || !ctx) return;
    const rect = cv.getBoundingClientRect();
    const x = ((e.clientX - rect.left) / rect.width) * cv.width;
    const y = ((e.clientY - rect.top) / rect.height) * cv.height;
    const now = performance.now();
    const dt = Math.max(4, now - drawRef.current.t) / 1000;
    const dist = Math.hypot(x - drawRef.current.x, y - drawRef.current.y);
    const speed = dist / dt;
    const norm = 1 - Math.max(0, Math.min(1, (speed - 80) / 900)) * 0.85;
    const smooth = drawRef.current.smooth + (norm - drawRef.current.smooth) * 0.28;
    const signalColor = getComputedStyle(document.documentElement)
      .getPropertyValue("--td-signal")
      .trim() || "#5b9dff";

    ctx.strokeStyle = signalColor;
    ctx.lineCap = "round";
    ctx.lineWidth = 1.8 + smooth * 10;
    ctx.beginPath();
    ctx.moveTo(drawRef.current.x, drawRef.current.y);
    ctx.lineTo(x, y);
    ctx.stroke();

    drawRef.current = { active: true, x, y, t: now, smooth };
    setPenSpeedReadout(Math.round(smooth * 1024));
  };

  return (
    <section id="controllers" className="band">
      <div className="container">
        <div className="workbench-head">
          <div>
            <h2 className="section-heading">Six controllers inside one phone app.</h2>
            <p className="section-lead">
              Every controller runs in full-screen focus mode with tactile feedback and
              automatic release of held inputs when you go back or disconnect.
            </p>
          </div>
          <span className="demo-caption">Interactive demos — try each mode below</span>
        </div>

        <div className="workbench-tabs" role="tablist" aria-label="Touch Deck controllers">
          {TABS.map((t) => (
            <button
              key={t.id}
              type="button"
              role="tab"
              aria-selected={tab === t.id}
              className={`tab-btn ${tab === t.id ? "active" : ""}`}
              onClick={() => setTab(t.id)}
            >
              {t.label}
            </button>
          ))}
        </div>

        <div className="workbench-stage">
          <div className="surface-panel stage-frame">
            {tab === "trackpad" && (
              <>
                <div className="wb-trackpad-grid">
                  <div
                    className="pad-motif-surface well"
                    data-motif={motif}
                    style={{ minHeight: 220, display: "flex", alignItems: "center", justifyContent: "center", padding: 16 }}
                  >
                    <PadMotifOverlay motif={motif} />
                    <span className="demo-caption" style={{ position: "relative", zIndex: 2 }}>
                      {mods.length > 0
                        ? `Held modifiers: ${mods.join(" + ")}`
                        : "Trackpad well with right-edge scroll rail & pinch zoom"}
                    </span>
                  </div>
                  <div className="wb-scroll-rail" aria-hidden="true">Scroll</div>
                </div>
                <div className="wb-mod-row">
                  {["Ctrl", "Shift", "Alt", "Win"].map((m) => (
                    <button
                      key={m}
                      type="button"
                      className={`key-cap ${mods.includes(m) ? "active" : ""}`}
                      onClick={() => toggleMod(m)}
                    >
                      {m}
                    </button>
                  ))}
                </div>
              </>
            )}

            {tab === "decks" && (
              <>
                <div className="wb-deck-grid">
                  <div className="wb-deck-keys">
                    {DECK_KEYS.map((k) => (
                      <button
                        key={k.id}
                        type="button"
                        className="key-cap"
                        style={{ minHeight: 74 }}
                        onMouseEnter={() => setShowMe(`${k.sub} — ${k.hint}`)}
                        onClick={() => setShowMe(`${k.sub} — ${k.hint}`)}
                      >
                        <span>{k.label}</span>
                        <span className="key-sub">{k.sub}</span>
                      </button>
                    ))}
                  </div>
                  <div className="wb-dial-stack">
                    <span className="demo-caption">Drag dial up/down</span>
                    <button
                      type="button"
                      className="dial-btn"
                      aria-label="Adjust rotary dial"
                      onPointerDown={(e) => {
                        e.currentTarget.setPointerCapture(e.pointerId);
                        e.currentTarget.dataset.startY = String(e.clientY);
                        e.currentTarget.dataset.startVal = String(dialVal);
                      }}
                      onPointerMove={(e) => {
                        const sy = Number(e.currentTarget.dataset.startY);
                        if (!sy) return;
                        const sv = Number(e.currentTarget.dataset.startVal);
                        setDialVal(Math.max(0, Math.min(100, Math.round(sv + (sy - e.clientY) * 0.6))));
                      }}
                      onPointerUp={(e) => {
                        delete e.currentTarget.dataset.startY;
                      }}
                    >
                      <DialGlyph kind={dialKind} value={dialVal} size={86} />
                    </button>
                    <span className="mono" style={{ fontSize: 13 }}>{dialVal}%</span>
                  </div>
                </div>
                <div className="show-me-strip" aria-live="polite">
                  <span>Show me</span>
                  <span style={{ color: "var(--td-muted)", textAlign: "right" }}>{showMe}</span>
                </div>
              </>
            )}

            {tab === "blender" && (
              <div className="wb-blender-grid">
                <div
                  className="wb-blender-view"
                  role="img"
                  aria-label="Interactive 3D wireframe cube — drag to orbit"
                  onPointerDown={(e) => {
                    e.currentTarget.setPointerCapture(e.pointerId);
                    orbitRef.current = { x: e.clientX, y: e.clientY, rx: rot.x, ry: rot.y };
                  }}
                  onPointerMove={(e) => {
                    const o = orbitRef.current;
                    if (!o) return;
                    setRot({
                      x: o.rx + (e.clientY - o.y) * 0.012,
                      y: o.ry + (e.clientX - o.x) * 0.012,
                    });
                  }}
                  onPointerUp={() => { orbitRef.current = null; }}
                >
                  <svg viewBox="0 0 270 236" width="270" height="236" aria-hidden="true">
                    {cubeEdges.map(([a, b], i) => {
                      const [x1, y1] = proj(cubeVerts[a]);
                      const [x2, y2] = proj(cubeVerts[b]);
                      return (
                        <line
                          key={i}
                          x1={x1}
                          y1={y1}
                          x2={x2}
                          y2={y2}
                          stroke={blMode === "Sculpt" ? "var(--td-signal)" : "var(--td-text)"}
                          strokeWidth={blMode === "Edit" ? 2.2 : 1.7}
                          strokeLinecap="round"
                        />
                      );
                    })}
                    {blMode === "Edit" &&
                      cubeVerts.map((v, i) => {
                        const [vx, vy] = proj(v);
                        return <circle key={i} cx={vx} cy={vy} r="3.8" fill="var(--td-signal)" />;
                      })}
                  </svg>
                  <span className="wb-blender-hint">Drag to orbit · {blMode} mode</span>
                </div>

                <div style={{ display: "flex", flexDirection: "column", gap: 8 }}>
                  {(["Object", "Edit", "Sculpt"] as const).map((m) => (
                    <button
                      key={m}
                      type="button"
                      className={`key-cap ${blMode === m ? "active" : ""}`}
                      onClick={() => setBlMode(m)}
                    >
                      {m} mode
                    </button>
                  ))}
                  <button
                    type="button"
                    className="btn btn-outline btn-sm"
                    style={{ marginTop: "auto" }}
                    onClick={() => setRot({ x: 0.45, y: 0.65 })}
                  >
                    Reset view
                  </button>
                </div>
              </div>
            )}

            {tab === "gamepad" && (
              <div className="wb-gamepad-shell">
                <div style={{ display: "flex", flexDirection: "column", alignItems: "center", gap: 8 }}>
                  <div
                    className="gp-stick-well"
                    onPointerDown={(e) => {
                      e.currentTarget.setPointerCapture(e.pointerId);
                      const r = e.currentTarget.getBoundingClientRect();
                      stickDragRef.current = { cx: r.left + r.width / 2, cy: r.top + r.height / 2 };
                    }}
                    onPointerMove={(e) => {
                      const d = stickDragRef.current;
                      if (!d) return;
                      const dx = e.clientX - d.cx;
                      const dy = e.clientY - d.cy;
                      const len = Math.hypot(dx, dy);
                      const max = 26;
                      const k = len > max ? max / len : 1;
                      setStick({ x: Math.round(dx * k), y: Math.round(dy * k) });
                    }}
                    onPointerUp={() => {
                      stickDragRef.current = null;
                      setStick({ x: 0, y: 0 });
                    }}
                  >
                    <div
                      className="gp-stick-cap"
                      style={{ transform: `translate(${stick.x}px, ${stick.y}px)` }}
                    />
                  </div>
                  <span className="mono demo-caption">LS ({stick.x}, {-stick.y})</span>
                </div>

                <div style={{ textAlign: "center" }}>
                  <span className="demo-caption">
                    {gpPressed ? `Button ${gpPressed} active` : "Drag stick or tap ABXY"}
                  </span>
                </div>

                <div className="gp-abxy">
                  <span />
                  <button type="button" className={`key-cap gp-face ${gpPressed === "Y" ? "active" : ""}`} onClick={() => setGpPressed("Y")}>Y</button>
                  <span />
                  <button type="button" className={`key-cap gp-face ${gpPressed === "X" ? "active" : ""}`} onClick={() => setGpPressed("X")}>X</button>
                  <span />
                  <button type="button" className={`key-cap gp-face ${gpPressed === "B" ? "active" : ""}`} onClick={() => setGpPressed("B")}>B</button>
                  <span />
                  <button type="button" className={`key-cap gp-face ${gpPressed === "A" ? "active" : ""}`} onClick={() => setGpPressed("A")}>A</button>
                  <span />
                </div>
              </div>
            )}

            {tab === "tablet" && (
              <div className="wb-tablet-grid">
                <div className="wb-tablet-rail">
                  <button type="button" className="key-cap" onClick={clearTablet}>Clear</button>
                  <div className="well" style={{ padding: "8px 6px", textAlign: "center" }}>
                    <span className="mono" style={{ fontSize: 12 }}>{penSpeedReadout}</span>
                    <div className="demo-caption" style={{ fontSize: 10.5 }}>/ 1024</div>
                  </div>
                  <span className="demo-caption" style={{ textAlign: "center" }}>Speed taper</span>
                </div>
                <canvas
                  ref={canvasRef}
                  className="wb-tablet-canvas"
                  width={640}
                  height={360}
                  aria-label="Interactive Speed-mode drawing tablet canvas"
                  onPointerDown={(e) => {
                    e.currentTarget.setPointerCapture(e.pointerId);
                    const rect = e.currentTarget.getBoundingClientRect();
                    const x = ((e.clientX - rect.left) / rect.width) * e.currentTarget.width;
                    const y = ((e.clientY - rect.top) / rect.height) * e.currentTarget.height;
                    drawRef.current = { active: true, x, y, t: performance.now(), smooth: 0.65 };
                  }}
                  onPointerMove={handleTabletMove}
                  onPointerUp={() => {
                    drawRef.current.active = false;
                    setPenSpeedReadout(0);
                  }}
                />
              </div>
            )}

            {tab === "presentation" && (
              <div className="wb-pres-grid">
                <div className={`wb-pres-slide ${slideMode === "black" ? "blackout" : slideMode === "white" ? "whiteout" : ""}`}>
                  <div>
                    <strong>{slideMode === "black" ? "Screen blacked out" : slideMode === "white" ? "Screen whiteout" : `Slide ${slide} of 12`}</strong>
                    <div className="demo-caption">
                      Timer: <span className="mono">{String(Math.floor(timerSec / 60)).padStart(2, "0")}:{String(timerSec % 60).padStart(2, "0")}</span>
                    </div>
                  </div>
                  <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                    <button type="button" className="btn btn-sm btn-outline" onClick={() => setTimerOn((v) => !v)}>
                      {timerOn ? "Pause timer" : "Start timer"}
                    </button>
                    <button type="button" className={`btn btn-sm ${slideMode === "black" ? "btn-signal" : "btn-outline"}`} onClick={() => setSlideMode((m) => (m === "black" ? "normal" : "black"))}>
                      Black
                    </button>
                    <button type="button" className={`btn btn-sm ${slideMode === "white" ? "btn-signal" : "btn-outline"}`} onClick={() => setSlideMode((m) => (m === "white" ? "normal" : "white"))}>
                      White
                    </button>
                  </div>
                </div>
                <button type="button" className="key-cap wb-pres-pad" onClick={() => setSlide((s) => Math.max(1, s - 1))}>
                  Previous slide
                  <span className="key-sub">ArrowLeft</span>
                </button>
                <button type="button" className="key-cap wb-pres-pad active" onClick={() => setSlide((s) => Math.min(12, s + 1))}>
                  Next slide
                  <span className="key-sub">ArrowRight</span>
                </button>
              </div>
            )}
          </div>

          <aside className="surface-panel stage-aside">
            {tab === "trackpad" && (
              <>
                <div>
                  <h3>Trackpad &amp; Keyboard</h3>
                  <p>
                    Smooth cursor glide, double-tap-hold dragging, two-finger scroll and
                    right-click, pinch zoom, Unicode typing, and a dedicated media strip.
                  </p>
                </div>
                <ul className="spec-lines">
                  <li><span>Transport</span><span className="mono">29 B datagram</span></li>
                  <li><span>Touch rate</span><span className="mono">113 Hz tested</span></li>
                  <li><span>Left-handed mode</span><span>Supported</span></li>
                  <li><span>Stuck-key release</span><span className="mono">1.5 s</span></li>
                </ul>
              </>
            )}
            {tab === "decks" && (
              <>
                <div>
                  <h3>Custom Decks &amp; Editor</h3>
                  <p>
                    Arrange buttons, dials, sliders, and toggles on the PC drag-and-drop
                    editor. Decks switch automatically when your active Windows app changes.
                  </p>
                </div>
                <ul className="spec-lines">
                  <li><span>Shortcut hints</span><span>Show me strip</span></li>
                  <li><span>Launch actions</span><span>Approval gate</span></li>
                  <li><span>Key recorder</span><span>App-window only</span></li>
                  <li><span>Format</span><span className="mono">JSON</span></li>
                </ul>
              </>
            )}
            {tab === "blender" && (
              <>
                <div>
                  <h3>Blender 5.2 LTS Control</h3>
                  <p>
                    Direct viewport Orbit, Pan, Zoom, Move/Rotate/Scale with axis locks and
                    one undo step per gesture through Blender&apos;s Python API on localhost.
                  </p>
                </div>
                <ul className="spec-lines">
                  <li><span>Bridge</span><span className="mono">127.0.0.1</span></li>
                  <li><span>Auth</span><span>256-bit local token</span></li>
                  <li><span>Modes</span><span>Object · Edit · Sculpt</span></li>
                  <li><span>Add-on license</span><span className="mono">GPL-3.0-or-later</span></li>
                </ul>
              </>
            )}
            {tab === "gamepad" && (
              <>
                <div>
                  <h3>Xbox 360 Gamepad &amp; Tilt</h3>
                  <p>
                    Landscape grip layout with multitouch sticks, triggers, D-pad, game
                    vibration (rumble), rotation-sensor tilt steering, and a PC Gamepad Tester.
                  </p>
                </div>
                <ul className="spec-lines">
                  <li><span>Driver needed</span><span>ViGEmBus v1.22.0</span></li>
                  <li><span>Install</span><span>Manual by user</span></li>
                  <li><span>Orientation</span><span>Landscape prompt</span></li>
                  <li><span>Anti-cheat note</span><span>May reject virtual input</span></li>
                </ul>
              </>
            )}
            {tab === "tablet" && (
              <>
                <div>
                  <h3>Drawing Tablet (PT_PEN)</h3>
                  <p>
                    Zero-driver Windows Ink pen input. Draw slow for thick lines or flick fast
                    for tapers in Speed mode, or use Slider + Heavy. Active styluses switch to
                    real hardware pressure in Auto / Pen mode.
                  </p>
                </div>
                <ul className="spec-lines">
                  <li><span>PC inject time</span><span className="mono">134 µs avg</span></li>
                  <li><span>Drivers needed</span><span>None (Windows 10/11)</span></li>
                  <li><span>Aspect lock</span><span className="mono">16:9 guide</span></li>
                  <li><span>Physical stylus</span><span>Not yet hand-tested</span></li>
                </ul>
              </>
            )}
            {tab === "presentation" && (
              <>
                <div>
                  <h3>Presentation Remote</h3>
                  <p>
                    Large blind-usable slide pads, black/white screen toggles, built-in
                    session timer with gentle haptic cues, and a spotlight pointer pad.
                  </p>
                </div>
                <ul className="spec-lines">
                  <li><span>Slides</span><span>PowerPoint / Web</span></li>
                  <li><span>Screen toggles</span><span>Black &amp; White</span></li>
                  <li><span>Timer alerts</span><span>Haptic vibration</span></li>
                  <li><span>Setup</span><span>Zero extra install</span></li>
                </ul>
              </>
            )}
          </aside>
        </div>
      </div>
    </section>
  );
}
