// GENERATED FROM design/tokens.json — DO NOT EDIT BY HAND.
// Run `node design/generate_tokens.mjs` to regenerate.
// Compatible with Flutter 3.47.1 (package:flutter/material.dart).

import 'package:flutter/material.dart';

enum TouchDeckThemeId {
  fieldStudio('field-studio', 'Field Studio', 'Cobalt'),
  monolith('monolith', 'Monolith', 'Vermilion'),
  atelierStone('atelier-stone', 'Atelier Stone', 'Jade'),
  amberConsole('amber-console', 'Amber Console', 'Amber'),
  copperWorkshop('copper-workshop', 'Copper Workshop', 'Copper'),
  ultravioletLab('ultraviolet-lab', 'Ultraviolet Lab', 'Iris');

  const TouchDeckThemeId(this.id, this.displayName, this.signalName);
  final String id;
  final String displayName;
  final String signalName;

  static const TouchDeckThemeId defaultTheme = TouchDeckThemeId.fieldStudio;
}

enum TouchDeckPadMotif {
  dotMatrix,
  cornerBrackets,
  concentricRipple,
  ruledLines,
  draftingReticle,
  chamferCorners,
}

enum TouchDeckDialStyle {
  encoderRing,
  apertureTicks,
  detentBead,
  vuArc,
  knurledCaliper,
  dualOrbit,
}

class TouchDeckMetrics {
  const TouchDeckMetrics._();

  static const double space1 = 4.0;
  static const double space2 = 8.0;
  static const double space3 = 12.0;
  static const double space4 = 16.0;
  static const double space5 = 20.0;
  static const double space6 = 24.0;
  static const double space8 = 32.0;
  static const double minTouchTarget = 48.0;
  static const double minTouchGap = 8.0;
  static const double deckTileMin = 64.0;
  static const double dialSize = 88.0;
  static const double trackpadMinHeight = 260.0;
  static const double faderTrackWidth = 8.0;
  static const double faderKnobHeight = 18.0;
  static const Duration pressDuration = Duration(milliseconds: 120);
  static const Duration transitionDuration = Duration(milliseconds: 160);
  static const Duration panelDuration = Duration(milliseconds: 180);
  static const Curve motionCurve = Cubic(0.22, 1.0, 0.36, 1.0);
}

@immutable
class TouchDeckPalette extends ThemeExtension<TouchDeckPalette> {
  const TouchDeckPalette({
    required this.id,
    required this.brightness,
    required this.bg,
    required this.surface,
    required this.well,
    required this.key,
    required this.keyHover,
    required this.keyPressed,
    required this.hairline,
    required this.borderControl,
    required this.textPrimary,
    required this.textSecondary,
    required this.signal,
    required this.onSignal,
    required this.signalText,
    required this.ok,
    required this.warn,
    required this.danger,
    required this.focusRing,
    required this.patternDot,
    required this.shellRadius,
    required this.panelRadius,
    required this.controlRadius,
    required this.buttonRadius,
    required this.keyLip,
    required this.displayFont,
    required this.bodyFont,
    required this.monoFont,
    required this.padMotif,
    required this.dialStyle,
    required this.showLinkRail,
  });

  final TouchDeckThemeId id;
  final Brightness brightness;
  final Color bg;
  final Color surface;
  final Color well;
  final Color key;
  final Color keyHover;
  final Color keyPressed;
  final Color hairline;
  final Color borderControl;
  final Color textPrimary;
  final Color textSecondary;
  final Color signal;
  final Color onSignal;
  final Color signalText;
  final Color ok;
  final Color warn;
  final Color danger;
  final Color focusRing;
  final Color patternDot;
  final double shellRadius;
  final double panelRadius;
  final double controlRadius;
  final double buttonRadius;
  final double keyLip;
  final String displayFont;
  final String bodyFont;
  final String monoFont;
  final TouchDeckPadMotif padMotif;
  final TouchDeckDialStyle dialStyle;
  final bool showLinkRail;

