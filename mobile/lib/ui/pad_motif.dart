import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design/tokens.dart';

/// Paints each theme's subtle signature trackpad surface motif with zero assets.
class PadMotifPainter extends CustomPainter {
  const PadMotifPainter({required this.palette});

  final TouchDeckPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    switch (palette.padMotif) {
      case TouchDeckPadMotif.dotMatrix:
        final paint = Paint()..color = palette.patternDot;
        const step = 18.0;
        final cols = (size.width / step).floor();
        final rows = (size.height / step).floor();
        final ox = (size.width - (cols - 1) * step) / 2;
        final oy = (size.height - (rows - 1) * step) / 2;
        for (int r = 0; r < rows; r++) {
          for (int c = 0; c < cols; c++) {
            canvas.drawCircle(
              Offset(ox + c * step, oy + r * step),
              1.15,
              paint,
            );
          }
        }
      case TouchDeckPadMotif.cornerBrackets:
        final paint = Paint()
          ..color = palette.borderControl
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5;
        const m = 16.0;
        const l = 16.0;
        canvas.drawPath(
          Path()
            ..moveTo(m, m + l)
            ..lineTo(m, m)
            ..lineTo(m + l, m)
            ..moveTo(size.width - m - l, m)
            ..lineTo(size.width - m, m)
            ..lineTo(size.width - m, m + l)
            ..moveTo(m, size.height - m - l)
            ..lineTo(m, size.height - m)
            ..lineTo(m + l, size.height - m)
            ..moveTo(size.width - m - l, size.height - m)
            ..lineTo(size.width - m, size.height - m)
            ..lineTo(size.width - m, size.height - m - l),
          paint,
        );
      case TouchDeckPadMotif.concentricRipple:
        final paint = Paint()
          ..color = palette.hairline
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1;
        final center = Offset(size.width / 2, size.height / 2);
        final maxR = math.min(size.width, size.height) * 0.42;
        canvas.drawCircle(center, maxR, paint);
        canvas.drawCircle(center, maxR * 0.56, paint);
      case TouchDeckPadMotif.ruledLines:
        final paint = Paint()
          ..color = palette.hairline
          ..strokeWidth = 1.0;
        for (double y = 24; y < size.height - 16; y += 24) {
          canvas.drawLine(Offset(18, y), Offset(size.width - 18, y), paint);
        }
      case TouchDeckPadMotif.draftingReticle:
        final paint = Paint()
          ..color = palette.borderControl.withValues(alpha: 0.72)
          ..strokeWidth = 1.3;
        final midY = size.height / 2;
        final midX = size.width / 2;
        canvas.drawLine(Offset(14, midY), Offset(38, midY), paint);
        canvas.drawLine(
          Offset(size.width - 38, midY),
          Offset(size.width - 14, midY),
          paint,
        );
        canvas.drawLine(Offset(midX, 14), Offset(midX, 34), paint);
        canvas.drawLine(
          Offset(midX, size.height - 34),
          Offset(midX, size.height - 14),
          paint,
        );
      case TouchDeckPadMotif.chamferCorners:
        final paint = Paint()
          ..color = palette.borderControl.withValues(alpha: 0.8)
          ..strokeWidth = 1.4;
        canvas.drawLine(const Offset(14, 30), const Offset(30, 14), paint);
        canvas.drawLine(
          Offset(size.width - 30, size.height - 14),
          Offset(size.width - 14, size.height - 30),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(covariant PadMotifPainter oldDelegate) =>
      oldDelegate.palette.id != palette.id ||
      oldDelegate.palette.patternDot != palette.patternDot ||
      oldDelegate.palette.hairline != palette.hairline ||
      oldDelegate.palette.borderControl != palette.borderControl;
}
