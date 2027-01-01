import { useEffect, useRef } from 'react';
import type { ThemePresetId } from './tweaksConfig';

const GLYPHS = '·.:-=+*#%@';

interface AsciiTerrainCanvasProps {
  theme: ThemePresetId;
  density: number;
  speed: number;
  monoFont: string;
}

export function AsciiTerrainCanvas({
  theme,
  density,
  speed,
  monoFont,
}: AsciiTerrainCanvasProps) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const propsRef = useRef({ theme, density, speed, monoFont });

  useEffect(() => {
    propsRef.current = { theme, density, speed, monoFont };
  }, [theme, density, speed, monoFont]);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const pointer = { x: 0.5, y: 0.72, tx: 0.5, ty: 0.72, active: false };
    const onMove = (e: PointerEvent) => {
      const rect = canvas.getBoundingClientRect();
      pointer.tx = (e.clientX - rect.left) / Math.max(1, rect.width);
      pointer.ty = (e.clientY - rect.top) / Math.max(1, rect.height);
      pointer.active = true;
    };
    const onLeave = () => {
      pointer.active = false;
    };

    window.addEventListener('pointermove', onMove, { passive: true });
    canvas.addEventListener('pointerleave', onLeave);

    let width = 0;
    let height = 0;

    const resize = () => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      width = canvas.clientWidth || window.innerWidth;
      height = canvas.clientHeight || 460;
      canvas.width = Math.floor(width * dpr);
      canvas.height = Math.floor(height * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.textBaseline = 'middle';
      ctx.textAlign = 'center';
    };
    resize();
    window.addEventListener('resize', resize);

    const prefersReduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    let rafId = 0;
    const start = performance.now();

    const draw = (now: number) => {
      rafId = requestAnimationFrame(draw);
      const { theme: th, density: den, speed: spd, monoFont: mf } = propsRef.current;
      const t = prefersReduced ? 0 : (now - start) * 0.0011 * Math.max(0.1, spd);

      pointer.x += (pointer.tx - pointer.x) * 0.1;
      pointer.y += (pointer.ty - pointer.y) * 0.1;

      ctx.clearRect(0, 0, width, height);

      const cw = width < 700 ? 11 : 12.5;
      const ch = width < 700 ? 13 : 14.5;
      ctx.font = `600 ${width < 700 ? 10 : 11.5}px ${mf}`;

      const ox = width * 0.5;
      const oy = height * 0.92;
      const unit = Math.min(width * 0.42, height * 0.88);

      // Authentic Wi-Fi icon fan angle (±50° from straight up)
      const coneHalf = (52 * Math.PI) / 180;
      const barThickness = unit * 0.088;
      const bars = [
        { r: unit * 0.28, delay: 0.0 },
        { r: unit * 0.52, delay: 0.55 },
        { r: unit * 0.76, delay: 1.1 },
        { r: unit * 1.0, delay: 1.65 },
      ];
      const dotR = unit * 0.095;

      const palette =
        th === 'paper-day'
          ? { dim: '#93C5FD', mid: '#2563EB', bright: '#1E3A8A', hi: '#0D1B35' }
          : th === 'minmin-dusk'
            ? { dim: '#2B4275', mid: '#5B9DFF', bright: '#E8A273', hi: '#FFF4EA' }
            : { dim: '#1C3666', mid: '#2E6AD1', bright: '#5B9DFF', hi: '#EEF3FA' };

      const cols = Math.floor(width / cw);
      const rows = Math.floor(height / ch);

      for (let r = 0; r <= rows; r++) {
        const y = r * ch + ch * 0.5;
        for (let c = 0; c <= cols; c++) {
          const x = c * cw + cw * 0.5;
          const dx = x - ox;
          const dy = oy - y; // positive upward
          if (dy < -dotR) continue;

          const dist = Math.hypot(dx, dy);
          // Angle from straight up (0 = straight up, PI/2 = horizontal)
          const angle = Math.abs(Math.atan2(dx, Math.max(0.001, dy)));

          let energy = 0;
          let color = palette.mid;

          // 1. Center Wi-Fi anchor dot
          if (dist <= dotR) {
            const pulse = 0.85 + Math.sin(t * 2.8) * 0.15;
            energy = (1 - dist / dotR) * 0.55 + 0.65 * pulse;
            color = dist < dotR * 0.5 ? palette.hi : palette.bright;
          }

          // 2. Crisp authentic Wi-Fi signal arcs (±52° fan with sequential pulse wave)
          if (energy === 0 && angle <= coneHalf + 0.08) {
            // Smooth soft edge at the sides of the Wi-Fi cone
            const edgeFade =
              angle <= coneHalf ? 1 : Math.max(0, 1 - (angle - coneHalf) / 0.08);

            for (let b = 0; b < bars.length; b++) {
              const bar = bars[b];
              const dBar = Math.abs(dist - bar.r);
              if (dBar < barThickness * 0.52) {
                const profile = 1 - dBar / (barThickness * 0.52);
                const wave = Math.sin(t * 2.5 - b * 0.9) * 0.5 + 0.5;
                const val = profile * (0.48 + wave * 0.62) * edgeFade;
                if (val > energy) {
                  energy = val;
                  color =
                    wave > 0.72
                      ? palette.hi
                      : b < 2
                        ? palette.bright
                        : palette.mid;
                }
              }
            }
          }

          // 3. Subtle wide ambient radar ripples fading outward behind the Wi-Fi symbol
          if (energy < 0.18 && dist > dotR * 1.4 && dist < Math.max(width * 0.52, height * 1.15)) {
            const normD = dist / Math.max(width * 0.52, height * 1.15);
            const ringWave = Math.sin(dist * 0.048 - t * 2.4) * 0.5 + 0.5;
            const ambient = Math.pow(ringWave, 5) * (1 - normD) * 0.42 * den;
            if (ambient > 0.12 && ambient > energy) {
              energy = ambient;
              color = palette.dim;
            }
          }

          // Interactive cursor highlight / ripple
          if (pointer.active && energy > 0.06) {
            const pd = Math.hypot(x - pointer.x * width, y - pointer.y * height);
            if (pd < 130) {
              const near = 1 - pd / 130;
              energy = Math.min(1, energy + near * 0.48);
              if (near > 0.35) color = palette.hi;
            }
          }

          if (energy < 0.13) continue;

          const idx = Math.min(GLYPHS.length - 1, Math.floor(energy * GLYPHS.length));
          ctx.fillStyle = color;
          ctx.globalAlpha = Math.min(1, energy * (0.78 + den * 0.2));
          ctx.fillText(GLYPHS[idx], x, y);
        }
      }

      ctx.globalAlpha = 1;
    };

    rafId = requestAnimationFrame(draw);

    return () => {
      cancelAnimationFrame(rafId);
      window.removeEventListener('pointermove', onMove);
      canvas.removeEventListener('pointerleave', onLeave);
      window.removeEventListener('resize', resize);
    };
  }, []);

  return (
    <canvas
      ref={canvasRef}
      className="mm-terrain"
      aria-label="Animated ASCII Wi-Fi signal waves"
    />
  );
}
