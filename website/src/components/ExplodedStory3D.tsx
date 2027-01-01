import { useEffect, useRef, useState } from "react";
import { scrollProgress } from "svg-scroll-draw/progress";

const STEPS = [
  {
    id: "phone",
    metric: "113 Hz",
    sub: "Touch sampling",
    title: "Your phone feels every move",
    desc: "Swipes, taps, and pen strokes leave your glass the instant your finger moves.",
  },
  {
    id: "wifi",
    metric: "8.1 ms",
    sub: "5 GHz home Wi-Fi",
    title: "Private link across your room",
    desc: "Encrypted directly to your PC — no cloud server, and big files never slow your mouse.",
  },
  {
    id: "pc",
    metric: "134 µs",
    sub: "Windows Ink inject",
    title: "Controls Windows directly",
    desc: "Drives your real cursor, pen canvas, and Blender — and releases everything if Wi-Fi drops.",
  },
];

function clamp(v: number, min = 0, max = 1) {
  return Math.max(min, Math.min(max, v));
}

/** Smooth bell-shaped focus weight in [0..1] for layer index `i` (0, 1, 2) */
function layerWeight(p: number, i: number) {
  const center = i === 0 ? 0.14 : i === 1 ? 0.5 : 0.86;
  const dist = Math.abs(p - center);
  return clamp(1 - dist / 0.44);
}

