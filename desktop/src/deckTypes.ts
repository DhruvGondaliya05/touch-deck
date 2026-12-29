export type ControlKind = "button" | "toggle" | "dial" | "slider";

export type MediaAction =
  | "play_pause"
  | "next"
  | "previous"
  | "volume_down"
  | "volume_up"
  | "mute";

export interface SequenceStep {
  mods: string[];
  key: string;
  delayMs: number;
}

export type DialStepMode =
  | { mode: "scroll_vertical" }
  | { mode: "zoom" }
  | { mode: "volume" }
  | {
      mode: "key_pair";
      dec_mods: string[];
      dec_key: string;
      inc_mods: string[];
      inc_key: string;
    };

export type DeckAction =
  | { type: "key_combo"; mods: string[]; key: string }
  | { type: "key_sequence"; steps: SequenceStep[] }
  | { type: "media"; action: MediaAction }
  | { type: "dial_step"; step: DialStepMode; unit: string }
  | { type: "open_app"; exe_path: string; display_name: string }
  | { type: "open_url"; url: string; display_name: string };

export interface DeckControl {
  id: string;
  label: string;
  description: string;
  kind: ControlKind;
  col: number;
  row: number;
  colSpan: number;
  rowSpan: number;
  action: DeckAction;
}

export interface DeckDefinition {
  id: string;
  name: string;
  appMatch: string | null;
  autoSwitch: boolean;
  approved: boolean;
  controls: DeckControl[];
}

export interface DeckBundle {
  schemaVersion: number;
  defaultDeckId: string;
  decks: DeckDefinition[];
}

export interface DeckApprovalSummary {
  deckId: string;
  deckName: string;
  items: string[];
}

export interface ImportDecksResult {
  importedIds: string[];
  needsApproval: DeckApprovalSummary[];
  bundle: DeckBundle;
}

export const MODIFIER_KEYS = [
  { id: "ctrl", label: "Ctrl" },
  { id: "shift", label: "Shift" },
  { id: "alt", label: "Alt" },
  { id: "win", label: "Win" },
];

export const ALL_KEYS: { id: string; label: string }[] = [
  ..."ABCDEFGHIJKLMNOPQRSTUVWXYZ".split("").map((ch) => ({
    id: `key${ch}`,
    label: ch,
  })),
  ..."0123456789".split("").map((d) => ({
    id: `digit${d}`,
    label: d,
  })),
  ...Array.from({ length: 12 }, (_, i) => ({
    id: `f${i + 1}`,
    label: `F${i + 1}`,
  })),
  { id: "enter", label: "Enter" },
  { id: "space", label: "Space" },
  { id: "escape", label: "Esc" },
  { id: "tab", label: "Tab" },
  { id: "backspace", label: "Bksp" },
  { id: "delete", label: "Del" },
  { id: "home", label: "Home" },
  { id: "end", label: "End" },
  { id: "pageUp", label: "PgUp" },
  { id: "pageDown", label: "PgDn" },
  { id: "arrowLeft", label: "←" },
  { id: "arrowRight", label: "→" },
  { id: "arrowUp", label: "↑" },
  { id: "arrowDown", label: "↓" },
  { id: "minus", label: "-" },
  { id: "equal", label: "=" },
  { id: "bracketLeft", label: "[" },
  { id: "bracketRight", label: "]" },
  { id: "backslash", label: "\\" },
  { id: "semicolon", label: ";" },
  { id: "quote", label: "'" },
  { id: "comma", label: "," },
  { id: "period", label: "." },
  { id: "slash", label: "/" },
  { id: "backquote", label: "`" },
];

const KEY_LABELS = new Map<string, string>([
  ...MODIFIER_KEYS.map((m) => [m.id, m.label] as [string, string]),
  ...ALL_KEYS.map((k) => [k.id, k.label] as [string, string]),
]);

export function keyLabel(id: string): string {
  return KEY_LABELS.get(id) ?? id;
}

