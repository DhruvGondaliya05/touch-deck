import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/tokens.dart';

/// Shared sculptural, physical-instrument styling primitives matching
/// `desktop/src/tokens.css` (`--td-key-shadow`, `--td-well-shadow`,
/// `--td-key-lip`) across all 6 curated themes and Dark/Light modes.
///
/// Zero heavy shaders or blurs — pure lightweight gradients, borders, and
/// crisp box shadows so touch latency stays flat.
class TdDecor {
  const TdDecor._();

  static Color _lighten(Color c, double amt) =>
      Color.lerp(c, Colors.white, amt) ?? c;

  static Color _darken(Color c, double amt) =>
      Color.lerp(c, Colors.black, amt) ?? c;

  /// Raised physical keycap lighting & drop shadow (including Amber Console's
  /// solid stepped mechanical lip via `p.keyLip`).
  static BoxDecoration key(
    TouchDeckPalette p, {
    bool active = false,
    bool pressed = false,
    bool circle = false,
    double? radius,
    Color? borderColor,
    double borderWidth = 1.0,
  }) {
    final isDark = p.brightness == Brightness.dark;
    final hasLip = p.keyLip > 0;
    final baseColor = active ? p.signal : (pressed ? p.keyPressed : p.key);
    final topColor = pressed
        ? _darken(baseColor, isDark ? 0.08 : 0.03)
        : _lighten(
            baseColor,
            active ? (isDark ? 0.10 : 0.08) : (isDark ? 0.065 : 0.35),
          );
    final botColor = pressed
        ? baseColor
        : _darken(baseColor, active ? 0.06 : (isDark ? 0.07 : 0.04));

    final topRim = active
        ? Colors.white.withValues(alpha: isDark ? 0.28 : 0.24)
        : Colors.white.withValues(alpha: isDark ? 0.11 : 0.90);

    final shadows = pressed
        ? <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.08),
              offset: const Offset(0, 1),
              blurRadius: hasLip ? 0 : 2,
            ),
          ]
        : hasLip
        ? <BoxShadow>[
            BoxShadow(
              color: active
                  ? _darken(p.signal, 0.38)
                  : Colors.black.withValues(alpha: isDark ? 0.56 : 0.20),
              offset: Offset(0, isDark ? 3.5 : 2.5),
              blurRadius: 0,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.08),
              offset: const Offset(0, 5),
              blurRadius: 8,
              spreadRadius: -4,
            ),
          ]
        : <BoxShadow>[
            BoxShadow(
              color: active
                  ? p.signal.withValues(alpha: isDark ? 0.32 : 0.24)
                  : Colors.black.withValues(alpha: isDark ? 0.44 : 0.11),
              offset: const Offset(0, 2.5),
              blurRadius: active ? 10 : 5,
              spreadRadius: active ? -2 : -1,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.06),
              offset: const Offset(0, 1),
              blurRadius: 1,
            ),
          ];

    final effectiveBorder =
        borderColor ?? (active ? p.signal : (isDark ? topRim : p.hairline));

    return BoxDecoration(
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: circle
          ? null
          : BorderRadius.circular(radius ?? p.controlRadius),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [topColor, botColor],
      ),
      border: Border.all(
        color: effectiveBorder,
        width: borderColor != null ? borderWidth : (isDark ? 0.8 : 1.0),
      ),
      boxShadow: shadows,
    );
  }

  /// Recessed matte cavity (trackpad, scroll rail, stick well, icon well, status chip).
  static BoxDecoration well(
    TouchDeckPalette p, {
    bool circle = false,
    double? radius,
    Color? borderColor,
    double borderWidth = 1.0,
  }) {
    final isDark = p.brightness == Brightness.dark;
    return BoxDecoration(
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: circle
          ? null
          : BorderRadius.circular(radius ?? p.panelRadius),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          _darken(p.well, isDark ? 0.22 : 0.05),
          p.well,
          _lighten(p.well, isDark ? 0.025 : 0.03),
        ],
        stops: const [0.0, 0.18, 1.0],
      ),
      border: Border.all(
        color:
            borderColor ??
            (isDark ? Colors.white.withValues(alpha: 0.06) : p.hairline),
        width: borderWidth,
      ),
    );
  }

  /// Quiet machined card matching desktop `.panel`.
  static BoxDecoration surfaceCard(
    TouchDeckPalette p, {
    double? radius,
    Color? borderColor,
    double borderWidth = 1.0,
  }) {
    final isDark = p.brightness == Brightness.dark;
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius ?? p.panelRadius),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_lighten(p.surface, isDark ? 0.028 : 0.35), p.surface],
      ),
      border: Border.all(color: borderColor ?? p.hairline, width: borderWidth),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.26 : 0.06),
          offset: const Offset(0, 6),
          blurRadius: 16,
          spreadRadius: -10,
        ),
      ],
    );
  }

  /// Enhances generated `TouchDeckTheme` with each theme's real bundled fonts
  /// and crisp bespoke widget styling (sliders, switches, chips, dialogs, buttons).
  static ThemeData decorateTheme(ThemeData base, TouchDeckPalette p) {
    final isDark = p.brightness == Brightness.dark;
    final bodyText = TextStyle(fontFamily: p.bodyFont, color: p.textPrimary);
    final displayText = TextStyle(
      fontFamily: p.displayFont,
      color: p.textPrimary,
    );
    final textTheme = base.textTheme
        .apply(
          fontFamily: p.bodyFont,
          bodyColor: p.textPrimary,
          displayColor: p.textPrimary,
        )
        .copyWith(
          headlineSmall: displayText.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
          titleLarge: displayText.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
          titleMedium: bodyText.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          bodyMedium: bodyText.copyWith(fontSize: 14),
          bodySmall: bodyText.copyWith(fontSize: 12, color: p.textSecondary),
        );

    return base.copyWith(
      textTheme: textTheme,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          elevation: 0,
          backgroundColor: p.signal,
          foregroundColor: p.onSignal,
          textStyle: TextStyle(
            fontFamily: p.bodyFont,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.01,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.buttonRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: p.textPrimary,
          side: BorderSide(color: p.borderControl, width: 1.1),
          textStyle: TextStyle(
            fontFamily: p.bodyFont,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(p.buttonRadius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.signalText,
          textStyle: TextStyle(
            fontFamily: p.bodyFont,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.signal,
        inactiveTrackColor: p.well,
        thumbColor: p.key,
        overlayColor: p.signal.withValues(alpha: 0.16),
        trackHeight: 6,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 9,
          elevation: 2,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? p.onSignal : p.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.signal : p.well,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.signal : p.borderControl,
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.well,
        selectedColor: p.signal,
        labelStyle: TextStyle(
          fontFamily: p.bodyFont,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: p.bodyFont,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: p.onSignal,
        ),
        side: BorderSide(color: p.hairline),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.buttonRadius),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(p.panelRadius),
          side: BorderSide(
            color: isDark ? p.hairline : p.borderControl.withValues(alpha: 0.3),
          ),
        ),
      ),
    );
  }
}

