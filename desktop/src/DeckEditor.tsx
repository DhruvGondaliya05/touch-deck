import { type KeyboardEvent, useEffect, useRef, useState } from "react";
import { invoke } from "@tauri-apps/api/core";
import { DialSvg } from "./DialSvg";
import {
  ALL_KEYS,
  type ControlKind,
  type DeckAction,
  type DeckApprovalSummary,
  type DeckBundle,
  type DeckControl,
  type DeckDefinition,
  type ImportDecksResult,
  MODIFIER_KEYS,
  type MediaAction,
  deckNeedsApproval,
  findFirstEmptySlot,
  formatActionLabel,
  isCellFree,
  keyLabel,
  mapBrowserKeyCode,
  slugify,
} from "./deckTypes";
import type { ThemePackId } from "./theme";

interface DeckGalleryEntry {
  id: string;
  name: string;
  author: string;
  category: string;
  appMatch: string | null;
  summary: string;
  tags: string[];
  isPreset: boolean;
  rawJson: string;
}

interface DeckEditorProps {
  pack: ThemePackId;
  clientConnected: boolean;
  clientName: string | null;
}

const SIZE_OPTIONS: { label: string; colSpan: number; rowSpan: number }[] = [
  { label: "1×1", colSpan: 1, rowSpan: 1 },
  { label: "1×2", colSpan: 1, rowSpan: 2 },
  { label: "1×3", colSpan: 1, rowSpan: 3 },
  { label: "2×1", colSpan: 2, rowSpan: 1 },
];