  @override
  TouchDeckPalette copyWith({Color? signal, Color? onSignal}) {
    return TouchDeckPalette(
      id: id,
      brightness: brightness,
      bg: bg,
      surface: surface,
      well: well,
      key: key,
      keyHover: keyHover,
      keyPressed: keyPressed,
      hairline: hairline,
      borderControl: borderControl,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      signal: signal ?? this.signal,
      onSignal: onSignal ?? this.onSignal,
      signalText: signalText,
      ok: ok,
      warn: warn,
      danger: danger,
      focusRing: focusRing,
      patternDot: patternDot,
      shellRadius: shellRadius,
      panelRadius: panelRadius,
      controlRadius: controlRadius,
      buttonRadius: buttonRadius,
      keyLip: keyLip,
      displayFont: displayFont,
      bodyFont: bodyFont,
      monoFont: monoFont,
      padMotif: padMotif,
      dialStyle: dialStyle,
      showLinkRail: showLinkRail,
    );
  }

  @override
  TouchDeckPalette lerp(ThemeExtension<TouchDeckPalette>? other, double t) {
    if (other is! TouchDeckPalette) return this;
    return TouchDeckPalette(
      id: t < 0.5 ? id : other.id,
      brightness: t < 0.5 ? brightness : other.brightness,
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      well: Color.lerp(well, other.well, t)!,
      key: Color.lerp(key, other.key, t)!,
      keyHover: Color.lerp(keyHover, other.keyHover, t)!,
      keyPressed: Color.lerp(keyPressed, other.keyPressed, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      borderControl: Color.lerp(borderControl, other.borderControl, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      signal: Color.lerp(signal, other.signal, t)!,
      onSignal: Color.lerp(onSignal, other.onSignal, t)!,
      signalText: Color.lerp(signalText, other.signalText, t)!,
      ok: Color.lerp(ok, other.ok, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      focusRing: Color.lerp(focusRing, other.focusRing, t)!,
      patternDot: Color.lerp(patternDot, other.patternDot, t)!,
      shellRadius: t < 0.5 ? shellRadius : other.shellRadius,
      panelRadius: t < 0.5 ? panelRadius : other.panelRadius,
      controlRadius: t < 0.5 ? controlRadius : other.controlRadius,
      buttonRadius: t < 0.5 ? buttonRadius : other.buttonRadius,
      keyLip: t < 0.5 ? keyLip : other.keyLip,
      displayFont: t < 0.5 ? displayFont : other.displayFont,
      bodyFont: t < 0.5 ? bodyFont : other.bodyFont,
      monoFont: t < 0.5 ? monoFont : other.monoFont,
      padMotif: t < 0.5 ? padMotif : other.padMotif,
      dialStyle: t < 0.5 ? dialStyle : other.dialStyle,
      showLinkRail: t < 0.5 ? showLinkRail : other.showLinkRail,
    );
  }
}

class TouchDeckTheme {
  const TouchDeckTheme._();

  static TouchDeckPalette paletteFor(
    TouchDeckThemeId id,
    Brightness brightness,
  ) {
    final bool isDark = brightness == Brightness.dark;
    switch (id) {
      case TouchDeckThemeId.fieldStudio:
        return isDark ? _fieldStudioDark : _fieldStudioLight;
      case TouchDeckThemeId.monolith:
        return isDark ? _monolithDark : _monolithLight;
      case TouchDeckThemeId.atelierStone:
        return isDark ? _atelierStoneDark : _atelierStoneLight;
      case TouchDeckThemeId.amberConsole:
        return isDark ? _amberConsoleDark : _amberConsoleLight;
      case TouchDeckThemeId.copperWorkshop:
        return isDark ? _copperWorkshopDark : _copperWorkshopLight;
      case TouchDeckThemeId.ultravioletLab:
        return isDark ? _ultravioletLabDark : _ultravioletLabLight;
    }
  }

  static ThemeData build(TouchDeckThemeId id, Brightness brightness) {
    final TouchDeckPalette p = paletteFor(id, brightness);
    final ColorScheme scheme = ColorScheme(
      brightness: brightness,
      primary: p.signal,
      onPrimary: p.onSignal,
      secondary: p.key,
      onSecondary: p.textPrimary,
      error: p.danger,
      onError: brightness == Brightness.dark
          ? const Color(0xFF1A0707)
          : const Color(0xFFFFFFFF),
      surface: p.surface,
      onSurface: p.textPrimary,
      surfaceContainerLowest: p.well,
      surfaceContainerLow: p.bg,
      surfaceContainer: p.surface,
      surfaceContainerHigh: p.key,
      surfaceContainerHighest: p.keyHover,
      outline: p.borderControl,
      outlineVariant: p.hairline,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg,
      dividerColor: p.hairline,
      extensions: <ThemeExtension<dynamic>>[p],
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(
            TouchDeckMetrics.minTouchTarget,
            TouchDeckMetrics.minTouchTarget,
          ),
          backgroundColor: p.signal,
          foregroundColor: p.onSignal,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.buttonRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(
            TouchDeckMetrics.minTouchTarget,
            TouchDeckMetrics.minTouchTarget,
          ),
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.borderControl),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.buttonRadius),
          ),
        ),
      ),
    );
  }

  static ThemeData dark({
    TouchDeckThemeId id = TouchDeckThemeId.defaultTheme,
  }) => build(id, Brightness.dark);

  static ThemeData light({
    TouchDeckThemeId id = TouchDeckThemeId.defaultTheme,
  }) => build(id, Brightness.light);

  static const TouchDeckPalette _fieldStudioDark = TouchDeckPalette(
    id: TouchDeckThemeId.fieldStudio,
    brightness: Brightness.dark,
    bg: Color(0xFF14181F),
    surface: Color(0xFF1A2029),
    well: Color(0xFF0D1015),
    key: Color(0xFF202631),
    keyHover: Color(0xFF28303E),
    keyPressed: Color(0xFF181D26),
    hairline: Color(0xFF2C3545),
    borderControl: Color(0xFF61728F),
    textPrimary: Color(0xFFEEF3FA),
    textSecondary: Color(0xFFA6B4C8),
    signal: Color(0xFF5B9DFF),
    onSignal: Color(0xFF071224),
    signalText: Color(0xFF87B9FF),
    ok: Color(0xFF4FD69B),
    warn: Color(0xFFF2B857),
    danger: Color(0xFFFF878B),
    focusRing: Color(0xFF7AB1FF),
    patternDot: Color(0xFF384B6B),
    shellRadius: 22.0,
    panelRadius: 16.0,
    controlRadius: 14.0,
    buttonRadius: 999.0,
    keyLip: 0.0,
    displayFont: 'Albert Sans',
    bodyFont: 'Albert Sans',
    monoFont: 'IBM Plex Mono',
    padMotif: TouchDeckPadMotif.dotMatrix,
    dialStyle: TouchDeckDialStyle.encoderRing,
    showLinkRail: true,
  );

  static const TouchDeckPalette _fieldStudioLight = TouchDeckPalette(
    id: TouchDeckThemeId.fieldStudio,
    brightness: Brightness.light,
    bg: Color(0xFFEAEEF3),
    surface: Color(0xFFF3F6FA),
    well: Color(0xFFDCE2EA),
    key: Color(0xFFFAFBFD),
    keyHover: Color(0xFFFFFFFF),
    keyPressed: Color(0xFFE3E8F0),
    hairline: Color(0xFFC5CEDB),
    borderControl: Color(0xFF657792),
    textPrimary: Color(0xFF0F1826),
    textSecondary: Color(0xFF415269),
    signal: Color(0xFF1455D1),
    onSignal: Color(0xFFFFFFFF),
    signalText: Color(0xFF0E43AB),
    ok: Color(0xFF0C6B43),
    warn: Color(0xFF8A5300),
    danger: Color(0xFFAE1E28),
    focusRing: Color(0xFF1455D1),
    patternDot: Color(0xFF9FB1C9),
    shellRadius: 22.0,
    panelRadius: 16.0,
    controlRadius: 14.0,
    buttonRadius: 999.0,
    keyLip: 0.0,
    displayFont: 'Albert Sans',
    bodyFont: 'Albert Sans',
    monoFont: 'IBM Plex Mono',
    padMotif: TouchDeckPadMotif.dotMatrix,
    dialStyle: TouchDeckDialStyle.encoderRing,
    showLinkRail: true,
  );

  static const TouchDeckPalette _monolithDark = TouchDeckPalette(
    id: TouchDeckThemeId.monolith,
    brightness: Brightness.dark,
    bg: Color(0xFF121316),
    surface: Color(0xFF181A1E),
    well: Color(0xFF0B0C0E),
    key: Color(0xFF1F2126),
    keyHover: Color(0xFF282B31),
    keyPressed: Color(0xFF16181C),
    hairline: Color(0xFF2D3038),
    borderControl: Color(0xFF626775),
    textPrimary: Color(0xFFF4F4F6),
    textSecondary: Color(0xFFABACB6),
    signal: Color(0xFFF24E29),
    onSignal: Color(0xFF140906),
    signalText: Color(0xFFFF876B),
    ok: Color(0xFF4FD690),
    warn: Color(0xFFF2B857),
    danger: Color(0xFFFF8585),
    focusRing: Color(0xFFFF7A59),
    patternDot: Color(0xFF494D58),
    shellRadius: 18.0,
    panelRadius: 12.0,
    controlRadius: 10.0,
    buttonRadius: 8.0,
    keyLip: 0.0,
    displayFont: 'Hanken Grotesk',
    bodyFont: 'Hanken Grotesk',
    monoFont: 'JetBrains Mono',
    padMotif: TouchDeckPadMotif.cornerBrackets,
    dialStyle: TouchDeckDialStyle.apertureTicks,
    showLinkRail: false,
  );

  static const TouchDeckPalette _monolithLight = TouchDeckPalette(
    id: TouchDeckThemeId.monolith,
    brightness: Brightness.light,
    bg: Color(0xFFF3F2EE),
    surface: Color(0xFFFAF9F6),
    well: Color(0xFFE5E3DD),
    key: Color(0xFFFFFFFF),
    keyHover: Color(0xFFFCFBF8),
    keyPressed: Color(0xFFECEAE4),
    hairline: Color(0xFFCECBC3),
    borderControl: Color(0xFF6C6D74),
    textPrimary: Color(0xFF141518),
    textSecondary: Color(0xFF494B54),
    signal: Color(0xFFC22D0B),
    onSignal: Color(0xFFFFFFFF),
    signalText: Color(0xFFA62407),
    ok: Color(0xFF0F6E40),
    warn: Color(0xFF875100),
    danger: Color(0xFFAE1F25),
    focusRing: Color(0xFFC22D0B),
    patternDot: Color(0xFFB8B5AC),
    shellRadius: 18.0,
    panelRadius: 12.0,
    controlRadius: 10.0,
    buttonRadius: 8.0,
    keyLip: 0.0,
    displayFont: 'Hanken Grotesk',
    bodyFont: 'Hanken Grotesk',
    monoFont: 'JetBrains Mono',
    padMotif: TouchDeckPadMotif.cornerBrackets,
    dialStyle: TouchDeckDialStyle.apertureTicks,
    showLinkRail: false,
  );

  static const TouchDeckPalette _atelierStoneDark = TouchDeckPalette(
    id: TouchDeckThemeId.atelierStone,
    brightness: Brightness.dark,
    bg: Color(0xFF131615),
    surface: Color(0xFF191E1C),
    well: Color(0xFF0C0F0E),
    key: Color(0xFF1F2523),
    keyHover: Color(0xFF28302D),
    keyPressed: Color(0xFF171C1A),
    hairline: Color(0xFF2C3632),
    borderControl: Color(0xFF5C6D66),
    textPrimary: Color(0xFFF1F3F1),
    textSecondary: Color(0xFFA6B3AD),
    signal: Color(0xFF4FD198),
    onSignal: Color(0xFF061810),
    signalText: Color(0xFF76E2B3),
    ok: Color(0xFF5EE0A6),
    warn: Color(0xFFF0BC5E),
    danger: Color(0xFFFF8D85),
    focusRing: Color(0xFF68DCA9),
    patternDot: Color(0xFF43534C),
    shellRadius: 26.0,
    panelRadius: 18.0,
    controlRadius: 16.0,
    buttonRadius: 999.0,
    keyLip: 0.0,
    displayFont: 'Newsreader',
    bodyFont: 'Onest',
    monoFont: 'JetBrains Mono',
    padMotif: TouchDeckPadMotif.concentricRipple,
    dialStyle: TouchDeckDialStyle.detentBead,
    showLinkRail: false,
  );

  static const TouchDeckPalette _atelierStoneLight = TouchDeckPalette(
    id: TouchDeckThemeId.atelierStone,
    brightness: Brightness.light,
    bg: Color(0xFFF5F4F0),
    surface: Color(0xFFFBFAF7),
    well: Color(0xFFE7E5DE),
    key: Color(0xFFFFFFFF),
    keyHover: Color(0xFFFDFDFB),
    keyPressed: Color(0xFFEDECE6),
    hairline: Color(0xFFCFCCC3),
    borderControl: Color(0xFF63726B),
    textPrimary: Color(0xFF161D1A),
    textSecondary: Color(0xFF45524C),
    signal: Color(0xFF106944),
    onSignal: Color(0xFFFFFFFF),
    signalText: Color(0xFF0B5436),
    ok: Color(0xFF0F6842),
    warn: Color(0xFF855200),
    danger: Color(0xFFA6221B),
    focusRing: Color(0xFF106944),
    patternDot: Color(0xFFBAB6AB),
    shellRadius: 26.0,
    panelRadius: 18.0,
    controlRadius: 16.0,
    buttonRadius: 999.0,
    keyLip: 0.0,
    displayFont: 'Newsreader',
    bodyFont: 'Onest',
    monoFont: 'JetBrains Mono',
    padMotif: TouchDeckPadMotif.concentricRipple,
    dialStyle: TouchDeckDialStyle.detentBead,
    showLinkRail: false,
  );

  static const TouchDeckPalette _amberConsoleDark = TouchDeckPalette(
    id: TouchDeckThemeId.amberConsole,
    brightness: Brightness.dark,
    bg: Color(0xFF171512),
    surface: Color(0xFF1E1B17),
    well: Color(0xFF0F0E0C),
    key: Color(0xFF25211C),
    keyHover: Color(0xFF302B24),
    keyPressed: Color(0xFF1B1814),
    hairline: Color(0xFF363028),
    borderControl: Color(0xFF786B5A),
    textPrimary: Color(0xFFF6F0E6),
    textSecondary: Color(0xFFBAB0A0),
    signal: Color(0xFFF0A52E),
    onSignal: Color(0xFF1A1104),
    signalText: Color(0xFFF8C062),
    ok: Color(0xFF69D692),
    warn: Color(0xFFF8C062),
    danger: Color(0xFFFF8D85),
    focusRing: Color(0xFFF5B54B),
    patternDot: Color(0xFF4F4639),
    shellRadius: 16.0,
    panelRadius: 10.0,
    controlRadius: 8.0,
    buttonRadius: 8.0,
    keyLip: 2.0,
    displayFont: 'Bricolage Grotesque',
    bodyFont: 'Bricolage Grotesque',
    monoFont: 'IBM Plex Mono',
    padMotif: TouchDeckPadMotif.ruledLines,
    dialStyle: TouchDeckDialStyle.vuArc,
    showLinkRail: false,
  );

  static const TouchDeckPalette _amberConsoleLight = TouchDeckPalette(
    id: TouchDeckThemeId.amberConsole,
    brightness: Brightness.light,
    bg: Color(0xFFF4EFE6),
    surface: Color(0xFFFBF7F0),
    well: Color(0xFFE6DFD2),
    key: Color(0xFFFFFCF6),
    keyHover: Color(0xFFFFFFFF),
    keyPressed: Color(0xFFEEE7DB),
    hairline: Color(0xFFCFC6B6),
    borderControl: Color(0xFF746652),
    textPrimary: Color(0xFF1F1911),
    textSecondary: Color(0xFF514636),
    signal: Color(0xFF945A00),
    onSignal: Color(0xFFFFFFFF),
    signalText: Color(0xFF784800),
    ok: Color(0xFF14693B),
    warn: Color(0xFF7A4B00),
    danger: Color(0xFFA62219),
    focusRing: Color(0xFF945A00),
    patternDot: Color(0xFFBCB19E),
    shellRadius: 16.0,
    panelRadius: 10.0,
    controlRadius: 8.0,
    buttonRadius: 8.0,
    keyLip: 2.0,
    displayFont: 'Bricolage Grotesque',
    bodyFont: 'Bricolage Grotesque',
    monoFont: 'IBM Plex Mono',
    padMotif: TouchDeckPadMotif.ruledLines,
    dialStyle: TouchDeckDialStyle.vuArc,
    showLinkRail: false,
  );

  static const TouchDeckPalette _copperWorkshopDark = TouchDeckPalette(
    id: TouchDeckThemeId.copperWorkshop,
    brightness: Brightness.dark,
    bg: Color(0xFF171311),
    surface: Color(0xFF1F1916),
    well: Color(0xFF100C0A),
    key: Color(0xFF27201C),
    keyHover: Color(0xFF332924),
    keyPressed: Color(0xFF1D1714),
    hairline: Color(0xFF3A2F29),
    borderControl: Color(0xFF786257),
    textPrimary: Color(0xFFF6EDE6),
    textSecondary: Color(0xFFC0ABA0),
    signal: Color(0xFFE38659),
    onSignal: Color(0xFF1C0D06),
    signalText: Color(0xFFF4A984),
    ok: Color(0xFF69D498),
    warn: Color(0xFFF2BC62),
    danger: Color(0xFFFF8D87),
    focusRing: Color(0xFFEC9B72),
    patternDot: Color(0xFF5A4940),
    shellRadius: 14.0,
    panelRadius: 12.0,
    controlRadius: 11.0,
    buttonRadius: 10.0,
    keyLip: 0.0,
    displayFont: 'Archivo',
    bodyFont: 'Archivo',
    monoFont: 'JetBrains Mono',
    padMotif: TouchDeckPadMotif.draftingReticle,
    dialStyle: TouchDeckDialStyle.knurledCaliper,
    showLinkRail: false,
  );

  static const TouchDeckPalette _copperWorkshopLight = TouchDeckPalette(
    id: TouchDeckThemeId.copperWorkshop,
    brightness: Brightness.light,
    bg: Color(0xFFF1E9E0),
    surface: Color(0xFFF9F3EC),
    well: Color(0xFFE3D8CB),
    key: Color(0xFFFDFAF6),
    keyHover: Color(0xFFFFFFFF),
    keyPressed: Color(0xFFECE2D6),
    hairline: Color(0xFFCBBDAE),
    borderControl: Color(0xFF785E50),
    textPrimary: Color(0xFF221712),
    textSecondary: Color(0xFF523E34),
    signal: Color(0xFF9E3F16),
    onSignal: Color(0xFFFFFFFF),
    signalText: Color(0xFF82310F),
    ok: Color(0xFF14683D),
    warn: Color(0xFF824E00),
    danger: Color(0xFFA3211A),
    focusRing: Color(0xFF9E3F16),
    patternDot: Color(0xFFB9A794),
    shellRadius: 14.0,
    panelRadius: 12.0,
    controlRadius: 11.0,
    buttonRadius: 10.0,
    keyLip: 0.0,
    displayFont: 'Archivo',
    bodyFont: 'Archivo',
    monoFont: 'JetBrains Mono',
    padMotif: TouchDeckPadMotif.draftingReticle,
    dialStyle: TouchDeckDialStyle.knurledCaliper,
    showLinkRail: false,
  );

  static const TouchDeckPalette _ultravioletLabDark = TouchDeckPalette(
    id: TouchDeckThemeId.ultravioletLab,
    brightness: Brightness.dark,
    bg: Color(0xFF14131D),
    surface: Color(0xFF1B1927),
    well: Color(0xFF0D0C14),
    key: Color(0xFF211F2E),
    keyHover: Color(0xFF2C293D),
    keyPressed: Color(0xFF191724),
    hairline: Color(0xFF322E47),
    borderControl: Color(0xFF706796),
    textPrimary: Color(0xFFF1EFFA),
    textSecondary: Color(0xFFB0AAC6),
    signal: Color(0xFFA994FF),
    onSignal: Color(0xFF130C29),
    signalText: Color(0xFFC7B8FF),
    ok: Color(0xFF5EDDA4),
    warn: Color(0xFFF2BE68),
    danger: Color(0xFFFF8F9F),
    focusRing: Color(0xFFB8A6FF),
    patternDot: Color(0xFF4A4468),
    shellRadius: 20.0,
    panelRadius: 14.0,
    controlRadius: 13.0,
    buttonRadius: 12.0,
    keyLip: 0.0,
    displayFont: 'Sora',
    bodyFont: 'Sora',
    monoFont: 'JetBrains Mono',
    padMotif: TouchDeckPadMotif.chamferCorners,
    dialStyle: TouchDeckDialStyle.dualOrbit,
    showLinkRail: false,
  );

  static const TouchDeckPalette _ultravioletLabLight = TouchDeckPalette(
    id: TouchDeckThemeId.ultravioletLab,
    brightness: Brightness.light,
    bg: Color(0xFFEFEDF6),
    surface: Color(0xFFF7F5FC),
    well: Color(0xFFE1DCEB),
    key: Color(0xFFFCFBFF),
    keyHover: Color(0xFFFFFFFF),
    keyPressed: Color(0xFFEAE6F3),
    hairline: Color(0xFFC6BFD8),
    borderControl: Color(0xFF635985),
    textPrimary: Color(0xFF191529),
    textSecondary: Color(0xFF494163),
    signal: Color(0xFF5538C2),
    onSignal: Color(0xFFFFFFFF),
    signalText: Color(0xFF452BA8),
    ok: Color(0xFF106843),
    warn: Color(0xFF825000),
    danger: Color(0xFFA61E3C),
    focusRing: Color(0xFF5538C2),
    patternDot: Color(0xFFADA5C4),
    shellRadius: 20.0,
    panelRadius: 14.0,
    controlRadius: 13.0,
    buttonRadius: 12.0,
    keyLip: 0.0,
    displayFont: 'Sora',
    bodyFont: 'Sora',
    monoFont: 'JetBrains Mono',
    padMotif: TouchDeckPadMotif.chamferCorners,
    dialStyle: TouchDeckDialStyle.dualOrbit,
    showLinkRail: false,
  );
}
