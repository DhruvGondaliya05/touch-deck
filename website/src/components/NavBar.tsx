import { useEffect, useState } from "react";
import { assetUrl } from "../theme";
import { IconClose, IconDownload, IconMenu } from "./Icons";

export function NavBar() {
  const [scrolled, setScrolled] = useState(false);
  const [onDark, setOnDark] = useState(false);
  const [open, setOpen] = useState(false);

  useEffect(() => {
    const update = () => {
      setScrolled(window.scrollY > 36);
      const darkSections = document.querySelectorAll<HTMLElement>("[data-dark-band='true']");
      const probeY = 44;
      let insideDark = false;
      darkSections.forEach((sec) => {
        const r = sec.getBoundingClientRect();
        if (r.top <= probeY && r.bottom >= probeY) insideDark = true;
      });
      setOnDark(insideDark);
    };
    update();
    window.addEventListener("scroll", update, { passive: true });
    window.addEventListener("resize", update);
    return () => {
      window.removeEventListener("scroll", update);
      window.removeEventListener("resize", update);
    };
  }, []);

  return (
    <>
      <header
        className={`morph-nav ${scrolled ? "is-pill" : "is-full"} ${onDark ? "on-dark" : ""}`}
      >
        <div className="morph-nav-inner">
          <a href="#top" className="nav-brand" aria-label="Touch Deck home">
            <img
              src={assetUrl(onDark ? "brand/lockup-dark.svg" : "brand/lockup-light.svg")}
              alt="Touch Deck"
            />
          </a>

          <nav className="nav-links" aria-label="Primary">
            <a href="#architecture">How it works</a>
            <a href="#studio">Controllers</a>
            <a href="#decks">Decks</a>
            <a href="#beam">File sharing</a>
            <a href="#download">Download</a>
          </nav>

          <div style={{ display: "flex", alignItems: "center", gap: 6 }}>
            <a
              href="#download"
              className={`pill-btn nav-cta-btn ${onDark ? "pill-btn-light" : "pill-btn-primary"}`}
            >
              <IconDownload size={14} />
              <span>Get v2.0.0</span>
            </a>
            <button
              type="button"
              className="nav-burger"
              aria-label={open ? "Close menu" : "Open menu"}
              aria-expanded={open}
              onClick={() => setOpen((v) => !v)}
            >
              {open ? <IconClose size={17} /> : <IconMenu size={17} />}
            </button>
          </div>
        </div>
      </header>

      {open && (
        <nav className="nav-mobile-panel" aria-label="Mobile menu">
          <a href="#architecture" onClick={() => setOpen(false)}>How it works</a>
          <a href="#studio" onClick={() => setOpen(false)}>Controllers</a>
          <a href="#decks" onClick={() => setOpen(false)}>Decks</a>
          <a href="#beam" onClick={() => setOpen(false)}>File sharing</a>
          <a href="#download" onClick={() => setOpen(false)}>Download v2.0.0</a>
        </nav>
      )}
    </>
  );
}
