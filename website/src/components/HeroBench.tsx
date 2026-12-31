import { useRef, useState } from "react";
import { APP_VERSION, REPO_URL } from "../data/release";
import type { ThemePackId } from "../theme";
import { IconDownload, IconNext, IconPause, IconPlay, IconPrev } from "./Icons";
import { PadMotifOverlay, motifForTheme } from "./PadAndDial";

interface HeroBenchProps {
  pack: ThemePackId;
}

const TARGETS = [
  { id: "editor", title: "Timeline", desc: "Click to select" },
  { id: "blender", title: "Viewport", desc: "Drag or click" },
  { id: "media", title: "Media dock", desc: "Play / pause test" },
  { id: "files", title: "Downloads", desc: "Stream D ready" },
];

export function HeroBench({ pack }: HeroBenchProps) {
  const padRef = useRef<HTMLDivElement>(null);
  const [cursor, setCursor] = useState({ x: 0.44, y: 0.46 });
  const [scrollPct, setScrollPct] = useState(28);
  const [playing, setPlaying] = useState(true);
  const [lastAction, setLastAction] = useState("Move inside the pad to drive the cursor");
  const [activeTile, setActiveTile] = useState(0);

  const motif = motifForTheme(pack);

  const handlePadPointer = (clientX: number, clientY: number) => {
    const rect = padRef.current?.getBoundingClientRect();
    if (!rect || rect.width === 0 || rect.height === 0) return;
    const nx = Math.max(0.06, Math.min(0.92, (clientX - rect.left) / rect.width));
    const ny = Math.max(0.08, Math.min(0.9, (clientY - rect.top) / rect.height));
    setCursor({ x: nx, y: ny });
    const col = nx > 0.5 ? 1 : 0;
    const row = ny > 0.5 ? 1 : 0;
    setActiveTile(row * 2 + col);
  };

  return (
    <section id="top" className="band-hero">
      <div className="container hero-grid">
        <div className="hero-enter">
          <h1 className="hero-title">
            Turn your Android phone into a studio controller for Windows.
          </h1>
          <p className="hero-copy">
            Trackpad, custom decks, Blender 5.2 viewport control, Xbox 360 gamepad,
            drawing tablet, and encrypted file transfer over your own Wi-Fi. Free,
            MIT-licensed, with no accounts or cloud servers.
          </p>
          <div className="hero-actions">
            <a className="btn btn-signal" href="#download">
              <IconDownload size={16} />
              <span>Download {APP_VERSION}</span>
            </a>
            <a className="btn btn-outline" href={REPO_URL} target="_blank" rel="noreferrer">
              Source on GitHub
            </a>
          </div>
          <div className="hero-meta">
            <span className="status-inline">
              <span className="dot dot-ok" />
              <span>Windows 10/11 &amp; Android 10+</span>
            </span>
            <span>Local Wi-Fi only</span>
            <span>Zero analytics</span>
          </div>
        </div>

        <div className="hero-enter-delay">
          <div className="bench-shell">
            <div className="bench-head">
              <span className="status-inline">
                <span className="dot dot-signal" />
                <span>Interactive preview (simulated cursor)</span>
              </span>
              <span className="mono">8.1 ms median</span>
            </div>

            <div className="bench-grid">
              <div className="bench-desktop" aria-label="Simulated Windows desktop">
                <div className="desktop-window-bar">
                  <span>Windows Desktop</span>
                  <span className="mono">{playing ? "Playing" : "Paused"}</span>
                </div>

                <div className="desktop-stage-items">
                  {TARGETS.map((t, i) => (
                    <div
                      key={t.id}
                      className={`desktop-target ${activeTile === i ? "lit" : ""}`}
                    >
                      <strong>{t.title}</strong>
                      <span>{i === 2 ? (playing ? "Audio active" : "Audio paused") : t.desc}</span>
                    </div>
                  ))}

                  <svg
                    className="sim-cursor"
                    style={{
                      left: `${Math.round(cursor.x * 88)}%`,
                      top: `${Math.round(cursor.y * 84)}%`,
                    }}
                    viewBox="0 0 24 24"
                    aria-hidden="true"
                  >
                    <path
                      d="M5 3l14 8-6.4 1.6L10.2 19 5 3z"
                      fill="var(--td-text)"
                      stroke="var(--td-bg)"
                      strokeWidth="1.8"
                      strokeLinejoin="round"
                    />
                  </svg>
                </div>

                <div className="bench-scroll-track" aria-hidden="true">
                  <div
                    className="bench-scroll-thumb"
                    style={{ top: `${scrollPct}%` }}
                  />
                </div>

                <div className="bench-desktop-foot">
                  <span>{lastAction}</span>
                  <span className="mono">
                    {Math.round(cursor.x * 1920)}, {Math.round(cursor.y * 1080)}
                  </span>
                </div>
              </div>

              <div className="bench-phone" aria-label="Interactive phone controller preview">
                <div
                  ref={padRef}
                  className="bench-phone-pad pad-motif-surface"
                  data-motif={motif}
                  onPointerMove={(e) => handlePadPointer(e.clientX, e.clientY)}
                  onPointerDown={(e) => {
                    handlePadPointer(e.clientX, e.clientY);
                    setLastAction(`Tap on ${TARGETS[activeTile].title}`);
                  }}
                  onWheel={(e) => {
                    e.preventDefault();
                    setScrollPct((prev) =>
                      Math.max(4, Math.min(70, prev + (e.deltaY > 0 ? 10 : -10)))
                    );
                    setLastAction(e.deltaY > 0 ? "Scroll down" : "Scroll up");
                  }}
                >
                  <PadMotifOverlay motif={motif} />
                  <span>Move finger or mouse here</span>
                </div>

                <div className="bench-clicks">
                  <button
                    type="button"
                    className="key-cap"
                    onClick={() => setLastAction(`Left click → ${TARGETS[activeTile].title}`)}
                  >
                    Left
                  </button>
                  <button
                    type="button"
                    className="key-cap"
                    onClick={() => setLastAction(`Right click → ${TARGETS[activeTile].title}`)}
                  >
                    Right
                  </button>
                </div>

                <div className="bench-media-row">
                  <button
                    type="button"
                    className="key-cap"
                    aria-label="Previous track"
                    onClick={() => setLastAction("Previous track")}
                  >
                    <IconPrev />
                  </button>
                  <button
                    type="button"
                    className={`key-cap ${playing ? "active" : ""}`}
                    aria-label={playing ? "Pause media" : "Play media"}
                    onClick={() => {
                      setPlaying((p) => !p);
                      setLastAction(playing ? "Paused media" : "Resumed media");
                    }}
                  >
                    {playing ? <IconPause /> : <IconPlay />}
                  </button>
                  <button
                    type="button"
                    className="key-cap"
                    aria-label="Next track"
                    onClick={() => setLastAction("Next track")}
                  >
                    <IconNext />
                  </button>
                </div>
              </div>
            </div>

            <div className="link-rail" aria-hidden="true">
              <strong>Phone</strong>
              <span className="link-rail-bar" />
              <span>5 GHz QUIC · mTLS</span>
              <span className="link-rail-bar" />
              <strong>PC</strong>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
