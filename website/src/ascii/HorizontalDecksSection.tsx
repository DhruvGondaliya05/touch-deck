import { useEffect, useRef } from 'react';
import { ArrowUpRight, Plus } from 'lucide-react';
import { COMMUNITY_DECKS_URL } from './releaseData';

interface DeckCard {
  id: string;
  name: string;
  category: string;
  appMatch: string;
  controlCount: number;
  brandTag: string;
  accent: string;
  surface: string;
  keyBg: string;
  keys: Array<{ label: string; kind: string }>;
}

const DECK_CARDS: DeckCard[] = [
  {
    id: 'obs-studio',
    name: 'OBS Studio',
    category: 'Streaming',
    appMatch: 'obs64.exe',
    controlCount: 12,
    brandTag: 'LIVE · BROADCAST',
    accent: '#e53935',
    surface: '#12151f',
    keyBg: '#1e2436',
    keys: [
      { label: 'Stream', kind: 'toggle' },
      { label: 'Record', kind: 'toggle' },
      { label: 'Pause Rec', kind: 'toggle' },
      { label: 'Replay', kind: 'button' },
    ],
  },
  {
    id: 'davinci-resolve',
    name: 'DaVinci Resolve',
    category: 'Video Editing',
    appMatch: 'Resolve.exe',
    controlCount: 11,
    brandTag: 'COLOR · TIMELINE',
    accent: '#f59e0b',
    surface: '#151518',
    keyBg: '#232329',
    keys: [
      { label: 'Reverse', kind: 'button' },
      { label: 'Stop', kind: 'button' },
      { label: 'Fast Fwd', kind: 'button' },
      { label: 'Zoom', kind: 'dial' },
    ],
  },
  {
    id: 'premiere-pro',
    name: 'Premiere Pro',
    category: 'Video Editing',
    appMatch: 'Adobe Premiere Pro.exe',
    controlCount: 11,
    brandTag: 'Pr · SEQUENCE',
    accent: '#9999ff',
    surface: '#140f26',
    keyBg: '#221a40',
    keys: [
      { label: 'Reverse', kind: 'button' },
      { label: 'Stop', kind: 'button' },
      { label: 'Fast Fwd', kind: 'button' },
      { label: 'Zoom', kind: 'dial' },
    ],
  },
  {
    id: 'vs-code',
    name: 'VS Code',
    category: 'Developer',
    appMatch: 'code.exe',
    controlCount: 12,
    brandTag: 'EDITOR · TERMINAL',
    accent: '#007acc',
    surface: '#1e1e1e',
    keyBg: '#2a2d2e',
    keys: [
      { label: 'Palette', kind: 'button' },
      { label: 'Open File', kind: 'button' },
      { label: 'Find', kind: 'button' },
      { label: 'Zoom', kind: 'dial' },
    ],
  },
  {
    id: 'spotify-media',
    name: 'Spotify / Media',
    category: 'Audio',
    appMatch: 'Spotify.exe',
    controlCount: 10,
    brandTag: 'NOW PLAYING',
    accent: '#1db954',
    surface: '#121212',
    keyBg: '#242424',
    keys: [
      { label: 'Play / Pause', kind: 'toggle' },
      { label: 'Next', kind: 'button' },
      { label: 'Prev', kind: 'button' },
      { label: 'Volume', kind: 'dial' },
    ],
  },
  {
    id: 'figma',
    name: 'Figma',
    category: 'Design',
    appMatch: 'Figma.exe',
    controlCount: 12,
    brandTag: 'CANVAS · AUTO LAYOUT',
    accent: '#0d99ff',
    surface: '#1e1e1e',
    keyBg: '#2c2c2c',
    keys: [
      { label: 'Frame', kind: 'button' },
      { label: 'Auto Layout', kind: 'toggle' },
      { label: 'Component', kind: 'button' },
      { label: 'Zoom', kind: 'dial' },
    ],
  },
];

function DeckSignatureHeader({ id }: { id: string }) {
  if (id === 'obs-studio') {
    return (
      <div className="sig-obs">
        <span className="sig-rec">
          <i /> REC 00:42:18
        </span>
        <div className="sig-meters">
          <span style={{ width: '74%' }} />
          <span style={{ width: '52%' }} />
        </div>
      </div>
    );
  }
  if (id === 'davinci-resolve') {
    return (
      <div className="sig-davinci">
        <span className="wheel w1" />
        <span className="wheel w2" />
        <span className="wheel w3" />
        <div className="sig-tl-line" />
      </div>
    );
  }
  if (id === 'premiere-pro') {
    return (
      <div className="sig-premiere">
        <span className="pr-badge">Pr</span>
        <div className="pr-tracks">
          <i style={{ width: '86%' }} />
          <i style={{ width: '62%', opacity: 0.65 }} />
        </div>
      </div>
    );
  }
  if (id === 'vs-code') {
    return (
      <div className="sig-vscode">
        <div className="vsc-dots">
          <i />
          <i />
          <i />
        </div>
        <span className="mm-mono">main.rs · Ln 42</span>
      </div>
    );
  }
  if (id === 'spotify-media') {
    return (
      <div className="sig-spotify">
        <span className="sp-art" />
        <div className="sp-bar">
          <i />
        </div>
        <span className="sp-play" />
      </div>
    );
  }
  return (
    <div className="sig-figma">
      <div className="fg-frame">
        <span>Frame 1280×800</span>
        <i className="h tl" />
        <i className="h tr" />
        <i className="h bl" />
        <i className="h br" />
      </div>
    </div>
  );
}

