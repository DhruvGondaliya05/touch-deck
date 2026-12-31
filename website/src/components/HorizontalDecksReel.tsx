import { useEffect, useRef } from "react";
import { scrollHorizontal } from "svg-scroll-draw/horizontal";
import { COMMUNITY_DECKS, formatActionHint } from "../data/decks";
import { COMMUNITY_DECKS_URL } from "../data/release";
import { IconExternal } from "./Icons";

export function HorizontalDecksReel() {
  const outerRef = useRef<HTMLElement>(null);
  const trackRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const outer = outerRef.current;
    const track = trackRef.current;
    if (!outer || !track) return;
    const mq = window.matchMedia("(max-width: 780px)");
    if (mq.matches) return;

    const inst = scrollHorizontal(track, {
      triggerElement: outer,
      easing: "linear",
    });
    return () => inst.destroy();
  }, []);

  return (
    <section id="decks" ref={outerRef} className="reel-outer">
      <div className="reel-sticky">
        <div className="reel-head">
          <div>
            <h2 className="display-lg">Ready-made decks. Zero cloud.</h2>
          </div>
          <div style={{ display: "flex", flexDirection: "column", gap: 12, alignItems: "flex-start" }}>
            <p>
              Keep scrolling to glide through all six curated presets loaded straight from{" "}
              <span className="mono">community-decks/</span> — validated automatically in CI.
            </p>
            <a
              className="pill-btn pill-btn-ghost-dark pill-btn-sm"
              href={COMMUNITY_DECKS_URL}
              target="_blank"
              rel="noreferrer"
            >
              <span>Browse deck JSONs</span>
              <IconExternal size={13} />
            </a>
          </div>
        </div>

        <div className="reel-track-viewport">
          <div ref={trackRef} className="reel-track">
            {COMMUNITY_DECKS.map((d) => (
              <article key={d.id} className="deck-3d-card">
                <div>
                  <div className="deck-3d-top">
                    <h3>{d.name}</h3>
                    <span className="deck-3d-cat">{d.category}</span>
                  </div>
                  <p style={{ margin: "10px 0 0", fontSize: 13.5, color: "var(--ink-muted)", lineHeight: 1.5 }}>
                    {d.summary}
                  </p>
                </div>

                <div className="deck-3d-keys">
                  {d.controls.slice(0, 4).map((c) => (
                    <div key={c.id} className="deck-mini-key">
                      <strong>{c.label}</strong>
                      <span>{formatActionHint(c)}</span>
                    </div>
                  ))}
                </div>

                <div style={{ display: "flex", justifyContent: "space-between", fontSize: 12, color: "var(--ink-muted)" }}>
                  <span className="mono">{d.appMatch}</span>
                  <span>{d.controls.length} controls</span>
                </div>
              </article>
            ))}
          </div>
        </div>
      </div>
    </section>
  );
}
