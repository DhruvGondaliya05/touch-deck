import type { ThemePackId } from "./theme";

export function BrandMark({ pack }: { pack: ThemePackId }) {
  if (pack === "monolith") {
    return (
      <svg width="20" height="20" viewBox="0 0 20 20" fill="none" aria-hidden="true">
        <rect x="2.5" y="2.5" width="15" height="15" rx="4" stroke="var(--td-text)" strokeWidth="1.6" />
        <circle cx="10" cy="10" r="3.1" fill="var(--td-signal)" />
      </svg>
    );
  }
  if (pack === "atelier-stone") {
    return (
      <svg width="20" height="20" viewBox="0 0 20 20" fill="none" aria-hidden="true">
        <circle cx="10" cy="10" r="7.2" stroke="var(--td-text)" strokeWidth="1.3" />
        <circle cx="10" cy="10" r="2.8" fill="var(--td-signal)" />
      </svg>
    );
  }
  if (pack === "amber-console") {
    return (
      <svg width="20" height="20" viewBox="0 0 20 20" fill="none" aria-hidden="true">
        <rect x="2.5" y="4.5" width="15" height="11" rx="2.5" stroke="var(--td-text)" strokeWidth="1.6" />
        <line x1="6.5" y1="10" x2="13.5" y2="10" stroke="var(--td-signal)" strokeWidth="2.2" strokeLinecap="round" />
      </svg>
    );
  }
  if (pack === "copper-workshop") {
    return (
      <svg width="20" height="20" viewBox="0 0 20 20" fill="none" aria-hidden="true">
        <polygon points="10,2 17,6 17,14 10,18 3,14 3,6" stroke="var(--td-text)" strokeWidth="1.5" fill="none" />
        <circle cx="10" cy="10" r="2.6" fill="var(--td-signal)" />
      </svg>
    );
  }
  if (pack === "ultraviolet-lab") {
    return (
      <svg width="20" height="20" viewBox="0 0 20 20" fill="none" aria-hidden="true">
        <circle cx="8.2" cy="10" r="5.2" stroke="var(--td-text)" strokeWidth="1.5" />
        <circle cx="12.6" cy="10" r="3.6" stroke="var(--td-signal)" strokeWidth="1.6" />
      </svg>
    );
  }
  return (
    <svg width="20" height="20" viewBox="0 0 20 20" fill="none" aria-hidden="true">
      <circle cx="10" cy="10" r="7.4" stroke="var(--td-text)" strokeWidth="1.6" />
      <circle cx="10" cy="10" r="2.8" fill="var(--td-signal)" />
    </svg>
  );
}
