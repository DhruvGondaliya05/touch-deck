import { useEffect, useRef, useState } from "react";
import { ScrollDraw } from "svg-scroll-draw/react";
import { scrollProgress } from "svg-scroll-draw/progress";

const STEPS = [
  {
    metric: "Instant",
    sub: "113 touches / sec",
    title: "Your phone feels every move",
    desc: "Smooth swipes, taps, and drawing strokes are captured straight from your screen with low-delay Wi-Fi locked on.",
  },
  {
    metric: "8.1 ms",
    sub: "Home Wi-Fi delay",
    title: "Private link across your room",
    desc: "Encrypted directly between your phone and PC — no cloud server in the middle, and big files never slow your mouse down.",
  },
  {
    metric: "Zero",
    sub: "Extra drivers needed",
    title: "Controls Windows directly",
    desc: "Moves your real cursor, draws smooth pen strokes, and drives Blender — and automatically lets go if Wi-Fi drops.",
  },
];

export function ExplodedStory3D() {
  const outerRef = useRef<HTMLElement>(null);
  const [prog, setProg] = useState(0.18);

  useEffect(() => {
    const el = outerRef.current;
    if (!el) return;
    const inst = scrollProgress(el, {
      variable: "--p",
      easedVariable: null,
      trigger: { start: "top top", end: "bottom bottom" },
      onProgress: (raw) => setProg(raw),
    });
    return () => inst.destroy();
  }, []);

  const p = Math.max(0, Math.min(1, prog));
  const activeStep = p < 0.34 ? 0 : p < 0.68 ? 1 : 2;
  // Staggered fan: ALL 3 cards stay 100% readable at once and glide apart dramatically on scroll.
  const drift = p * 22;

  return (
    <section
      id="architecture"
      ref={outerRef}
      className="exploded-outer"
      data-dark-band="true"
    >
      <div className="exploded-sticky">
        <div className="exploded-glow" aria-hidden="true" />
        <div className="exploded-grid">
          <div className="exploded-copy">
            <h2 className="display-lg">
              Three simple steps. Feels like a cable.
            </h2>
            <p>
              Even over wireless Wi-Fi, moving your finger moves your PC cursor almost
              instantly — privately, inside your own home network.
            </p>

            <div className="stage-step-list">
              {STEPS.map((s, i) => (
                <div
                  key={s.title}
                  className={`stage-step ${activeStep === i ? "active" : ""}`}
                >
                  <div className="stage-step-metric-col">
                    <span className="stage-step-metric">{s.metric}</span>
                    <small>{s.sub}</small>
                  </div>
                  <div>
                    <strong>{s.title}</strong>
                    <span>{s.desc}</span>
                  </div>
                </div>
              ))}
            </div>
          </div>

          {/* All 3 3D cards remain fully visible side-by-side in a staggered cascade */}
          <div className="cascade-stage" aria-label="Three-step wireless flow visual">
            <ScrollDraw
              className="cascade-trace-svg"
              trigger={{ start: "top 85%", end: "bottom 25%" }}
              easing="ease-out"
            >
              <svg viewBox="0 0 560 490" width="100%" height="100%" aria-hidden="true">
                <path
                  d="M415 112 C480 155, 360 195, 290 218 C200 245, 95 280, 145 362"
                  fill="none"
                  stroke="#5e8eff"
                  strokeWidth="2.4"
                  strokeLinecap="round"
                  strokeDasharray="6 8"
                />
                <circle cx="415" cy="112" r="5" fill="#5e8eff" />
                <circle cx="290" cy="218" r="5" fill="#5e8eff" />
                <circle cx="145" cy="362" r="5" fill="#49e09d" />
              </svg>
            </ScrollDraw>

            <div
              className={`cascade-card cc-1 ${activeStep === 0 ? "is-focus" : ""}`}
              style={{
                transform: `perspective(1200px) translate3d(${drift * 0.45}px, ${-drift * 0.7}px, 0) rotateY(-12deg) rotateX(6deg)`,
              }}
            >
              <div className="cc-head">
                <span className="cc-num">01 · Your Phone</span>
                <span className="mono cc-chip">113 Hz</span>
              </div>
              <h3>Smooth touch &amp; pen screen</h3>
              <p>Captures every swipe, click, tilt, and drawing stroke the moment your finger moves.</p>
            </div>

            <div
              className={`cascade-card cc-2 ${activeStep === 1 ? "is-focus" : ""}`}
              style={{
                transform: `perspective(1200px) translate3d(${-drift * 0.35}px, 0px, 20px) rotateY(8deg) rotateX(4deg)`,
              }}
            >
              <div className="cc-head">
                <span className="cc-num">02 · Private Wi-Fi</span>
                <span className="mono cc-chip">8.1 ms</span>
              </div>
              <h3>Direct encrypted tunnel</h3>
              <p>Goes straight to your PC — no cloud servers, and big video files never lag your mouse.</p>
            </div>

            <div
              className={`cascade-card cc-3 ${activeStep === 2 ? "is-focus" : ""}`}
              style={{
                transform: `perspective(1200px) translate3d(${drift * 0.5}px, ${drift * 0.7}px, 0) rotateY(-10deg) rotateX(5deg)`,
              }}
            >
              <div className="cc-head">
                <span className="cc-num">03 · Windows PC</span>
                <span className="mono cc-chip ok">134 µs</span>
              </div>
              <h3>Instant real PC control</h3>
              <p>Moves your cursor, types text, draws ink, and releases held keys automatically if Wi-Fi drops.</p>
            </div>
          </div>
        </div>

        <div className="stage-progress-track" aria-hidden="true">
          <div
            className="stage-progress-fill"
            style={{ transform: `scaleY(${Math.max(0.08, p)})` }}
          />
        </div>
      </div>
    </section>
  );
}
