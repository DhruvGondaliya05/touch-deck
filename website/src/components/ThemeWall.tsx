import { THEME_LIST, type ThemeMode, type ThemePackId } from "../theme";
import { DialGlyph, PadMotifOverlay, dialForTheme, motifForTheme } from "./PadAndDial";

interface ThemeWallProps {
  pack: ThemePackId;
  mode: ThemeMode;
  onChangeTheme: (pack: ThemePackId, mode: ThemeMode) => void;
}

export function ThemeWall({ pack, mode, onChangeTheme }: ThemeWallProps) {
  return (
    <section id="themes" className="band">
      <div className="container">
        <div className="theme-wall-head">
          <div>
            <h2 className="section-heading">Six studio themes. Identical muscle memory.</h2>
            <p className="section-lead">
              Click any plate below to switch this entire website live—and see the same six
              palettes that ship inside both the Windows app and Android app. Every button
              keeps its exact position so your fingers never have to relearn a layout.
            </p>
          </div>

          <div className="mode-switch" role="group" aria-label="Dark or light theme mode">
            <button
              type="button"
              className={mode === "dark" ? "active" : ""}
              onClick={() => onChangeTheme(pack, "dark")}
            >
              Dark mode
            </button>
            <button
              type="button"
              className={mode === "light" ? "active" : ""}
              onClick={() => onChangeTheme(pack, "light")}
            >
              Light mode
            </button>
          </div>
        </div>

        <div className="theme-wall-grid">
          {THEME_LIST.map((t) => {
            const active = pack === t.id;
            const swatch = mode === "dark" ? t.darkSwatch : t.lightSwatch;
            return (
              <button
                key={t.id}
                type="button"
                className={`theme-plate ${active ? "active" : ""}`}
                onClick={() => onChangeTheme(t.id, mode)}
              >
                <div
                  className="theme-plate-visual"
                  data-theme-pack={t.id}
                  data-mode={mode}
                >
                  <div
                    className="theme-plate-pad pad-motif-surface"
                    data-motif={motifForTheme(t.id)}
                  >
                    <PadMotifOverlay motif={motifForTheme(t.id)} />
                  </div>
                  <div style={{ display: "flex", justifyContent: "center" }}>
                    <DialGlyph kind={dialForTheme(t.id)} value={64} size={66} />
                  </div>
                </div>

                <div className="theme-plate-meta">
                  <div className="theme-plate-title-row">
                    <span className="theme-plate-title">{t.name}</span>
                    <span
                      className="swatch-dot"
                      style={{ background: swatch }}
                      aria-hidden="true"
                    />
                  </div>
                  <span className="theme-plate-sub">
                    {t.signalName} · {t.padMotifLabel} · {t.dialLabel}
                  </span>
                  <span className="theme-plate-sub">{t.fontsLabel}</span>
                </div>
              </button>
            );
          })}
        </div>

        <p className="demo-caption" style={{ marginTop: 18 }}>
          All 12 palettes (6 themes × Dark &amp; Light) pass WCAG AA contrast automatically
          in CI via <span className="mono">design/generate_tokens.mjs --check</span>.
        </p>
      </div>
    </section>
  );
}
