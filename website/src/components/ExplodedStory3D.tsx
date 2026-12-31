import { useEffect, useRef, useState } from "react";
import { ScrollDraw } from "svg-scroll-draw/react";
import { scrollProgress } from "svg-scroll-draw/progress";

const STEPS = [
  {
    metric: "113 Hz",
    title: "Touch & Stylus Glass",
    desc: "Android collects raw MotionEvent coordinates every 8.8 ms with a low-latency Wi-Fi lock.",
  },
  {
    metric: "8.1 ms",
    title: "Shared Rust QUIC Engine",
    desc: "Tiny 18–29 B running-total datagrams fly over encrypted TLS 1.3. Stream D stays capped at priority -10.",
  },
  {
    metric: "134 µs",
    title: "Zero-Driver Windows Input",
    desc: "SendInput, Windows Ink PT_PEN, and Blender localhost control — with 1.5 s stuck-key safety.",
  },
];

export function ExplodedStory3D() {
  const outerRef = useRef<HTMLElement>(null);
  const [prog, setProg] = useState(0);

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

  const spread = Math.min(1, prog * 1.1);
  const activeStep = prog < 0.34 ? 0 : prog < 0.68 ? 1 : 2;
  const topZ = 76 + spread * 72;
  const midZ = 0;
  const botZ = -76 - spread * 72;
  const rotZ = -32 + spread * 14;
  const rotX = 56 - spread * 6;

  return (
    <section
      id="architecture"
      ref={outerRef}
      className="exploded-outer"
      data-dark-band="true"
    >
      <div className="exploded-sticky">
        <div className="exploded-grid">
          <div className="exploded-copy">
            <h2 className="display-lg">
              Three layers engineered to feel instant.
            </h2>
            <p>
              Scroll down to pull Touch Deck apart. Every packet, key lift, and pen
              frame rides one encrypted local connection on UDP port{" "}
              <span className="mono">47830</span>.
            </p>

            <div className="stage-step-list">
              {STEPS.map((s, i) => (
                <div
                  key={s.title}
                  className={`stage-step ${activeStep === i ? "active" : ""}`}
                >
                  <span className="stage-step-metric">{s.metric}</span>
                  <div>
                    <strong>{s.title}</strong>
                    <span>{s.desc}</span>
                  </div>
                </div>
              ))}
            </div>
          </div>

          <div className="iso-stage" aria-label="3D exploded architecture diagram">
            <div
              className="iso-stack"
              style={{
                transform: `rotateX(${rotX}deg) rotateZ(${rotZ}deg)`,
              }}
            >
              {/* Bottom Layer: Windows OS Injection */}
              <div
                className="iso-layer iso-layer-bot"
                style={{ transform: `translateZ(${botZ}px)` }}
              >
                <span className="iso-layer-sub">Layer 03 · Windows 10/11</span>
                <div className="iso-layer-title">SendInput · PT_PEN · ViGEm</div>
                <span className="iso-layer-detail">
                  134 µs avg pen inject · releases all held inputs in 1.5 s
                </span>
              </div>

              {/* Middle Layer: Rust QUIC Engine */}
              <div
                className="iso-layer iso-layer-mid"
                style={{ transform: `translateZ(${midZ}px)` }}
              >
                <span className="iso-layer-sub">Layer 02 · Shared Rust Core</span>
                <div className="iso-layer-title">Encrypted QUIC + mTLS</div>
                <span className="iso-layer-detail">
                  8.1 ms Wi-Fi med · 1.46 ms loopback during 50 MiB transfer
                </span>
              </div>

              {/* Top Layer: Android Touch Glass */}
              <div
                className="iso-layer iso-layer-top"
                style={{ transform: `translateZ(${topZ}px)` }}
              >
                <span className="iso-layer-sub">Layer 01 · Android 10+</span>
                <div className="iso-layer-title">Touch &amp; Stylus Glass</div>
                <span className="iso-layer-detail">
                  113 Hz sampling · Speed taper · Stylus auto-detect
                </span>
              </div>
            </div>

            {/* Live scroll-drawn ink trace */}
            <ScrollDraw
              className="iso-scroll-trace"
              trigger={{ start: "top 80%", end: "bottom 20%" }}
              easing="ease-in-out"
            >
              <svg viewBox="0 0 420 440" width="100%" height="100%" aria-hidden="true">
                <path
                  d="M72 92 L72 348"
                  fill="none"
                  stroke="#5e8eff"
                  strokeWidth="1.8"
                  strokeLinecap="round"
                  opacity="0.7"
                />
                <path
                  d="M348 92 C348 180, 380 220, 348 348"
                  fill="none"
                  stroke="#5e8eff"
                  strokeWidth="1.5"
                  strokeDasharray="4 6"
                  opacity="0.6"
                />
                <circle cx="72" cy="92" r="4" fill="#5e8eff" />
                <circle cx="72" cy="220" r="4" fill="#5e8eff" />
                <circle cx="72" cy="348" r="4" fill="#49e09d" />
              </svg>
            </ScrollDraw>
          </div>
        </div>

        <div className="stage-progress-track" aria-hidden="true">
          <div
            className="stage-progress-fill"
            style={{ transform: `scaleY(${Math.max(0.05, prog)})` }}
          />
        </div>
      </div>
    </section>
  );
}
