import { useEffect, useRef } from "react";
import { scrollHorizontal } from "svg-scroll-draw/horizontal";
import { COMMUNITY_DECKS, formatActionHint } from "../data/decks";
import { COMMUNITY_DECKS_URL } from "../data/release";
import { IconExternal } from "./Icons";

interface AppSkin {
  className: string;
  brandTag: string;
  accent: string;
  surface: string;
  keyBg: string;
}

const APP_SKINS: Record<string, AppSkin> = {
  "obs-studio": {
    className: "skin-obs",
    brandTag: "LIVE · BROADCAST",
    accent: "#e53935",
    surface: "#12151f",
    keyBg: "#1e2436",
  },
  "davinci-resolve": {
    className: "skin-davinci",
    brandTag: "COLOR · TIMELINE",
    accent: "#f59e0b",
    surface: "#151518",
    keyBg: "#232329",
  },
  "premiere-pro": {
    className: "skin-premiere",
    brandTag: "Pr · SEQUENCE",
    accent: "#9999ff",
    surface: "#140f26",
    keyBg: "#221a40",
  },
  "vs-code": {
    className: "skin-vscode",
    brandTag: "EDITOR · TERMINAL",
    accent: "#007acc",
    surface: "#1e1e1e",
    keyBg: "#2a2d2e",
  },
  "spotify-media": {
    className: "skin-spotify",
    brandTag: "NOW PLAYING",
    accent: "#1db954",
    surface: "#121212",
    keyBg: "#242424",
  },
  figma: {
    className: "skin-figma",
    brandTag: "CANVAS · AUTO LAYOUT",
    accent: "#0d99ff",
    surface: "#1e1e1e",
    keyBg: "#2c2c2c",
  },
};

function DeckSignatureHeader({ id }: { id: string }) {
  if (id === "obs-studio") {
    return (
      <div className="sig-obs">
        <span className="sig-rec"><i /> REC 00:42:18</span>
        <div className="sig-meters">
          <span style={{ width: "74%" }} />
          <span style={{ width: "52%" }} />
        </div>
      </div>
    );
  }
  if (id === "davinci-resolve") {
    return (
      <div className="sig-davinci">
        <span className="wheel w1" />
        <span className="wheel w2" />
        <span className="wheel w3" />
        <div className="sig-tl-line" />
      </div>
    );
  }
  if (id === "premiere-pro") {
    return (
      <div className="sig-premiere">
        <span className="pr-badge">Pr</span>
        <div className="pr-tracks">
          <i style={{ width: "86%" }} />
          <i style={{ width: "62%", opacity: 0.65 }} />
        </div>
      </div>
    );
  }
  if (id === "vs-code") {
    return (
      <div className="sig-vscode">
        <div className="vsc-dots"><i /><i /><i /></div>
        <span className="mono">main.rs · Ln 42</span>
      </div>
    );
  }
  if (id === "spotify-media") {
    return (
      <div className="sig-spotify">
        <span className="sp-art" />
        <div className="sp-bar"><i /></div>
        <span className="sp-play" />
      </div>
    );
  }
  return (
    <div className="sig-figma">
      <div className="fg-frame">
        <span>Frame 1280×800</span>
        <i className="h tl" /><i className="h tr" /><i className="h bl" /><i className="h br" />
      </div>
    </div>
  );
}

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
              Each preset matches the feel of the app it controls — loaded straight from{" "}
              <span className="mono">community-decks/</span>.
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
            {COMMUNITY_DECKS.map((d) => {
              const skin = APP_SKINS[d.id] ?? APP_SKINS["vs-code"];
              return (
                <article
                  key={d.id}
                  className={`deck-id-card ${skin.className}`}
                  style={
                    {
                      "--skin-accent": skin.accent,
                      "--skin-bg": skin.surface,
                      "--skin-key": skin.keyBg,
                    } as React.CSSProperties
                  }
                >
                  <div className="deck-id-top">
                    <div>
                      <span className="deck-id-kicker">{skin.brandTag}</span>
                      <h3>{d.name}</h3>
                    </div>
                    <span className="deck-id-cat">{d.category}</span>
                  </div>

                  <DeckSignatureHeader id={d.id} />

                  <div className="deck-id-keys">
                    {d.controls.slice(0, 4).map((c) => (
                      <div key={c.id} className="deck-id-key">
                        <strong>{c.label}</strong>
                        <span>{formatActionHint(c)}</span>
                      </div>
                    ))}
                  </div>

                  <div className="deck-id-foot">
                    <span className="mono">{d.appMatch}</span>
                    <span>{d.controls.length} controls</span>
                  </div>
                </article>
              );
            })}
          </div>
        </div>
      </div>
    </section>
  );
}
