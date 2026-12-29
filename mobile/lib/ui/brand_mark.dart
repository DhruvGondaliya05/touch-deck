import 'package:flutter/material.dart';

import '../design/tokens.dart';

/// Theme-specific minimalist Touch Deck brand emblem matching DESIGN.md.
class TouchDeckBrandMark extends StatelessWidget {
  const TouchDeckBrandMark({super.key, required this.palette, this.size = 20});

  final TouchDeckPalette palette;
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _BrandMarkPainter(palette),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  _BrandMarkPainter(this.palette);
  final TouchDeckPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 20.0;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = palette.textPrimary
      ..strokeWidth = 1.6 * s
      ..strokeCap = StrokeCap.round;
    final signalFill = Paint()
      ..style = PaintingStyle.fill
      ..color = palette.signal;
    final signalStroke = Paint()
      ..style = PaintingStyle.stroke
      ..color = palette.signal
      ..strokeWidth = 1.8 * s
      ..strokeCap = StrokeCap.round;

    switch (palette.id) {
      case TouchDeckThemeId.monolith:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(2.5 * s, 2.5 * s, 15 * s, 15 * s),
            Radius.circular(4 * s),
          ),
          stroke,
        );
        canvas.drawCircle(Offset(10 * s, 10 * s), 3.1 * s, signalFill);
      case TouchDeckThemeId.atelierStone:
        stroke.strokeWidth = 1.3 * s;
        canvas.drawCircle(Offset(10 * s, 10 * s), 7.2 * s, stroke);
        canvas.drawCircle(Offset(10 * s, 10 * s), 2.8 * s, signalFill);
      case TouchDeckThemeId.amberConsole:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(2.5 * s, 4.5 * s, 15 * s, 11 * s),
            Radius.circular(2.5 * s),
          ),
          stroke,
        );
        signalStroke.strokeWidth = 2.2 * s;
        canvas.drawLine(
          Offset(6.5 * s, 10 * s),
          Offset(13.5 * s, 10 * s),
          signalStroke,
        );
      case TouchDeckThemeId.copperWorkshop:
        final path = Path()
          ..moveTo(10 * s, 2 * s)
          ..lineTo(17 * s, 6 * s)
          ..lineTo(17 * s, 14 * s)
          ..lineTo(10 * s, 18 * s)
          ..lineTo(3 * s, 14 * s)
          ..lineTo(3 * s, 6 * s)
          ..close();
        canvas.drawPath(path, stroke);
        canvas.drawCircle(Offset(10 * s, 10 * s), 2.6 * s, signalFill);
      case TouchDeckThemeId.ultravioletLab:
        canvas.drawCircle(Offset(8.2 * s, 10 * s), 5.2 * s, stroke);
        signalStroke.strokeWidth = 1.6 * s;
        canvas.drawCircle(Offset(12.6 * s, 10 * s), 3.6 * s, signalStroke);
      case TouchDeckThemeId.fieldStudio:
        canvas.drawCircle(Offset(10 * s, 10 * s), 7.4 * s, stroke);
        canvas.drawCircle(Offset(10 * s, 10 * s), 2.8 * s, signalFill);
    }
  }

  @override
  bool shouldRepaint(covariant _BrandMarkPainter oldDelegate) =>
      oldDelegate.palette.id != palette.id ||
      oldDelegate.palette.signal != palette.signal ||
      oldDelegate.palette.textPrimary != palette.textPrimary;
}
