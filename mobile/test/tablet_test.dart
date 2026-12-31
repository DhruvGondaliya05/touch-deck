import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/settings_store.dart';
import 'package:touch_deck_mobile/ui/keys.dart';
import 'package:touch_deck_mobile/ui/tablet_screen.dart';

void main() {
  group('PenPressureEngine', () {
    test('speed mode presses heavy when slow and tapers thin when fast', () {
      final slow = PenPressureEngine.computeNormalized(
        mode: TabletPressureMode.speed,
        curve: TabletPressureCurve.linear,
        constantPressure: 0.6,
        heavyHold: false,
        isStylus: false,
        sawVariablePressure: false,
        rawPressure: 1.0,
        rawSize: 0.04,
        velocityDpPerSec: 60,
        prevSmoothed: 0.5,
      );
      final fast = PenPressureEngine.computeNormalized(
        mode: TabletPressureMode.speed,
        curve: TabletPressureCurve.linear,
        constantPressure: 0.6,
        heavyHold: false,
        isStylus: false,
        sawVariablePressure: false,
        rawPressure: 1.0,
        rawSize: 0.04,
        velocityDpPerSec: 1200,
        prevSmoothed: 0.5,
      );
      expect(slow, greaterThan(fast));
      expect(PenPressureEngine.toWin32Pressure(slow), greaterThan(500));
    });

    test('slider mode honors steady pressure and heavyHold forces 100%', () {
      final steady = PenPressureEngine.computeNormalized(
        mode: TabletPressureMode.slider,
        curve: TabletPressureCurve.linear,
        constantPressure: 0.42,
        heavyHold: false,
        isStylus: false,
        sawVariablePressure: false,
        rawPressure: 1.0,
        rawSize: 0.04,
        velocityDpPerSec: 500,
        prevSmoothed: 0.5,
      );
      expect(steady, closeTo(0.42, 0.001));

      final heavy = PenPressureEngine.computeNormalized(
        mode: TabletPressureMode.slider,
        curve: TabletPressureCurve.firm,
        constantPressure: 0.42,
        heavyHold: true,
        isStylus: false,
        sawVariablePressure: false,
        rawPressure: 0.2,
        rawSize: 0.02,
        velocityDpPerSec: 900,
        prevSmoothed: 0.2,
      );
      expect(heavy, 1.0);
    });

    test(
      'autoStylus uses real pen pressure and falls back for constant finger',
      () {
        final stylus = PenPressureEngine.computeNormalized(
          mode: TabletPressureMode.autoStylus,
          curve: TabletPressureCurve.linear,
          constantPressure: 0.65,
          heavyHold: false,
          isStylus: true,
          sawVariablePressure: false,
          rawPressure: 0.35,
          rawSize: 0.03,
          velocityDpPerSec: 100,
          prevSmoothed: 0.5,
        );
        expect(stylus, closeTo(0.35, 0.001));

        final finger = PenPressureEngine.computeNormalized(
          mode: TabletPressureMode.autoStylus,
          curve: TabletPressureCurve.linear,
          constantPressure: 0.55,
          heavyHold: false,
          isStylus: false,
          sawVariablePressure: false,
          rawPressure: 1.0,
          rawSize: 0.03,
          velocityDpPerSec: 100,
          prevSmoothed: 0.5,
        );
        expect(finger, closeTo(0.55, 0.001));
      },
    );

    test('size mode maps owner 0.020..0.051 range without clamping flat', () {
      final light = PenPressureEngine.computeNormalized(
        mode: TabletPressureMode.size,
        curve: TabletPressureCurve.linear,
        constantPressure: 0.6,
        heavyHold: false,
        isStylus: false,
        sawVariablePressure: false,
        rawPressure: 1.0,
        rawSize: 0.020,
        velocityDpPerSec: 100,
        prevSmoothed: 0.5,
      );
      final heavy = PenPressureEngine.computeNormalized(
        mode: TabletPressureMode.size,
        curve: TabletPressureCurve.linear,
        constantPressure: 0.6,
        heavyHold: false,
        isStylus: false,
        sawVariablePressure: false,
        rawPressure: 1.0,
        rawSize: 0.051,
        velocityDpPerSec: 100,
        prevSmoothed: 0.5,
      );
      expect(heavy, greaterThan(light + 0.3));
    });

    test(
      '16:9 guide rect pillarboxes wider landscape canvas symmetrically',
      () {
        final r = computeTabletGuideRect(const Size(720, 270), true);
        expect(r.width, closeTo(480, 0.5));
        expect(r.left, closeTo(120, 0.5));
        final (cx, cy) = mapOffsetToPenU16(r.center, r);
        expect((cx - 32768).abs(), lessThanOrEqualTo(1));
        expect((cy - 32768).abs(), lessThanOrEqualTo(1));
      },
    );
  });

  testWidgets(
    'TabletScreen sends strokes, Express Keys, and lifts on dispose',
    (tester) async {
      final p = TouchDeckTheme.paletteFor(
        TouchDeckThemeId.fieldStudio,
        Brightness.dark,
      );
      final dgEvents = <int>[];
      final relEvents = <int>[];
      final keys = <(int, bool)>[];
      var currentSettings = const TouchDeckSettings();

      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: MaterialApp(
            theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
            home: Scaffold(
              body: TabletScreen(
                pcName: 'THUNDER',
                palette: p,
                settings: currentSettings,
                onSettingsChanged: (s) => currentSettings = s,
                onBackToHome: () {},
                onToggleOrientation: (_) {},
                onOpenProbe: () {},
                onPenStateOverride: ({
                  required seq,
                  required flags,
                  required x,
                  required y,
                  required pressure,
                  required tiltX,
                  required tiltY,
                }) => dgEvents.add(flags),
                onPenReliableOverride: ({
                  required seq,
                  required flags,
                  required x,
                  required y,
                  required pressure,
                  required tiltX,
                  required tiltY,
                }) => relEvents.add(flags),
                onKeyEventOverride: ({required keyCode, required down}) =>
                    keys.add((keyCode, down)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Undo Express Key sends Ctrl+Z combo cleanly.
      await tester.tap(find.byKey(const Key('tablet_undo_btn')));
      await tester.pump();
      expect(keys, contains((TdKey.ctrl, true)));
      expect(keys, contains((TdKey.keyZ, true)));
      expect(keys, contains((TdKey.keyZ, false)));
      expect(keys, contains((TdKey.ctrl, false)));

      // Drag across canvas sends reliable contact-down, datagram moves, reliable lift.
      final canvasCenter = tester.getCenter(
        find.byKey(const Key('tablet_canvas')),
      );
      final g = await tester.startGesture(canvasCenter - const Offset(60, 0));
      await g.moveBy(const Offset(120, 20));
      await g.up();
      await tester.pump();

      expect(dgEvents, isNotEmpty);
      expect(relEvents.first & TdPenFlag.inContact, isNonZero);
      expect(relEvents.last, 0);

      // Disposing TabletScreen must send a reliable neutral lift (flags == 0).
      await tester.pumpWidget(const SizedBox.shrink());
      expect(relEvents.last, 0);
    },
  );

  testWidgets('TabletScreen renders cleanly in portrait at 1.3x scale', (
    tester,
  ) async {
    final p = TouchDeckTheme.paletteFor(
      TouchDeckThemeId.fieldStudio,
      Brightness.dark,
    );
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: MaterialApp(
          theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
          home: Scaffold(
            body: TabletScreen(
              pcName: 'THUNDER',
              palette: p,
              settings: const TouchDeckSettings(),
              onSettingsChanged: (_) {},
              onBackToHome: () {},
              onToggleOrientation: (_) {},
              onOpenProbe: () {},
              onPenStateOverride: ({
                required seq,
                required flags,
                required x,
                required y,
                required pressure,
                required tiltX,
                required tiltY,
              }) {},
              onPenReliableOverride: ({
                required seq,
                required flags,
                required x,
                required y,
                required pressure,
                required tiltX,
                required tiltY,
              }) {},
              onKeyEventOverride: ({required keyCode, required down}) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('tablet_landscape_dialog')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
