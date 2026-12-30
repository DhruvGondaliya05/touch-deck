import type { ThemePackId } from "./theme";

/**
 * Approved Touch Deck "Phone & PC" brand emblem (`design/logo/symbol-dark.svg`).
 * Automatically inherits each theme's text and signal colors.
 */
export function BrandMark({ pack: _pack }: { pack: ThemePackId }) {
  return (
    <svg width="24" height="24" viewBox="0 0 256 256" fill="none" aria-hidden="true">
      <path
        fill="var(--td-text)"
        d="M 44 40 H 196 A 24 24 0 0 1 220 64 V 66 A 12 12 0 0 1 196 66 V 65 A 3 3 0 0 0 193 62 H 47 A 3 3 0 0 0 44 65 V 149 A 3 3 0 0 0 47 152 H 132 A 12 12 0 0 1 132 176 H 44 A 24 24 0 0 1 20 152 V 64 A 24 24 0 0 1 44 40 Z"
      />
      <rect x="64" y="192" width="72" height="24" rx="12" fill="var(--td-text)" />
      <path
        fill="var(--td-signal)"
        fillRule="evenodd"
        d="M 180 94 H 218 A 18 18 0 0 1 236 112 V 198 A 18 18 0 0 1 218 216 H 180 A 18 18 0 0 1 162 198 V 112 A 18 18 0 0 1 180 94 Z M 184 114 H 214 A 6 6 0 0 1 220 120 V 176 A 6 6 0 0 1 214 182 H 184 A 6 6 0 0 1 178 176 V 120 A 6 6 0 0 1 184 114 Z"
      />
      <circle cx="199" cy="148" r="10.5" fill="var(--td-signal)" />
    </svg>
  );
}