export function ExplodedStory3D() {
  const outerRef = useRef<HTMLElement>(null);
  const targetPRef = useRef(0.14);
  const smoothPRef = useRef(0.14);
  const [p, setP] = useState(0.14);

  useEffect(() => {
    const el = outerRef.current;
    if (!el) return;

    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    let rafId = 0;

    const tick = () => {
      const diff = targetPRef.current - smoothPRef.current;
      if (Math.abs(diff) < 0.0008) {
        smoothPRef.current = targetPRef.current;
        setP(smoothPRef.current);
        rafId = 0;
        return;
      }
      smoothPRef.current += diff * 0.14;
      setP(smoothPRef.current);
      rafId = window.requestAnimationFrame(tick);
    };

    const kick = () => {
      if (reduce) {
        smoothPRef.current = targetPRef.current;
        setP(targetPRef.current);
        return;
      }
      if (!rafId) rafId = window.requestAnimationFrame(tick);
    };

    const inst = scrollProgress(el, {
      variable: "--p",
      easedVariable: null,
      trigger: { start: "top top", end: "bottom bottom" },
      onProgress: (raw) => {
        targetPRef.current = clamp(raw);
        kick();
      },
    });

    return () => {
      inst.destroy();
      if (rafId) window.cancelAnimationFrame(rafId);
    };
  }, []);

  const activeStep = p < 0.34 ? 0 : p < 0.68 ? 1 : 2;
  const w0 = layerWeight(p, 0);
  const w1 = layerWeight(p, 1);
  const w2 = layerWeight(p, 2);

  // Measure real plate center Ys so the spine line starts/ends at exact node centers on EVERY viewport
  const stageRef = useRef<HTMLDivElement>(null);
  const pRefs = useRef<Array<HTMLDivElement | null>>([null, null, null]);
  const [spineBounds, setSpineBounds] = useState({ top: 72, bottom: 72, mids: [72, 232, 392] });

  useEffect(() => {
    const stage = stageRef.current;
    if (!stage) return;
    const measure = () => {
      const plates = pRefs.current[0]?.parentElement;
      if (!plates) return;
      const ph = plates.offsetHeight;
      const mids = pRefs.current.map((el) => (el ? el.offsetTop + el.offsetHeight / 2 : 0));
      if (mids.every((m) => m > 0) && ph > 0) {
        setSpineBounds({ top: mids[0], bottom: ph - mids[2], mids });
      }
    };
    measure();
    const ro = new ResizeObserver(measure);
    ro.observe(stage);
    pRefs.current.forEach((el) => el && ro.observe(el));
    return () => ro.disconnect();
  }, []);

  // Smooth vertical spotlight position (0% top → 50% mid → 100% bottom)
  const spotY = 18 + p * 64;
  // Continuous fiber fill mapped so the glowing orb lands accurately on node 0 → 1 → 2
  const railFill = clamp((p - 0.08) / 0.82);
  const accentColor = activeStep === 2 ? "rgba(73, 224, 157, 0.22)" : "rgba(48, 107, 255, 0.26)";

  const jumpToStep = (i: number) => {
    const el = outerRef.current;
    if (!el) return;
    const targetFrac = i === 0 ? 0.1 : i === 1 ? 0.5 : 0.92;
    const scrollable = el.offsetHeight - window.innerHeight;
    if (scrollable > 0) {
      const top = el.getBoundingClientRect().top + window.scrollY + scrollable * targetFrac;
      window.scrollTo({ top, behavior: "smooth" });
    } else {
      targetPRef.current = targetFrac;
      smoothPRef.current = targetFrac;
      setP(targetFrac);
    }
  };

  // Continuous, unified 3D plate choreography (zero Y drift so arms lock 0px onto spine nodes!)
  const plateStyle = (w: number, idx: number): React.CSSProperties => {
    const shiftX = (1 - w) * (idx === 1 ? 8 : -3);
    const scale = 0.96 + w * 0.04;
    const rotX = (1 - w) * 6.5;
    const rotY = -4 + w * 4;
    return {
      transform: `perspective(1400px) translate3d(${shiftX.toFixed(2)}px, 0px, 0) rotateX(${rotX.toFixed(2)}deg) rotateY(${rotY.toFixed(2)}deg) scale(${scale.toFixed(4)})`,
      opacity: +(0.64 + w * 0.36).toFixed(3),
      zIndex: Math.round(10 + w * 20),
    };
  };

  return (
    <section
      id="architecture"
      ref={outerRef}
      className="exploded-outer"
      data-dark-band="true"
    >
      <div className="exploded-sticky">
        <div
          className="exploded-glow"
          aria-hidden="true"
          style={{
            background: `radial-gradient(circle 420px at 74% ${spotY.toFixed(1)}%, ${accentColor} 0%, transparent 72%)`,
          }}
        />
        <div className="exploded-grid">
          {/* Left column: clear human story + interactive clickable rows */}
          <div className="exploded-copy">
            <h2 className="display-lg exploded-title">
              Three simple steps.<br />Feels like a cable.
            </h2>
            <p>
              Moving your finger on your phone moves your Windows cursor almost instantly —
              privately inside your own home Wi-Fi.
            </p>

            <div className="stage-step-list" role="tablist" aria-label="How Touch Deck works">
              {STEPS.map((s, i) => {
                const isAct = activeStep === i;
                return (
                  <button
                    key={s.id}
                    type="button"
                    role="tab"
                    aria-selected={isAct}
                    className={`stage-step ${isAct ? "active" : ""} ${i === 2 ? "is-ok" : ""}`}
                    onClick={() => jumpToStep(i)}
                  >
                    <span className="stage-step-metric-col">
                      <span className="stage-step-metric">{s.metric}</span>
                      <small>{s.sub}</small>
                    </span>
                    <span className="stage-step-text">
                      <strong>{s.title}</strong>
                      <span className="stage-step-desc">{s.desc}</span>
                    </span>
                  </button>
                );
              })}
            </div>
          </div>

          {/* Right column: Precision 3-plate hardware pipeline with continuous fiber spine */}
          <div ref={stageRef} className="pipeline-stage" aria-label="Three-layer wireless hardware flow">
            <div className="pipeline-grid-bg" aria-hidden="true" />

            {/* Continuous anchored signal spine measured directly to plate centers */}
            <div className="pipeline-spine" aria-hidden="true">
              <div
                className="pipeline-spine-track"
                style={{ top: `${spineBounds.top}px`, bottom: `${spineBounds.bottom}px` }}
              >
                <div
                  className="pipeline-spine-fill"
                  style={{
                    transform: `scaleY(${Math.max(0.02, railFill).toFixed(4)})`,
                    background:
                      activeStep === 2
                        ? "linear-gradient(180deg, #5e8eff 0%, #49e09d 100%)"
                        : "linear-gradient(180deg, #3b72ff 0%, #7ba4ff 100%)",
                  }}
                />
                <span
                  className={`pipeline-orb ${activeStep === 2 ? "is-ok" : ""}`}
                  style={{ top: `${(railFill * 100).toFixed(2)}%` }}
                />
              </div>
              <span
                className={`spine-node ${activeStep >= 0 ? "lit" : ""}`}
                style={{ top: `${spineBounds.mids[0]}px` }}
              />
              <span
                className={`spine-node ${p > 0.34 ? "lit" : ""}`}
                style={{ top: `${spineBounds.mids[1]}px` }}
              />
              <span
                className={`spine-node ${p > 0.68 ? "lit ok" : ""}`}
                style={{ top: `${spineBounds.mids[2]}px` }}
              />
            </div>

            <div className="pipeline-plates">
              {/* Plate 01 — Touch Surface / Phone Sensor */}
              <div
                ref={(el) => { pRefs.current[0] = el; }}
                className={`hw-plate p-phone ${activeStep === 0 ? "is-active" : ""}`}
                style={plateStyle(w0, 0)}
                onClick={() => jumpToStep(0)}
              >
                <span className="hw-arm" aria-hidden="true" />
                <div className="hw-plate-body">
                  <div className="hw-meta">
                    <div className="hw-kicker">
                      <span className="hw-idx mono">01</span>
                      <span>Android Touch Surface</span>
                    </div>
                    <span className="hw-chip mono">113 Hz</span>
                  </div>

                  <div className="hw-visual hw-vis-phone" aria-hidden="true">
                    <div className="touch-pad-mini">
                      <span className="touch-ring r1" />
                      <span className="touch-ring r2" />
                      <span className="touch-dot" />
                      <svg className="touch-arc-svg" viewBox="0 0 180 68" fill="none">
                        <path
                          d="M14 54 C54 12, 108 16, 162 40"
                          stroke="#5e8eff"
                          strokeWidth="2.4"
                          strokeLinecap="round"
                          strokeDasharray="4 5"
                          opacity="0.7"
                        />
                        <circle cx="162" cy="40" r="4" fill="#7ba4ff" />
                      </svg>
                    </div>
                    <div className="hw-bars-mini">
                      <div className="hw-wave-label">
                        <span className="mono">8.8 ms</span>
                        <small>sample gap</small>
                      </div>
                      <div className="hw-spark">
                        {[38, 62, 54, 86, 72, 92, 68, 84, 58, 78, 90, 66].map((h, idx) => (
                          <i key={idx} style={{ height: `${h}%`, animationDelay: `${idx * 0.08}s` }} />
                        ))}
                      </div>
                    </div>
                  </div>
                </div>
              </div>

              {/* Plate 02 — Dual-Lane Encrypted Wi-Fi Bridge */}
              <div
                ref={(el) => { pRefs.current[1] = el; }}
                className={`hw-plate p-wifi ${activeStep === 1 ? "is-active" : ""}`}
                style={plateStyle(w1, 1)}
                onClick={() => jumpToStep(1)}
              >
                <span className="hw-arm" aria-hidden="true" />
                <div className="hw-plate-body">
                  <div className="hw-meta">
                    <div className="hw-kicker">
                      <span className="hw-idx mono">02</span>
                      <span>Direct Encrypted Wi-Fi · QUIC</span>
                    </div>
                    <span className="hw-chip mono">8.1 ms</span>
                  </div>

                  <div className="hw-visual hw-vis-lanes" aria-hidden="true">
                    <div className="lane-row priority">
                      <span className="lane-label">Mouse &amp; keys</span>
                      <div className="lane-track">
                        <i className="lane-pkt fast a" />
                        <i className="lane-pkt fast b" />
                        <i className="lane-pkt fast c" />
                      </div>
                      <span className="lane-tag mono">Fast lane</span>
                    </div>

                    <div className="lane-row bulk">
                      <span className="lane-label">Large files</span>
                      <div className="lane-track muted">
                        <i className="lane-pkt slow a" />
                        <i className="lane-pkt slow b" />
                      </div>
                      <span className="lane-tag mono dim">Separate</span>
                    </div>

                    <div className="lane-shield">
                      <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
                        <rect x="4" y="11" width="16" height="10" rx="2" />
                        <path d="M8 11V7a4 4 0 0 1 8 0v4" />
                      </svg>
                      <span className="mono">TLS 1.3 · Local Wi-Fi · Zero cloud</span>
                    </div>
                  </div>
                </div>
              </div>

              {/* Plate 03 — Native Windows Output + Safety */}
              <div
                ref={(el) => { pRefs.current[2] = el; }}
                className={`hw-plate p-pc ${activeStep === 2 ? "is-active" : ""}`}
                style={plateStyle(w2, 2)}
                onClick={() => jumpToStep(2)}
              >
                <span className="hw-arm ok" aria-hidden="true" />
                <div className="hw-plate-body">
                  <div className="hw-meta">
                    <div className="hw-kicker">
                      <span className="hw-idx mono ok">03</span>
                      <span>Windows Native Output</span>
                    </div>
                    <span className="hw-chip mono ok">134 µs</span>
                  </div>

                  <div className="hw-visual hw-vis-pc" aria-hidden="true">
                    <div className="pc-ink-canvas">
                      <svg viewBox="0 0 240 58" width="100%" height="58" fill="none">
                        <defs>
                          <linearGradient id="inkGrad" x1="0" y1="0" x2="240" y2="0" gradientUnits="userSpaceOnUse">
                            <stop offset="0%" stopColor="#5e8eff" />
                            <stop offset="100%" stopColor="#49e09d" />
                          </linearGradient>
                        </defs>
                        {/* Faint guide track so canvas always looks intentional */}
                        <path
                          d="M12 42 C46 6, 86 50, 128 24 C162 4, 192 34, 224 18"
                          stroke="rgba(255,255,255,0.12)"
                          strokeWidth="2"
                          strokeLinecap="round"
                          strokeDasharray="4 6"
                        />
                        <path
                          d="M12 42 C46 6, 86 50, 128 24 C162 4, 192 34, 224 18"
                          stroke="url(#inkGrad)"
                          strokeWidth="4.5"
                          strokeLinecap="round"
                          pathLength="1"
                          strokeDasharray="1"
                          strokeDashoffset={Math.max(0.0, 1 - w2 * 1.18).toFixed(3)}
                          opacity={w2 > 0.08 ? 1 : 0}
                        />
                        <circle
                          cx="224"
                          cy="18"
                          r="4.5"
                          fill="#49e09d"
                          opacity={w2 > 0.72 ? 1 : 0}
                        />
                      </svg>
                    </div>
                    <div className="pc-badges">
                      <span className="pc-pill ok">
                        <i /> Cursor &amp; Pen
                      </span>
                      <span className="pc-pill">
                        Auto-release on drop
                      </span>
                    </div>
                  </div>
                </div>
              </div>
            </div>
          </div>
        </div>

        <div className="stage-progress-track" aria-hidden="true">
          <div
            className="stage-progress-fill"
            style={{
              transform: `scaleY(${Math.max(0.06, p).toFixed(4)})`,
              background: activeStep === 2 ? "var(--ok-bright)" : "var(--accent-bright)",
            }}
          />
        </div>
      </div>
    </section>
  );
}
