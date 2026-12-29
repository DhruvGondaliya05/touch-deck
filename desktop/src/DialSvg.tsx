import type { ThemePackId } from "./theme";

/** Theme-specific rotary dial preview matching `design/mockups/shared/mockups.js`. */
export function DialSvg({
  pack,
  pct = 0.62,
  size = 76,
}: {
  pack: ThemePackId;
  pct?: number;
  size?: number;
}) {
  const cx = 40;
  const cy = 40;
  const clamped = Math.max(0, Math.min(1, pct));
  const angleDeg = -135 + clamped * 270;
  const rad = ((angleDeg - 90) * Math.PI) / 180;

  if (pack === "monolith") {
    return (
      <svg width={size} height={size} viewBox="0 0 80 80" aria-hidden="true">
        {Array.from({ length: 36 }, (_, i) => {
          const a = ((i * 10 - 90) * Math.PI) / 180;
          const major = i % 9 === 0;
          const r1 = major ? 29 : 32;
          return (
            <line
              key={i}
              x1={(cx + r1 * Math.cos(a)).toFixed(2)}
              y1={(cy + r1 * Math.sin(a)).toFixed(2)}
              x2={(cx + 36 * Math.cos(a)).toFixed(2)}
              y2={(cy + 36 * Math.sin(a)).toFixed(2)}
              stroke={major ? "var(--td-text)" : "var(--td-muted)"}
              strokeOpacity={major ? 0.8 : 0.45}
              strokeWidth={major ? 1.5 : 1}
            />
          );
        })}
        <circle cx={cx} cy={cy} r={24} fill="var(--td-key)" stroke="var(--td-hairline)" strokeWidth={1.2} />
        <line
          x1={cx}
          y1={cy}
          x2={(cx + 18 * Math.cos(rad)).toFixed(2)}
          y2={(cy + 18 * Math.sin(rad)).toFixed(2)}
          stroke="var(--td-signal)"
          strokeWidth={2.8}
          strokeLinecap="round"
        />
        <circle cx={cx} cy={cy} r={3.4} fill="var(--td-text)" />
      </svg>
    );
  }

  if (pack === "atelier-stone") {
    return (
      <svg width={size} height={size} viewBox="0 0 80 80" aria-hidden="true">
        <circle cx={cx} cy={cy} r={32} fill="none" stroke="var(--td-hairline)" strokeWidth={1.2} />
        <circle cx={cx} cy={cy} r={24} fill="var(--td-key)" stroke="var(--td-hairline)" strokeWidth={1.2} />
        <circle
          cx={(cx + 17 * Math.cos(rad)).toFixed(2)}
          cy={(cy + 17 * Math.sin(rad)).toFixed(2)}
          r={4.5}
          fill="var(--td-signal)"
        />
        <circle cx={cx} cy={cy} r={4.5} fill="var(--td-well)" />
      </svg>
    );
  }

  if (pack === "amber-console") {
    const count = 15;
    return (
      <svg width={size} height={size} viewBox="0 0 80 80" aria-hidden="true">
        {Array.from({ length: count }, (_, i) => {
          const a = ((-225 + (i / (count - 1)) * 270) * Math.PI) / 180;
          const lit = i / (count - 1) <= clamped;
          return (
            <line
              key={i}
              x1={(cx + 28 * Math.cos(a)).toFixed(2)}
              y1={(cy + 28 * Math.sin(a)).toFixed(2)}
              x2={(cx + 35 * Math.cos(a)).toFixed(2)}
              y2={(cy + 35 * Math.sin(a)).toFixed(2)}
              stroke={lit ? "var(--td-signal)" : "var(--td-border-control)"}
              strokeOpacity={lit ? 1 : 0.45}
              strokeWidth={lit ? 2.4 : 1.7}
              strokeLinecap="round"
            />
          );
        })}
        <circle cx={cx} cy={cy} r={22} fill="var(--td-key)" stroke="var(--td-hairline)" strokeWidth={1.2} />
        <line
          x1={cx}
          y1={cy}
          x2={(cx + 16 * Math.cos(rad)).toFixed(2)}
          y2={(cy + 16 * Math.sin(rad)).toFixed(2)}
          stroke="var(--td-signal)"
          strokeWidth={2.8}
          strokeLinecap="round"
        />
        <circle cx={cx} cy={cy} r={3.2} fill="var(--td-text)" />
      </svg>
    );
  }

  if (pack === "copper-workshop") {
    return (
      <svg width={size} height={size} viewBox="0 0 80 80" aria-hidden="true">
        <circle
          cx={cx}
          cy={cy}
          r={32}
          fill="none"
          stroke="var(--td-border-control)"
          strokeWidth={2.4}
          strokeDasharray="2.6 2.8"
        />
        <circle cx={cx} cy={cy} r={24} fill="var(--td-key)" stroke="var(--td-hairline)" strokeWidth={1.2} />
        <line
          x1={(cx + 10 * Math.cos(rad)).toFixed(2)}
          y1={(cy + 10 * Math.sin(rad)).toFixed(2)}
          x2={(cx + 21 * Math.cos(rad)).toFixed(2)}
          y2={(cy + 21 * Math.sin(rad)).toFixed(2)}
          stroke="var(--td-signal)"
          strokeWidth={3.4}
          strokeLinecap="round"
        />
        <circle cx={cx} cy={cy} r={6} fill="var(--td-well)" stroke="var(--td-hairline)" strokeWidth={1.2} />
      </svg>
    );
  }

  if (pack === "ultraviolet-lab") {
    return (
      <svg width={size} height={size} viewBox="0 0 80 80" aria-hidden="true">
        <circle cx={cx} cy={cy} r={32} fill="none" stroke="var(--td-hairline)" strokeWidth={1.4} />
        <circle
          cx={cx}
          cy={cy}
          r={22}
          fill="none"
          stroke="var(--td-signal)"
          strokeOpacity={0.45}
          strokeWidth={1.6}
          strokeDasharray="20 7"
        />
        <circle cx={cx} cy={cy} r={12} fill="var(--td-key)" stroke="var(--td-hairline)" strokeWidth={1.2} />
        <circle
          cx={(cx + 32 * Math.cos(rad)).toFixed(2)}
          cy={(cy + 32 * Math.sin(rad)).toFixed(2)}
          r={4.4}
          fill="var(--td-signal)"
        />
      </svg>
    );
  }

  // Field Studio default encoder ring
  const r = 30;
  const startRad = (-225 * Math.PI) / 180;
  const endRad = startRad + clamped * ((270 * Math.PI) / 180);
  const x1 = cx + r * Math.cos(startRad);
  const y1 = cy + r * Math.sin(startRad);
  const x2 = cx + r * Math.cos(endRad);
  const y2 = cy + r * Math.sin(endRad);
  const largeArc = clamped * 270 > 180 ? 1 : 0;

  return (
    <svg width={size} height={size} viewBox="0 0 80 80" aria-hidden="true">
      <circle cx={cx} cy={cy} r={r} fill="none" stroke="var(--td-hairline)" strokeWidth={4.8} />
      <path
        d={`M ${x1.toFixed(2)} ${y1.toFixed(2)} A ${r} ${r} 0 ${largeArc} 1 ${x2.toFixed(2)} ${y2.toFixed(2)}`}
        fill="none"
        stroke="var(--td-signal)"
        strokeWidth={4.8}
        strokeLinecap="round"
      />
      <circle cx={cx} cy={cy} r={18} fill="var(--td-key)" stroke="var(--td-hairline)" strokeWidth={1.2} />
      <circle
        cx={(cx + 11 * Math.cos(rad)).toFixed(2)}
        cy={(cy + 11 * Math.sin(rad)).toFixed(2)}
        r={2.8}
        fill="var(--td-signal)"
      />
    </svg>
  );
}
