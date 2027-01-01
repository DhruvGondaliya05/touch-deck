import { useEffect, useRef, useState } from 'react';
import { Cpu, Lock, Smartphone } from 'lucide-react';

const LAYERS = [
  {
    index: '01',
    metric: '113 Hz',
    label: 'Android 10+',
    title: 'Touch & Stylus Glass',
    desc: 'Android collects raw MotionEvent coordinates every 8.8 ms with a low-latency Wi-Fi lock.',
    chips: ['113 Hz', 'Speed Taper', 'Stylus Auto'],
    accent: '#5B9DFF',
    icon: Smartphone,
  },
  {
    index: '02',
    metric: '8.1 ms',
    label: 'Shared Rust Core',
    title: 'Encrypted QUIC + mTLS',
    desc: 'Tiny 18–29 B running-total datagrams fly over TLS 1.3. Stream D stays capped at priority -10.',
    chips: ['TLS 1.3', 'UDP 47830', '29 B packet'],
    accent: '#7EB2FF',
    icon: Lock,
  },
  {
    index: '03',
    metric: '134 µs',
    label: 'Windows 10 / 11',
    title: 'Zero-Driver Input',
    desc: 'SendInput, Windows Ink PT_PEN, and Blender localhost control with 1.5 s stuck-key safety.',
    chips: ['SendInput', 'PT_PEN', 'ViGEm opt.'],
    accent: '#34D399',
    icon: Cpu,
  },
];

export function ExplodedLayersSection() {
  const outerRef = useRef<HTMLElement>(null);
  const [prog, setProg] = useState(0);

  useEffect(() => {
    const outer = outerRef.current;
    if (!outer) return;

    let raf = 0;
    const onScroll = () => {
      cancelAnimationFrame(raf);
      raf = requestAnimationFrame(() => {
        const rect = outer.getBoundingClientRect();
        const total = Math.max(1, outer.offsetHeight - window.innerHeight);
        const raw = -rect.top / total;
        setProg(Math.max(0, Math.min(1, raw)));
      });
    };

    window.addEventListener('scroll', onScroll, { passive: true });
    onScroll();
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener('scroll', onScroll);
    };
  }, []);

  const spread = Math.min(1, prog * 1.15);
  const activeStep = prog < 0.34 ? 0 : prog < 0.68 ? 1 : 2;
  const gapY = 66 + spread * 92;
  const tiltX = 42 - spread * 8;
  const rotZ = -22 + spread * 8;

  return (
    <section
      id="architecture"
      ref={outerRef}
      className="el-outer"
      aria-label="Three layers engineered to feel instant"
    >
      <div className="el-sticky">
        <div className="el-grid">
          <div className="el-copy">
            <h2>
              Three layers
              <br />
              engineered to
              <br />
              feel instant.
            </h2>
            <p className="el-lead">
              Scroll down to pull Touch Deck apart. Every packet, key lift, and pen frame rides one encrypted local connection on UDP port{' '}
              <code className="mm-mono">47830</code>.
            </p>

            <div className="el-steps">
              {LAYERS.map((layer, i) => (
                <button
                  key={layer.title}
                  type="button"
                  className={`el-step ${activeStep === i ? 'is-active' : ''}`}
                  onClick={() => {
                    const outer = outerRef.current;
                    if (!outer) return;
                    const total = Math.max(1, outer.offsetHeight - window.innerHeight);
                    window.scrollTo({
                      top: outer.offsetTop + ((i + 0.15) / 3) * total,
                      behavior: 'smooth',
                    });
                  }}
                >
                  <span className="el-metric mm-mono">{layer.metric}</span>
                  <div>
                    <strong>{layer.title}</strong>
                    <span>{layer.desc}</span>
                  </div>
                </button>
              ))}
            </div>
          </div>

          <div className="el-stage-v2">
            {/* Subtle vertical guide rail positioned cleanly outside the cards */}
            <div className="el-rail-v2" aria-hidden="true">
              {LAYERS.map((layer, i) => (
                <span
                  key={layer.index}
                  className={`el-rail-dot ${activeStep === i ? 'is-active' : ''}`}
                  style={{ '--dot-c': layer.accent } as React.CSSProperties}
                />
              ))}
            </div>

            <div className="el-deck-v2">
              {LAYERS.map((layer, i) => {
                const Icon = layer.icon;
                const yOffset = (i - 1) * gapY;
                const zIndex = 3 - i;
                const isFocus = activeStep === i;
                return (
                  <div
                    key={layer.index}
                    className={`el-card-v2 el-card-${i} ${isFocus ? 'is-focus' : ''}`}
                    style={{
                      transform: `translate3d(0, ${yOffset}px, 0) perspective(1100px) rotateX(${tiltX}deg) rotateZ(${rotZ}deg) scale(${isFocus ? 1.03 : 0.97})`,
                      zIndex,
                      '--lc': layer.accent,
                    } as React.CSSProperties}
                  >
                    <div className="el-card-v2-top">
                      <span className="el-card-v2-label mm-mono">
                        <Icon size={12} strokeWidth={2} />
                        LAYER {layer.index} · {layer.label}
                      </span>
                      <span className="el-card-v2-metric mm-mono">{layer.metric}</span>
                    </div>

                    <div className="el-card-v2-title">{layer.title}</div>

                    <div className="el-card-v2-chips">
                      {layer.chips.map((chip) => (
                        <span key={chip} className="mm-mono">
                          {chip}
                        </span>
                      ))}
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
        </div>

        <div className="el-progress" aria-hidden="true">
          <div style={{ transform: `scaleY(${Math.max(0.06, prog)})` }} />
        </div>
      </div>
    </section>
  );
}
