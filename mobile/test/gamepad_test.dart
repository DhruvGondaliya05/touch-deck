import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/gamepad_models.dart';
import 'package:touch_deck_mobile/ui/gamepad_screen.dart';

void main() {
  final darkPalette = TouchDeckTheme.paletteFor(
    TouchDeckThemeId.fieldStudio,
    Brightness.dark,
  );

  test(
    'computeTiltSteering respects dead zone, range, sensitivity, invert',
    () {
      expect(
        computeTiltSteering(
          angleDeg: 3.5,
          deadZoneDeg: 4.0,
          maxAngleDeg: 40.0,
          sensitivity: 1.0,
        ),
        0,
      );
      final right = computeTiltSteering(
        angleDeg: 22.0,
        deadZoneDeg: 4.0,
        maxAngleDeg: 40.0,
        sensitivity: 1.0,
      );
      expect(right, greaterThan(15000));
      expect(right, lessThan(17500));

      final inverted = computeTiltSteering(
        angleDeg: 22.0,
        deadZoneDeg: 4.0,
        maxAngleDeg: 40.0,
        sensitivity: 1.0,
        invert: true,
      );
      expect(inverted, -right);

      final full = computeTiltSteering(
        angleDeg: 80.0,
        deadZoneDeg: 4.0,
        maxAngleDeg: 40.0,
        sensitivity: 1.2,
      );
      expect(full, 32767);
    },
  );

  test(
    'applyRadialDeadZone clamps circle and flips Y to XInput up-positive',
    () {
      final dz = applyRadialDeadZone(
        const Offset(2, 2),
        radius: 50,
        deadZone: 0.1,
      );
      expect(dz.x, 0);
      expect(dz.y, 0);

      final upRight = applyRadialDeadZone(
        const Offset(80, -80),
        radius: 50,
        deadZone: 0.08,
      );
      expect(upRight.x, greaterThan(22000));
      expect(upRight.y, greaterThan(22000));
      expect(upRight.normX, closeTo(0.707, 0.01));
      expect(upRight.normY, closeTo(-0.707, 0.01));
    },
  );

  test('GamepadLayoutConfig JSON round-trip clamps safe ranges', () {
    final cfg = const GamepadLayoutConfig()
        .copyWith(
          tiltEnabled: true,
          tiltPosture: 'flat',
          tiltDeadZoneDeg: 6.5,
          tiltMaxAngleDeg: 50,
          tiltSensitivity: 1.4,
          tiltInvert: true,
          rumbleEnabled: false,
          rumbleStrength: 0.6,
        )
        .withPlacement(
          GamepadClusterId.abxy,
          const ClusterPlacement(dx: 0.9, dy: -0.9, scale: 3.0),
        );
    final decoded = GamepadLayoutConfig.fromJson(cfg.toJson());
    expect(decoded.tiltEnabled, isTrue);
    expect(decoded.tiltPosture, 'flat');
    expect(decoded.tiltDeadZoneDeg, 6.5);
    expect(decoded.tiltInvert, isTrue);
    expect(decoded.rumbleEnabled, isFalse);
    final p = decoded.placementFor(GamepadClusterId.abxy);
    expect(p.dx, 0.28);
    expect(p.dy, -0.28);
    expect(p.scale, 1.35);
    expect(safeScaledSize(48, 0.75), 48.0);
  });

  for (final sz in const [Size(915, 412), Size(800, 360), Size(360, 780)]) {
    testWidgets('GamepadScreen renders cleanly at ${sz.width}x${sz.height}', (
      tester,
    ) async {
      tester.view.physicalSize = sz;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
          home: Scaffold(
            body: GamepadScreen(
              pcName: 'Gaming-PC',
              palette: darkPalette,
              rttMedianUs: 8100,
              haptics: false,
              rumbleLarge: 0,
              rumbleSmall: 0,
              onBackToHome: () {},
              onOpenTabs: () {},
              onToggleOrientation: (_) {},
              onSendStateOverride: (_, _, _) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('gp_lt')), findsOneWidget);
      expect(find.byKey(const Key('gp_rt')), findsOneWidget);
      expect(find.byKey(const Key('gp_ls')), findsOneWidget);
      expect(find.byKey(const Key('gp_rs')), findsOneWidget);
      expect(find.byKey(const Key('gp_a')), findsOneWidget);
      expect(find.byKey(const Key('gp_back_btn')), findsOneWidget);

      if (sz.height >= sz.width) {
        expect(find.byKey(const Key('gp_landscape_dialog')), findsOneWidget);
        expect(
          find.byKey(const Key('gp_rotate_landscape_btn')),
          findsOneWidget,
        );
      } else {
        expect(find.byKey(const Key('gp_landscape_dialog')), findsNothing);
      }
    });
  }

  testWidgets(
    'GamepadScreen portrait dialog rotates and Back button exits cleanly',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var rotateCalls = 0;
      var backCalls = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
          home: Scaffold(
            body: GamepadScreen(
              pcName: 'Gaming-PC',
              palette: darkPalette,
              rttMedianUs: 8100,
              haptics: false,
              rumbleLarge: 0,
              rumbleSmall: 0,
              onBackToHome: () => backCalls += 1,
              onOpenTabs: () {},
              onToggleOrientation: (toLand) {
                if (toLand) rotateCalls += 1;
              },
              onSendStateOverride: (_, _, _) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('gp_rotate_landscape_btn')));
      await tester.pumpAndSettle();
      expect(rotateCalls, 1);
      expect(find.byKey(const Key('gp_landscape_dialog')), findsNothing);

      await tester.tap(find.byKey(const Key('gp_back_btn')));
      await tester.pumpAndSettle();
      expect(backCalls, 1);
    },
  );

  testWidgets(
    'GamepadScreen handles multitouch RT + A + LS and resets on dispose',
    (tester) async {
      tester.view.physicalSize = const Size(915, 412);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final events = <(int, GamepadInputState, bool)>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
          home: Scaffold(
            body: GamepadScreen(
              pcName: 'Gaming-PC',
              palette: darkPalette,
              rttMedianUs: 8100,
              haptics: false,
              rumbleLarge: 0,
              rumbleSmall: 0,
              onBackToHome: () {},
              onOpenTabs: () {},
              onToggleOrientation: (_) {},
              onSendStateOverride: (seq, state, reliable) {
                events.add((seq, state, reliable));
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final gRt = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('gp_rt'))),
        pointer: 1,
      );
      await tester.pump(const Duration(milliseconds: 20));
      final gA = await tester.startGesture(
        tester.getCenter(find.byKey(const Key('gp_a'))),
        pointer: 2,
      );
      await tester.pump(const Duration(milliseconds: 20));
      final lsCenter = tester.getCenter(find.byKey(const Key('gp_ls')));
      final gLs = await tester.startGesture(lsCenter, pointer: 3);
      await tester.pump(const Duration(milliseconds: 20));
      await gLs.moveBy(const Offset(36, 0));
      await tester.pump(const Duration(milliseconds: 20));

      final held = events.last.$2;
      expect(held.rightTrigger, 255);
      expect(held.buttons & GpBtn.a, isNonZero);
      expect(held.leftX, greaterThan(15000));

      // Releasing A sends reliable update while keeping RT and LS held.
      await gA.up();
      await tester.pump(const Duration(milliseconds: 20));
      expect(events.last.$3, isTrue);
      expect(events.last.$2.buttons & GpBtn.a, 0);
      expect(events.last.$2.rightTrigger, 255);
      expect(events.last.$2.leftX, greaterThan(15000));

      await gRt.up();
      await gLs.up();
      await tester.pump(const Duration(milliseconds: 20));

      // Disposing the screen sends reliable neutral reset (seq = 0).
      await tester.pumpWidget(const SizedBox.shrink());
      expect(events.last.$1, 0);
      expect(events.last.$2.isNeutral, isTrue);
      expect(events.last.$3, isTrue);
    },
  );
}
