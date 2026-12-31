import {
  APP_VERSION,
  COMMUNITY_DECKS_URL,
  LICENSE_URL,
  RELEASES_LATEST_URL,
  REPO_URL,
} from "../data/release";
import { type ThemeMode, assetUrl } from "../theme";

export function Footer({ mode }: { mode: ThemeMode }) {
  const logoSrc = assetUrl(
    mode === "dark" ? "brand/lockup-dark.svg" : "brand/lockup-light.svg"
  );

  return (
    <footer className="site-footer">
      <div className="container">
        <div className="footer-inner">
          <div className="footer-brand">
            <img src={logoSrc} alt="Touch Deck" />
            <p>
              Fast, local Wi-Fi controller turning an Android phone into a tactile studio
              surface for Windows 10/11. Zero cloud, zero accounts, zero analytics.
            </p>
          </div>

          <div className="footer-links">
            <a href={RELEASES_LATEST_URL} target="_blank" rel="noreferrer">
              Releases ({APP_VERSION})
            </a>
            <a href={REPO_URL} target="_blank" rel="noreferrer">
              Source on GitHub
            </a>
            <a href={COMMUNITY_DECKS_URL} target="_blank" rel="noreferrer">
              Community Decks
            </a>
            <a href={`${REPO_URL}/tree/main/docs/learn`} target="_blank" rel="noreferrer">
              Docs
            </a>
            <a href={LICENSE_URL} target="_blank" rel="noreferrer">
              MIT License
            </a>
          </div>
        </div>

        <div className="footer-legal">
          <span>MIT License — Copyright (c) 2026 Dhruv Gondaliya.</span>
          <span>Blender 5.2 add-on in blender-addon/ licensed under GPL-3.0-or-later.</span>
        </div>
      </div>
    </footer>
  );
}
