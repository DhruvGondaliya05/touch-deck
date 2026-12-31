export type ThemePackId =
  | "field-studio"
  | "monolith"
  | "atelier-stone"
  | "amber-console"
  | "copper-workshop"
  | "ultraviolet-lab";

export type ThemeMode = "dark" | "light";

export interface ThemeMeta {
  id: ThemePackId;
  name: string;
  signalName: string;
  darkSwatch: string;
  lightSwatch: string;
  padMotifLabel: string;
  dialLabel: string;
  fontsLabel: string;
  description: string;
}

export const THEME_LIST: ThemeMeta[] = [
  {
    id: "field-studio",
    name: "Field Studio",
    signalName: "Cobalt",
    darkSwatch: "#5b9dff",
    lightSwatch: "#1455d1",
    padMotifLabel: "Dot-matrix pad",
    dialLabel: "Encoder ring",
    fontsLabel: "Albert Sans + IBM Plex Mono",
    description: "Titanium and brushed silver-chalk with stadium pills and the live link rail.",
  },
  {
    id: "monolith",
    name: "Monolith",
    signalName: "Vermilion",
    darkSwatch: "#f24e29",
    lightSwatch: "#c22d0b",
    padMotifLabel: "Corner brackets",
    dialLabel: "Aperture ticks",
    fontsLabel: "Hanken Grotesk + JetBrains Mono",
    description: "Milled obsidian and warm alabaster with crisp squircles and a 36-tick dial.",
  },
  {
    id: "atelier-stone",
    name: "Atelier Stone",
    signalName: "Jade",
    darkSwatch: "#4fd198",
    lightSwatch: "#106944",
    padMotifLabel: "Concentric ripple",
    dialLabel: "Detent bead",
    fontsLabel: "Newsreader + Onest",
    description: "Mineral charcoal and porcelain with editorial serif headings and pillowed tiles.",
  },
  {
    id: "amber-console",
    name: "Amber Console",
    signalName: "Amber",
    darkSwatch: "#f0a52e",
    lightSwatch: "#945a00",
    padMotifLabel: "Ruled console",
    dialLabel: "Lit VU arc",
    fontsLabel: "Bricolage Grotesque + IBM Plex Mono",
    description: "Warm graphite and studio cream with 2 px stepped synth keycaps.",
  },
  {
    id: "copper-workshop",
    name: "Copper Workshop",
    signalName: "Copper",
    darkSwatch: "#e38659",
    lightSwatch: "#9e3f16",
    padMotifLabel: "Drafting reticle",
    dialLabel: "Knurled caliper",
    fontsLabel: "Archivo + JetBrains Mono",
    description: "Bronze-espresso and sandstone built for workshops and maker desks.",
  },
  {
    id: "ultraviolet-lab",
    name: "Ultraviolet Lab",
    signalName: "Iris",
    darkSwatch: "#a994ff",
    lightSwatch: "#5538c2",
    padMotifLabel: "Chamfered corners",
    dialLabel: "Dual-orbit phase",
    fontsLabel: "Sora + JetBrains Mono",
    description: "Slate-plum and cool pearl with crisp geometric plates and dual-orbit dial.",
  },
];

const PACK_KEY = "td_web_theme";
const MODE_KEY = "td_web_mode";

export function readInitialTheme(): { pack: ThemePackId; mode: ThemeMode } {
  const fallback: { pack: ThemePackId; mode: ThemeMode } = {
    pack: "field-studio",
    mode: "dark",
  };
  try {
    const rawPack = localStorage.getItem(PACK_KEY) as ThemePackId | null;
    const rawMode = localStorage.getItem(MODE_KEY);
    const pack = THEME_LIST.some((t) => t.id === rawPack) && rawPack ? rawPack : fallback.pack;
    const mode: ThemeMode = rawMode === "light" ? "light" : "dark";
    return { pack, mode };
  } catch {
    return fallback;
  }
}

export function applyTheme(pack: ThemePackId, mode: ThemeMode): void {
  const el = document.documentElement;
  el.setAttribute("data-theme-pack", pack);
  el.setAttribute("data-mode", mode);
  try {
    localStorage.setItem(PACK_KEY, pack);
    localStorage.setItem(MODE_KEY, mode);
  } catch {
    // Private browsing or blocked storage — keep in-memory state only.
  }
  const metaTheme = document.querySelector('meta[name="theme-color"]');
  if (metaTheme) {
    const bg = getComputedStyle(el).getPropertyValue("--td-bg").trim();
    if (bg) metaTheme.setAttribute("content", bg);
  }
}

export function assetUrl(path: string): string {
  return `${import.meta.env.BASE_URL}${path.replace(/^\/+/, "")}`;
}
