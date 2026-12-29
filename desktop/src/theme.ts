export type ThemePackId =
  | "field-studio"
  | "monolith"
  | "atelier-stone"
  | "amber-console"
  | "copper-workshop"
  | "ultraviolet-lab";

export type ThemeMode = "dark" | "light";

export interface ThemePackMeta {
  id: ThemePackId;
  name: string;
  shortName: string;
  signalName: string;
  swatchDark: string;
  swatchLight: string;
}

export const THEME_PACKS: ThemePackMeta[] = [
  {
    id: "field-studio",
    name: "Field Studio",
    shortName: "Field",
    signalName: "Cobalt",
    swatchDark: "#5b9dff",
    swatchLight: "#1455d1",
  },
  {
    id: "monolith",
    name: "Monolith",
    shortName: "Monolith",
    signalName: "Vermilion",
    swatchDark: "#f24e29",
    swatchLight: "#c22d0b",
  },
  {
    id: "atelier-stone",
    name: "Atelier Stone",
    shortName: "Atelier",
    signalName: "Jade",
    swatchDark: "#4fd198",
    swatchLight: "#106944",
  },
  {
    id: "amber-console",
    name: "Amber Console",
    shortName: "Amber",
    signalName: "Amber",
    swatchDark: "#f0a52e",
    swatchLight: "#945a00",
  },
  {
    id: "copper-workshop",
    name: "Copper Workshop",
    shortName: "Copper",
    signalName: "Copper",
    swatchDark: "#e38659",
    swatchLight: "#9e3f16",
  },
  {
    id: "ultraviolet-lab",
    name: "Ultraviolet Lab",
    shortName: "Iris",
    signalName: "Iris",
    swatchDark: "#a994ff",
    swatchLight: "#5538c2",
  },
];

const PACK_KEY = "td-theme-pack";
const MODE_KEY = "td-theme-mode";

export function loadSavedTheme(): { pack: ThemePackId; mode: ThemeMode } {
  try {
    const rawPack = localStorage.getItem(PACK_KEY);
    const rawMode = localStorage.getItem(MODE_KEY);
    const pack = THEME_PACKS.some((t) => t.id === rawPack)
      ? (rawPack as ThemePackId)
      : "field-studio";
    const mode: ThemeMode = rawMode === "light" ? "light" : "dark";
    return { pack, mode };
  } catch {
    return { pack: "field-studio", mode: "dark" };
  }
}

export function applyAndSaveTheme(pack: ThemePackId, mode: ThemeMode): void {
  document.documentElement.setAttribute("data-theme-pack", pack);
  document.documentElement.setAttribute("data-mode", mode);
  try {
    localStorage.setItem(PACK_KEY, pack);
    localStorage.setItem(MODE_KEY, mode);
  } catch {
    // ignore storage errors
  }
}
