import { useEffect, useState } from 'react';
import Lenis from 'lenis';
import {
  ArrowUpRight,
  Check,
  Copy,
  Download,
  Monitor,
  Smartphone,
  Box,
} from 'lucide-react';
import { SETUP_STEPS } from '../shared/touchDeckData';
import {
  APP_VERSION,
  COMMUNITY_DECKS_URL,
  DOWNLOAD_ITEMS,
  LICENSE_URL,
  MEASURED_METRICS,
  RELEASES_LATEST_URL,
  REPO_URL,
  VIGEMBUS_URL,
} from './releaseData';
import { AsciiTerrainCanvas } from './AsciiTerrainCanvas';
import { AsciiWordmark } from './AsciiWordmark';
import { HeroPlayground } from './HeroPlayground';
import { ExplodedLayersSection } from './ExplodedLayersSection';
import { PlaygroundSection } from './PlaygroundSection';
import { HorizontalDecksSection } from './HorizontalDecksSection';
import { FileTransferSection } from './FileTransferSection';
import { FaqChatSection } from './FaqChatSection';
import {
  AsciiRibbon,
  BlurReveal,
  SpotlightCard,
} from './MotionPrimitives';
import { DEFAULT_TWEAKS } from './tweaksConfig';
import './styles.css';

export function App() {
  const tweaks = DEFAULT_TWEAKS;
  const [navCompact, setNavCompact] = useState(false);
  const [scrollPct, setScrollPct] = useState(0);
  const [copiedId, setCopiedId] = useState<string | null>(null);

  // Morphing navbar + top scroll progress bar
  useEffect(() => {
    const onScroll = () => {
      const y = window.scrollY;
      setNavCompact(y > 48);
      const docH = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
      setScrollPct(Math.max(0, Math.min(1, y / docH)));
    };
    window.addEventListener('scroll', onScroll, { passive: true });
    onScroll();
    return () => window.removeEventListener('scroll', onScroll);
  }, []);

  // Silky-smooth Lenis inertia scrolling
  useEffect(() => {
    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (reduced) return;

    const lenis = new Lenis({
      duration: 1.05,
      smoothWheel: true,
      wheelMultiplier: 0.95,
    });

    let rafId = 0;
    const raf = (time: number) => {
      lenis.raf(time);
      rafId = requestAnimationFrame(raf);
    };
    rafId = requestAnimationFrame(raf);

    return () => {
      cancelAnimationFrame(rafId);
      lenis.destroy();
    };
  }, []);

  // Apply live tweaks straight to document CSS variables
  useEffect(() => {
    const root = document.documentElement;
    root.setAttribute('data-theme', tweaks.theme);
    root.style.setProperty('--font-display', tweaks.displayFont);
    root.style.setProperty('--font-body', tweaks.bodyFont);
    root.style.setProperty('--font-mono', tweaks.monoFont);
    root.style.setProperty('--radius', `${tweaks.radius}px`);
    root.style.setProperty('--grid-opacity', String(tweaks.gridOpacity));
  }, [tweaks]);

  const copySha = async (id: string, sha: string) => {
    try {
      await navigator.clipboard.writeText(sha);
      setCopiedId(id);
      window.setTimeout(() => setCopiedId((cur) => (cur === id ? null : cur)), 2000);
    } catch {
      setCopiedId(null);
    }
  };

  return (
    <div className="mm-shell">
      <div
        className="mm-scroll-progress"
        style={{ transform: `scaleX(${scrollPct})` }}
        aria-hidden="true"
      />
      <div className={`mm-nav-wrap ${navCompact ? 'is-compact' : ''}`}>
        <header className="mm-nav">
          <a className="mm-logo" href="#top" aria-label="Touch Deck home">
            <img src={`${import.meta.env.BASE_URL}brand/symbol-dark.svg`} alt="" />
            <span className="mm-logo-text">Touch Deck</span>
          </a>

          <nav className="mm-links" aria-label="Primary">
            <a href="#trackpad">Trackpad</a>
            <a href="#playground">Studio</a>
            <a href="#decks">Decks</a>
            <a href="#download">Download</a>
          </nav>

          <a className="mm-nav-cta" href="#download">
            Download {APP_VERSION}
          </a>
        </header>
      </div>

      <main id="top">
        {/* Section 1: Clean, calm Hero with 42% live ASCII art */}
        <section className="mm-hero">
          <div className="mm-hero-inner">
            <BlurReveal>
              <div className="mm-badge-pair">
                <span className="mm-badge solid">UDP 47830 · mTLS</span>
                <span className="mm-badge soft">Zero cloud · MIT</span>
              </div>
              <h1 className="mm-headline">
                Your phone, built <span>for your desk.</span>
              </h1>
              <p className="mm-sub">
                Turn any Android 10+ phone into a low-latency local Wi-Fi controller for Windows 10 and 11.
              </p>
              <div className="mm-hero-actions">
                <a className="mm-split-cta mm-fill-btn" href="#download">
                  <span className="mm-split-label">
                    Download {APP_VERSION}
                  </span>
                  <span className="mm-split-arrow" aria-hidden="true">
                    <ArrowUpRight size={17} strokeWidth={2.2} />
                  </span>
                </a>
              </div>
            </BlurReveal>
          </div>

          <AsciiTerrainCanvas
            theme={tweaks.theme}
            density={tweaks.asciiDensity}
            speed={tweaks.asciiSpeed}
            monoFont={tweaks.monoFont}
          />
        </section>

        <AsciiRibbon
          theme={tweaks.theme}
          speed={tweaks.asciiSpeed}
          monoFont={tweaks.monoFont}
          label="01 · ARCHITECTURE"
        />

        {/* Section 2: Iconic 3-Layer Scroll-Driven Isometric Stack */}
        <ExplodedLayersSection />

        <AsciiRibbon
          theme={tweaks.theme}
          speed={tweaks.asciiSpeed}
          monoFont={tweaks.monoFont}
          label="02 · LIVE TRACKPAD DEMO"
        />

        {/* Section 2: Dedicated Smooth 120Hz Phone -> Desktop Trackpad Demo */}
        <section id="trackpad" className="mm-demo-wrap">
          <div className="mm-inner">
            <BlurReveal>
              <div className="mm-sec-head">
                <h2>
                  Steer your desk. <span>Right from the pad.</span>
                </h2>
                <p>
                  Slide or tap inside the phone trackpad to move the Windows cursor across desktop tiles, toggle media, and adjust volume.
                </p>
              </div>
            </BlurReveal>
            <BlurReveal delay={0.08}>
              <HeroPlayground />
            </BlurReveal>
          </div>
        </section>

        <AsciiRibbon
          theme={tweaks.theme}
          speed={tweaks.asciiSpeed}
          monoFont={tweaks.monoFont}
          label="03 · INTERACTIVE STUDIO"
        />

        {/* Section 3: Dedicated Playful Studio Playground */}
        <PlaygroundSection />

        {/* Section 4: Sticky Horizontal Scroll Custom Decks (6 Unique Interactive App Decks) */}
        <HorizontalDecksSection />

        <AsciiRibbon
          theme={tweaks.theme}
          speed={tweaks.asciiSpeed}
          monoFont={tweaks.monoFont}
          label="04 · MEASURED LATENCY"
        />

        {/* Section 5: File & Clipboard Transfer (matching reference bridge) */}
        <FileTransferSection />

        <AsciiRibbon
          theme={tweaks.theme}
          speed={tweaks.asciiSpeed}
          monoFont={tweaks.monoFont}
          label="05 · MEASURED LATENCY"
        />

        {/* Section 6: Measured Speed */}
        <section id="speed" className="mm-section">
          <div className="mm-inner">
            <BlurReveal>
              <div className="mm-sec-head">
                <h2>
                  Measured local speed. <span>Not guesses.</span>
                </h2>
                <p>
                  Real benchmarks from 5 GHz Wi-Fi and loopback tests. Stream D caps bulk file transfers so the trackpad never stutters.
                </p>
              </div>
            </BlurReveal>

            <div className="mm-metrics">
              {MEASURED_METRICS.map((m, idx) => (
                <BlurReveal key={m.label} delay={idx * 0.05}>
                  <SpotlightCard className="mm-metric">
                    <strong>{m.value}</strong>
                    <h3>{m.label}</h3>
                    <p>{m.context}</p>
                  </SpotlightCard>
                </BlurReveal>
              ))}
            </div>
          </div>
        </section>

        {/* Section 7: 3-Column Download Cards */}
        <section id="download" className="mm-section">
          <div className="mm-inner">
            <BlurReveal>
              <div className="dl-head">
                <h2>Download {APP_VERSION}</h2>
                <p>
                  Free, open-source, and signed for {APP_VERSION}. Download both apps, scan the QR code once, and take control of your Windows PC in under five minutes.
                </p>
              </div>
            </BlurReveal>

            <div className="dl-cards">
              {DOWNLOAD_ITEMS.map((item, idx) => {
                const Icon = idx === 0 ? Monitor : idx === 1 ? Smartphone : Box;
                const shortSha = `${item.sha256.slice(0, 18)}...${item.sha256.slice(-8)}`;
                const btnLabel =
                  idx === 0
                    ? 'Download Windows Installer'
                    : idx === 1
                      ? 'Download Android'
                      : 'Download Blender';
                return (
                  <article
                    key={item.id}
                    className={`dl-card-v2 ${idx === 0 ? 'is-primary' : ''}`}
                  >
                    <div className="dl-card-top">
                      <span className="dl-card-icon">
                        <Icon size={18} strokeWidth={1.9} />
                      </span>
                      <div className="dl-card-pills">
                        <span>{item.size}</span>
                        <span>{item.licenseNote}</span>
                      </div>
                    </div>

                    <h3>{item.platform}</h3>
                    <span className="dl-card-req">{item.requirement}</span>
                    <p>{item.note}</p>

                    <div className="dl-sha-box">
                      <code className="mm-mono">{shortSha}</code>
                      <button
                        type="button"
                        onClick={() => void copySha(item.id, item.sha256)}
                      >
                        {copiedId === item.id ? <Check size={12} /> : <Copy size={12} />}
                        <span>{copiedId === item.id ? 'Copied' : 'SHA-256'}</span>
                      </button>
                    </div>

                    <a
                      className={`dl-card-btn ${idx === 0 ? 'is-blue' : 'is-white'}`}
                      href={item.url}
                      target="_blank"
                      rel="noreferrer"
                    >
                      <Download size={14} strokeWidth={2.2} />
                      <span>{btnLabel}</span>
                    </a>
                  </article>
                );
              })}
            </div>

            <div className="dl-vigem-bar">
              <span>
                Using Xbox 360 Gamepad? Install Microsoft-signed ViGEmBus v1.22.0 separately.
              </span>
              <a href={VIGEMBUS_URL} target="_blank" rel="noreferrer">
                Open ViGEmBus <ArrowUpRight size={13} />
              </a>
            </div>
          </div>
        </section>

        <AsciiRibbon
          theme={tweaks.theme}
          speed={tweaks.asciiSpeed}
          monoFont={tweaks.monoFont}
          label="06 · THREE-STEP PAIRING"
        />

        {/* Section 7: Dedicated Three-Step Pairing */}
        <section id="pairing" className="mm-section">
          <div className="mm-inner">
            <BlurReveal>
              <div className="mm-sec-head">
                <h2>
                  Three-step pairing. <span>Zero relays.</span>
                </h2>
                <p>
                  Pair once over your home Wi-Fi network. Reconnect automatically next time without scanning another QR code.
                </p>
              </div>
            </BlurReveal>
            <div className="mm-pairing-grid">
              {SETUP_STEPS.map((s) => (
                <SpotlightCard key={s.step} className="mm-step-card">
                  <span>{s.step} · {s.file}</span>
                  <h3>{s.title}</h3>
                  <p>{s.detail}</p>
                </SpotlightCard>
              ))}
            </div>
          </div>
        </section>

        <AsciiRibbon
          theme={tweaks.theme}
          speed={tweaks.asciiSpeed}
          monoFont={tweaks.monoFont}
          label="07 · FAQ"
        />

        {/* Section 8: Dedicated RareUI Inline Chat FAQ */}
        <section id="faq" className="mm-section">
          <div className="mm-inner" style={{ maxWidth: 820 }}>
            <BlurReveal>
              <div className="mm-sec-head">
                <h2>
                  Questions, <span>answered.</span>
                </h2>
                <p>Tap any question below to open the straight answer inline.</p>
              </div>
            </BlurReveal>
            <FaqChatSection />
          </div>
        </section>
      </main>

      {/* Rich multi-column Footer + Animated ASCII "Touch Deck" Wordmark */}
      <footer className="mm-footer-pro">
        <div className="mm-footer-grid">
          <div className="mm-footer-brand-col">
            <a className="mm-footer-logo" href="#top">
              <img src={`${import.meta.env.BASE_URL}brand/symbol-dark.svg`} alt="" />
              <span>Touch Deck</span>
            </a>
            <p>
              Low-latency local Wi-Fi controller for Windows 10/11 and Android 10+.
            </p>
            <a
              className="mm-footer-gh-btn"
              href={REPO_URL}
              target="_blank"
              rel="noreferrer"
            >
              View on GitHub <ArrowUpRight size={13} />
            </a>
            <span className="mm-footer-status mm-mono">
              <i /> UDP 47830 · {APP_VERSION} ready
            </span>
          </div>

          <div className="mm-footer-cols">
            <div>
              <h4>Product</h4>
              <a href="#architecture">Architecture</a>
              <a href="#trackpad">Trackpad</a>
              <a href="#playground">Drawing Tablet</a>
              <a href="#playground">Blender 5.2</a>
              <a href="#playground">Gamepad</a>
              <a href="#decks">Custom Decks</a>
            </div>
            <div>
              <h4>Downloads</h4>
              <a href="#download">Windows Installer</a>
              <a href="#download">Android APK</a>
              <a href="#download">Blender Add-on</a>
              <a href={VIGEMBUS_URL} target="_blank" rel="noreferrer">ViGEmBus</a>
            </div>
            <div>
              <h4>Resources</h4>
              <a href="#transfer">File Transfer</a>
              <a href="#speed">Benchmarks</a>
              <a href="#pairing">3-Step Pairing</a>
              <a href="#faq">FAQ</a>
              <a href={COMMUNITY_DECKS_URL} target="_blank" rel="noreferrer">Deck JSONs</a>
            </div>
            <div>
              <h4>Legal</h4>
              <a href={LICENSE_URL} target="_blank" rel="noreferrer">MIT License</a>
              <a href={RELEASES_LATEST_URL} target="_blank" rel="noreferrer">Releases</a>
              <a href={REPO_URL} target="_blank" rel="noreferrer">Source Code</a>
            </div>
          </div>
        </div>

        <AsciiWordmark theme={tweaks.theme} monoFont={tweaks.monoFont} />

        <div className="mm-footer-legal">
          <span>
            Touch Deck runs locally over encrypted QUIC mTLS. No cloud relay, no accounts, no telemetry.
          </span>
          <span>© 2026 Dhruv Gondaliya · MIT / GPL-3.0-or-later</span>
        </div>
      </footer>
    </div>
  );
}
