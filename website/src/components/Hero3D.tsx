import { useEffect, useRef, useState } from "react";
import { ScrollDraw } from "svg-scroll-draw/react";
import { scrollProgress } from "svg-scroll-draw/progress";
import { APP_VERSION, REPO_URL } from "../data/release";
import { IconDownload } from "./Icons";

const TILES = [
  { id: "timeline", title: "Timeline", desc: "Split · Scrub" },
  { id: "blender", title: "Blender 5.2", desc: "1-finger orbit" },
  { id: "tablet", title: "Paint canvas", desc: "PT_PEN active" },
  { id: "share", title: "Downloads", desc: "Stream D ready" },
];

export function Hero3D() {
  const stageRef = useRef<HTMLDivElement>(null);
  const rigRef = useRef<HTMLDivElement>(null);
  const padRef = useRef<HTMLDivElement>(null);
  const [cursor, setCursor] = useState({ x: 0.42, y: 0.44 });
  const [hotIdx, setHotIdx] = useState(0);
  const [playing, setPlaying] = useState(true);
  const [status, setStatus] = useState("Slide on the 3D phone");

  useEffect(() => {
    const el = stageRef.current;
    if (!el) return;
    const inst = scrollProgress(el, {
      variable: "--scroll-p",
      easedVariable: null,
      trigger: { start: "top top", end: "bottom top" },
    });
    return () => inst.destroy();
  }, []);

  const handleRigTilt = (e: React.PointerEvent<HTMLDivElement>) => {
    const rig = rigRef.current;
    if (!rig) return;
    const r = rig.getBoundingClientRect();
    const px = (e.clientX - r.left) / r.width - 0.5;
    const py = (e.clientY - r.top) / r.height - 0.5;
    rig.style.transform = `perspective(1500px) rotateY(${px * 7}deg) rotateX(${-py * 5}deg)`;
  };

  const resetRigTilt = () => {
    if (rigRef.current) {
      rigRef.current.style.transform = "perspective(1500px) rotateY(0deg) rotateX(0deg)";
    }
  };

  const moveCursor = (clientX: number, clientY: number) => {
    const rect = padRef.current?.getBoundingClientRect();
    if (!rect || rect.width === 0 || rect.height === 0) return;
    const nx = Math.max(0.06, Math.min(0.92, (clientX - rect.left) / rect.width));
    const ny = Math.max(0.08, Math.min(0.9, (clientY - rect.top) / rect.height));
    setCursor({ x: nx, y: ny });
    setHotIdx((ny > 0.5 ? 1 : 0) * 2 + (nx > 0.5 ? 1 : 0));
  };

  return (
    <section id="top" className="hero-section">
      <div className="hero-bg-grid" aria-hidden="true" />
      <div className="wrap hero-layout">
        <div className="hero-copy-enter">
          <h1 className="display-xl hero-headline">
            Your phone, built for your{" "}
            <span className="hero-accent-word">desk.</span>
          </h1>
          <p className="hero-sub">
            Turn any Android 10+ phone into a low-delay trackpad, custom deck, Blender
            controller, Xbox 360 gamepad, drawing tablet, and encrypted file sender for
            Windows 10/11. Free, MIT-licensed, and strictly local Wi-Fi.
          </p>
          <div className="hero-ctas">
            <a className="pill-btn pill-btn-primary" href="#download">
              <IconDownload size={16} />
              <span>Download {APP_VERSION}</span>
            </a>
            <a
              className="pill-btn pill-btn-ghost-dark"
              href={REPO_URL}
              target="_blank"
              rel="noreferrer"
            >
              Source on GitHub
            </a>
          </div>
          <div className="hero-facts">
            <span className="hero-fact-dot">
              <i />
              8.1 ms median 5 GHz Wi-Fi
            </span>
            <span>No cloud · No account</span>
            <span>Zero kernel drivers</span>
          </div>
        </div>

        <div
          ref={stageRef}
          className="hero-3d-stage"
          onPointerMove={handleRigTilt}
          onPointerLeave={resetRigTilt}
        >
          <div ref={rigRef} className="hero-3d-rig">
            {/* Angled floating PC display */}
            <div className="hero-screen-3d" aria-label="Simulated Windows desktop">
              <div className="screen-topbar">
                <span>Windows 11 · THUNDER</span>
                <span className="mono">{playing ? "Audio on" : "Paused"}</span>
              </div>

              <div className="screen-canvas">
                {TILES.map((t, i) => (
                  <div key={t.id} className={`screen-card ${hotIdx === i ? "hot" : ""}`}>
                    <strong>{t.title}</strong>
                    <span>{t.desc}</span>
                  </div>
                ))}
                <svg
                  className="screen-cursor"
                  style={{
                    left: `${Math.round(cursor.x * 86)}%`,
                    top: `${Math.round(cursor.y * 80)}%`,
                  }}
                  viewBox="0 0 24 24"
                  aria-hidden="true"
                >
                  <path
                    d="M5 3l14 8-6.4 1.6L10.2 19 5 3z"
                    fill="#ffffff"
                    stroke="#0b0d11"
                    strokeWidth="1.8"
                    strokeLinejoin="round"
                  />
                </svg>
              </div>

              <div className="screen-foot">
                <span>{status}</span>
                <span className="mono">
                  {Math.round(cursor.x * 1920)}, {Math.round(cursor.y * 1080)}
                </span>
              </div>
            </div>

            {/* Ink-scroll signal arc linking Phone and PC cleanly in the gap */}
            <ScrollDraw
              className="hero-signal-svg"
              trigger={{ start: "top bottom", end: "center top" }}
              easing="ease-out"
            >
              <svg viewBox="0 0 650 460" width="100%" height="100%" aria-hidden="true">
                <path
                  d="M460 184 C450 184, 444 172, 434 172"
                  fill="none"
                  stroke="#1450ff"
                  strokeWidth="2.4"
                  strokeLinecap="round"
                  strokeDasharray="4 4"
                />
                <circle cx="460" cy="184" r="4" fill="#1450ff" />
                <circle cx="434" cy="172" r="4" fill="#1450ff" />
              </svg>
            </ScrollDraw>

            {/* Floating 3D Titanium Android Phone */}
            <div className="hero-phone-3d" aria-label="Interactive 3D phone controller">
              <div className="hero-phone-screen">
                <div className="phone-notch" aria-hidden="true" />
                <div
                  ref={padRef}
                  className="phone-live-pad"
                  onPointerMove={(e) => moveCursor(e.clientX, e.clientY)}
                  onPointerDown={(e) => {
                    moveCursor(e.clientX, e.clientY);
                    setStatus(`Tapped ${TILES[hotIdx].title}`);
                  }}
                >
                  Move here to steer the 3D display
                </div>
                <div className="phone-btn-row">
                  <button
                    type="button"
                    className="phone-key"
                    onClick={() => setStatus(`Click → ${TILES[hotIdx].title}`)}
                  >
                    Click
                  </button>
                  <button
                    type="button"
                    className={`phone-key ${playing ? "accent" : ""}`}
                    onClick={() => {
                      setPlaying((p) => !p);
                      setStatus(playing ? "Media paused" : "Media resumed");
                    }}
                  >
                    {playing ? "Pause" : "Play"}
                  </button>
                </div>
              </div>
            </div>

            <div className="hero-badge-float">
              <span>Live demo ·</span>
              <span className="mono">QUIC · mTLS</span>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
