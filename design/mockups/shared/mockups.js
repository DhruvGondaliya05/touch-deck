// Shared runtime for Touch Deck Milestone 3 Round 2 mockups.
// Handles live 6-theme + dark/light switching, URL query params,
// theme-specific brand marks, trackpad motifs, and rotary dial SVGs.

const TD_THEMES = [
  { id: "field-studio", name: "Field Studio", swatch: "#5b9dff", swatchLight: "#1455d1" },
  { id: "monolith", name: "Monolith", swatch: "#f24e29", swatchLight: "#c22d0b" },
  { id: "atelier-stone", name: "Atelier Stone", swatch: "#4fd198", swatchLight: "#106944" },
  { id: "amber-console", name: "Amber Console", swatch: "#f0a52e", swatchLight: "#945a00" },
  { id: "copper-workshop", name: "Copper Workshop", swatch: "#e38659", swatchLight: "#9e3f16" },
  { id: "ultraviolet-lab", name: "Ultraviolet Lab", swatch: "#a994ff", swatchLight: "#5538c2" },
];

const SVG_NS = "http://www.w3.org/2000/svg";

function getState() {
  const params = new URLSearchParams(window.location.search);
  const storedPack = localStorage.getItem("td-pack");
  const storedMode = localStorage.getItem("td-mode");
  const pack = params.get("pack") || storedPack || "field-studio";
  const mode = params.get("mode") || storedMode || "dark";
  const clean = params.get("clean") === "1";
  return {
    pack: TD_THEMES.some((t) => t.id === pack) ? pack : "field-studio",
    mode: mode === "light" ? "light" : "dark",
    clean,
  };
}

function applyTheme(pack, mode, persist = true) {
  document.documentElement.setAttribute("data-theme-pack", pack);
  document.documentElement.setAttribute("data-mode", mode);
  if (persist) {
    try {
      localStorage.setItem("td-pack", pack);
      localStorage.setItem("td-mode", mode);
    } catch (_) {
      // ignore storage issues on file://
    }
  }
  document.querySelectorAll(".js-brand-svg").forEach((el) => renderBrandMark(el, pack));
  document.querySelectorAll(".js-pad-motif").forEach((el) => renderPadMotif(el, pack));
  document.querySelectorAll(".js-dial").forEach((el) => {
    const pct = Number(el.getAttribute("data-pct") || "0.62");
    renderDial(el, pack, pct);
  });
  document.querySelectorAll("[data-pack-btn]").forEach((btn) => {
    btn.classList.toggle("active", btn.getAttribute("data-pack-btn") === pack);
  });
  document.querySelectorAll("[data-mode-btn]").forEach((btn) => {
    btn.classList.toggle("active", btn.getAttribute("data-mode-btn") === mode);
  });
  const sel = document.getElementById("td-pack-select");
  if (sel) sel.value = pack;
  const modeBtn = document.getElementById("td-mode-toggle");
  if (modeBtn) modeBtn.textContent = mode === "dark" ? "Light mode" : "Dark mode";
}

function elSvg(tag, attrs = {}) {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, String(v));
  return node;
}

function renderBrandMark(svg, pack) {
  svg.innerHTML = "";
  svg.setAttribute("viewBox", "0 0 20 20");
  svg.setAttribute("fill", "none");
  if (pack === "monolith") {
    svg.appendChild(elSvg("rect", { x: 2.5, y: 2.5, width: 15, height: 15, rx: 4, stroke: "var(--td-text)", "stroke-width": 1.6 }));
    svg.appendChild(elSvg("circle", { cx: 10, cy: 10, r: 3.1, fill: "var(--td-signal)" }));
  } else if (pack === "atelier-stone") {
    svg.appendChild(elSvg("circle", { cx: 10, cy: 10, r: 7.2, stroke: "var(--td-text)", "stroke-width": 1.3 }));
    svg.appendChild(elSvg("circle", { cx: 10, cy: 10, r: 2.8, fill: "var(--td-signal)" }));
  } else if (pack === "amber-console") {
    svg.appendChild(elSvg("rect", { x: 2.5, y: 4.5, width: 15, height: 11, rx: 2.5, stroke: "var(--td-text)", "stroke-width": 1.6 }));
    svg.appendChild(elSvg("line", { x1: 6.5, y1: 10, x2: 13.5, y2: 10, stroke: "var(--td-signal)", "stroke-width": 2.2, "stroke-linecap": "round" }));
  } else if (pack === "copper-workshop") {
    svg.appendChild(elSvg("polygon", { points: "10,2 17,6 17,14 10,18 3,14 3,6", stroke: "var(--td-text)", "stroke-width": 1.5, fill: "none" }));
    svg.appendChild(elSvg("circle", { cx: 10, cy: 10, r: 2.6, fill: "var(--td-signal)" }));
  } else if (pack === "ultraviolet-lab") {
    svg.appendChild(elSvg("circle", { cx: 8.2, cy: 10, r: 5.2, stroke: "var(--td-text)", "stroke-width": 1.5 }));
    svg.appendChild(elSvg("circle", { cx: 12.6, cy: 10, r: 3.6, stroke: "var(--td-signal)", "stroke-width": 1.6 }));
  } else {
    // Field Studio default
    svg.appendChild(elSvg("circle", { cx: 10, cy: 10, r: 7.4, stroke: "var(--td-text)", "stroke-width": 1.6 }));
    svg.appendChild(elSvg("circle", { cx: 10, cy: 10, r: 2.8, fill: "var(--td-signal)" }));
  }
}

