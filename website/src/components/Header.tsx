import { useEffect, useRef, useState } from "react";
import { THEME_LIST, type ThemeMode, type ThemePackId, assetUrl } from "../theme";
import { IconClose, IconDownload, IconMenu } from "./Icons";

interface HeaderProps {
  pack: ThemePackId;
  mode: ThemeMode;
  onChangeTheme: (pack: ThemePackId, mode: ThemeMode) => void;
}

export function Header({ pack, mode, onChangeTheme }: HeaderProps) {
  const [popoverOpen, setPopoverOpen] = useState(false);
  const [drawerOpen, setDrawerOpen] = useState(false);
  const popRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!popoverOpen) return;
    const onDown = (e: MouseEvent) => {
      if (popRef.current && !popRef.current.contains(e.target as Node)) {
        setPopoverOpen(false);
      }
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") setPopoverOpen(false);
    };
    window.addEventListener("mousedown", onDown);
    window.addEventListener("keydown", onKey);
    return () => {
      window.removeEventListener("mousedown", onDown);
      window.removeEventListener("keydown", onKey);
    };
  }, [popoverOpen]);

  const logoSrc = assetUrl(
    mode === "dark" ? "brand/lockup-dark.svg" : "brand/lockup-light.svg"
  );
  const currentMeta = THEME_LIST.find((t) => t.id === pack) ?? THEME_LIST[0];

  return (
    <>
      <header className="site-header">
        <div className="container header-inner">
          <a className="brand-link" href="#top" aria-label="Touch Deck home">
            <img src={logoSrc} alt="Touch Deck" />
          </a>

          <nav className="desktop-nav" aria-label="Primary">
            <a className="nav-link" href="#controllers">Controllers</a>
            <a className="nav-link" href="#speed">Speed &amp; privacy</a>
            <a className="nav-link" href="#decks">Decks</a>
            <a className="nav-link" href="#themes">Themes</a>
            <a className="nav-link" href="#download">Download</a>
          </nav>

          <div className="header-actions" ref={popRef}>
            <button
              type="button"
              className="theme-trigger"
              aria-expanded={popoverOpen}
              aria-label={`Switch theme (current: ${currentMeta.name}, ${mode})`}
              onClick={() => setPopoverOpen((v) => !v)}
            >
              <span className="theme-dot-mini" />
              <span>{currentMeta.name.split(" ")[0]}</span>
            </button>

            {popoverOpen && (
              <div className="theme-popover" role="dialog" aria-label="Theme picker">
                <div className="popover-head">
                  <span>Appearance</span>
                  <div className="mode-switch" role="group" aria-label="Light or dark mode">
                    <button
                      type="button"
                      className={mode === "dark" ? "active" : ""}
                      onClick={() => onChangeTheme(pack, "dark")}
                    >
                      Dark
                    </button>
                    <button
                      type="button"
                      className={mode === "light" ? "active" : ""}
                      onClick={() => onChangeTheme(pack, "light")}
                    >
                      Light
                    </button>
                  </div>
                </div>
                <div className="popover-swatches">
                  {THEME_LIST.map((t) => (
                    <button
                      key={t.id}
                      type="button"
                      className={`swatch-chip ${pack === t.id ? "active" : ""}`}
                      onClick={() => onChangeTheme(t.id, mode)}
                    >
                      <span
                        className="swatch-dot"
                        style={{
                          background: mode === "dark" ? t.darkSwatch : t.lightSwatch,
                        }}
                      />
                      <span>{t.name.split(" ")[0]}</span>
                    </button>
                  ))}
                </div>
              </div>
            )}

            <a className="btn btn-signal btn-sm header-cta" href="#download">
              <IconDownload size={14} />
              <span>Download v2.0</span>
            </a>

            <button
              type="button"
              className="mobile-menu-btn"
              aria-expanded={drawerOpen}
              aria-label={drawerOpen ? "Close menu" : "Open menu"}
              onClick={() => setDrawerOpen((v) => !v)}
            >
              {drawerOpen ? <IconClose /> : <IconMenu />}
            </button>
          </div>
        </div>
      </header>

      {drawerOpen && (
        <nav className="mobile-drawer" aria-label="Mobile menu">
          <a href="#controllers" onClick={() => setDrawerOpen(false)}>Controllers</a>
          <a href="#speed" onClick={() => setDrawerOpen(false)}>Speed &amp; privacy</a>
          <a href="#decks" onClick={() => setDrawerOpen(false)}>Decks</a>
          <a href="#themes" onClick={() => setDrawerOpen(false)}>Themes</a>
          <a href="#download" onClick={() => setDrawerOpen(false)}>Download v2.0.0</a>
        </nav>
      )}
    </>
  );
}
