import { useEffect, useRef } from 'react';
import type { ThemePresetId } from './tweaksConfig';

const WORD_STREAM =
  'trackpad · quic · mtls · udp47830 · pt_pen · blender · gamepad · vigem · obs · davinci · premiere · vscode · spotify · figma · sha256 · clipboard · hotkey · sendinput · ';

export function AsciiWordmark({
  theme,
  monoFont,
}: {
  theme: ThemePresetId;
  monoFont: string;
}) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const propsRef = useRef({ theme, monoFont });

  useEffect(() => {
    propsRef.current = { theme, monoFont };
  }, [theme, monoFont]);

  useEffect(() => {
    const cv = canvasRef.current;
    if (!cv) return;
    const ctx = cv.getContext('2d');
    if (!ctx) return;

    const pointer = { x: -1000, y: -1000, tx: -1000, ty: -1000 };
    const onMove = (e: PointerEvent) => {
      const r = cv.getBoundingClientRect();
      pointer.tx = e.clientX - r.left;
      pointer.ty = e.clientY - r.top;
    };
    const onLeave = () => {
      pointer.tx = -1000;
      pointer.ty = -1000;
    };
    cv.addEventListener('pointermove', onMove, { passive: true });
    cv.addEventListener('pointerleave', onLeave);

    let width = 0;
    let height = 0;
    let rowText = '';
    let rowRepeatW = 1;
    let fontSize = 11;
    let rowH = 13;
    let maskCanvas: HTMLCanvasElement | null = null;
    let workCanvas: HTMLCanvasElement | null = null;

    const setup = () => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      width = Math.max(1, Math.floor(cv.clientWidth || window.innerWidth));
      height = Math.max(1, Math.floor(cv.clientHeight || 260));
      cv.width = Math.floor(width * dpr);
      cv.height = Math.floor(height * dpr);
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

      const isMobile = width < 700;
      fontSize = isMobile ? 6.5 : 10.5;
      rowH = isMobile ? 7.2 : 12.5;

      workCanvas = document.createElement('canvas');
      workCanvas.width = width;
      workCanvas.height = height;

      maskCanvas = document.createElement('canvas');
      maskCanvas.width = width;
      maskCanvas.height = height;
      const mctx = maskCanvas.getContext('2d');
      if (!mctx) return;

      const textSize = Math.min(height * (isMobile ? 0.82 : 0.78), width * (isMobile ? 0.168 : 0.145));
      mctx.clearRect(0, 0, width, height);
      mctx.fillStyle = '#ffffff';
      mctx.textAlign = 'center';
      mctx.textBaseline = 'middle';
      mctx.font = `800 ${textSize}px "Inter Tight", "Inter", system-ui, sans-serif`;
      mctx.fillText('Touch Deck', width / 2, height / 2 + textSize * 0.03);

      ctx.font = `600 ${fontSize}px ${propsRef.current.monoFont}`;
      rowRepeatW = Math.max(1, ctx.measureText(WORD_STREAM).width);
      const reps = Math.ceil((width + rowRepeatW) / rowRepeatW) + 1;
      rowText = WORD_STREAM.repeat(reps);
    };

    setup();
    window.addEventListener('resize', setup);

    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    let raf = 0;
    const t0 = performance.now();

    const draw = (now: number) => {
      raf = requestAnimationFrame(draw);
      if (width < 700 || !maskCanvas || !workCanvas) return;
      const wctx = workCanvas.getContext('2d');
      if (!wctx) return;

      const { theme: th, monoFont: mf } = propsRef.current;
      const t = reduced ? 0 : (now - t0) * 0.001;

      pointer.x += (pointer.tx - pointer.x) * 0.16;
      pointer.y += (pointer.ty - pointer.y) * 0.16;

      wctx.globalCompositeOperation = 'source-over';
      wctx.clearRect(0, 0, width, height);
      wctx.font = `600 ${fontSize}px ${mf}`;
      wctx.textBaseline = 'middle';
      wctx.textAlign = 'left';

      const baseInk = th === 'paper-day' ? '#1e3a8a' : '#dce6f5';
      const accentInk = th === 'minmin-dusk' ? '#E8A273' : '#5B9DFF';

      const rows = Math.ceil(height / rowH);
      for (let r = 0; r < rows; r++) {
        const y = (r + 0.5) * rowH;
        const dir = r % 2 === 0 ? -1 : 1;
        const speed = 22 + (r % 3) * 9;
        const rawOffset = (t * speed * dir + r * 53) % rowRepeatW;
        const xStart = rawOffset > 0 ? rawOffset - rowRepeatW : rawOffset;

        // Smooth rolling wave brightness across the rows
        const pulse = 0.72 + Math.sin(r * 0.45 - t * 2.1) * 0.24;
        wctx.fillStyle = baseInk;
        wctx.globalAlpha = pulse;
        wctx.fillText(rowText, xStart, y);
      }

      // Sweeping autonomous cobalt light ribbon + interactive pointer glow
      wctx.globalCompositeOperation = 'source-atop';
      const sweepX = ((t * 0.18) % 1.4 - 0.2) * width;
      const sweepGrad = wctx.createLinearGradient(sweepX - 180, 0, sweepX + 180, 0);
      sweepGrad.addColorStop(0, 'transparent');
      sweepGrad.addColorStop(0.5, accentInk);
      sweepGrad.addColorStop(1, 'transparent');
      wctx.globalAlpha = 0.75;
      wctx.fillStyle = sweepGrad;
      wctx.fillRect(0, 0, width, height);

      if (pointer.x > -200) {
        const pGrad = wctx.createRadialGradient(pointer.x, pointer.y, 12, pointer.x, pointer.y, 185);
        pGrad.addColorStop(0, '#eef3fa');
        pGrad.addColorStop(0.45, accentInk);
        pGrad.addColorStop(1, 'transparent');
        wctx.globalAlpha = 0.95;
        wctx.fillStyle = pGrad;
        wctx.fillRect(0, 0, width, height);
      }

      // Clip cleanly to exact "Touch Deck" wordmark mask
      wctx.globalCompositeOperation = 'destination-in';
      wctx.globalAlpha = 1;
      wctx.drawImage(maskCanvas, 0, 0, width, height);

      ctx.clearRect(0, 0, width, height);
      ctx.drawImage(workCanvas, 0, 0, width, height);
    };

    raf = requestAnimationFrame(draw);

    return () => {
      cancelAnimationFrame(raf);
      cv.removeEventListener('pointermove', onMove);
      cv.removeEventListener('pointerleave', onLeave);
      window.removeEventListener('resize', setup);
    };
  }, []);

  return (
    <>
      <canvas
        ref={canvasRef}
        className="mm-ascii-wordmark"
        aria-label="Touch Deck animated ASCII command wordmark"
      />
      <div className="mm-wordmark-mobile" aria-hidden="true">
        Touch <span>Deck</span>
      </div>
    </>
  );
}