function renderPadMotif(container, pack) {
  container.innerHTML = "";
  const w = 360;
  const h = 360;
  const svg = elSvg("svg", { viewBox: `0 0 ${w} ${h}`, width: "100%", height: "100%", preserveAspectRatio: "none" });

  if (pack === "monolith") {
    const m = 16;
    const len = 18;
    const paths = [
      `M ${m} ${m + len} V ${m} H ${m + len}`,
      `M ${w - m - len} ${m} H ${w - m} V ${m + len}`,
      `M ${m} ${h - m - len} V ${h - m} H ${m + len}`,
      `M ${w - m - len} ${h - m} H ${w - m} V ${h - m - len}`,
    ];
    for (const d of paths) {
      svg.appendChild(elSvg("path", { d, stroke: "var(--td-border-control)", "stroke-width": 1.5, fill: "none" }));
    }
    container.appendChild(svg);
  } else if (pack === "atelier-stone") {
    const ringSvg = elSvg("svg", { viewBox: "0 0 260 260", width: "100%", height: "100%", preserveAspectRatio: "xMidYMid meet" });
    ringSvg.appendChild(elSvg("circle", { cx: 130, cy: 130, r: 92, stroke: "var(--td-hairline)", "stroke-width": 1, fill: "none" }));
    ringSvg.appendChild(elSvg("circle", { cx: 130, cy: 130, r: 52, stroke: "var(--td-hairline)", "stroke-width": 1, fill: "none" }));
    container.appendChild(ringSvg);
  } else if (pack === "amber-console") {
    for (let y = 24; y < h; y += 24) {
      svg.appendChild(elSvg("line", { x1: 20, y1: y, x2: w - 20, y2: y, stroke: "var(--td-hairline)", "stroke-width": 1 }));
    }
    container.appendChild(svg);
  } else if (pack === "copper-workshop") {
    const ticks = [
      [0, h / 2, 26, h / 2],
      [w - 26, h / 2, w, h / 2],
      [w / 2, 0, w / 2, 20],
      [w / 2, h - 20, w / 2, h],
    ];
    for (const [x1, y1, x2, y2] of ticks) {
      svg.appendChild(elSvg("line", { x1, y1, x2, y2, stroke: "var(--td-border-control)", "stroke-width": 1.4 }));
    }
    container.appendChild(svg);
  } else if (pack === "ultraviolet-lab") {
    svg.appendChild(elSvg("line", { x1: 14, y1: 30, x2: 30, y2: 14, stroke: "var(--td-border-control)", "stroke-width": 1.4 }));
    svg.appendChild(elSvg("line", { x1: w - 30, y1: h - 14, x2: w - 14, y2: h - 30, stroke: "var(--td-border-control)", "stroke-width": 1.4 }));
    container.appendChild(svg);
  }
  // field-studio uses CSS radial dot-matrix directly on .pad-surface
}

