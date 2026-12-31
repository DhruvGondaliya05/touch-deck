import type { ThemePackId } from "../theme";

export type PadMotifKind =
  | "dot-matrix"
  | "corner-brackets"
  | "concentric-ripple"
  | "ruled-lines"
  | "drafting-reticle"
  | "chamfer-corners";

export type DialKind =
  | "encoder-ring"
  | "aperture-ticks"
  | "detent-bead"
  | "vu-arc"
  | "knurled-caliper"
  | "dual-orbit";

export function motifForTheme(pack: ThemePackId): PadMotifKind {
  switch (pack) {
    case "monolith":
      return "corner-brackets";
    case "atelier-stone":
      return "concentric-ripple";
    case "amber-console":
      return "ruled-lines";
    case "copper-workshop":
      return "drafting-reticle";
    case "ultraviolet-lab":
      return "chamfer-corners";
    default:
      return "dot-matrix";
  }
}

export function dialForTheme(pack: ThemePackId): DialKind {
  switch (pack) {
    case "monolith":
      return "aperture-ticks";
    case "atelier-stone":
      return "detent-bead";
    case "amber-console":
      return "vu-arc";
    case "copper-workshop":
      return "knurled-caliper";
    case "ultraviolet-lab":
      return "dual-orbit";
    default:
      return "encoder-ring";
  }
}

export function PadMotifOverlay({ motif }: { motif: PadMotifKind }) {
  if (motif === "corner-brackets") {
    return (
      <svg className="pad-motif-svg" viewBox="0 0 200 120" preserveAspectRatio="none" aria-hidden="true">
        <path d="M12 28V12h16M188 28V12h-16M12 92v16h16M188 92v16h-16" fill="none" stroke="var(--td-pattern-dot)" strokeWidth="1.6" />
        <path d="M96 60h8M100 56v8" stroke="var(--td-pattern-dot)" strokeWidth="1.2" opacity="0.7" />
      </svg>
    );
  }
  if (motif === "concentric-ripple") {
    return (
      <svg className="pad-motif-svg" viewBox="0 0 200 120" aria-hidden="true">
        <circle cx="100" cy="60" r="18" fill="none" stroke="var(--td-pattern-dot)" strokeWidth="1.4" opacity="0.95" />
        <circle cx="100" cy="60" r="34" fill="none" stroke="var(--td-pattern-dot)" strokeWidth="1.3" opacity="0.8" />
        <circle cx="100" cy="60" r="50" fill="none" stroke="var(--td-pattern-dot)" strokeWidth="1.2" opacity="0.6" />
      </svg>
    );
  }
  if (motif === "drafting-reticle") {
    return (
      <svg className="pad-motif-svg" viewBox="0 0 200 120" aria-hidden="true">
        <line x1="16" y1="60" x2="184" y2="60" stroke="var(--td-pattern-dot)" strokeWidth="0.9" strokeDasharray="3 4" />
        <line x1="100" y1="12" x2="100" y2="108" stroke="var(--td-pattern-dot)" strokeWidth="0.9" strokeDasharray="3 4" />
        <circle cx="100" cy="60" r="16" fill="none" stroke="var(--td-pattern-dot)" strokeWidth="1.1" />
      </svg>
    );
  }
  if (motif === "chamfer-corners") {
    return (
      <svg className="pad-motif-svg" viewBox="0 0 200 120" preserveAspectRatio="none" aria-hidden="true">
        <polygon points="16,8 184,8 192,16 192,104 184,112 16,112 8,104 8,16" fill="none" stroke="var(--td-pattern-dot)" strokeWidth="1.2" opacity="0.8" />
      </svg>
    );
  }
  return null;
}

