#!/usr/bin/env node
// Zero-dependency token generator and WCAG contrast auditor for Touch Deck.
// Reads design/tokens.json and writes:
//   - desktop/src/tokens.css
//   - website/src/styles/tokens.css
//   - mobile/lib/design/tokens.dart
// Usage:
//   node design/generate_tokens.mjs           # generate both files + audit contrast
//   node design/generate_tokens.mjs --check   # verify files match tokens.json + audit contrast
//   node design/generate_tokens.mjs --audit   # print full WCAG contrast report only

import { readFileSync, writeFileSync, mkdirSync, existsSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const root = resolve(here, "..");
const tokensPath = resolve(here, "tokens.json");
const cssPath = resolve(root, "desktop/src/tokens.css");
const webCssPath = resolve(root, "website/src/styles/tokens.css");
const dartPath = resolve(root, "mobile/lib/design/tokens.dart");

const args = new Set(process.argv.slice(2));
const checkOnly = args.has("--check");
const auditOnly = args.has("--audit");

const tokens = JSON.parse(readFileSync(tokensPath, "utf8"));

function hexToRgb(hex) {
  const clean = hex.replace("#", "");
  const n = parseInt(clean, 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

function relativeLuminance(hex) {
  const [r, g, b] = hexToRgb(hex).map((v) => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

function contrastRatio(a, b) {
  const l1 = relativeLuminance(a);
  const l2 = relativeLuminance(b);
  const hi = Math.max(l1, l2);
  const lo = Math.min(l1, l2);
  return (hi + 0.05) / (lo + 0.05);
}

function auditContrast() {
  const failures = [];
  const rows = [];
  const textChecks = [
    ["textPrimary", "bg"],
    ["textPrimary", "surface"],
    ["textPrimary", "well"],
    ["textPrimary", "key"],
    ["textSecondary", "bg"],
    ["textSecondary", "surface"],
    ["textSecondary", "well"],
    ["textSecondary", "key"],
    ["onSignal", "signal"],
    ["signalText", "bg"],
    ["signalText", "surface"],
    ["signalText", "well"],
    ["ok", "bg"],
    ["ok", "surface"],
    ["ok", "well"],
    ["warn", "bg"],
    ["warn", "surface"],
    ["warn", "well"],
    ["danger", "bg"],
    ["danger", "surface"],
    ["danger", "well"],
  ];
  const nonTextChecks = [
    ["borderControl", "bg"],
    ["borderControl", "surface"],
    ["focusRing", "bg"],
    ["focusRing", "surface"],
  ];

  for (const theme of tokens.themes) {
    for (const modeName of ["dark", "light"]) {
      const m = theme.modes[modeName];
      let minText = Infinity;
      let minNonText = Infinity;
      for (const [fg, bg] of textChecks) {
        const ratio = contrastRatio(m[fg], m[bg]);
        if (ratio < minText) minText = ratio;
        if (ratio < 4.5) {
          failures.push(
            `${theme.id}/${modeName}: text ${fg} (${m[fg]}) on ${bg} (${m[bg]}) = ${ratio.toFixed(2)}:1 < 4.5:1`
          );
        }
      }
      for (const [fg, bg] of nonTextChecks) {
        const ratio = contrastRatio(m[fg], m[bg]);
        if (ratio < minNonText) minNonText = ratio;
        if (ratio < 3.0) {
          failures.push(
            `${theme.id}/${modeName}: non-text ${fg} (${m[fg]}) on ${bg} (${m[bg]}) = ${ratio.toFixed(2)}:1 < 3.0:1`
          );
        }
      }
      rows.push({
        theme: `${theme.id} (${modeName})`,
        minText: minText.toFixed(2),
        minNonText: minNonText.toFixed(2),
        onSignal: contrastRatio(m.onSignal, m.signal).toFixed(2),
      });
    }
  }
  return { rows, failures };
}

function toCamel(id) {
  return id.replace(/-([a-z])/g, (_, c) => c.toUpperCase());
}

function toDartColor(hex) {
  const clean = hex.replace("#", "").toUpperCase();
  return `Color(0xFF${clean})`;
}

function generateCss() {
  const p = tokens.primitive;
  const c = tokens.component;
  const lines = [];
  lines.push("/* GENERATED FROM design/tokens.json — DO NOT EDIT BY HAND. */");
  lines.push("/* Run `node design/generate_tokens.mjs` to regenerate. */");
  lines.push("");
  lines.push(":root {");
  lines.push(`  --td-default-theme: "${tokens.defaultTheme}";`);
  lines.push(`  --td-default-mode: "${tokens.defaultMode}";`);
  for (const [k, v] of Object.entries(p.spacing)) {
    lines.push(`  --td-space-${k}: ${v}px;`);
  }
  for (const [k, v] of Object.entries(p.fontSize)) {
    lines.push(`  --td-text-${k}: ${(v / 16).toFixed(4).replace(/\.?0+$/, "")}rem;`);
  }
  for (const [k, v] of Object.entries(p.lineHeight)) {
    lines.push(`  --td-leading-${k}: ${v};`);
  }
  for (const [k, v] of Object.entries(p.fontWeight)) {
    lines.push(`  --td-weight-${k}: ${v};`);
  }
  lines.push(`  --td-motion-press: ${p.motion.pressMs}ms;`);
  lines.push(`  --td-motion-transition: ${p.motion.transitionMs}ms;`);
  lines.push(`  --td-motion-panel: ${p.motion.panelMs}ms;`);
  lines.push(`  --td-ease: ${p.motion.easing};`);
  lines.push(`  --td-target-min: ${p.touchTarget.minDp}px;`);
  lines.push(`  --td-target-gap: ${p.touchTarget.minGapDp}px;`);
  lines.push(`  --td-btn-desktop: ${p.touchTarget.desktopButtonPx}px;`);
  lines.push(`  --td-focus-width: ${c.focusRingWidthPx}px;`);
  lines.push(`  --td-focus-offset: ${c.focusRingOffsetPx}px;`);
  lines.push(`  --td-sidebar-w: ${p.layout.sidebarPx}px;`);
  lines.push(`  --td-inspector-w: ${p.layout.inspectorPx}px;`);
  lines.push(`  --td-topbar-h: ${p.layout.topbarPx}px;`);
  lines.push("}");
  lines.push("");

  for (const theme of tokens.themes) {
    const isDefault = theme.id === tokens.defaultTheme;
    const packSelector = isDefault
      ? `:root, [data-theme-pack="${theme.id}"]`
      : `[data-theme-pack="${theme.id}"]`;

    lines.push(`${packSelector} {`);
    lines.push(`  --td-font-display: "${theme.fonts.display}", "Segoe UI", system-ui, sans-serif;`);
    lines.push(`  --td-font-body: "${theme.fonts.body}", "Segoe UI", system-ui, sans-serif;`);
    lines.push(`  --td-font-mono: "${theme.fonts.mono}", ui-monospace, Consolas, monospace;`);
    lines.push(`  --td-display-weight: ${theme.fonts.displayWeight};`);
    lines.push(`  --td-radius-shell: ${theme.radii.shell}px;`);
    lines.push(`  --td-radius-panel: ${theme.radii.panel}px;`);
    lines.push(`  --td-radius-control: ${theme.radii.control}px;`);
    lines.push(`  --td-radius-button: ${theme.radii.button}px;`);
    lines.push(`  --td-radius-chip: ${theme.radii.chip}px;`);
    lines.push(`  --td-key-lip: ${theme.signature.keyLipPx}px;`);
    lines.push("}");
    lines.push("");

    for (const modeName of ["dark", "light"]) {
      const m = theme.modes[modeName];
      const selectors = [];
      if (isDefault && modeName === tokens.defaultMode) {
        selectors.push(":root");
      }
      if (modeName === tokens.defaultMode) {
        selectors.push(`[data-theme-pack="${theme.id}"]`);
      }
      if (isDefault) {
        selectors.push(`[data-mode="${modeName}"]`);
      }
      selectors.push(`[data-theme-pack="${theme.id}"][data-mode="${modeName}"]`);
      const uniqueSelectors = [...new Set(selectors)];

      lines.push(`${uniqueSelectors.join(",\n")} {`);
      lines.push(`  color-scheme: ${modeName};`);
      lines.push(`  --td-bg: ${m.bg};`);
      lines.push(`  --td-surface: ${m.surface};`);
      lines.push(`  --td-well: ${m.well};`);
      lines.push(`  --td-key: ${m.key};`);
      lines.push(`  --td-key-hover: ${m.keyHover};`);
      lines.push(`  --td-key-pressed: ${m.keyPressed};`);
      lines.push(`  --td-hairline: ${m.hairline};`);
      lines.push(`  --td-border-control: ${m.borderControl};`);
      lines.push(`  --td-text: ${m.textPrimary};`);
      lines.push(`  --td-muted: ${m.textSecondary};`);
      lines.push(`  --td-signal: ${m.signal};`);
      lines.push(`  --td-on-signal: ${m.onSignal};`);
      lines.push(`  --td-signal-text: ${m.signalText};`);
      lines.push(`  --td-ok: ${m.ok};`);
      lines.push(`  --td-warn: ${m.warn};`);
      lines.push(`  --td-danger: ${m.danger};`);
      lines.push(`  --td-focus: ${m.focusRing};`);
      lines.push(`  --td-pattern-dot: ${m.patternDot};`);
      lines.push(`  --td-grain-opacity: ${m.grainOpacity};`);
      if (modeName === "dark") {
        lines.push(`  --td-key-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.09), 0 ${2 + theme.signature.keyLipPx}px ${theme.signature.keyLipPx ? 0 : 5}px rgba(0, 0, 0, ${theme.signature.keyLipPx ? "0.52" : "0.42"});`);
        lines.push(`  --td-well-shadow: inset 0 2px 10px rgba(0, 0, 0, 0.65), 0 1px 0 rgba(255, 255, 255, 0.05);`);
      } else {
        lines.push(`  --td-key-shadow: inset 0 1px 0 rgba(255, 255, 255, 0.96), 0 ${1 + theme.signature.keyLipPx}px ${theme.signature.keyLipPx ? 0 : 3}px rgba(20, 24, 34, ${theme.signature.keyLipPx ? "0.18" : "0.09"}), 0 4px 10px -6px rgba(20, 24, 34, 0.14);`);
        lines.push(`  --td-well-shadow: inset 0 2px 6px rgba(20, 24, 34, 0.12), 0 1px 0 rgba(255, 255, 255, 0.8);`);
      }
      lines.push("}");
      lines.push("");
    }
  }

  lines.push("/* Reduced motion safeguard */");
  lines.push("@media (prefers-reduced-motion: reduce) {");
  lines.push("  :root {");
  lines.push("    --td-motion-press: 0.01ms;");
  lines.push("    --td-motion-transition: 0.01ms;");
  lines.push("    --td-motion-panel: 0.01ms;");
  lines.push("  }");
  lines.push("}");
  lines.push("");
  return lines.join("\n");
}

function generateDart() {
  const p = tokens.primitive;
  const c = tokens.component;
  const lines = [];
  lines.push("// GENERATED FROM design/tokens.json — DO NOT EDIT BY HAND.");
  lines.push("// Run `node design/generate_tokens.mjs` to regenerate.");
  lines.push("// Compatible with Flutter 3.47.1 (package:flutter/material.dart).");
  lines.push("");
  lines.push("import 'package:flutter/material.dart';");
  lines.push("");
  lines.push("enum TouchDeckThemeId {");
  for (let i = 0; i < tokens.themes.length; i++) {
    const t = tokens.themes[i];
    const comma = i < tokens.themes.length - 1 ? "," : ";";
    lines.push(`  ${toCamel(t.id)}('${t.id}', '${t.name}', '${t.signalName}')${comma}`);
  }
  lines.push("");
  lines.push("  const TouchDeckThemeId(this.id, this.displayName, this.signalName);");
  lines.push("  final String id;");
  lines.push("  final String displayName;");
  lines.push("  final String signalName;");
  lines.push("");
  lines.push(
    `  static const TouchDeckThemeId defaultTheme = TouchDeckThemeId.${toCamel(tokens.defaultTheme)};`
  );
  lines.push("}");
  lines.push("");
  lines.push("enum TouchDeckPadMotif {");
  lines.push("  dotMatrix,");
  lines.push("  cornerBrackets,");
  lines.push("  concentricRipple,");
  lines.push("  ruledLines,");
  lines.push("  draftingReticle,");
  lines.push("  chamferCorners,");
  lines.push("}");
  lines.push("");
  lines.push("enum TouchDeckDialStyle {");
  lines.push("  encoderRing,");
  lines.push("  apertureTicks,");
  lines.push("  detentBead,");
  lines.push("  vuArc,");
  lines.push("  knurledCaliper,");
  lines.push("  dualOrbit,");
  lines.push("}");
  lines.push("");
  lines.push("class TouchDeckMetrics {");
  lines.push("  const TouchDeckMetrics._();");
  lines.push("");
  lines.push(`  static const double space1 = ${p.spacing["1"].toFixed(1)};`);
  lines.push(`  static const double space2 = ${p.spacing["2"].toFixed(1)};`);
  lines.push(`  static const double space3 = ${p.spacing["3"].toFixed(1)};`);
  lines.push(`  static const double space4 = ${p.spacing["4"].toFixed(1)};`);
  lines.push(`  static const double space5 = ${p.spacing["5"].toFixed(1)};`);
  lines.push(`  static const double space6 = ${p.spacing["6"].toFixed(1)};`);
  lines.push(`  static const double space8 = ${p.spacing["8"].toFixed(1)};`);
  lines.push(`  static const double minTouchTarget = ${p.touchTarget.minDp.toFixed(1)};`);
  lines.push(`  static const double minTouchGap = ${p.touchTarget.minGapDp.toFixed(1)};`);
  lines.push(`  static const double deckTileMin = ${p.touchTarget.deckTileMinDp.toFixed(1)};`);
  lines.push(`  static const double dialSize = ${c.dialSizeDp.toFixed(1)};`);
  lines.push(`  static const double trackpadMinHeight = ${c.trackpadMinHeightDp.toFixed(1)};`);
  lines.push(`  static const double faderTrackWidth = ${c.faderTrackWidthDp.toFixed(1)};`);
  lines.push(`  static const double faderKnobHeight = ${c.faderKnobHeightDp.toFixed(1)};`);
  lines.push(`  static const Duration pressDuration = Duration(milliseconds: ${p.motion.pressMs});`);
  lines.push(
    `  static const Duration transitionDuration = Duration(milliseconds: ${p.motion.transitionMs});`
  );
  lines.push(`  static const Duration panelDuration = Duration(milliseconds: ${p.motion.panelMs});`);
  lines.push("  static const Curve motionCurve = Cubic(0.22, 1.0, 0.36, 1.0);");
  lines.push("}");
  lines.push("");
  lines.push("@immutable");
  lines.push("class TouchDeckPalette extends ThemeExtension<TouchDeckPalette> {");
  lines.push("  const TouchDeckPalette({");
  lines.push("    required this.id,");
  lines.push("    required this.brightness,");
  lines.push("    required this.bg,");
  lines.push("    required this.surface,");
  lines.push("    required this.well,");
  lines.push("    required this.key,");
  lines.push("    required this.keyHover,");
  lines.push("    required this.keyPressed,");
  lines.push("    required this.hairline,");
  lines.push("    required this.borderControl,");
  lines.push("    required this.textPrimary,");
  lines.push("    required this.textSecondary,");
  lines.push("    required this.signal,");
  lines.push("    required this.onSignal,");
  lines.push("    required this.signalText,");
  lines.push("    required this.ok,");
  lines.push("    required this.warn,");
  lines.push("    required this.danger,");
  lines.push("    required this.focusRing,");
  lines.push("    required this.patternDot,");
  lines.push("    required this.shellRadius,");
  lines.push("    required this.panelRadius,");
  lines.push("    required this.controlRadius,");
  lines.push("    required this.buttonRadius,");
  lines.push("    required this.keyLip,");
  lines.push("    required this.displayFont,");
  lines.push("    required this.bodyFont,");
  lines.push("    required this.monoFont,");
  lines.push("    required this.padMotif,");
  lines.push("    required this.dialStyle,");
  lines.push("    required this.showLinkRail,");
  lines.push("  });");
  lines.push("");
  lines.push("  final TouchDeckThemeId id;");
  lines.push("  final Brightness brightness;");
  lines.push("  final Color bg;");
  lines.push("  final Color surface;");
  lines.push("  final Color well;");
  lines.push("  final Color key;");
  lines.push("  final Color keyHover;");
  lines.push("  final Color keyPressed;");
  lines.push("  final Color hairline;");
  lines.push("  final Color borderControl;");
  lines.push("  final Color textPrimary;");
  lines.push("  final Color textSecondary;");
  lines.push("  final Color signal;");
  lines.push("  final Color onSignal;");
  lines.push("  final Color signalText;");
  lines.push("  final Color ok;");
  lines.push("  final Color warn;");
  lines.push("  final Color danger;");
  lines.push("  final Color focusRing;");
  lines.push("  final Color patternDot;");
  lines.push("  final double shellRadius;");
  lines.push("  final double panelRadius;");
  lines.push("  final double controlRadius;");
  lines.push("  final double buttonRadius;");
  lines.push("  final double keyLip;");
  lines.push("  final String displayFont;");
  lines.push("  final String bodyFont;");
  lines.push("  final String monoFont;");
  lines.push("  final TouchDeckPadMotif padMotif;");
  lines.push("  final TouchDeckDialStyle dialStyle;");
  lines.push("  final bool showLinkRail;");
  lines.push("");
  lines.push("  @override");
  lines.push("  TouchDeckPalette copyWith({Color? signal, Color? onSignal}) {");
  lines.push("    return TouchDeckPalette(");
  lines.push("      id: id,");
  lines.push("      brightness: brightness,");
  lines.push("      bg: bg,");
  lines.push("      surface: surface,");
  lines.push("      well: well,");
  lines.push("      key: key,");
  lines.push("      keyHover: keyHover,");
  lines.push("      keyPressed: keyPressed,");
  lines.push("      hairline: hairline,");
  lines.push("      borderControl: borderControl,");
  lines.push("      textPrimary: textPrimary,");
  lines.push("      textSecondary: textSecondary,");
  lines.push("      signal: signal ?? this.signal,");
  lines.push("      onSignal: onSignal ?? this.onSignal,");
  lines.push("      signalText: signalText,");
  lines.push("      ok: ok,");
  lines.push("      warn: warn,");
  lines.push("      danger: danger,");
  lines.push("      focusRing: focusRing,");
  lines.push("      patternDot: patternDot,");
  lines.push("      shellRadius: shellRadius,");
  lines.push("      panelRadius: panelRadius,");
  lines.push("      controlRadius: controlRadius,");
  lines.push("      buttonRadius: buttonRadius,");
  lines.push("      keyLip: keyLip,");
  lines.push("      displayFont: displayFont,");
  lines.push("      bodyFont: bodyFont,");
  lines.push("      monoFont: monoFont,");
  lines.push("      padMotif: padMotif,");
  lines.push("      dialStyle: dialStyle,");
  lines.push("      showLinkRail: showLinkRail,");
  lines.push("    );");
  lines.push("  }");
  lines.push("");
  lines.push("  @override");
  lines.push("  TouchDeckPalette lerp(ThemeExtension<TouchDeckPalette>? other, double t) {");
  lines.push("    if (other is! TouchDeckPalette) return this;");
  lines.push("    return TouchDeckPalette(");
  lines.push("      id: t < 0.5 ? id : other.id,");
  lines.push("      brightness: t < 0.5 ? brightness : other.brightness,");
  lines.push("      bg: Color.lerp(bg, other.bg, t)!,");
  lines.push("      surface: Color.lerp(surface, other.surface, t)!,");
  lines.push("      well: Color.lerp(well, other.well, t)!,");
  lines.push("      key: Color.lerp(key, other.key, t)!,");
  lines.push("      keyHover: Color.lerp(keyHover, other.keyHover, t)!,");
  lines.push("      keyPressed: Color.lerp(keyPressed, other.keyPressed, t)!,");
  lines.push("      hairline: Color.lerp(hairline, other.hairline, t)!,");
  lines.push("      borderControl: Color.lerp(borderControl, other.borderControl, t)!,");
  lines.push("      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,");
  lines.push("      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,");
  lines.push("      signal: Color.lerp(signal, other.signal, t)!,");
  lines.push("      onSignal: Color.lerp(onSignal, other.onSignal, t)!,");
  lines.push("      signalText: Color.lerp(signalText, other.signalText, t)!,");
  lines.push("      ok: Color.lerp(ok, other.ok, t)!,");
  lines.push("      warn: Color.lerp(warn, other.warn, t)!,");
  lines.push("      danger: Color.lerp(danger, other.danger, t)!,");
  lines.push("      focusRing: Color.lerp(focusRing, other.focusRing, t)!,");
  lines.push("      patternDot: Color.lerp(patternDot, other.patternDot, t)!,");
  lines.push("      shellRadius: t < 0.5 ? shellRadius : other.shellRadius,");
  lines.push("      panelRadius: t < 0.5 ? panelRadius : other.panelRadius,");
  lines.push("      controlRadius: t < 0.5 ? controlRadius : other.controlRadius,");
  lines.push("      buttonRadius: t < 0.5 ? buttonRadius : other.buttonRadius,");
  lines.push("      keyLip: t < 0.5 ? keyLip : other.keyLip,");
  lines.push("      displayFont: t < 0.5 ? displayFont : other.displayFont,");
  lines.push("      bodyFont: t < 0.5 ? bodyFont : other.bodyFont,");
  lines.push("      monoFont: t < 0.5 ? monoFont : other.monoFont,");
  lines.push("      padMotif: t < 0.5 ? padMotif : other.padMotif,");
  lines.push("      dialStyle: t < 0.5 ? dialStyle : other.dialStyle,");
  lines.push("      showLinkRail: t < 0.5 ? showLinkRail : other.showLinkRail,");
  lines.push("    );");
  lines.push("  }");
  lines.push("}");
  lines.push("");
  lines.push("class TouchDeckTheme {");
  lines.push("  const TouchDeckTheme._();");
  lines.push("");
  lines.push("  static TouchDeckPalette paletteFor(");
  lines.push("    TouchDeckThemeId id,");
  lines.push("    Brightness brightness,");
  lines.push("  ) {");
  lines.push("    final bool isDark = brightness == Brightness.dark;");
  lines.push("    switch (id) {");
  for (const theme of tokens.themes) {
    const enumName = `TouchDeckThemeId.${toCamel(theme.id)}`;
    lines.push(`      case ${enumName}:`);
    lines.push(`        return isDark ? _${toCamel(theme.id)}Dark : _${toCamel(theme.id)}Light;`);
  }
  lines.push("    }");
  lines.push("  }");
  lines.push("");
  lines.push("  static ThemeData build(TouchDeckThemeId id, Brightness brightness) {");
  lines.push("    final TouchDeckPalette p = paletteFor(id, brightness);");
  lines.push("    final ColorScheme scheme = ColorScheme(");
  lines.push("      brightness: brightness,");
  lines.push("      primary: p.signal,");
  lines.push("      onPrimary: p.onSignal,");
  lines.push("      secondary: p.key,");
  lines.push("      onSecondary: p.textPrimary,");
  lines.push("      error: p.danger,");
  lines.push("      onError: brightness == Brightness.dark");
  lines.push("          ? const Color(0xFF1A0707)");
  lines.push("          : const Color(0xFFFFFFFF),");
  lines.push("      surface: p.surface,");
  lines.push("      onSurface: p.textPrimary,");
  lines.push("      surfaceContainerLowest: p.well,");
  lines.push("      surfaceContainerLow: p.bg,");
  lines.push("      surfaceContainer: p.surface,");
  lines.push("      surfaceContainerHigh: p.key,");
  lines.push("      surfaceContainerHighest: p.keyHover,");
  lines.push("      outline: p.borderControl,");
  lines.push("      outlineVariant: p.hairline,");
  lines.push("    );");
  lines.push("");
  lines.push("    return ThemeData(");
  lines.push("      useMaterial3: true,");
  lines.push("      brightness: brightness,");
  lines.push("      colorScheme: scheme,");
  lines.push("      scaffoldBackgroundColor: p.bg,");
  lines.push("      dividerColor: p.hairline,");
  lines.push("      extensions: <ThemeExtension<dynamic>>[p],");
  lines.push("      filledButtonTheme: FilledButtonThemeData(");
  lines.push("        style: FilledButton.styleFrom(");
  lines.push("          minimumSize: const Size(");
  lines.push("            TouchDeckMetrics.minTouchTarget,");
  lines.push("            TouchDeckMetrics.minTouchTarget,");
  lines.push("          ),");
  lines.push("          backgroundColor: p.signal,");
  lines.push("          foregroundColor: p.onSignal,");
  lines.push("          shape: RoundedRectangleBorder(");
  lines.push("            borderRadius: BorderRadius.circular(p.buttonRadius),");
  lines.push("          ),");
  lines.push("        ),");
  lines.push("      ),");
  lines.push("      outlinedButtonTheme: OutlinedButtonThemeData(");
  lines.push("        style: OutlinedButton.styleFrom(");
  lines.push("          minimumSize: const Size(");
  lines.push("            TouchDeckMetrics.minTouchTarget,");
  lines.push("            TouchDeckMetrics.minTouchTarget,");
  lines.push("          ),");
  lines.push("          foregroundColor: p.textPrimary,");
  lines.push("          side: BorderSide(color: p.borderControl),");
  lines.push("          shape: RoundedRectangleBorder(");
  lines.push("            borderRadius: BorderRadius.circular(p.buttonRadius),");
  lines.push("          ),");
  lines.push("        ),");
  lines.push("      ),");
  lines.push("    );");
  lines.push("  }");
  lines.push("");
  lines.push("  static ThemeData dark({");
  lines.push("    TouchDeckThemeId id = TouchDeckThemeId.defaultTheme,");
  lines.push("  }) => build(id, Brightness.dark);");
  lines.push("");
  lines.push("  static ThemeData light({");
  lines.push("    TouchDeckThemeId id = TouchDeckThemeId.defaultTheme,");
  lines.push("  }) => build(id, Brightness.light);");
  lines.push("");

  for (const theme of tokens.themes) {
    for (const modeName of ["dark", "light"]) {
      const m = theme.modes[modeName];
      const varName = `_${toCamel(theme.id)}${modeName === "dark" ? "Dark" : "Light"}`;
      lines.push(`  static const TouchDeckPalette ${varName} = TouchDeckPalette(`);
      lines.push(`    id: TouchDeckThemeId.${toCamel(theme.id)},`);
      lines.push(`    brightness: Brightness.${modeName},`);
      lines.push(`    bg: ${toDartColor(m.bg)},`);
      lines.push(`    surface: ${toDartColor(m.surface)},`);
      lines.push(`    well: ${toDartColor(m.well)},`);
      lines.push(`    key: ${toDartColor(m.key)},`);
      lines.push(`    keyHover: ${toDartColor(m.keyHover)},`);
      lines.push(`    keyPressed: ${toDartColor(m.keyPressed)},`);
      lines.push(`    hairline: ${toDartColor(m.hairline)},`);
      lines.push(`    borderControl: ${toDartColor(m.borderControl)},`);
      lines.push(`    textPrimary: ${toDartColor(m.textPrimary)},`);
      lines.push(`    textSecondary: ${toDartColor(m.textSecondary)},`);
      lines.push(`    signal: ${toDartColor(m.signal)},`);
      lines.push(`    onSignal: ${toDartColor(m.onSignal)},`);
      lines.push(`    signalText: ${toDartColor(m.signalText)},`);
      lines.push(`    ok: ${toDartColor(m.ok)},`);
      lines.push(`    warn: ${toDartColor(m.warn)},`);
      lines.push(`    danger: ${toDartColor(m.danger)},`);
      lines.push(`    focusRing: ${toDartColor(m.focusRing)},`);
      lines.push(`    patternDot: ${toDartColor(m.patternDot)},`);
      lines.push(`    shellRadius: ${theme.radii.shell.toFixed(1)},`);
      lines.push(`    panelRadius: ${theme.radii.panel.toFixed(1)},`);
      lines.push(`    controlRadius: ${theme.radii.control.toFixed(1)},`);
      lines.push(`    buttonRadius: ${theme.radii.button.toFixed(1)},`);
      lines.push(`    keyLip: ${theme.signature.keyLipPx.toFixed(1)},`);
      lines.push(`    displayFont: '${theme.fonts.display}',`);
      lines.push(`    bodyFont: '${theme.fonts.body}',`);
      lines.push(`    monoFont: '${theme.fonts.mono}',`);
      lines.push(`    padMotif: TouchDeckPadMotif.${toCamel(theme.signature.padMotif)},`);
      lines.push(`    dialStyle: TouchDeckDialStyle.${toCamel(theme.signature.dialStyle)},`);
      lines.push(`    showLinkRail: ${theme.signature.showLinkRail},`);
      lines.push("  );");
      if (!(theme === tokens.themes[tokens.themes.length - 1] && modeName === "light")) {
        lines.push("");
      }
    }
  }
  lines.push("}");
  lines.push("");
  return lines.join("\n");
}

const { rows, failures } = auditContrast();
console.log("WCAG contrast summary across all 6 themes × 2 modes (12 palettes):");
for (const r of rows) {
  console.log(
    `  ${r.theme.padEnd(26)} minText=${r.minText}:1  onSignal=${r.onSignal}:1  minNonText=${r.minNonText}:1`
  );
}

if (failures.length > 0) {
  console.error("\nContrast failures:");
  for (const f of failures) console.error("  FAIL:", f);
  process.exit(1);
}
console.log("All 12 palettes pass WCAG AA (>= 4.5:1 text, >= 3.0:1 non-text).");

if (auditOnly) {
  process.exit(0);
}

const css = generateCss();
const dart = generateDart();

const normalizeEol = (s) => s.replace(/\r\n/g, "\n");

if (checkOnly) {
  const drift = [];
  if (!existsSync(cssPath) || normalizeEol(readFileSync(cssPath, "utf8")) !== normalizeEol(css)) {
    drift.push("desktop/src/tokens.css is out of date");
  }
  if (!existsSync(webCssPath) || normalizeEol(readFileSync(webCssPath, "utf8")) !== normalizeEol(css)) {
    drift.push("website/src/styles/tokens.css is out of date");
  }
  if (!existsSync(dartPath) || normalizeEol(readFileSync(dartPath, "utf8")) !== normalizeEol(dart)) {
    drift.push("mobile/lib/design/tokens.dart is out of date");
  }
  if (drift.length > 0) {
    console.error("Token drift detected:\n  - " + drift.join("\n  - "));
    process.exit(1);
  }
  console.log("Token files are up to date.");
} else {
  mkdirSync(dirname(cssPath), { recursive: true });
  mkdirSync(dirname(webCssPath), { recursive: true });
  mkdirSync(dirname(dartPath), { recursive: true });
  writeFileSync(cssPath, css, "utf8");
  writeFileSync(webCssPath, css, "utf8");
  writeFileSync(dartPath, dart, "utf8");
  console.log("Wrote desktop/src/tokens.css, website/src/styles/tokens.css, and mobile/lib/design/tokens.dart.");
}