function renderDial(svg, pack, pct) {
  svg.innerHTML = "";
  svg.setAttribute("viewBox", "0 0 80 80");
  const cx = 40;
  const cy = 40;
  const angleDeg = -135 + pct * 270;
  const rad = ((angleDeg - 90) * Math.PI) / 180;

  if (pack === "monolith") {
    for (let i = 0; i < 36; i++) {
      const a = ((i * 10 - 90) * Math.PI) / 180;
      const major = i % 9 === 0;
      const r1 = major ? 29 : 32;
      const r2 = 36;
      svg.appendChild(
        elSvg("line", {
          x1: (cx + r1 * Math.cos(a)).toFixed(2),
          y1: (cy + r1 * Math.sin(a)).toFixed(2),
          x2: (cx + r2 * Math.cos(a)).toFixed(2),
          y2: (cy + r2 * Math.sin(a)).toFixed(2),
          stroke: major ? "var(--td-text)" : "var(--td-muted)",
          "stroke-opacity": major ? 0.8 : 0.45,
          "stroke-width": major ? 1.5 : 1,
        })
      );
    }
    svg.appendChild(elSvg("circle", { cx, cy, r: 24, fill: "var(--td-key)", stroke: "var(--td-hairline)", "stroke-width": 1.2 }));
    svg.appendChild(elSvg("line", { x1: cx, y1: cy, x2: (cx + 18 * Math.cos(rad)).toFixed(2), y2: (cy + 18 * Math.sin(rad)).toFixed(2), stroke: "var(--td-signal)", "stroke-width": 2.8, "stroke-linecap": "round" }));
    svg.appendChild(elSvg("circle", { cx, cy, r: 3.4, fill: "var(--td-text)" }));
  } else if (pack === "atelier-stone") {
    svg.appendChild(elSvg("circle", { cx, cy, r: 32, fill: "none", stroke: "var(--td-hairline)", "stroke-width": 1.2 }));
    svg.appendChild(elSvg("circle", { cx, cy, r: 24, fill: "var(--td-key)", stroke: "var(--td-hairline)", "stroke-width": 1.2 }));
    svg.appendChild(elSvg("circle", { cx: (cx + 17 * Math.cos(rad)).toFixed(2), cy: (cy + 17 * Math.sin(rad)).toFixed(2), r: 4.5, fill: "var(--td-signal)" }));
    svg.appendChild(elSvg("circle", { cx, cy, r: 4.5, fill: "var(--td-well)" }));
  } else if (pack === "amber-console") {
    const count = 15;
    for (let i = 0; i < count; i++) {
      const a = ((-225 + (i / (count - 1)) * 270) * Math.PI) / 180;
      const lit = i / (count - 1) <= pct;
      svg.appendChild(
        elSvg("line", {
          x1: (cx + 28 * Math.cos(a)).toFixed(2),
          y1: (cy + 28 * Math.sin(a)).toFixed(2),
          x2: (cx + 35 * Math.cos(a)).toFixed(2),
          y2: (cy + 35 * Math.sin(a)).toFixed(2),
          stroke: lit ? "var(--td-signal)" : "var(--td-border-control)",
          "stroke-opacity": lit ? 1 : 0.45,
          "stroke-width": lit ? 2.4 : 1.7,
          "stroke-linecap": "round",
        })
      );
    }
    svg.appendChild(elSvg("circle", { cx, cy, r: 22, fill: "var(--td-key)", stroke: "var(--td-hairline)", "stroke-width": 1.2 }));
    svg.appendChild(elSvg("line", { x1: cx, y1: cy, x2: (cx + 16 * Math.cos(rad)).toFixed(2), y2: (cy + 16 * Math.sin(rad)).toFixed(2), stroke: "var(--td-signal)", "stroke-width": 2.8, "stroke-linecap": "round" }));
    svg.appendChild(elSvg("circle", { cx, cy, r: 3.2, fill: "var(--td-text)" }));
  } else if (pack === "copper-workshop") {
    svg.appendChild(elSvg("circle", { cx, cy, r: 32, fill: "none", stroke: "var(--td-border-control)", "stroke-width": 2.4, "stroke-dasharray": "2.6 2.8" }));
    svg.appendChild(elSvg("circle", { cx, cy, r: 24, fill: "var(--td-key)", stroke: "var(--td-hairline)", "stroke-width": 1.2 }));
    svg.appendChild(
      elSvg("line", {
        x1: (cx + 10 * Math.cos(rad)).toFixed(2),
        y1: (cy + 10 * Math.sin(rad)).toFixed(2),
        x2: (cx + 21 * Math.cos(rad)).toFixed(2),
        y2: (cy + 21 * Math.sin(rad)).toFixed(2),
        stroke: "var(--td-signal)",
        "stroke-width": 3.4,
        "stroke-linecap": "round",
      })
    );
    svg.appendChild(elSvg("circle", { cx, cy, r: 6, fill: "var(--td-well)", stroke: "var(--td-hairline)", "stroke-width": 1.2 }));
  } else if (pack === "ultraviolet-lab") {
    svg.appendChild(elSvg("circle", { cx, cy, r: 32, fill: "none", stroke: "var(--td-hairline)", "stroke-width": 1.4 }));
    svg.appendChild(elSvg("circle", { cx, cy, r: 22, fill: "none", stroke: "var(--td-signal)", "stroke-opacity": 0.45, "stroke-width": 1.6, "stroke-dasharray": "20 7" }));
    svg.appendChild(elSvg("circle", { cx, cy, r: 12, fill: "var(--td-key)", stroke: "var(--td-hairline)", "stroke-width": 1.2 }));
    svg.appendChild(elSvg("circle", { cx: (cx + 32 * Math.cos(rad)).toFixed(2), cy: (cy + 32 * Math.sin(rad)).toFixed(2), r: 4.4, fill: "var(--td-signal)" }));
  } else {
    // Field Studio encoder ring
    const r = 30;
    const startRad = (-225 * Math.PI) / 180;
    const endRad = startRad + pct * (270 * Math.PI) / 180;
    const x1 = cx + r * Math.cos(startRad);
    const y1 = cy + r * Math.sin(startRad);
    const x2 = cx + r * Math.cos(endRad);
    const y2 = cy + r * Math.sin(endRad);
    const largeArc = pct * 270 > 180 ? 1 : 0;
    svg.appendChild(elSvg("circle", { cx, cy, r, fill: "none", stroke: "var(--td-hairline)", "stroke-width": 4.8 }));
    svg.appendChild(elSvg("path", { d: `M ${x1.toFixed(2)} ${y1.toFixed(2)} A ${r} ${r} 0 ${largeArc} 1 ${x2.toFixed(2)} ${y2.toFixed(2)}`, fill: "none", stroke: "var(--td-signal)", "stroke-width": 4.8, "stroke-linecap": "round" }));
    svg.appendChild(elSvg("circle", { cx, cy, r: 18, fill: "var(--td-key)", stroke: "var(--td-hairline)", "stroke-width": 1.2 }));
    svg.appendChild(elSvg("circle", { cx: (cx + 11 * Math.cos(rad)).toFixed(2), cy: (cy + 11 * Math.sin(rad)).toFixed(2), r: 2.8, fill: "var(--td-signal)" }));
  }
}