export function DialGlyph({
  kind,
  value = 62,
  size = 64,
}: {
  kind: DialKind;
  value?: number;
  size?: number;
}) {
  const frac = Math.max(0, Math.min(1, value / 100));
  const angle = -135 + frac * 270;
  const rad = (angle - 90) * (Math.PI / 180);
  const dotX = 40 + Math.cos(rad) * 24;
  const dotY = 40 + Math.sin(rad) * 24;
  const circumference = 2 * Math.PI * 30;
  const arcLen = circumference * 0.75 * frac;

  return (
    <svg width={size} height={size} viewBox="0 0 80 80" aria-hidden="true">
      <circle cx="40" cy="40" r="30" fill="var(--td-surface)" stroke="var(--td-hairline)" strokeWidth="1.5" />
      {kind === "encoder-ring" && (
        <>
          <circle
            cx="40"
            cy="40"
            r="30"
            fill="none"
            stroke="var(--td-signal)"
            strokeWidth="3"
            strokeDasharray={`${arcLen} ${circumference}`}
            strokeLinecap="round"
            transform="rotate(135 40 40)"
          />
          <circle cx="40" cy="40" r="19" fill="var(--td-key)" stroke="var(--td-border-control)" strokeWidth="1" />
          <circle cx={40 + Math.cos(rad) * 13} cy={40 + Math.sin(rad) * 13} r="2.8" fill="var(--td-signal)" />
        </>
      )}
      {kind === "aperture-ticks" && (
        <>
          {Array.from({ length: 18 }).map((_, i) => {
            const a = ((i / 17) * 270 - 225) * (Math.PI / 180);
            const lit = i / 17 <= frac;
            return (
              <line
                key={i}
                x1={40 + Math.cos(a) * 24}
                y1={40 + Math.sin(a) * 24}
                x2={40 + Math.cos(a) * 29}
                y2={40 + Math.sin(a) * 29}
                stroke={lit ? "var(--td-signal)" : "var(--td-hairline)"}
                strokeWidth="1.8"
                strokeLinecap="round"
              />
            );
          })}
          <circle cx="40" cy="40" r="17" fill="var(--td-key)" />
          <line x1="40" y1="40" x2={40 + Math.cos(rad) * 14} y2={40 + Math.sin(rad) * 14} stroke="var(--td-signal)" strokeWidth="2.2" strokeLinecap="round" />
        </>
      )}
      {kind === "detent-bead" && (
        <>
          <circle cx="40" cy="40" r="24" fill="none" stroke="var(--td-hairline)" strokeWidth="1.5" />
          <circle cx="40" cy="40" r="16" fill="var(--td-key)" />
          <circle cx={dotX} cy={dotY} r="4.5" fill="var(--td-signal)" />
        </>
      )}
      {kind === "vu-arc" && (
        <>
          {Array.from({ length: 13 }).map((_, i) => {
            const a = ((i / 12) * 240 - 210) * (Math.PI / 180);
            const lit = i / 12 <= frac;
            return (
              <circle
                key={i}
                cx={40 + Math.cos(a) * 27}
                cy={40 + Math.sin(a) * 27}
                r={lit ? "2.6" : "1.8"}
                fill={lit ? "var(--td-signal)" : "var(--td-hairline)"}
              />
            );
          })}
          <circle cx="40" cy="40" r="17" fill="var(--td-key)" stroke="var(--td-border-control)" strokeWidth="1" />
          <line x1="40" y1="40" x2={40 + Math.cos(rad) * 12} y2={40 + Math.sin(rad) * 12} stroke="var(--td-text)" strokeWidth="2" strokeLinecap="round" />
        </>
      )}
      {kind === "knurled-caliper" && (
        <>
          <circle cx="40" cy="40" r="27" fill="none" stroke="var(--td-border-control)" strokeWidth="3.5" strokeDasharray="2 3.2" />
          <circle cx="40" cy="40" r="18" fill="var(--td-key)" />
          <line x1="40" y1="40" x2={40 + Math.cos(rad) * 15} y2={40 + Math.sin(rad) * 15} stroke="var(--td-signal)" strokeWidth="2.4" strokeLinecap="round" />
        </>
      )}
      {kind === "dual-orbit" && (
        <>
          <circle cx="40" cy="40" r="28" fill="none" stroke="var(--td-hairline)" strokeWidth="1.2" strokeDasharray="8 6" />
          <circle cx="40" cy="40" r="21" fill="none" stroke="var(--td-signal)" strokeWidth="2" strokeDasharray={`${arcLen * 0.72} ${circumference}`} transform="rotate(135 40 40)" />
          <circle cx={40 + Math.cos(rad) * 21} cy={40 + Math.sin(rad) * 21} r="3.2" fill="var(--td-signal)" />
          <circle cx="40" cy="40" r="9" fill="var(--td-key)" />
        </>
      )}
    </svg>
  );
}