export function HorizontalDecksSection() {
  const outerRef = useRef<HTMLElement>(null);
  const trackRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const outer = outerRef.current;
    const track = trackRef.current;
    if (!outer || !track) return;

    const mq = window.matchMedia('(max-width: 780px)');
    let raf = 0;

    const update = () => {
      cancelAnimationFrame(raf);
      raf = requestAnimationFrame(() => {
        if (mq.matches) {
          track.style.transform = 'none';
          return;
        }
        const rect = outer.getBoundingClientRect();
        const total = Math.max(1, outer.offsetHeight - window.innerHeight);
        const p = Math.max(0, Math.min(1, -rect.top / total));
        const maxShift = Math.max(0, track.scrollWidth - window.innerWidth + 48);
        track.style.transform = `translate3d(${-p * maxShift}px, 0, 0)`;
      });
    };

    window.addEventListener('scroll', update, { passive: true });
    window.addEventListener('resize', update);
    update();
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener('scroll', update);
      window.removeEventListener('resize', update);
    };
  }, []);

  return (
    <section id="decks" ref={outerRef} className="reel-outer">
      <div className="reel-sticky">
        <div className="reel-head">
          <div>
            <h2>Ready-made decks. Zero cloud.</h2>
            <p>
              Each preset matches the feel of the app it controls — loaded straight from{' '}
              <span className="mm-mono">community-decks/</span>.
            </p>
            <a
              className="reel-json-btn"
              href={COMMUNITY_DECKS_URL}
              target="_blank"
              rel="noreferrer"
            >
              <span>Browse deck JSONs</span>
              <ArrowUpRight size={13} />
            </a>
          </div>
        </div>

        <div className="reel-track-viewport">
          <div ref={trackRef} className="reel-track">
            {DECK_CARDS.map((d) => (
              <article
                key={d.id}
                className="deck-id-card"
                style={
                  {
                    '--skin-accent': d.accent,
                    '--skin-bg': d.surface,
                    '--skin-key': d.keyBg,
                  } as React.CSSProperties
                }
              >
                <div className="deck-id-top">
                  <div>
                    <span className="deck-id-kicker">{d.brandTag}</span>
                    <h3>{d.name}</h3>
                  </div>
                  <span className="deck-id-cat">{d.category}</span>
                </div>

                <DeckSignatureHeader id={d.id} />

                <div className="deck-id-keys">
                  {d.keys.map((c) => (
                    <div key={c.label} className="deck-id-key">
                      <strong>{c.label}</strong>
                      <span>{c.kind}</span>
                    </div>
                  ))}
                </div>

                <div className="deck-id-foot">
                  <span className="mm-mono">{d.appMatch}</span>
                  <span>{d.controlCount} controls</span>
                </div>
              </article>
            ))}

            {/* 7th Panel: Full-width continuous scroll finale — Add your own app / deck */}
            <article className="deck-id-card deck-id-full">
              <div className="deck-full-left">
                <span className="deck-id-kicker">CUSTOM · ANY WINDOWS APP</span>
                <h3>Add your own app or deck.</h3>
                <p className="deck-full-desc">
                  Don&apos;t see your tool in the gallery? Open the built-in drag-and-drop deck editor on Windows to build button grids, rotary dials, sliders, and toggles — saved as plain JSON you can share or import anywhere.
                </p>
                <div className="deck-full-cta">
                  <a
                    className="reel-json-btn deck-json-primary"
                    href={COMMUNITY_DECKS_URL}
                    target="_blank"
                    rel="noreferrer"
                  >
                    <span>Browse community-decks/</span>
                    <ArrowUpRight size={14} />
                  </a>
                  <span className="mm-mono deck-full-meta">your-app.exe · JSON import/export</span>
                </div>
              </div>

              <div className="deck-full-right">
                <div className="deck-full-grid">
                  <div className="deck-full-item">
                    <strong>Drag &amp; drop editor</strong>
                    <span>Buttons, dials, faders &amp; toggles sized however you want.</span>
                  </div>
                  <div className="deck-full-item">
                    <strong>Auto-switch on focus</strong>
                    <span>Matches the active Windows executable automatically.</span>
                  </div>
                  <div className="deck-full-item">
                    <strong>Safe key recorder</strong>
                    <span>Records shortcuts inside the app window only.</span>
                  </div>
                  <div className="deck-full-item">
                    <strong>Approval gates</strong>
                    <span>Launch actions always ask before running anything.</span>
                  </div>
                </div>
                <div className="deck-custom-drop">
                  <Plus size={20} strokeWidth={2} />
                  <span>Drop a JSON file into community-decks/ or build from scratch</span>
                </div>
              </div>
            </article>
          </div>
        </div>
      </div>
    </section>
  );
}