export function DeckEditor({ pack, clientConnected, clientName }: DeckEditorProps) {
  const [bundle, setBundle] = useState<DeckBundle | null>(null);
  const [activeDeckId, setActiveDeckId] = useState("");
  const [selectedCtlId, setSelectedCtlId] = useState<string | null>(null);
  const [dirty, setDirty] = useState(false);
  const [statusMsg, setStatusMsg] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [runningApps, setRunningApps] = useState<string[]>([]);
  const [dragCtlId, setDragCtlId] = useState<string | null>(null);
  const [dropCell, setDropCell] = useState<string | null>(null);
  const [recordingMode, setRecordingMode] = useState<"combo" | "seq" | null>(null);
  const [approvalQueue, setApprovalQueue] = useState<DeckApprovalSummary[]>([]);
  const [galleryOpen, setGalleryOpen] = useState(false);
  const [galleryFilter, setGalleryFilter] = useState<"all" | "video" | "work">("all");
  const [galleryItems, setGalleryItems] = useState<DeckGalleryEntry[]>([]);
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    invoke<DeckBundle>("get_decks")
      .then((b) => {
        setBundle(b);
        const startDeck = b.decks.find((d) => d.id === b.defaultDeckId) ?? b.decks[0];
        if (startDeck) {
          setActiveDeckId(startDeck.id);
          setSelectedCtlId(startDeck.controls[0]?.id ?? null);
        }
      })
      .catch((e) => setError(String(e)));
    refreshApps();
  }, []);

  function refreshApps() {
    invoke<string[]>("list_running_apps")
      .then(setRunningApps)
      .catch(() => {});
  }

  const deck: DeckDefinition | null =
    bundle?.decks.find((d) => d.id === activeDeckId) ?? bundle?.decks[0] ?? null;
  const selectedCtl: DeckControl | null =
    deck?.controls.find((c) => c.id === selectedCtlId) ?? null;

  function mutateDeck(fn: (d: DeckDefinition) => DeckDefinition) {
    if (!bundle || !deck) return;
    setBundle({
      ...bundle,
      decks: bundle.decks.map((item) => (item.id === deck.id ? fn(item) : item)),
    });
    setDirty(true);
    setStatusMsg(null);
  }

  function mutateSelected(fn: (c: DeckControl) => DeckControl) {
    if (!selectedCtl) return;
    mutateDeck((d) => ({
      ...d,
      controls: d.controls.map((c) => (c.id === selectedCtl.id ? fn(c) : c)),
    }));
  }

  async function onSaveAndSync() {
    if (!bundle) return;
    setError(null);
    setStatusMsg(null);
    try {
      const saved = await invoke<DeckBundle>("save_decks", { bundle });
      setBundle(saved);
      setDirty(false);
      setStatusMsg(
        clientConnected
          ? `Saved & synced to ${clientName ?? "phone"}`
          : "Saved on this PC — syncs when phone connects",
      );
    } catch (e) {
      setError(String(e));
    }
  }

  function onAddDeck() {
    if (!bundle) return;
    const base = `deck-${bundle.decks.length + 1}`;
    let id = base;
    let n = 2;
    while (bundle.decks.some((d) => d.id === id)) {
      id = `${base}-${n++}`;
    }
    const newDeck: DeckDefinition = {
      id,
      name: `New Deck ${bundle.decks.length + 1}`,
      appMatch: null,
      autoSwitch: false,
      approved: true,
      controls: [
        {
          id: "sample_copy",
          label: "Copy",
          description: "Copies selected item",
          kind: "button",
          col: 0,
          row: 0,
          colSpan: 1,
          rowSpan: 1,
          action: { type: "key_combo", mods: ["ctrl"], key: "keyC" },
        },
      ],
    };
    setBundle({ ...bundle, decks: [...bundle.decks, newDeck] });
    setActiveDeckId(newDeck.id);
    setSelectedCtlId("sample_copy");
    setDirty(true);
  }

  function onDeleteDeck() {
    if (!bundle || !deck || bundle.decks.length <= 1) return;
    const remaining = bundle.decks.filter((d) => d.id !== deck.id);
    const nextDefault =
      bundle.defaultDeckId === deck.id ? remaining[0].id : bundle.defaultDeckId;
    setBundle({ ...bundle, defaultDeckId: nextDefault, decks: remaining });
    setActiveDeckId(remaining[0].id);
    setSelectedCtlId(remaining[0].controls[0]?.id ?? null);
    setDirty(true);
  }

  function onAddControl(kind: ControlKind, targetCol?: number, targetRow?: number) {
    if (!deck) return;
    const rowSpan = kind === "dial" || kind === "slider" ? 2 : 1;
    let pos: { col: number; row: number } | null = null;
    if (
      targetCol !== undefined &&
      targetRow !== undefined &&
      isCellFree(deck, targetCol, targetRow, 1, rowSpan)
    ) {
      pos = { col: targetCol, row: targetRow };
    } else if (
      targetCol !== undefined &&
      targetRow !== undefined &&
      isCellFree(deck, targetCol, targetRow, 1, 1)
    ) {
      pos = { col: targetCol, row: targetRow };
    } else {
      pos = findFirstEmptySlot(deck, 1, rowSpan) ?? findFirstEmptySlot(deck, 1, 1);
    }
    if (!pos) {
      setError("No open slot on the 4×3 grid. Delete or shrink a tile first.");
      return;
    }
    const finalRowSpan = isCellFree(deck, pos.col, pos.row, 1, rowSpan) ? rowSpan : 1;
    const prefix = kind === "button" ? "btn" : kind;
    let id = `${prefix}_${Date.now().toString(36).slice(-4)}`;
    while (deck.controls.some((c) => c.id === id)) {
      id = `${prefix}_${Math.random().toString(36).slice(2, 6)}`;
    }
    const action: DeckAction =
      kind === "dial"
        ? { type: "dial_step", step: { mode: "volume" }, unit: "%" }
        : kind === "slider"
          ? { type: "dial_step", step: { mode: "scroll_vertical" }, unit: "%" }
          : kind === "toggle"
            ? { type: "media", action: "mute" }
            : { type: "key_combo", mods: ["ctrl"], key: "keyS" };

    const ctl: DeckControl = {
      id,
      label:
        kind === "dial"
          ? "Dial"
          : kind === "slider"
            ? "Slider"
            : kind === "toggle"
              ? "Toggle"
              : "Button",
      description: "",
      kind,
      col: pos.col,
      row: pos.row,
      colSpan: 1,
      rowSpan: finalRowSpan,
      action,
    };
    setError(null);
    mutateDeck((d) => ({ ...d, controls: [...d.controls, ctl] }));
    setSelectedCtlId(ctl.id);
  }

  function onDuplicateControl() {
    if (!deck || !selectedCtl) return;
    const pos =
      findFirstEmptySlot(deck, selectedCtl.colSpan, selectedCtl.rowSpan) ??
      findFirstEmptySlot(deck, 1, 1);
    if (!pos) {
      setError("No open slot available to duplicate this control.");
      return;
    }
    const fitCol = isCellFree(deck, pos.col, pos.row, selectedCtl.colSpan, selectedCtl.rowSpan)
      ? selectedCtl.colSpan
      : 1;
    const fitRow = isCellFree(deck, pos.col, pos.row, fitCol, selectedCtl.rowSpan)
      ? selectedCtl.rowSpan
      : 1;
    const copyId = slugify(`${selectedCtl.id}_copy`, "copy") + Date.now().toString(36).slice(-3);
    const copy: DeckControl = {
      ...selectedCtl,
      id: copyId.slice(0, 32),
      col: pos.col,
      row: pos.row,
      colSpan: fitCol,
      rowSpan: fitRow,
    };
    mutateDeck((d) => ({ ...d, controls: [...d.controls, copy] }));
    setSelectedCtlId(copy.id);
  }

  function onDeleteControl() {
    if (!deck || !selectedCtl) return;
    mutateDeck((d) => ({
      ...d,
      controls: d.controls.filter((c) => c.id !== selectedCtl.id),
    }));
    setSelectedCtlId(null);
  }

  function onDropAt(targetCol: number, targetRow: number) {
    setDropCell(null);
    if (!deck || !dragCtlId) return;
    const dragged = deck.controls.find((c) => c.id === dragCtlId);
    setDragCtlId(null);
    if (!dragged) return;
    if (dragged.col === targetCol && dragged.row === targetRow) return;

    // Check if target cell holds a single same-sized control for clean swap.
    const occupant = deck.controls.find(
      (c) =>
        c.id !== dragged.id &&
        targetCol >= c.col &&
        targetCol < c.col + c.colSpan &&
        targetRow >= c.row &&
        targetRow < c.row + c.rowSpan,
    );
    if (occupant && occupant.colSpan === dragged.colSpan && occupant.rowSpan === dragged.rowSpan) {
      mutateDeck((d) => ({
        ...d,
        controls: d.controls.map((c) => {
          if (c.id === dragged.id) return { ...c, col: occupant.col, row: occupant.row };
          if (c.id === occupant.id) return { ...c, col: dragged.col, row: dragged.row };
          return c;
        }),
      }));
      return;
    }

    if (isCellFree(deck, targetCol, targetRow, dragged.colSpan, dragged.rowSpan, dragged.id)) {
      mutateDeck((d) => ({
        ...d,
        controls: d.controls.map((c) =>
          c.id === dragged.id ? { ...c, col: targetCol, row: targetRow } : c,
        ),
      }));
      setSelectedCtlId(dragged.id);
    } else {
      setError("Tile does not fit in that spot without overlapping another control.");
    }
  }

  function onNudgeSelected(dCol: number, dRow: number) {
    if (!deck || !selectedCtl) return;
    const nextCol = selectedCtl.col + dCol;
    const nextRow = selectedCtl.row + dRow;
    if (
      isCellFree(
        deck,
        nextCol,
        nextRow,
        selectedCtl.colSpan,
        selectedCtl.rowSpan,
        selectedCtl.id,
      )
    ) {
      mutateSelected((c) => ({ ...c, col: nextCol, row: nextRow }));
      setError(null);
    }
  }

  function onCaptureKey(e: KeyboardEvent<HTMLDivElement>) {
    if (!recordingMode || !selectedCtl) return;
    e.preventDefault();
    e.stopPropagation();
    const mapped = mapBrowserKeyCode(e.code);
    if (!mapped) return;
    const mods: string[] = [];
    if (e.ctrlKey) mods.push("ctrl");
    if (e.shiftKey) mods.push("shift");
    if (e.altKey) mods.push("alt");
    if (e.metaKey) mods.push("win");

    if (recordingMode === "combo") {
      mutateSelected((c) => ({
        ...c,
        action: { type: "key_combo", mods, key: mapped },
      }));
      setRecordingMode(null);
    } else if (selectedCtl.action.type === "key_sequence") {
      if (selectedCtl.action.steps.length >= 16) return;
      const nextSteps = [
        ...selectedCtl.action.steps,
        { mods, key: mapped, delayMs: 80 },
      ];
      mutateSelected((c) => ({
        ...c,
        action: { type: "key_sequence", steps: nextSteps },
      }));
    }
  }

  async function onExportJson(single: boolean) {
    if (!deck) return;
    setError(null);
    try {
      const json = await invoke<string>("export_decks_json", {
        deckId: single ? deck.id : null,
      });
      const blob = new Blob([json], { type: "application/json" });
      const url = URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = single ? `touch-deck-${deck.id}.json` : "touch-deck-all.json";
      a.click();
      URL.revokeObjectURL(url);
      setStatusMsg(single ? `Exported ${deck.name}.json` : "Exported all decks");
    } catch (e) {
      setError(String(e));
    }
  }

  async function onImportFile(file: File | undefined) {
    if (!file) return;
    setError(null);
    try {
      const text = await file.text();
      const res = await invoke<ImportDecksResult>("import_decks_json", { rawJson: text });
      setBundle(res.bundle);
      setDirty(false);
      if (res.importedIds.length > 0) {
        setActiveDeckId(res.importedIds[0]);
      }
      if (res.needsApproval.length > 0) {
        setApprovalQueue(res.needsApproval);
      } else {
        setStatusMsg(`Imported ${res.importedIds.length} deck(s) cleanly`);
      }
    } catch (e) {
      setError(String(e));
    } finally {
      if (fileInputRef.current) fileInputRef.current.value = "";
    }
  }

  async function openGallery() {
    setError(null);
    setGalleryOpen(true);
    if (galleryItems.length === 0) {
      try {
        const items = await invoke<DeckGalleryEntry[]>("list_deck_gallery");
        setGalleryItems(items);
      } catch (e) {
        setError(String(e));
      }
    }
  }

  async function onAddFromGallery(item: DeckGalleryEntry) {
    setError(null);
    try {
      const res = await invoke<ImportDecksResult>("import_decks_json", {
        rawJson: item.rawJson,
      });
      setBundle(res.bundle);
      setDirty(false);
      if (res.importedIds.length > 0) {
        setActiveDeckId(res.importedIds[0]);
      }
      setGalleryOpen(false);
      if (res.needsApproval.length > 0) {
        setApprovalQueue(res.needsApproval);
      } else {
        setStatusMsg(
          clientConnected
            ? `Added “${item.name}” & synced to ${clientName ?? "phone"}`
            : `Added “${item.name}” — syncs when phone connects`,
        );
      }
    } catch (e) {
      setError(String(e));
    }
  }

  async function onOpenCommunityGithub() {
    try {
      await invoke<void>("open_community_github");
    } catch (e) {
      setError(String(e));
    }
  }

  async function onApproveDeck(deckId: string) {
    setError(null);
    try {
      const updated = await invoke<DeckBundle>("approve_deck", { deckId });
      setBundle(updated);
      setApprovalQueue((q) => q.filter((item) => item.deckId !== deckId));
      setStatusMsg("Deck approved and synced to phone");
    } catch (e) {
      setError(String(e));
    }
  }

  if (!bundle || !deck) {
    return (
      <div style={{ padding: 26, color: "var(--td-muted)" }}>
        {error ? <div className="alert-banner">{error}</div> : "Loading decks…"}
      </div>
    );
  }

  // Build map of covered cells so empty slots fill every uncovered cell cleanly.
  const covered = new Set<string>();
  for (const c of deck.controls) {
    for (let r = c.row; r < c.row + c.rowSpan; r++) {
      for (let col = c.col; col < c.col + c.colSpan; col++) {
        covered.add(`${col},${r}`);
      }
    }
  }
  const emptyCells: { col: number; row: number }[] = [];
  for (let r = 0; r < 3; r++) {
    for (let col = 0; col < 4; col++) {
      if (!covered.has(`${col},${r}`)) emptyCells.push({ col, row: r });
    }
  }

  const deckRiskyUnapproved = !deck.approved && deckNeedsApproval(deck);
  const currentApproval = approvalQueue[0] ?? null;

  return (
    <div className="editor-split">
      <section className="canvas-pane" aria-label="Deck canvas">
        <div className="canvas-toolbar">
          <div className="deck-tabs" role="tablist" aria-label="Deck pages">
            {bundle.decks.map((d) => (
              <button
                key={d.id}
                type="button"
                className={`deck-tab ${d.id === deck.id ? "active" : ""}`}
                onClick={() => {
                  setActiveDeckId(d.id);
                  setSelectedCtlId(d.controls[0]?.id ?? null);
                  setRecordingMode(null);
                  setError(null);
                }}
              >
                {d.name}
                {!d.approved && deckNeedsApproval(d) ? " !" : ""}
              </button>
            ))}
            <button type="button" className="deck-tab" onClick={onAddDeck}>
              + New deck
            </button>
          </div>

          <div className="editor-actions">
            <input
              ref={fileInputRef}
              type="file"
              accept=".json,application/json"
              style={{ display: "none" }}
              onChange={(e) => void onImportFile(e.target.files?.[0])}
            />
            <button
              className="btn btn-outline btn-sm"
              type="button"
              onClick={() => void openGallery()}
            >
              Templates &amp; Community
            </button>
            <button
              className="btn btn-outline btn-sm"
              type="button"
              onClick={() => fileInputRef.current?.click()}
            >
              Import JSON
            </button>
            <button
              className="btn btn-outline btn-sm"
              type="button"
              onClick={() => void onExportJson(true)}
            >
              Export JSON
            </button>
            <button
              className="btn btn-signal btn-sm"
              type="button"
              onClick={() => void onSaveAndSync()}
            >
              {dirty ? "Save & Sync*" : "Save & Sync"}
            </button>
          </div>
        </div>

        <div className="canvas-meta-row">
          <div style={{ display: "flex", alignItems: "center", gap: 10, flexWrap: "wrap" }}>
            <span className="pill">
              Auto-switch:{" "}
              <span className="mono">
                {deck.autoSwitch && deck.appMatch ? deck.appMatch : "Manual only"}
              </span>
            </span>
            {bundle.defaultDeckId === deck.id && (
              <span className="pill">Default deck</span>
            )}
            {statusMsg && (
              <span style={{ fontSize: 12.5, color: "var(--td-ok)" }}>{statusMsg}</span>
            )}
            {dirty && !statusMsg && (
              <span style={{ fontSize: 12.5, color: "var(--td-warn)" }}>
                Unsaved edits
              </span>
            )}
          </div>
          <span className="mono" style={{ fontSize: 12, color: "var(--td-muted)" }}>
            4 × 3 landscape grid · 48 dp minimum
          </span>
        </div>

        {error && <div className="alert-banner">{error}</div>}

        {deckRiskyUnapproved && (
          <div className="approval-inline">
            <div>
              <strong>Approval needed before this deck can run launch or sequence actions.</strong>
              <p className="section-sub">
                Imported actions stay blocked on the PC until you review and approve them.
              </p>
            </div>
            <button
              className="btn btn-signal btn-sm"
              type="button"
              onClick={() =>
                setApprovalQueue([
                  {
                    deckId: deck.id,
                    deckName: deck.name,
                    items: deck.controls
                      .filter(
                        (c) =>
                          c.action.type === "open_app" ||
                          c.action.type === "open_url" ||
                          c.action.type === "key_sequence",
                      )
                      .map((c) => {
                        if (c.action.type === "open_app") {
                          return `${c.label} — Opens app: ${c.action.exe_path}`;
                        }
                        if (c.action.type === "open_url") {
                          return `${c.label} — Opens URL: ${c.action.url}`;
                        }
                        return `${c.label} — Key sequence: ${formatActionLabel(c.action)}`;
                      }),
                  },
                ])
              }
            >
              Review &amp; approve
            </button>
          </div>
        )}

        <div className="phone-stage" aria-label="Editable landscape deck grid">
          {deck.controls.map((c) => {
            const isSel = c.id === selectedCtlId;
            return (
              <div
                key={c.id}
                draggable
                onDragStart={() => setDragCtlId(c.id)}
                onDragEnd={() => {
                  setDragCtlId(null);
                  setDropCell(null);
                }}
                onDragOver={(e) => {
                  e.preventDefault();
                  setDropCell(`${c.col},${c.row}`);
                }}
                onDrop={(e) => {
                  e.preventDefault();
                  onDropAt(c.col, c.row);
                }}
                onClick={() => {
                  setSelectedCtlId(c.id);
                  setRecordingMode(null);
                }}
                style={{
                  gridColumn: `${c.col + 1} / span ${c.colSpan}`,
                  gridRow: `${c.row + 1} / span ${c.rowSpan}`,
                }}
                className={`slot ${c.rowSpan > 1 ? "span-tall" : ""} ${isSel ? "selected" : ""} ${dropCell === `${c.col},${c.row}` ? "drop-over" : ""}`}
              >
                {c.kind === "dial" ? (
                  <>
                    <span className="slot-sub">{c.label}</span>
                    <DialSvg pack={pack} pct={0.62} size={c.rowSpan >= 2 ? 78 : 52} />
                    <span className="mono" style={{ fontSize: 12.5, color: "var(--td-signal-text)" }}>
                      {formatActionLabel(c.action)}
                    </span>
                  </>
                ) : c.kind === "slider" ? (
                  <>
                    <span className="slot-sub">{c.label}</span>
                    <div className="editor-fader">
                      <div className="editor-fader-fill" />
                      <div className="editor-fader-knob" />
                    </div>
                    <span className="mono" style={{ fontSize: 12 }}>
                      {formatActionLabel(c.action)}
                    </span>
                  </>
                ) : (
                  <>
                    <span>{c.label}</span>
                    <span className="slot-sub">
                      {c.kind === "toggle"
                        ? `${formatActionLabel(c.action)} · Toggle`
                        : formatActionLabel(c.action)}
                    </span>
                  </>
                )}
              </div>
            );
          })}

          {emptyCells.map(({ col, row }) => {
            const key = `${col},${row}`;
            return (
              <button
                key={key}
                type="button"
                style={{ gridColumn: col + 1, gridRow: row + 1 }}
                className={`slot empty ${dropCell === key ? "drop-over" : ""}`}
                onClick={() => onAddControl("button", col, row)}
                onDragOver={(e) => {
                  e.preventDefault();
                  setDropCell(key);
                }}
                onDragLeave={() => setDropCell((cur) => (cur === key ? null : cur))}
                onDrop={(e) => {
                  e.preventDefault();
                  onDropAt(col, row);
                }}
              >
                + Drop control
              </button>
            );
          })}
        </div>

        <div className="palette-row">
          <span style={{ fontSize: 12.5, color: "var(--td-muted)", fontWeight: 600 }}>
            Add control:
          </span>
          <button className="btn btn-sm" type="button" onClick={() => onAddControl("button")}>
            + Button
          </button>
          <button className="btn btn-sm" type="button" onClick={() => onAddControl("dial")}>
            + Rotary dial
          </button>
          <button className="btn btn-sm" type="button" onClick={() => onAddControl("slider")}>
            + Slider
          </button>
          <button className="btn btn-sm" type="button" onClick={() => onAddControl("toggle")}>
            + Toggle
          </button>
          <span style={{ marginLeft: "auto", fontSize: 12, color: "var(--td-muted)" }}>
            Drag tiles to move or swap positions.
          </span>
        </div>

        <div className="deck-props-row">
          <div className="field-inline">
            <label htmlFor="deck-name-input">Deck name</label>
            <input
              id="deck-name-input"
              className="input"
              value={deck.name}
              maxLength={32}
              onChange={(e) => mutateDeck((d) => ({ ...d, name: e.target.value }))}
            />
          </div>

          <div className="field-inline">
            <label htmlFor="deck-app-input">Auto-switch app (.exe)</label>
            <input
              id="deck-app-input"
              className="input mono"
              list="running-apps-list"
              placeholder="e.g. blender.exe"
              value={deck.appMatch ?? ""}
              onChange={(e) =>
                mutateDeck((d) => ({
                  ...d,
                  appMatch: e.target.value.trim() ? e.target.value.trim().toLowerCase() : null,
                }))
              }
              onFocus={refreshApps}
            />
            <datalist id="running-apps-list">
              {runningApps.map((app) => (
                <option key={app} value={app} />
              ))}
            </datalist>
          </div>

          <label className="check-pill">
            <input
              type="checkbox"
              checked={deck.autoSwitch}
              onChange={(e) => mutateDeck((d) => ({ ...d, autoSwitch: e.target.checked }))}
            />
            Auto-switch
          </label>

          <button
            className="btn btn-outline btn-sm"
            type="button"
            disabled={bundle.defaultDeckId === deck.id}
            onClick={() => {
              setBundle({ ...bundle, defaultDeckId: deck.id });
              setDirty(true);
            }}
          >
            Set default
          </button>

          <button
            className="btn btn-danger btn-sm"
            type="button"
            disabled={bundle.decks.length <= 1}
            onClick={onDeleteDeck}
          >
            Delete deck
          </button>
        </div>
      </section>

      <aside className="inspector" aria-label="Control inspector">
        {!selectedCtl ? (
          <div style={{ color: "var(--td-muted)", fontSize: 13 }}>
            Select any tile on the 4×3 grid to edit its label, size, shortcut, or “Show me” hint.
          </div>
        ) : (
          <>
            <div>
              <h2 className="section-title" style={{ fontSize: 17 }}>
                {selectedCtl.label}
              </h2>
              <p className="section-sub">
                Row {selectedCtl.row + 1}, Col {selectedCtl.col + 1} · {selectedCtl.colSpan}×
                {selectedCtl.rowSpan}
              </p>
            </div>

            <div className="field">
              <label htmlFor="ctl-label">Label</label>
              <input
                id="ctl-label"
                className="input"
                maxLength={32}
                value={selectedCtl.label}
                onChange={(e) => mutateSelected((c) => ({ ...c, label: e.target.value }))}
              />
            </div>

            <div className="field">
              <label htmlFor="ctl-desc">“Show me” description (long-press hint)</label>
              <input
                id="ctl-desc"
                className="input"
                maxLength={120}
                placeholder="Plain-English note shown on phone"
                value={selectedCtl.description}
                onChange={(e) => mutateSelected((c) => ({ ...c, description: e.target.value }))}
              />
            </div>

            <div className="field">
              <label>Control type</label>
              <div className="seg-4" role="group" aria-label="Control type">
                {(["button", "dial", "slider", "toggle"] as ControlKind[]).map((k) => (
                  <button
                    key={k}
                    type="button"
                    className={selectedCtl.kind === k ? "active" : ""}
                    onClick={() => mutateSelected((c) => ({ ...c, kind: k }))}
                  >
                    {k === "button" ? "Btn" : k === "dial" ? "Dial" : k === "slider" ? "Slider" : "Toggle"}
                  </button>
                ))}
              </div>
            </div>

            <div className="field">
              <label>Tile size &amp; move</label>
              <div className="seg-4">
                {SIZE_OPTIONS.map((sz) => {
                  const fits = isCellFree(
                    deck,
                    selectedCtl.col,
                    selectedCtl.row,
                    sz.colSpan,
                    sz.rowSpan,
                    selectedCtl.id,
                  );
                  const active =
                    selectedCtl.colSpan === sz.colSpan && selectedCtl.rowSpan === sz.rowSpan;
                  return (
                    <button
                      key={sz.label}
                      type="button"
                      disabled={!fits && !active}
                      className={active ? "active" : ""}
                      onClick={() =>
                        mutateSelected((c) => ({
                          ...c,
                          colSpan: sz.colSpan,
                          rowSpan: sz.rowSpan,
                        }))
                      }
                    >
                      {sz.label}
                    </button>
                  );
                })}
              </div>
              <div className="nudge-row">
                <button className="btn btn-outline btn-sm" type="button" onClick={() => onNudgeSelected(-1, 0)}>←</button>
                <button className="btn btn-outline btn-sm" type="button" onClick={() => onNudgeSelected(0, -1)}>↑</button>
                <button className="btn btn-outline btn-sm" type="button" onClick={() => onNudgeSelected(0, 1)}>↓</button>
                <button className="btn btn-outline btn-sm" type="button" onClick={() => onNudgeSelected(1, 0)}>→</button>
              </div>
            </div>

            <div className="field">
              <label htmlFor="ctl-action-kind">Action</label>
              <select
                id="ctl-action-kind"
                className="input"
                value={selectedCtl.action.type}
                onChange={(e) => {
                  const t = e.target.value as DeckAction["type"];
                  setRecordingMode(null);
                  const nextAction: DeckAction =
                    t === "key_combo"
                      ? { type: "key_combo", mods: ["ctrl"], key: "keyC" }
                      : t === "key_sequence"
                        ? { type: "key_sequence", steps: [{ mods: [], key: "keyE", delayMs: 80 }] }
                        : t === "media"
                          ? { type: "media", action: "play_pause" }
                          : t === "dial_step"
                            ? { type: "dial_step", step: { mode: "volume" }, unit: "%" }
                            : t === "open_app"
                              ? { type: "open_app", exe_path: "C:\\Windows\\notepad.exe", display_name: "Notepad" }
                              : { type: "open_url", url: "https://example.com", display_name: "Website" };
                  mutateSelected((c) => ({ ...c, action: nextAction }));
                }}
              >
                <option value="key_combo">Key combination</option>
                <option value="key_sequence">Key sequence (multi-step)</option>
                <option value="media">Media / Volume</option>
                <option value="dial_step">Dial / Slider step</option>
                <option value="open_app">Approved PC app (.exe)</option>
                <option value="open_url">Approved website (URL)</option>
              </select>
            </div>

            {selectedCtl.action.type === "key_combo" && (
              <div className="field">
                <label>Record a button</label>
                <div
                  tabIndex={0}
                  className={`record-box ${recordingMode === "combo" ? "recording" : ""}`}
                  onClick={() => setRecordingMode("combo")}
                  onBlur={() => setRecordingMode(null)}
                  onKeyDown={onCaptureKey}
                >
                  <span className="record-keys">
                    {recordingMode === "combo"
                      ? "Press any shortcut now…"
                      : formatActionLabel(selectedCtl.action)}
                  </span>
                  <span style={{ fontSize: 11.5, color: "var(--td-muted)" }}>
                    Click here and press keys. Captured inside this box only — no system-wide logger.
                  </span>
                </div>
                <div className="mod-chips">
                  {MODIFIER_KEYS.map((m) => {
                    const act = selectedCtl.action;
                    if (act.type !== "key_combo") return null;
                    const on = act.mods.includes(m.id);
                    return (
                      <button
                        key={m.id}
                        type="button"
                        className={`chip-btn ${on ? "active" : ""}`}
                        onClick={() =>
                          mutateSelected((c) =>
                            c.action.type !== "key_combo"
                              ? c
                              : {
                                  ...c,
                                  action: {
                                    ...c.action,
                                    mods: on
                                      ? c.action.mods.filter((x) => x !== m.id)
                                      : [...c.action.mods, m.id],
                                  },
                                },
                          )
                        }
                      >
                        {m.label}
                      </button>
                    );
                  })}
                </div>
                <select
                  className="input mono"
                  value={selectedCtl.action.key}
                  onChange={(e) =>
                    mutateSelected((c) =>
                      c.action.type !== "key_combo"
                        ? c
                        : { ...c, action: { ...c.action, key: e.target.value } },
                    )
                  }
                >
                  {ALL_KEYS.map((k) => (
                    <option key={k.id} value={k.id}>
                      {k.label}
                    </option>
                  ))}
                </select>
              </div>
            )}

            {selectedCtl.action.type === "key_sequence" && (
              <div className="field">
                <label>Record steps (max 16)</label>
                <div
                  tabIndex={0}
                  className={`record-box ${recordingMode === "seq" ? "recording" : ""}`}
                  onClick={() => setRecordingMode("seq")}
                  onBlur={() => setRecordingMode(null)}
                  onKeyDown={onCaptureKey}
                >
                  <span className="record-keys">
                    {recordingMode === "seq"
                      ? "Press keys to append step…"
                      : formatActionLabel(selectedCtl.action)}
                  </span>
                  <span style={{ fontSize: 11.5, color: "var(--td-muted)" }}>
                    Click inside and press keys one by one. Stops immediately on Pause.
                  </span>
                </div>
                <div className="seq-list">
                  {selectedCtl.action.steps.map((st, idx) => (
                    <div key={idx} className="seq-item">
                      <span className="mono" style={{ fontSize: 12 }}>
                        {idx + 1}. {[...st.mods.map(keyLabel), keyLabel(st.key)].join("+")}
                      </span>
                      <input
                        className="input mono"
                        type="number"
                        min={0}
                        max={500}
                        style={{ width: 68, minHeight: 30, padding: "0 6px" }}
                        value={st.delayMs}
                        onChange={(e) => {
                          const ms = Math.max(0, Math.min(500, Number(e.target.value) || 0));
                          mutateSelected((c) => {
                            if (c.action.type !== "key_sequence") return c;
                            const steps = c.action.steps.map((s, i) =>
                              i === idx ? { ...s, delayMs: ms } : s,
                            );
                            return { ...c, action: { type: "key_sequence", steps } };
                          });
                        }}
                      />
                      <span style={{ fontSize: 11, color: "var(--td-muted)" }}>ms</span>
                      <button
                        type="button"
                        className="btn btn-outline btn-sm"
                        style={{ minHeight: 28, padding: "0 8px" }}
                        onClick={() =>
                          mutateSelected((c) => {
                            if (c.action.type !== "key_sequence" || c.action.steps.length <= 1) {
                              return c;
                            }
                            return {
                              ...c,
                              action: {
                                type: "key_sequence",
                                steps: c.action.steps.filter((_, i) => i !== idx),
                              },
                            };
                          })
                        }
                      >
                        ×
                      </button>
                    </div>
                  ))}
                </div>
              </div>
            )}

            {selectedCtl.action.type === "media" && (
              <div className="field">
                <label htmlFor="ctl-media">Media action</label>
                <select
                  id="ctl-media"
                  className="input"
                  value={selectedCtl.action.action}
                  onChange={(e) =>
                    mutateSelected((c) => ({
                      ...c,
                      action: { type: "media", action: e.target.value as MediaAction },
                    }))
                  }
                >
                  <option value="play_pause">Play / Pause</option>
                  <option value="next">Next track</option>
                  <option value="previous">Previous track</option>
                  <option value="volume_down">Volume down</option>
                  <option value="volume_up">Volume up</option>
                  <option value="mute">Mute / Unmute</option>
                </select>
              </div>
            )}

            {selectedCtl.action.type === "dial_step" && (
              <div className="field">
                <label htmlFor="ctl-dial-mode">Dial / Slider mode</label>
                <select
                  id="ctl-dial-mode"
                  className="input"
                  value={selectedCtl.action.step.mode}
                  onChange={(e) => {
                    const mode = e.target.value;
                    mutateSelected((c) => {
                      if (c.action.type !== "dial_step") return c;
                      const step =
                        mode === "scroll_vertical"
                          ? { mode: "scroll_vertical" as const }
                          : mode === "zoom"
                            ? { mode: "zoom" as const }
                            : mode === "key_pair"
                              ? {
                                  mode: "key_pair" as const,
                                  dec_mods: [],
                                  dec_key: "bracketLeft",
                                  inc_mods: [],
                                  inc_key: "bracketRight",
                                }
                              : { mode: "volume" as const };
                      return { ...c, action: { ...c.action, step } };
                    });
                  }}
                >
                  <option value="volume">System volume</option>
                  <option value="scroll_vertical">Scroll active window</option>
                  <option value="zoom">Zoom (Ctrl + wheel)</option>
                  <option value="key_pair">Key pair (e.g. [ / ])</option>
                </select>
                {selectedCtl.action.step.mode === "key_pair" && (
                  <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: 8 }}>
                    <select
                      className="input mono"
                      value={selectedCtl.action.step.dec_key}
                      onChange={(e) =>
                        mutateSelected((c) =>
                          c.action.type !== "dial_step" || c.action.step.mode !== "key_pair"
                            ? c
                            : {
                                ...c,
                                action: {
                                  ...c.action,
                                  step: { ...c.action.step, dec_key: e.target.value },
                                },
                              },
                        )
                      }
                    >
                      {ALL_KEYS.map((k) => (
                        <option key={k.id} value={k.id}>
                          − {k.label}
                        </option>
                      ))}
                    </select>
                    <select
                      className="input mono"
                      value={selectedCtl.action.step.inc_key}
                      onChange={(e) =>
                        mutateSelected((c) =>
                          c.action.type !== "dial_step" || c.action.step.mode !== "key_pair"
                            ? c
                            : {
                                ...c,
                                action: {
                                  ...c.action,
                                  step: { ...c.action.step, inc_key: e.target.value },
                                },
                              },
                        )
                      }
                    >
                      {ALL_KEYS.map((k) => (
                        <option key={k.id} value={k.id}>
                          + {k.label}
                        </option>
                      ))}
                    </select>
                  </div>
                )}
                <input
                  className="input mono"
                  maxLength={8}
                  placeholder="Unit (%, px)"
                  value={selectedCtl.action.unit}
                  onChange={(e) =>
                    mutateSelected((c) =>
                      c.action.type !== "dial_step"
                        ? c
                        : { ...c, action: { ...c.action, unit: e.target.value } },
                    )
                  }
                />
              </div>
            )}

            {selectedCtl.action.type === "open_app" && (
              <div className="field">
                <label>Application display name</label>
                <input
                  className="input"
                  maxLength={32}
                  value={selectedCtl.action.display_name}
                  onChange={(e) =>
                    mutateSelected((c) =>
                      c.action.type !== "open_app"
                        ? c
                        : { ...c, action: { ...c.action, display_name: e.target.value } },
                    )
                  }
                />
                <label>Full Windows .exe path (no arguments)</label>
                <input
                  className="input mono"
                  placeholder="C:\Windows\notepad.exe"
                  value={selectedCtl.action.exe_path}
                  onChange={(e) =>
                    mutateSelected((c) =>
                      c.action.type !== "open_app"
                        ? c
                        : { ...c, action: { ...c.action, exe_path: e.target.value } },
                    )
                  }
                />
                <span style={{ fontSize: 11.5, color: "var(--td-muted)" }}>
                  Stored only on this PC. The phone only sends the button ID.
                </span>
              </div>
            )}

            {selectedCtl.action.type === "open_url" && (
              <div className="field">
                <label>Link display name</label>
                <input
                  className="input"
                  maxLength={32}
                  value={selectedCtl.action.display_name}
                  onChange={(e) =>
                    mutateSelected((c) =>
                      c.action.type !== "open_url"
                        ? c
                        : { ...c, action: { ...c.action, display_name: e.target.value } },
                    )
                  }
                />
                <label>Website URL (http:// or https:// only)</label>
                <input
                  className="input mono"
                  placeholder="https://example.com"
                  value={selectedCtl.action.url}
                  onChange={(e) =>
                    mutateSelected((c) =>
                      c.action.type !== "open_url"
                        ? c
                        : { ...c, action: { ...c.action, url: e.target.value } },
                    )
                  }
                />
                <span style={{ fontSize: 11.5, color: "var(--td-muted)" }}>
                  Stored only on this PC. The phone never receives this URL.
                </span>
              </div>
            )}

            <div className="inspector-foot">
              <button className="btn btn-danger btn-sm" type="button" style={{ flex: 1 }} onClick={onDeleteControl}>
                Delete
              </button>
              <button className="btn btn-outline btn-sm" type="button" style={{ flex: 1 }} onClick={onDuplicateControl}>
                Duplicate
              </button>
            </div>
          </>
        )}
      </aside>

      {galleryOpen && (
        <div
          className="modal-backdrop"
          role="dialog"
          aria-modal="true"
          aria-label="Templates and community deck gallery"
        >
          <div className="modal-card gallery-modal">
            <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", gap: 12 }}>
              <div>
                <h2 className="section-title">Templates &amp; Community Gallery</h2>
                <p className="section-sub">
                  Built-in offline starter decks from <span className="mono">community-decks/</span> — zero accounts, zero tracking. Every added deck is validated safely on this PC.
                </p>
              </div>
              <button
                className="btn btn-outline btn-sm"
                type="button"
                onClick={() => setGalleryOpen(false)}
              >
                Close
              </button>
            </div>

            <div className="deck-tabs" role="tablist" aria-label="Filter gallery">
              <button
                type="button"
                className={`deck-tab ${galleryFilter === "all" ? "active" : ""}`}
                onClick={() => setGalleryFilter("all")}
              >
                All ({galleryItems.length})
              </button>
              <button
                type="button"
                className={`deck-tab ${galleryFilter === "video" ? "active" : ""}`}
                onClick={() => setGalleryFilter("video")}
              >
                OBS &amp; Video
              </button>
              <button
                type="button"
                className={`deck-tab ${galleryFilter === "work" ? "active" : ""}`}
                onClick={() => setGalleryFilter("work")}
              >
                Coding, Media &amp; Design
              </button>
            </div>

            <div className="gallery-grid">
              {galleryItems
                .filter((item) => {
                  if (galleryFilter === "video") return item.isPreset;
                  if (galleryFilter === "work") return !item.isPreset;
                  return true;
                })
                .map((item) => (
                  <div key={item.id} className="gallery-card">
                    <div className="gallery-card-head">
                      <div>
                        <strong>{item.name}</strong>
                        <div className="gallery-meta">
                          {item.category}
                          {item.appMatch ? ` · ${item.appMatch}` : ""}
                        </div>
                      </div>
                      <span className="pill">{item.isPreset ? "Preset" : "Community"}</span>
                    </div>
                    <p className="gallery-desc">{item.summary}</p>
                    <div className="gallery-card-foot">
                      <span className="mono" style={{ fontSize: 11, color: "var(--td-muted)" }}>
                        by {item.author}
                      </span>
                      <button
                        className="btn btn-signal btn-sm"
                        type="button"
                        onClick={() => void onAddFromGallery(item)}
                      >
                        Add deck
                      </button>
                    </div>
                  </div>
                ))}
            </div>

            <div className="gallery-foot">
              <button
                className="btn btn-outline btn-sm"
                type="button"
                onClick={() => void onOpenCommunityGithub()}
              >
                Browse community-decks/ on GitHub
              </button>
              <button
                className="btn btn-outline btn-sm"
                type="button"
                onClick={() => {
                  setGalleryOpen(false);
                  fileInputRef.current?.click();
                }}
              >
                Import downloaded .json…
              </button>
            </div>
          </div>
        </div>
      )}

      {currentApproval && (
        <div className="modal-backdrop" role="dialog" aria-modal="true" aria-label="Approve imported deck">
          <div className="modal-card">
            <h2 className="section-title">Approve imported actions in “{currentApproval.deckName}”?</h2>
            <p className="section-sub">
              This deck includes actions that open apps/websites or run multiple key steps. Review every item carefully before enabling it:
            </p>
            <ul className="approval-list">
              {currentApproval.items.map((line, i) => (
                <li key={i} className="mono">{line}</li>
              ))}
            </ul>
            <div style={{ display: "flex", gap: 10, justifyContent: "flex-end" }}>
              <button
                className="btn btn-outline"
                type="button"
                onClick={() => setApprovalQueue((q) => q.slice(1))}
              >
                Keep disabled
              </button>
              <button
                className="btn btn-signal"
                type="button"
                onClick={() => void onApproveDeck(currentApproval.deckId)}
              >
                Approve &amp; enable
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
