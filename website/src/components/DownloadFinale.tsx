import { useState } from "react";
import { ScrollText } from "svg-scroll-draw/react";
import {
  APP_VERSION,
  COMMUNITY_DECKS_URL,
  DOWNLOAD_ITEMS,
  FAQ_ENTRIES,
  LICENSE_URL,
  RELEASES_LATEST_URL,
  REPO_URL,
  VIGEMBUS_URL,
} from "../data/release";
import { assetUrl } from "../theme";
import { IconCheck, IconChevronDown, IconCopy, IconDownload, IconExternal } from "./Icons";

function PlatformGlyph({ id }: { id: string }) {
  if (id === "windows") {
    return (
      <svg width="26" height="26" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
        <rect x="3" y="3" width="8.2" height="8.2" rx="1.4" />
        <rect x="12.8" y="3" width="8.2" height="8.2" rx="1.4" />
        <rect x="3" y="12.8" width="8.2" height="8.2" rx="1.4" />
        <rect x="12.8" y="12.8" width="8.2" height="8.2" rx="1.4" />
      </svg>
    );
  }
  if (id === "android") {
    return (
      <svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
        <rect x="6" y="3" width="12" height="18" rx="3" />
        <line x1="10" y1="17.5" x2="14" y2="17.5" />
      </svg>
    );
  }
  if (id === "blender") {
    return (
      <svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
        <circle cx="13" cy="13" r="6" />
        <circle cx="13" cy="13" r="2.2" fill="currentColor" stroke="none" />
        <line x1="5" y1="9" x2="10" y2="9" strokeLinecap="round" />
        <line x1="7" y1="5.5" x2="11.5" y2="7.5" strokeLinecap="round" />
      </svg>
    );
  }
  return (
    <svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <rect x="3" y="7" width="18" height="10" rx="5" />
      <line x1="8" y1="10" x2="8" y2="14" />
      <line x1="6" y1="12" x2="10" y2="12" />
      <circle cx="16" cy="11" r="0.8" fill="currentColor" stroke="none" />
      <circle cx="18" cy="13" r="0.8" fill="currentColor" stroke="none" />
    </svg>
  );
}

