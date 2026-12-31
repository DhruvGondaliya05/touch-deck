import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/ui/pen_probe_screen.dart';

void main() {
  test(
    'PenProbeStats verdicts classify stylus, finger, size, and constant',
    () {
      const stylus = PenProbeStats(
        sampleCount: 40,
        stylusCount: 40,
        lastTool: 'stylus',
        pressureDistinct: 24,
      );
      expect(stylus.verdict, contains('Active stylus pressure ready'));

      const fingerVar = PenProbeStats(
        sampleCount: 40,
        fingerCount: 40,
        lastTool: 'finger',
        pressureDistinct: 12,
      );
      expect(fingerVar.verdict, contains('Finger pressure varies'));

      const sizeOnly = PenProbeStats(
        sampleCount: 40,
        fingerCount: 40,
        pressureDistinct: 1,
        sizeDistinct: 10,
      );
      expect(sizeOnly.verdict, contains('contact size varies'));

      const constant = PenProbeStats(
        sampleCount: 40,
        fingerCount: 40,
        pressureLast: 1.0,
        pressureDistinct: 1,
        sizeDistinct: 1,
      );
      expect(constant.verdict, contains('Constant pressure only'));
    },
  );

  for (final sz in const [Size(360, 780), Size(800, 360)]) {
    testWidgets(
      'PenProbeScreen renders cleanly at ${sz.width}x${sz.height} with 1.3x scale',
      (tester) async {
        tester.view.physicalSize = sz;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final p = TouchDeckTheme.paletteFor(
          TouchDeckThemeId.fieldStudio,
          Brightness.dark,
        );
        var back = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
              child: Scaffold(
                body: PenProbeScreen(
                  palette: p,
                  haptics: false,
                  onBack: () => back += 1,
                  statsOverride: const PenProbeStats(
                    sampleCount: 25,
                    fingerCount: 25,
                    lastTool: 'finger',
                    pressureMin: 0.25,
                    pressureMax: 0.90,
                    pressureLast: 0.65,
                    pressureDistinct: 9,
                    sizeMin: 0.04,
                    sizeMax: 0.14,
                    sizeDistinct: 7,
                    estimatedHz: 120,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('pen_probe_canvas')), findsOneWidget);
        await tester.tap(find.byKey(const Key('pen_probe_back_btn')));
        expect(back, 1);
      },
    );
  }
}