/// Top-edge specular catch-light overlay for raised panels and recessed wells.
class TdInnerRimPainter extends CustomPainter {
  const TdInnerRimPainter({
    required this.radius,
    required this.isDark,
    this.recessed = false,
  });

  final double radius;
  final bool isDark;
  final bool recessed;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(radius),
    );
    if (recessed) {
      // Subtle dark inner top shadow to carve depth into trackpad / wells.
      final shadowPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: isDark ? 0.52 : 0.14),
            Colors.transparent,
          ],
          stops: const [0.0, 0.14],
        ).createShader(rect);
      canvas.drawRRect(rr, shadowPaint);
    } else {
      final rimPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: isDark ? 0.13 : 0.85),
            Colors.transparent,
          ],
          stops: const [0.0, 0.45],
        ).createShader(rect);
      canvas.drawRRect(rr, rimPaint);
    }
  }

  @override
  bool shouldRepaint(covariant TdInnerRimPainter old) =>
      old.radius != radius || old.isDark != isDark || old.recessed != recessed;
}

/// Crisp tactile button with real press travel (`translateY`) and optional haptic click.
class TdKeyCap extends StatefulWidget {
  const TdKeyCap({
    super.key,
    required this.palette,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.active = false,
    this.circle = false,
    this.radius,
    this.borderColor,
    this.padding,
    this.haptics = true,
  });