export function DownloadFinale() {
  const [copiedId, setCopiedId] = useState<string | null>(null);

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
    <section id="download" className="finale-band" data-dark-band="true">
      <div className="finale-spot" aria-hidden="true" />
      <div className="wrap finale-inner">
        <div className="finale-hero">
          <ScrollText
            as="h2"
            className="display-xl"
            split="words"
            stagger={0.05}
            easing="ease-out"
            from={{ opacity: 0.2, y: 20 }}
            trigger={{ start: "top 90%", end: "center 58%" }}
            once
          >
            Your desk is already in your pocket.
          </ScrollText>
          <p>
            Free, open-source, and signed for {APP_VERSION}. Download both apps, scan the
            QR code once, and take control of your Windows PC in under five minutes.
          </p>
        </div>

        {/* Tactile Dimensional Download Cards */}
        <div className="dl-cards-grid">
          {DOWNLOAD_ITEMS.map((item) => (
            <article key={item.id} className={`dl-card ${item.id === "windows" ? "is-featured" : ""}`}>
              <div className="dl-card-head">
                <div className="dl-icon-box">
                  <PlatformGlyph id={item.id} />
                </div>
                <div className="dl-chips">
                  <span className="mono">{item.size}</span>
                  <span>{item.licenseNote}</span>
                </div>
              </div>

              <div>
                <h3>{item.platform}</h3>
                <span className="dl-req">{item.requirement}</span>
                <p>{item.note}</p>
              </div>

              <div className="dl-hash-pill">
                <span className="mono">{item.sha256.slice(0, 18)}…{item.sha256.slice(-8)}</span>
                <button
                  type="button"
                  onClick={() => void copySha(item.id, item.sha256)}
                  aria-label={`Copy SHA-256 for ${item.fileName}`}
                >
                  {copiedId === item.id ? <IconCheck size={14} /> : <IconCopy size={14} />}
                  <span>{copiedId === item.id ? "Copied" : "SHA-256"}</span>
                </button>
              </div>

              <a
                className={`pill-btn ${item.id === "windows" ? "pill-btn-accent" : "pill-btn-light"}`}
                href={item.url}
                target="_blank"
                rel="noreferrer"
                style={{ width: "100%" }}
              >
                <IconDownload size={15} />
                <span>{item.id === "windows" ? "Download Windows Installer" : `Download ${item.platform.split(" ")[0]}`}</span>
              </a>
            </article>
          ))}
        </div>

        {/* Optional Gamepad Driver Banner */}
        <div className="vigem-strip">
          <div style={{ display: "flex", alignItems: "center", gap: 14 }}>
            <div className="dl-icon-box sm">
              <PlatformGlyph id="gamepad" />
            </div>
            <div>
              <strong>Using Xbox 360 Gamepad? Install ViGEmBus v1.22.0 separately.</strong>
              <span>Touch Deck never bundles kernel drivers. Microsoft-signed upstream release works on Windows 10/11.</span>
            </div>
          </div>
          <a className="pill-btn pill-btn-ghost-light pill-btn-sm" href={VIGEMBUS_URL} target="_blank" rel="noreferrer">
            <span>Open ViGEmBus</span>
            <IconExternal size={13} />
          </a>
        </div>

        {/* Security & FAQ Split */}
        <div className="finale-subgrid">
          <div className="security-card">
            <h3>Built for trust &amp; safety</h3>
            <ul className="trust-items">
              <li>
                <strong>2-minute single-use QR pairing</strong>
                <span>Encrypted TLS 1.3 with a matching 6-digit verification code.</span>
              </li>
              <li>
                <strong>No stuck keys, ever</strong>
                <span>Releases every held key, click, pen tip, and stick after 1.5 s or Ctrl+Alt+Shift+P.</span>
              </li>
              <li>
                <strong>Protected private keys</strong>
                <span>Stored in Windows DPAPI and AndroidKeyStore AES-256-GCM.</span>
              </li>
              <li>
                <strong>Zero hidden commands or logs</strong>
                <span>Typed text, clipboard, and drawing strokes are never logged or sent online.</span>
              </li>
            </ul>
          </div>

          <div>
            <h3>Honest limits &amp; questions</h3>
            <div className="faq-cards">
              {FAQ_ENTRIES.map((f) => (
                <details key={f.q} className="faq-card">
                  <summary>
                    <span>{f.q}</span>
                    <span className="faq-chev"><IconChevronDown size={16} /></span>
                  </summary>
                  <p>{f.a}</p>
                </details>
              ))}
            </div>
          </div>
        </div>

        {/* Sculpted Footer with subtle watermark */}
        <footer className="luxe-footer">
          <div className="footer-top-row">
            <div>
              <img src={assetUrl("brand/lockup-dark.svg")} alt="Touch Deck" />
              <p>Local Wi-Fi controller for Windows 10/11 &amp; Android 10+. Zero cloud, zero accounts.</p>
            </div>
            <div className="foot-cols">
              <div>
                <strong>Product</strong>
                <a href="#architecture">How it works</a>
                <a href="#studio">Controllers</a>
                <a href="#decks">Decks</a>
                <a href="#beam">File sharing</a>
              </div>
              <div>
                <strong>Project</strong>
                <a href={RELEASES_LATEST_URL} target="_blank" rel="noreferrer">Releases ({APP_VERSION})</a>
                <a href={REPO_URL} target="_blank" rel="noreferrer">GitHub Source</a>
                <a href={COMMUNITY_DECKS_URL} target="_blank" rel="noreferrer">Community Decks</a>
                <a href={LICENSE_URL} target="_blank" rel="noreferrer">MIT License</a>
              </div>
            </div>
          </div>

          <div className="footer-watermark" aria-hidden="true">Touch Deck</div>

          <div className="foot-bottom">
            <span>MIT License — Copyright (c) 2026 Dhruv Gondaliya.</span>
            <span>Blender 5.2 add-on in blender-addon/ licensed under GPL-3.0-or-later.</span>
          </div>
        </footer>
      </div>
    </section>
  );
}