function mountPreviewBar(clean) {
  if (clean) return;
  const bar = document.createElement("div");
  bar.className = "td-preview-bar";
  bar.setAttribute("role", "region");
  bar.setAttribute("aria-label", "Preview theme controls");

  const home = document.createElement("a");
  home.href = "index.html";
  home.textContent = "All screens";

  const sel = document.createElement("select");
  sel.id = "td-pack-select";
  sel.setAttribute("aria-label", "Theme pack");
  for (const t of TD_THEMES) {
    const opt = document.createElement("option");
    opt.value = t.id;
    opt.textContent = t.name;
    sel.appendChild(opt);
  }
  sel.addEventListener("change", () => applyTheme(sel.value, getState().mode));

  const modeBtn = document.createElement("button");
  modeBtn.id = "td-mode-toggle";
  modeBtn.type = "button";
  modeBtn.addEventListener("click", () => {
    const cur = getState();
    applyTheme(cur.pack, cur.mode === "dark" ? "light" : "dark");
  });

  bar.appendChild(home);
  bar.appendChild(sel);
  bar.appendChild(modeBtn);
  document.body.appendChild(bar);
}

// Apply theme attributes immediately on script parse so first paint uses final tokens (no mid-transition flash).
(function hydrateEarly() {
  document.documentElement.classList.add("no-transition");
  const params = new URLSearchParams(window.location.search);
  const pack = params.get("pack") || (function () { try { return localStorage.getItem("td-pack"); } catch (_) { return null; } })() || "field-studio";
  const mode = params.get("mode") || (function () { try { return localStorage.getItem("td-mode"); } catch (_) { return null; } })() || "dark";
  document.documentElement.setAttribute("data-theme-pack", TD_THEMES.some((t) => t.id === pack) ? pack : "field-studio");
  document.documentElement.setAttribute("data-mode", mode === "light" ? "light" : "dark");
})();

document.addEventListener("DOMContentLoaded", () => {
  const state = getState();
  mountPreviewBar(state.clean);
  applyTheme(state.pack, state.mode, !state.clean);
  if (!state.clean) {
    requestAnimationFrame(() => requestAnimationFrame(() => {
      document.documentElement.classList.remove("no-transition");
    }));
  }

  // Wire up any inline swatch pickers inside PC Settings mockups
  document.querySelectorAll("[data-pack-btn]").forEach((btn) => {
    btn.addEventListener("click", () => applyTheme(btn.getAttribute("data-pack-btn"), getState().mode));
  });
  document.querySelectorAll("[data-mode-btn]").forEach((btn) => {
    btn.addEventListener("click", () => applyTheme(getState().pack, btn.getAttribute("data-mode-btn")));
  });
  // Wire up interactive toggle buttons
  document.querySelectorAll(".js-toggle").forEach((btn) => {
    btn.addEventListener("click", () => {
      btn.classList.toggle("on");
      btn.setAttribute("aria-pressed", btn.classList.contains("on") ? "true" : "false");
    });
  });
  document.querySelectorAll(".js-key-toggle").forEach((btn) => {
    btn.addEventListener("click", () => btn.classList.toggle("active"));
  });
});