  final TouchDeckPalette palette;
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool active;
  final bool circle;
  final double? radius;
  final Color? borderColor;
  final EdgeInsetsGeometry? padding;
  final bool haptics;

  @override
  State<TdKeyCap> createState() => _TdKeyCapState();
}

class _TdKeyCapState extends State<TdKeyCap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final dur = reduced ? Duration.zero : const Duration(milliseconds: 90);
    final travel = _pressed ? (p.keyLip > 0 ? 2.0 : 1.0) : 0.0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _pressed = true),
      onTapCancel: () {
        if (_pressed) setState(() => _pressed = false);
      },
      onTapUp: widget.onTap == null
          ? null
          : (_) {
              setState(() => _pressed = false);
              if (widget.haptics) HapticFeedback.selectionClick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              setState(() => _pressed = false);
              if (widget.haptics) HapticFeedback.lightImpact();
              widget.onLongPress!();
            },
      child: AnimatedContainer(
        duration: dur,
        curve: TouchDeckMetrics.motionCurve,
        transform: Matrix4.translationValues(0, travel, 0),
        padding: widget.padding,
        decoration: TdDecor.key(
          p,
          active: widget.active,
          pressed: _pressed,
          circle: widget.circle,
          radius: widget.radius,
          borderColor: widget.borderColor,
        ),
        child: widget.child,
      ),
    );
  }
}

/// Sculpted primary signal CTA matching `phone-home.html` (`Connect to PC`, `Scan QR`).
class TdSignalButton extends StatefulWidget {
  const TdSignalButton({
    super.key,
    required this.palette,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 52,
    this.loading = false,
  });

  final TouchDeckPalette palette;
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;
  final bool loading;

  @override
  State<TdSignalButton> createState() => _TdSignalButtonState();
}

class _TdSignalButtonState extends State<TdSignalButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final enabled = widget.onPressed != null && !widget.loading;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final travel = _pressed && enabled ? (p.keyLip > 0 ? 2.0 : 1.5) : 0.0;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
      onTapCancel: () {
        if (_pressed) setState(() => _pressed = false);
      },
      onTapUp: enabled
          ? (_) {
              setState(() => _pressed = false);
              HapticFeedback.selectionClick();
              widget.onPressed!();
            }
          : null,
      child: Opacity(
        opacity: enabled || widget.loading ? 1.0 : 0.45,
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 95),
          curve: TouchDeckMetrics.motionCurve,
          transform: Matrix4.translationValues(0, travel, 0),
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: TdDecor.key(
            p,
            active: true,
            pressed: _pressed,
            radius: p.buttonRadius,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.loading) ...[
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: p.onSignal,
                  ),
                ),
                const SizedBox(width: 9),
              ] else if (widget.icon != null) ...[
                Icon(widget.icon, size: 19, color: p.onSignal),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: p.bodyFont,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.01,
                      color: p.onSignal,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Live horizontal signal rail (`Phone —— Local Wi-Fi —— PC`).
class TdLinkRail extends StatelessWidget {
  const TdLinkRail({
    super.key,
    required this.palette,
    required this.label,
    required this.connected,
  });

  final TouchDeckPalette palette;
  final String label;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final lineColor = connected
        ? p.signal
        : p.borderControl.withValues(alpha: 0.45);
    return Row(
      children: [
        Text(
          'Phone',
          style: TextStyle(
            fontFamily: p.monoFont,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            height: 2,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              color: lineColor,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: p.monoFont,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: p.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: Container(
            height: 2,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              color: lineColor,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          'PC',
          style: TextStyle(
            fontFamily: p.monoFont,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
      ],
    );
  }
}
