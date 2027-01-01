/**
 * Sculpted curved SVG architectural dividers replacing flat straight lines
 * between contrast sections.
 */
export function SectionArc({
  from,
  to,
  variant = "arch",
}: {
  from: string;
  to: string;
  variant?: "arch" | "dip" | "wave" | "angle";
}) {
  let d = "M0,68 Q720,0 1440,68 L1440,90 L0,90 Z";
  if (variant === "dip") {
    d = "M0,12 Q720,86 1440,12 L1440,90 L0,90 Z";
  } else if (variant === "wave") {
    d = "M0,48 C360,92 1080,0 1440,48 L1440,90 L0,90 Z";
  } else if (variant === "angle") {
    d = "M0,74 L1440,12 L1440,90 L0,90 Z";
  }

  return (
    <div
      className="section-arc"
      style={{ background: from }}
      aria-hidden="true"
    >
      <svg viewBox="0 0 1440 88" preserveAspectRatio="none" focusable="false">
        <path d={d} fill={to} />
      </svg>
    </div>
  );
}