export function formatActionLabel(action: DeckAction): string {
  switch (action.type) {
    case "key_combo":
      return [...action.mods.map(keyLabel), keyLabel(action.key)].join("+");
    case "key_sequence":
      if (action.steps.length <= 3) {
        return action.steps
          .map((s) => [...s.mods.map(keyLabel), keyLabel(s.key)].join("+"))
          .join(" → ");
      }
      return `${action.steps.length} steps`;
    case "media":
      return {
        play_pause: "Play / Pause",
        next: "Next",
        previous: "Prev",
        volume_down: "Vol −",
        volume_up: "Vol +",
        mute: "Mute",
      }[action.action];
    case "dial_step":
      if (action.step.mode === "scroll_vertical") return "Scroll";
      if (action.step.mode === "zoom") return "Ctrl+Wheel";
      if (action.step.mode === "volume") return "Volume";
      return `${[...action.step.dec_mods.map(keyLabel), keyLabel(action.step.dec_key)].join("+")} / ${[...action.step.inc_mods.map(keyLabel), keyLabel(action.step.inc_key)].join("+")}`;
    case "open_app":
      return action.display_name ? `App: ${action.display_name}` : "Open app";
    case "open_url":
      return action.display_name ? `URL: ${action.display_name}` : "Open URL";
  }
}

export function deckNeedsApproval(deck: DeckDefinition): boolean {
  return deck.controls.some(
    (c) =>
      c.action.type === "open_app" ||
      c.action.type === "open_url" ||
      c.action.type === "key_sequence",
  );
}

/** Map a DOM KeyboardEvent.code inside the safe "Record a button" box to a VirtualKey ID. */
export function mapBrowserKeyCode(code: string): string | null {
  if (/^Key[A-Z]$/.test(code)) return `key${code.slice(3)}`;
  if (/^Digit[0-9]$/.test(code)) return `digit${code.slice(5)}`;
  if (/^F([1-9]|1[0-2])$/.test(code)) return code.toLowerCase();
  const table: Record<string, string> = {
    Enter: "enter",
    Backspace: "backspace",
    Tab: "tab",
    Escape: "escape",
    Delete: "delete",
    Space: "space",
    Home: "home",
    End: "end",
    PageUp: "pageUp",
    PageDown: "pageDown",
    ArrowLeft: "arrowLeft",
    ArrowRight: "arrowRight",
    ArrowUp: "arrowUp",
    ArrowDown: "arrowDown",
    Minus: "minus",
    Equal: "equal",
    BracketLeft: "bracketLeft",
    BracketRight: "bracketRight",
    Backslash: "backslash",
    Semicolon: "semicolon",
    Quote: "quote",
    Comma: "comma",
    Period: "period",
    Slash: "slash",
    Backquote: "backquote",
  };
  return table[code] ?? null;
}

export function slugify(raw: string, fallback: string): string {
  const cleaned = raw
    .toLowerCase()
    .replace(/[^a-z0-9_-]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 28);
  return cleaned || fallback;
}

export function isCellFree(
  deck: DeckDefinition,
  col: number,
  row: number,
  colSpan: number,
  rowSpan: number,
  ignoreId?: string,
): boolean {
  if (col < 0 || row < 0 || col + colSpan > 4 || row + rowSpan > 3) return false;
  for (const c of deck.controls) {
    if (c.id === ignoreId) continue;
    const horiz = col < c.col + c.colSpan && col + colSpan > c.col;
    const vert = row < c.row + c.rowSpan && row + rowSpan > c.row;
    if (horiz && vert) return false;
  }
  return true;
}

export function findFirstEmptySlot(
  deck: DeckDefinition,
  colSpan = 1,
  rowSpan = 1,
): { col: number; row: number } | null {
  for (let row = 0; row <= 3 - rowSpan; row++) {
    for (let col = 0; col <= 4 - colSpan; col++) {
      if (isCellFree(deck, col, row, colSpan, rowSpan)) return { col, row };
    }
  }
  return null;
}
