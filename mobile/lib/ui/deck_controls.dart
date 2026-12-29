import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../deck_models.dart';
import '../design/tokens.dart';

/// Paints all 6 curated Touch Deck rotary dial styles matching `mockups.js`.
class ThemeDialPainter extends CustomPainter {
  const ThemeDialPainter({required this.palette, required this.fraction});

  final TouchDeckPalette palette;
  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    final p = palette;
    final pct = fraction.clamp(0.0, 1.0);
    final cx = size.width / 2;
    final cy = size.height / 2;
    final scale = size.shortestSide / 80.0;
    final center = Offset(cx, cy);
    final angleDeg = -135.0 + pct * 270.0;
    final rad = ((angleDeg - 90.0) * math.pi) / 180.0;

    switch (p.dialStyle) {
      case TouchDeckDialStyle.apertureTicks:
        for (int i = 0; i < 36; i++) {
          final a = ((i * 10 - 90) * math.pi) / 180.0;
          final major = i % 9 == 0;
          final r1 = (major ? 29.0 : 32.0) * scale;
          final r2 = 36.0 * scale;
          canvas.drawLine(
            Offset(cx + r1 * math.cos(a), cy + r1 * math.sin(a)),
            Offset(cx + r2 * math.cos(a), cy + r2 * math.sin(a)),
            Paint()
              ..color = (major ? p.textPrimary : p.textSecondary).withValues(
                alpha: major ? 0.8 : 0.45,
              )
              ..strokeWidth = (major ? 1.5 : 1.0) * scale,
          );
        }
        canvas.drawCircle(center, 24 * scale, Paint()..color = p.key);
        canvas.drawCircle(
          center,
          24 * scale,
          Paint()
            ..color = p.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 * scale,
        );
        canvas.drawLine(
          center,
          Offset(
            cx + 18 * scale * math.cos(rad),
            cy + 18 * scale * math.sin(rad),
          ),
          Paint()
            ..color = p.signal
            ..strokeWidth = 2.8 * scale
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(center, 3.4 * scale, Paint()..color = p.textPrimary);

      case TouchDeckDialStyle.detentBead:
        canvas.drawCircle(
          center,
          32 * scale,
          Paint()
            ..color = p.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 * scale,
        );
        canvas.drawCircle(center, 24 * scale, Paint()..color = p.key);
        canvas.drawCircle(
          center,
          24 * scale,
          Paint()
            ..color = p.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 * scale,
        );
        canvas.drawCircle(
          Offset(
            cx + 17 * scale * math.cos(rad),
            cy + 17 * scale * math.sin(rad),
          ),
          4.5 * scale,
          Paint()..color = p.signal,
        );
        canvas.drawCircle(center, 4.5 * scale, Paint()..color = p.well);

      case TouchDeckDialStyle.vuArc:
        const count = 15;
        for (int i = 0; i < count; i++) {
          final a = ((-225.0 + (i / (count - 1)) * 270.0) * math.pi) / 180.0;
          final lit = i / (count - 1) <= pct;
          canvas.drawLine(
            Offset(
              cx + 28 * scale * math.cos(a),
              cy + 28 * scale * math.sin(a),
            ),
            Offset(
              cx + 35 * scale * math.cos(a),
              cy + 35 * scale * math.sin(a),
            ),
            Paint()
              ..color = lit ? p.signal : p.borderControl.withValues(alpha: 0.45)
              ..strokeWidth = (lit ? 2.4 : 1.7) * scale
              ..strokeCap = StrokeCap.round,
          );
        }
        canvas.drawCircle(center, 22 * scale, Paint()..color = p.key);
        canvas.drawCircle(
          center,
          22 * scale,
          Paint()
            ..color = p.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 * scale,
        );
        canvas.drawLine(
          center,
          Offset(
            cx + 16 * scale * math.cos(rad),
            cy + 16 * scale * math.sin(rad),
          ),
          Paint()
            ..color = p.signal
            ..strokeWidth = 2.8 * scale
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(center, 3.2 * scale, Paint()..color = p.textPrimary);

      case TouchDeckDialStyle.knurledCaliper:
        const dashes = 32;
        for (int i = 0; i < dashes; i++) {
          final a = (i / dashes) * math.pi * 2;
          canvas.drawLine(
            Offset(
              cx + 31 * scale * math.cos(a),
              cy + 31 * scale * math.sin(a),
            ),
            Offset(
              cx + 34 * scale * math.cos(a),
              cy + 34 * scale * math.sin(a),
            ),
            Paint()
              ..color = p.borderControl
              ..strokeWidth = 2.0 * scale,
          );
        }
        canvas.drawCircle(center, 24 * scale, Paint()..color = p.key);
        canvas.drawCircle(
          center,
          24 * scale,
          Paint()
            ..color = p.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 * scale,
        );
        canvas.drawLine(
          Offset(
            cx + 10 * scale * math.cos(rad),
            cy + 10 * scale * math.sin(rad),
          ),
          Offset(
            cx + 21 * scale * math.cos(rad),
            cy + 21 * scale * math.sin(rad),
          ),
          Paint()
            ..color = p.signal
            ..strokeWidth = 3.4 * scale
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(center, 6 * scale, Paint()..color = p.well);

      case TouchDeckDialStyle.dualOrbit:
        canvas.drawCircle(
          center,
          32 * scale,
          Paint()
            ..color = p.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4 * scale,
        );
        canvas.drawCircle(
          center,
          22 * scale,
          Paint()
            ..color = p.signal.withValues(alpha: 0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6 * scale,
        );
        canvas.drawCircle(center, 12 * scale, Paint()..color = p.key);
        canvas.drawCircle(
          center,
          12 * scale,
          Paint()
            ..color = p.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 * scale,
        );
        canvas.drawCircle(
          Offset(
            cx + 32 * scale * math.cos(rad),
            cy + 32 * scale * math.sin(rad),
          ),
          4.4 * scale,
          Paint()..color = p.signal,
        );

      case TouchDeckDialStyle.encoderRing:
        final r = 30 * scale;
        canvas.drawCircle(
          center,
          r,
          Paint()
            ..color = p.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.8 * scale,
        );
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: r),
          (-225.0 * math.pi) / 180.0,
          pct * ((270.0 * math.pi) / 180.0),
          false,
          Paint()
            ..color = p.signal
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.8 * scale
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawCircle(center, 18 * scale, Paint()..color = p.key);
        canvas.drawCircle(
          center,
          18 * scale,
          Paint()
            ..color = p.hairline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 * scale,
        );
        canvas.drawCircle(
          Offset(
            cx + 11 * scale * math.cos(rad),
            cy + 11 * scale * math.sin(rad),
          ),
          2.8 * scale,
          Paint()..color = p.signal,
        );
    }
  }

  @override
  bool shouldRepaint(covariant ThemeDialPainter old) =>
      old.fraction != fraction ||
      old.palette.id != palette.id ||
      old.palette.brightness != palette.brightness;
}

class DeckKeyTile extends StatefulWidget {
  const DeckKeyTile({
    super.key,
    required this.control,
    required this.palette,
    required this.active,
    required this.blocked,
    required this.haptics,
    required this.onTrigger,
    required this.onShowMeStart,
    required this.onShowMeEnd,
  });

  final PhoneDeckControl control;
  final TouchDeckPalette palette;
  final bool active;
  final bool blocked;
  final bool haptics;
  final VoidCallback onTrigger;
  final VoidCallback onShowMeStart;
  final VoidCallback onShowMeEnd;

  @override
  State<DeckKeyTile> createState() => _DeckKeyTileState();
}

class _DeckKeyTileState extends State<DeckKeyTile> {
  bool _pressed = false;
  bool _peeking = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final isLit = widget.active || _pressed;
    final bg = widget.blocked ? p.well : (isLit ? p.signal : p.key);
    final fg = widget.blocked
        ? p.textSecondary
        : (isLit ? p.onSignal : p.textPrimary);
    final borderColor = _peeking
        ? p.signal
        : (widget.blocked ? p.warn : (isLit ? p.signal : p.hairline));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) {
        setState(() => _pressed = false);
        if (_peeking) return;
        if (widget.haptics) HapticFeedback.selectionClick();
        widget.onTrigger();
      },
      onLongPressStart: (_) {
        if (widget.haptics) HapticFeedback.lightImpact();
        setState(() {
          _pressed = false;
          _peeking = true;
        });
        widget.onShowMeStart();
      },
      onLongPressEnd: (_) {
        setState(() => _peeking = false);
        widget.onShowMeEnd();
      },
      onLongPressCancel: () {
        setState(() => _peeking = false);
        widget.onShowMeEnd();
      },
      child: AnimatedContainer(
        duration: reduced ? Duration.zero : TouchDeckMetrics.pressDuration,
        curve: TouchDeckMetrics.motionCurve,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(p.controlRadius),
          border: Border.all(color: borderColor, width: _peeking ? 2.0 : 1.0),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              widget.control.label,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 13,
                height: 1.15,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                widget.blocked
                    ? 'Approve on PC'
                    : (widget.control.kind == DeckControlKind.toggle
                          ? (widget.active
                                ? 'ON'
                                : widget.control.shortcutLabel)
                          : widget.control.shortcutLabel),
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.monoFont,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: isLit ? p.onSignal : p.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RotaryDialWidget extends StatefulWidget {
  const RotaryDialWidget({
    super.key,
    required this.control,
    required this.palette,
    required this.haptics,
    required this.onStep,
    required this.onShowMeStart,
    required this.onShowMeEnd,
    this.onDragActive,
  });

  final PhoneDeckControl control;
  final TouchDeckPalette palette;
  final bool haptics;
  final ValueChanged<int> onStep;
  final VoidCallback onShowMeStart;
  final VoidCallback onShowMeEnd;
  final ValueChanged<bool>? onDragActive;

  @override
  State<RotaryDialWidget> createState() => _RotaryDialWidgetState();
}

class _RotaryDialWidgetState extends State<RotaryDialWidget> {
  double _pct = 0.5;
  double _dragAccum = 0;
  bool _peeking = false;

  void _handleDelta(double dy) {
    _dragAccum += -dy; // Drag up raises value.
    const stepPx = 18.0;
    if (_dragAccum.abs() >= stepPx) {
      final steps = (_dragAccum / stepPx).truncate();
      _dragAccum -= steps * stepPx;
      setState(() => _pct = (_pct + steps * 0.04).clamp(0.0, 1.0));
      if (widget.haptics) HapticFeedback.selectionClick();
      widget.onStep(steps.clamp(-6, 6));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final readout = widget.control.unit.isEmpty
        ? widget.control.shortcutLabel
        : '${(_pct * 100).round()} ${widget.control.unit}';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (_) => widget.onDragActive?.call(true),
      onVerticalDragUpdate: (d) => _handleDelta(d.delta.dy),
      onVerticalDragEnd: (_) {
        _dragAccum = 0;
        widget.onDragActive?.call(false);
      },
      onVerticalDragCancel: () {
        _dragAccum = 0;
        widget.onDragActive?.call(false);
      },
      onLongPressStart: (_) {
        if (widget.haptics) HapticFeedback.lightImpact();
        setState(() => _peeking = true);
        widget.onShowMeStart();
      },
      onLongPressEnd: (_) {
        setState(() => _peeking = false);
        widget.onShowMeEnd();
      },
      child: Container(
        decoration: BoxDecoration(
          color: p.well,
          borderRadius: BorderRadius.circular(p.panelRadius),
          border: Border.all(
            color: _peeking ? p.signal : p.hairline,
            width: _peeking ? 2.0 : 1.0,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                widget.control.label,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.bodyFont,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: ThemeDialPainter(palette: p, fraction: _pct),
                    ),
                  ),
                ),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                readout,
                maxLines: 1,
                style: TextStyle(
                  fontFamily: p.monoFont,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VerticalFaderWidget extends StatefulWidget {
  const VerticalFaderWidget({
    super.key,
    required this.control,
    required this.palette,
    required this.haptics,
    required this.onStep,
    required this.onShowMeStart,
    required this.onShowMeEnd,
    this.onDragActive,
  });

  final PhoneDeckControl control;
  final TouchDeckPalette palette;
  final bool haptics;
  final ValueChanged<int> onStep;
  final VoidCallback onShowMeStart;
  final VoidCallback onShowMeEnd;
  final ValueChanged<bool>? onDragActive;

  @override
  State<VerticalFaderWidget> createState() => _VerticalFaderWidgetState();
}

class _VerticalFaderWidgetState extends State<VerticalFaderWidget> {
  double _pct = 0.55;
  double _dragAccum = 0;
  bool _peeking = false;

  void _handleDrag(double dy) {
    _dragAccum += -dy;
    const stepPx = 16.0;
    if (_dragAccum.abs() >= stepPx) {
      final steps = (_dragAccum / stepPx).truncate();
      _dragAccum -= steps * stepPx;
      setState(() => _pct = (_pct + steps * 0.05).clamp(0.0, 1.0));
      if (widget.haptics) HapticFeedback.selectionClick();
      widget.onStep(steps.clamp(-6, 6));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final pctInt = (_pct * 100).round();

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (_) => widget.onDragActive?.call(true),
      onVerticalDragUpdate: (d) => _handleDrag(d.delta.dy),
      onVerticalDragEnd: (_) {
        _dragAccum = 0;
        widget.onDragActive?.call(false);
      },
      onVerticalDragCancel: () {
        _dragAccum = 0;
        widget.onDragActive?.call(false);
      },
      onLongPressStart: (_) {
        if (widget.haptics) HapticFeedback.lightImpact();
        setState(() => _peeking = true);
        widget.onShowMeStart();
      },
      onLongPressEnd: (_) {
        setState(() => _peeking = false);
        widget.onShowMeEnd();
      },
      child: Container(
        decoration: BoxDecoration(
          color: p.well,
          borderRadius: BorderRadius.circular(p.panelRadius),
          border: Border.all(
            color: _peeking ? p.signal : p.hairline,
            width: _peeking ? 2.0 : 1.0,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          children: [
            Text(
              widget.control.label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: p.bodyFont,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final h = constraints.maxHeight;
                  const knobH = 18.0;
                  final usable = (h - knobH).clamp(1.0, 600.0);
                  final knobBottom = (_pct * usable).clamp(0.0, usable);
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: TouchDeckMetrics.faderTrackWidth,
                        height: h,
                        decoration: BoxDecoration(
                          color: p.bg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        child: Container(
                          width: TouchDeckMetrics.faderTrackWidth,
                          height: (knobBottom + knobH / 2).clamp(0.0, h),
                          decoration: BoxDecoration(
                            color: p.signal,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: knobBottom,
                        child: Container(
                          width: 34,
                          height: knobH,
                          decoration: BoxDecoration(
                            color: p.key,
                            borderRadius: BorderRadius.circular(p.buttonRadius),
                            border: Border.all(color: p.borderControl),
                          ),
                          child: Center(
                            child: Container(
                              width: 14,
                              height: 2,
                              color: p.textPrimary.withValues(alpha: 0.78),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.control.unit.isEmpty
                  ? '$pctInt%'
                  : '$pctInt${widget.control.unit}',
              style: TextStyle(
                fontFamily: p.monoFont,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
