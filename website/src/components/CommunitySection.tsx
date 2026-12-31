import { useState } from "react";
import { COMMUNITY_DECKS, formatActionHint } from "../data/decks";
import { COMMUNITY_DECKS_URL } from "../data/release";
import { IconExternal } from "./Icons";

export function CommunitySection() {
  const [selectedId, setSelectedId] = useState(COMMUNITY_DECKS[0]?.id ?? "obs-studio");
  const deck = COMMUNITY_DECKS.find((d) => d.id === selectedId) ?? COMMUNITY_DECKS[0];

  if (!deck) return null;

  return (
    <section id="decks" className="band band-surface">
      <div className="container">
        <h2 className="section-heading">Ready-made decks straight from the repo.</h2>
        <p className="section-lead">
          Six curated presets ship offline inside Touch Deck and live as readable JSON in{" "}
          <span className="mono">community-decks/</span>—validated by CI with zero cloud
          backend. Imported decks containing launch actions always require your approval on
          the PC first.
        </p>

        <div className="decks-layout">
          <div className="deck-list" role="tablist" aria-label="Curated decks">
            {COMMUNITY_DECKS.map((d) => (
              <button
                key={d.id}
                type="button"
                role="tab"
                aria-selected={d.id === deck.id}
                className={`deck-row-btn ${d.id === deck.id ? "active" : ""}`}
                onClick={() => setSelectedId(d.id)}
              >
                <div className="deck-row-top">
                  <span>{d.name}</span>
                  <span className="deck-row-cat">{d.category}</span>
                </div>
                <span className="mono" style={{ fontSize: 11.5, color: "var(--td-muted)" }}>
                  {d.appMatch}
                </span>
              </button>
            ))}
          </div>

          <div className="surface-panel deck-inspector">
            <div className="deck-inspector-head">
              <div>
                <h3 style={{ margin: "0 0 6px", fontFamily: "var(--td-font-display)", fontSize: 22 }}>
                  {deck.name}
                </h3>
                <p style={{ margin: 0, fontSize: 14, color: "var(--td-muted)", maxWidth: "56ch" }}>
                  {deck.summary}
                </p>
              </div>
              <a
                className="btn btn-outline btn-sm"
                href={`${COMMUNITY_DECKS_URL}`}
                target="_blank"
                rel="noreferrer"
              >
                <span>Browse JSON</span>
                <IconExternal size={13} />
              </a>
            </div>

            <div className="deck-preview-grid">
              {deck.controls.slice(0, 8).map((c) => (
                <div key={c.id} className="deck-preview-tile">
                  <strong>{c.label}</strong>
                  <span>{formatActionHint(c)}</span>
                </div>
              ))}
            </div>

            <div className="demo-caption">
              Auto-switches when <span className="mono">{deck.appMatch}</span> is focused ·{" "}
              {deck.controls.length} controls defined in <span className="mono">{deck.file}</span>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}
