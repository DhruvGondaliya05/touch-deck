export type ThemePresetId = 'midnight-cobalt' | 'minmin-dusk' | 'pure-void' | 'paper-day';

export interface ThemePreset {
  id: ThemePresetId;
  label: string;
  swatch: string;
  accent: string;
  isLight?: boolean;
}

export const THEME_PRESETS: ThemePreset[] = [
  { id: 'midnight-cobalt', label: 'Midnight Cobalt', swatch: '#06080D', accent: '#5B9DFF' },
  { id: 'minmin-dusk', label: 'Minmin Dusk', swatch: '#0E1529', accent: '#E8A273' },
  { id: 'pure-void', label: 'Pure Void', swatch: '#000000', accent: '#5B9DFF' },
  { id: 'paper-day', label: 'Paper Day', swatch: '#F5F7FC', accent: '#2563EB', isLight: true },
];

export const DISPLAY_FONTS = [
  { label: 'Bricolage Grotesque', value: "'Bricolage Grotesque', system-ui, sans-serif" },
  { label: 'Space Grotesk', value: "'Space Grotesk', system-ui, sans-serif" },
  { label: 'Inter Tight', value: "'Inter Tight', system-ui, sans-serif" },
  { label: 'Syne', value: "'Syne', system-ui, sans-serif" },
  { label: 'Unbounded', value: "'Unbounded', system-ui, sans-serif" },
  { label: 'Outfit', value: "'Outfit', system-ui, sans-serif" },
  { label: 'Sora', value: "'Sora', system-ui, sans-serif" },
  { label: 'Plus Jakarta Sans', value: "'Plus Jakarta Sans', system-ui, sans-serif" },
  { label: 'DM Sans', value: "'DM Sans', system-ui, sans-serif" },
  { label: 'Instrument Serif', value: "'Instrument Serif', Georgia, serif" },
  { label: 'Playfair Display', value: "'Playfair Display', Georgia, serif" },
  { label: 'Archivo Black', value: "'Archivo Black', Impact, sans-serif" },
  { label: 'Anton', value: "'Anton', Impact, sans-serif" },
  { label: 'JetBrains Mono', value: "'JetBrains Mono', ui-monospace, monospace" },
];

export const BODY_FONTS = [
  { label: 'Inter', value: "'Inter', system-ui, sans-serif" },
  { label: 'Plus Jakarta Sans', value: "'Plus Jakarta Sans', system-ui, sans-serif" },
  { label: 'DM Sans', value: "'DM Sans', system-ui, sans-serif" },
  { label: 'Instrument Sans', value: "'Instrument Sans', system-ui, sans-serif" },
  { label: 'IBM Plex Sans', value: "'IBM Plex Sans', system-ui, sans-serif" },
  { label: 'Space Grotesk', value: "'Space Grotesk', system-ui, sans-serif" },
  { label: 'Outfit', value: "'Outfit', system-ui, sans-serif" },
  { label: 'JetBrains Mono', value: "'JetBrains Mono', ui-monospace, monospace" },
];

export const MONO_FONTS = [
  { label: 'JetBrains Mono', value: "'JetBrains Mono', ui-monospace, monospace" },
  { label: 'IBM Plex Mono', value: "'IBM Plex Mono', ui-monospace, monospace" },
  { label: 'Space Mono', value: "'Space Mono', ui-monospace, monospace" },
  { label: 'Fira Code', value: "'Fira Code', ui-monospace, monospace" },
];

export interface TweakState {
  theme: ThemePresetId;
  displayFont: string;
  bodyFont: string;
  monoFont: string;
  radius: number;
  asciiDensity: number;
  asciiSpeed: number;
  gridOpacity: number;
}

export const DEFAULT_TWEAKS: TweakState = {
  theme: 'pure-void',
  displayFont: "'Syne', system-ui, sans-serif",
  bodyFont: "'Inter', system-ui, sans-serif",
  monoFont: "'JetBrains Mono', ui-monospace, monospace",
  radius: 24,
  asciiDensity: 1.15,
  asciiSpeed: 1,
  gridOpacity: 0.09,
};
