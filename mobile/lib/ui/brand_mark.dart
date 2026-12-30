import 'package:flutter/material.dart';

import '../design/tokens.dart';

/// Approved Touch Deck "Phone & PC" brand emblem (`design/logo/symbol-dark.svg`).
/// Automatically adapts to each theme's text and signal colors.
class TouchDeckBrandMark extends StatelessWidget {
  const TouchDeckBrandMark({super.key, required this.palette, this.size = 24});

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
    final s = size.width / 256.0;
    final mainPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = palette.textPrimary;
    final signalPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = palette.signal;

    // PC monitor frame cut cleanly around lower-right phone (no masks needed)
    final monitor = Path()
      ..moveTo(44 * s, 40 * s)
      ..lineTo(196 * s, 40 * s)
      ..arcToPoint(Offset(220 * s, 64 * s), radius: Radius.circular(24 * s))
      ..lineTo(220 * s, 66 * s)
      ..arcToPoint(Offset(196 * s, 66 * s), radius: Radius.circular(12 * s))
      ..lineTo(196 * s, 65 * s)
      ..arcToPoint(
        Offset(193 * s, 62 * s),
        radius: Radius.circular(3 * s),
        clockwise: false,
      )
      ..lineTo(47 * s, 62 * s)
      ..arcToPoint(
        Offset(44 * s, 65 * s),
        radius: Radius.circular(3 * s),
        clockwise: false,
      )
      ..lineTo(44 * s, 149 * s)
      ..arcToPoint(
        Offset(47 * s, 152 * s),
        radius: Radius.circular(3 * s),
        clockwise: false,
      )
      ..lineTo(132 * s, 152 * s)
      ..arcToPoint(Offset(132 * s, 176 * s), radius: Radius.circular(12 * s))
      ..lineTo(44 * s, 176 * s)
      ..arcToPoint(Offset(20 * s, 152 * s), radius: Radius.circular(24 * s))
      ..lineTo(20 * s, 64 * s)
      ..arcToPoint(Offset(44 * s, 40 * s), radius: Radius.circular(24 * s))
      ..close();
    canvas.drawPath(monitor, mainPaint);

    // Monitor stand bar
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(64 * s, 192 * s, 72 * s, 24 * s),
        Radius.circular(12 * s),
      ),
      mainPaint,
    );

    // Nested touch-phone controller with cutout screen
    final phone = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(162 * s, 94 * s, 74 * s, 122 * s),
          Radius.circular(18 * s),
        ),
      )
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(178 * s, 114 * s, 42 * s, 68 * s),
          Radius.circular(6 * s),
        ),
      );
    canvas.drawPath(phone, signalPaint);

    // Active touch point dot on phone screen
    canvas.drawCircle(Offset(199 * s, 148 * s), 10.5 * s, signalPaint);
  }

  @override
  bool shouldRepaint(covariant _BrandMarkPainter oldDelegate) =>
      oldDelegate.palette.signal != palette.signal ||
      oldDelegate.palette.textPrimary != palette.textPrimary;
}
