import indexJson from "@community-decks/index.json";
import obsJson from "@community-decks/obs-studio.json";
import davinciJson from "@community-decks/davinci-resolve.json";
import premiereJson from "@community-decks/premiere-pro.json";
import vscodeJson from "@community-decks/vs-code.json";
import spotifyJson from "@community-decks/spotify-media.json";
import figmaJson from "@community-decks/figma.json";

export interface CommunityControl {
  id: string;
  label: string;
  kind: string;
  col?: number;
  row?: number;
  colSpan?: number;
  rowSpan?: number;
  action?: {
    type?: string;
    mods?: string[];
    key?: string;
    media?: string;
  };
  cwAction?: { type?: string; mods?: string[]; key?: string; media?: string };
  ccwAction?: { type?: string; mods?: string[]; key?: string; media?: string };
}

export interface RawDeckFile {
  id?: string;
  name?: string;
  cols?: number;
  rows?: number;
  appMatch?: string | string[];
  controls?: CommunityControl[];
  decks?: Array<{
    id?: string;
    name?: string;
    cols?: number;
    rows?: number;
    appMatch?: string | string[];
    controls?: CommunityControl[];
  }>;
}

export interface CommunityDeckEntry {
  id: string;
  name: string;
  file: string;
  author: string;
  category: string;
  appMatch: string;
  summary: string;
  tags: string[];
  cols: number;
  rows: number;
  controls: CommunityControl[];
}

const RAW_BY_ID: Record<string, RawDeckFile> = {
  "obs-studio": obsJson as RawDeckFile,
  "davinci-resolve": davinciJson as RawDeckFile,
  "premiere-pro": premiereJson as RawDeckFile,
  "vs-code": vscodeJson as RawDeckFile,
  "spotify-media": spotifyJson as RawDeckFile,
  figma: figmaJson as RawDeckFile,
};

function sanitizeDeckSummary(text: string): string {
  // Normalize any mojibake dash if present in source metadata.
  return text.replace(/â€“/g, "–").replace(/â†’/g, "→");
}

export const COMMUNITY_DECKS: CommunityDeckEntry[] = indexJson.decks.map((meta) => {
  const raw = RAW_BY_ID[meta.id] ?? {};
  const firstDeck = Array.isArray(raw.decks) && raw.decks.length > 0 ? raw.decks[0] : raw;
  return {
    id: meta.id,
    name: meta.name,
    file: meta.file,
    author: meta.author,
    category: meta.category,
    appMatch: meta.appMatch,
    summary: sanitizeDeckSummary(meta.summary),
    tags: meta.tags,
    cols: firstDeck.cols ?? 4,
    rows: firstDeck.rows ?? 3,
    controls: firstDeck.controls ?? [],
  };
});

export function formatActionHint(c: CommunityControl): string {
  const act = c.action ?? c.cwAction;
  if (!act) return c.kind;
  if (act.type === "media" && act.media) return act.media;
  if (act.type === "keyCombo") {
    const mods = (act.mods ?? []).join("+");
    return mods ? `${mods}+${act.key ?? ""}` : act.key ?? "";
  }
  return c.kind;
}
