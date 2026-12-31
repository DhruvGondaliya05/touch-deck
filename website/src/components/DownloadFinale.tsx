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
      <div className="wrap">
        <div className="finale-hero">
          <ScrollText
            as="h2"
            className="display-xl"
            split="words"
            stagger={0.06}
            easing="ease-out"
            from={{ opacity: 0.16, y: 24 }}
            trigger={{ start: "top 88%", end: "center 55%" }}
            once
          >
            Your desk is already in your pocket.
          </ScrollText>
          <p>
            Download Touch Deck {APP_VERSION} for Windows 10/11 and Android 10+. Every file
            includes its verified SHA-256 checksum. No account, no subscription, zero cloud.
          </p>
        </div>

        <div className="dl-table">
          {DOWNLOAD_ITEMS.map((item) => (
            <div key={item.id} className="dl-item">
              <div>
                <h3>{item.platform}</h3>
                <p>
                  {item.requirement} · <span className="mono">{item.fileName}</span> ·{" "}
                  <span className="mono">{item.size}</span> · {item.licenseNote}
                </p>
                <p style={{ marginTop: 6 }}>{item.note}</p>
              </div>
              <div className="dl-sha">SHA-256: {item.sha256}</div>
              <div className="dl-btns">
                <a
                  className={`pill-btn ${item.id === "windows" ? "pill-btn-accent" : "pill-btn-light"}`}
                  href={item.url}
                  target="_blank"
                  rel="noreferrer"
                >
                  <IconDownload size={15} />
                  <span>{item.id === "windows" ? "Download on GitHub" : "Download"}</span>
                </a>
                <button
                  type="button"
                  className="pill-btn pill-btn-ghost-light pill-btn-sm"
                  onClick={() => void copySha(item.id, item.sha256)}
                >
                  {copiedId === item.id ? <IconCheck size={14} /> : <IconCopy size={14} />}
                  <span>{copiedId === item.id ? "Copied" : "Copy SHA-256"}</span>
                </button>
              </div>
            </div>
          ))}

          <div className="dl-item">
            <div>
              <h3>ViGEmBus v1.22.0 (Optional Gamepad driver)</h3>
              <p>
                Only needed if you use the Xbox 360 Gamepad tab. Never bundled or silently
                installed by Touch Deck — grab the Microsoft-signed release directly upstream.
              </p>
            </div>
            <div className="dl-sha">Archived upstream, still signed on Windows 10/11</div>
            <div className="dl-btns">
              <a className="pill-btn pill-btn-ghost-light" href={VIGEMBUS_URL} target="_blank" rel="noreferrer">
                <span>Open ViGEmBus</span>
                <IconExternal size={14} />
              </a>
            </div>
          </div>
        </div>

        <div className="finale-subgrid">
          <div>
            <h3>Security &amp; 3-step pairing</h3>
            <ul className="dark-list">
              <li>
                <strong>1. Install on Windows &amp; Android</strong>
                Setup adds one local-subnet firewall rule on UDP 47830 and removes it cleanly on uninstall.
              </li>
              <li>
                <strong>2. Scan the 2-minute QR code</strong>
                Single-use token with TLS 1.3 certificate pinning and a matching 6-digit code.
              </li>
              <li>
                <strong>3. Hardware-backed keys &amp; stuck-key safety</strong>
                Windows DPAPI, AndroidKeyStore AES-256-GCM, and automatic release of held inputs after 1.5 s or Ctrl+Alt+Shift+P.
              </li>
              <li>
                <strong>Zero arbitrary commands</strong>
                No message can execute shell commands, and typed text or clipboard contents are never logged.
              </li>
            </ul>
          </div>

          <div>
            <h3>Honest limits &amp; FAQ</h3>
            <div className="faq-dark">
              {FAQ_ENTRIES.map((f) => (
                <details key={f.q}>
                  <summary>
                    <span>{f.q}</span>
                    <IconChevronDown size={16} />
                  </summary>
                  <p>{f.a}</p>
                </details>
              ))}
            </div>
          </div>
        </div>

        <footer className="site-foot">
          <div>
            <img src={assetUrl("brand/lockup-dark.svg")} alt="Touch Deck" />
            <p style={{ margin: 0, maxWidth: "42ch", fontSize: 13.5, color: "var(--stage-muted)" }}>
              Fast local Wi-Fi controller for Windows 10/11 and Android 10+.
            </p>
          </div>
          <div className="foot-links">
            <a href={RELEASES_LATEST_URL} target="_blank" rel="noreferrer">Releases ({APP_VERSION})</a>
            <a href={REPO_URL} target="_blank" rel="noreferrer">GitHub</a>
            <a href={COMMUNITY_DECKS_URL} target="_blank" rel="noreferrer">Community Decks</a>
            <a href={`${REPO_URL}/tree/main/docs/learn`} target="_blank" rel="noreferrer">Docs</a>
            <a href={LICENSE_URL} target="_blank" rel="noreferrer">MIT License</a>
          </div>
        </footer>

        <div className="foot-bottom">
          <span>MIT License — Copyright (c) 2026 Dhruv Gondaliya.</span>
          <span>Blender 5.2 extension in blender-addon/ licensed under GPL-3.0-or-later.</span>
        </div>
      </div>
    </section>
  );
}
