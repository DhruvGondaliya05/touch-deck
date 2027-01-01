import { useEffect, useRef, useState, type ReactNode } from 'react';
import { motion } from 'motion/react';
import type { ThemePresetId } from './tweaksConfig';

const SCRAMBLE_POOL = '0147830mtlsquic#/+*=:';

export function DecryptedText({
  text,
  className = '',
}: {
  text: string;
  className?: string;
}) {
  const [display, setDisplay] = useState(text);
  const timerRef = useRef<number | null>(null);

  const run = () => {
    if (timerRef.current) window.clearInterval(timerRef.current);
    let step = 0;
    timerRef.current = window.setInterval(() => {
      step += 1;
      const next = text
        .split('')
        .map((ch, idx) => {
          if (ch === ' ' || ch === '.') return ch;
          if (idx < step - 1) return ch;
          return SCRAMBLE_POOL[(step * 5 + idx * 3) % SCRAMBLE_POOL.length];
        })
        .join('');
      setDisplay(next);
      if (step > text.length + 3) {
        setDisplay(text);
        if (timerRef.current) window.clearInterval(timerRef.current);
      }
    }, 30);
  };

  useEffect(() => {
    return () => {
      if (timerRef.current) window.clearInterval(timerRef.current);
    };
  }, []);

  return (
    <span className={className} onMouseEnter={run}>
      {display}
    </span>
  );
}

export function BlurReveal({
  children,
  delay = 0,
  className = '',
}: {
  children: ReactNode;
  delay?: number;
  className?: string;
}) {
  return (
    <motion.div
      className={className}
      initial={{ opacity: 0, y: 14, filter: 'blur(6px)' }}
      whileInView={{ opacity: 1, y: 0, filter: 'blur(0px)' }}
      viewport={{ once: true, amount: 0.12 }}
      transition={{ duration: 0.42, delay: delay * 0.5, ease: [0.23, 1, 0.32, 1] }}
    >
      {children}
    </motion.div>
  );
}

export function SpotlightCard({
  children,
  className = '',
}: {
  children: ReactNode;
  className?: string;
}) {
  const ref = useRef<HTMLDivElement>(null);

  const onMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const el = ref.current;
    if (!el) return;
    const r = el.getBoundingClientRect();
    el.style.setProperty('--mx', `${e.clientX - r.left}px`);
    el.style.setProperty('--my', `${e.clientY - r.top}px`);
  };

  return (
    <div ref={ref} className={`mm-spotlight ${className}`} onPointerMove={onMove}>
      {children}
    </div>
  );
}

export function Magnetic({
  children,
  strength = 0.22,
  className = '',
}: {
  children: ReactNode;
  strength?: number;
  className?: string;
}) {
  const [offset, setOffset] = useState({ x: 0, y: 0 });
  const ref = useRef<HTMLDivElement>(null);

  const onMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const el = ref.current;
    if (!el) return;
    const r = el.getBoundingClientRect();
    const dx = e.clientX - (r.left + r.width / 2);
    const dy = e.clientY - (r.top + r.height / 2);
    setOffset({ x: dx * strength, y: dy * strength });
  };

  return (
    <div
      ref={ref}
      className={className}
      style={{
        display: 'inline-block',
        transform: `translate3d(${offset.x}px, ${offset.y}px, 0)`,
        transition:
          offset.x === 0 && offset.y === 0
            ? 'transform 420ms cubic-bezier(0.23, 1, 0.32, 1)'
            : 'transform 80ms linear',
      }}
      onPointerMove={onMove}
      onPointerLeave={() => setOffset({ x: 0, y: 0 })}
    >
      {children}
    </div>
  );
}

const RIBBON_GLYPHS = '·.:-=+*#%@';

export function AsciiRibbon({
  theme,
  speed = 1,
  monoFont,
  label,
}: {
  theme: ThemePresetId;
  speed?: number;
  monoFont: string;
  label?: string;
}) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const propsRef = useRef({ theme, speed, monoFont });

  useEffect(() => {
    propsRef.current = { theme, speed, monoFont };
  }, [theme, speed, monoFont]);

  useEffect(() => {
    const cv = canvasRef.current;
    if (!cv) return;
    const ctx = cv.getContext('2d');
    if (!ctx) return;

    const cellW = 12;
    const cellH = 14;
    let w = 0;
    let h = 0;

    const resize = () => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      w = cv.clientWidth || window.innerWidth;
      h = cv.clientHeight || 56;
      cv.width = Math.floor(w * dpr);
      cv.height = Math.floor(h * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.textBaseline = 'middle';
    };
    resize();
    window.addEventListener('resize', resize);

    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    let raf = 0;
    const t0 = performance.now();

    const loop = (now: number) => {
      raf = requestAnimationFrame(loop);
      const { theme: th, speed: spd, monoFont: mf } = propsRef.current;
      const t = reduced ? 0 : (now - t0) * 0.0011 * spd;

      ctx.clearRect(0, 0, w, h);
      ctx.font = `500 11px ${mf}`;

      const cols = Math.ceil(w / cellW);
      const rows = Math.max(4, Math.floor(h / cellH));

      const baseColor =
        th === 'paper-day'
          ? '#2563EB'
          : th === 'minmin-dusk'
            ? '#E8A273'
            : '#5B9DFF';

      for (let c = 0; c < cols; c++) {
        const nx = c / Math.max(1, cols - 1);
        // Sculptural smooth curved arc peaking in the center
        const arc = Math.sin(nx * Math.PI);
        const arcY = h * 0.78 - arc * (h * 0.52);

        for (let r = 0; r < rows; r++) {
          const y = (r + 0.5) * (h / rows);
          const distFromArc = Math.abs(y - arcY);
          if (distFromArc > h * 0.34) continue;

          const band = 1 - distFromArc / (h * 0.34);
          const wave = Math.sin(nx * 14 - t * 2.1 + r * 0.8) * 0.5 + 0.5;
          const energy = band * 0.72 + wave * 0.28;
          if (energy < 0.28) continue;

          const idx = Math.min(
            RIBBON_GLYPHS.length - 1,
            Math.floor(energy * RIBBON_GLYPHS.length)
          );
          ctx.fillStyle = baseColor;
          ctx.globalAlpha = 0.08 + energy * 0.52;
          ctx.fillText(RIBBON_GLYPHS[idx], c * cellW, y);
        }
      }
      ctx.globalAlpha = 1;
    };

    raf = requestAnimationFrame(loop);
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener('resize', resize);
    };
  }, []);

  return (
    <div className="mm-ascii-ribbon" aria-hidden="true">
      <svg
        className="mm-ribbon-arc"
        viewBox="0 0 1440 84"
        preserveAspectRatio="none"
      >
        <path
          d="M 0 68 Q 720 4 1440 68"
          fill="none"
          stroke="var(--accent)"
          strokeOpacity="0.28"
          strokeWidth="1.2"
        />
      </svg>
      <canvas ref={canvasRef} />
      {label && <span className="mm-ribbon-label">{label}</span>}
    </div>
  );
}
