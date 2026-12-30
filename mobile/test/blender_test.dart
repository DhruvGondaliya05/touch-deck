import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/blender_models.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/ui/blender_screen.dart';

void main() {
  test('BlenderState parses valid JSON and defaults safely', () {
    expect(BlenderState.tryParse(null).connected, isFalse);
    final st = BlenderState.tryParse(
      '{"connected":true,"version":"5.2.0 LTS","mode":"SCULPT","workspace":"Sculpting","brushSize":64,"brushStrength":0.75,"frame":12,"frameStart":1,"frameEnd":250,"savedViewsMask":3}',
    );
    expect(st.connected, isTrue);
    expect(st.mode, 'SCULPT');
    expect(st.brushSize, 64);
    expect(st.savedViewsMask, 3);
  });

  testWidgets('BlenderScreen renders in narrow portrait and short landscape', (
    WidgetTester tester,
  ) async {
    const st = BlenderState(
      connected: true,
      version: '5.2.0 LTS',
      mode: 'OBJECT',
      workspace: 'Layout',
      activeObject: 'Cube',
      brushSize: 48,
      brushStrength: 0.6,
      frame: 10,
      frameStart: 1,
      frameEnd: 120,
    );

    final palette = TouchDeckTheme.paletteFor(
      TouchDeckThemeId.fieldStudio,
      Brightness.dark,
    );
    final cmds = <String>[];

    Widget wrap(BlenderState state) => MaterialApp(
      theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
      home: Scaffold(
        body: SafeArea(
          child: BlenderScreen(
            pcName: 'THUNDER',
            palette: palette,
            state: state,
            rttMedianUs: 8100,
            haptics: false,
            onBackToHome: () {},
            onSwitchToTrackpad: () {},
            onToggleOrientation: (_) {},
            onNavOverride: (_, _, _, _, _) {},
            onCmdOverride: (c, i, u) => cmds.add('$c:$i:$u'),
          ),
        ),
      ),
    );

    // Narrow portrait (360x780)
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(st));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('3D Viewport'), findsOneWidget);

    // Short landscape (800x360)
    tester.view.physicalSize = const Size(800, 360);
    await tester.pumpWidget(wrap(st));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Switch to Sculpt tab and verify command emitted.
    await tester.tap(find.text('Sculpt'));
    await tester.pumpAndSettle();
    expect(cmds.contains('${BlCmd.setMode}:0:2'), isTrue);
    expect(find.text('Brush Size'), findsOneWidget);
    expect(find.text('Strength'), findsOneWidget);
  });

  testWidgets('3D pad Orbit/Pan/Zoom pills emit independent running totals', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final navEvents = <String>[];
    final palette = TouchDeckTheme.paletteFor(
      TouchDeckThemeId.fieldStudio,
      Brightness.dark,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
        home: Scaffold(
          body: SafeArea(
            child: BlenderScreen(
              pcName: 'THUNDER',
              palette: palette,
              state: const BlenderState(
                connected: true,
                version: '5.2.0 LTS',
                mode: 'OBJECT',
              ),
              rttMedianUs: 8100,
              haptics: false,
              onBackToHome: () {},
              onSwitchToTrackpad: () {},
              onToggleOrientation: (_) {},
              onNavOverride: (k, e, s, a, b) => navEvents.add('$k:$s:$a:$b'),
              onCmdOverride: (_, _, _) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Pan pill -> 1-finger drag sends accumulating running totals for Pan!
    await tester.tap(find.text('Pan'));
    await tester.pump();
    final center = tester.getCenter(find.text('3D Viewport'));
    final g = await tester.startGesture(center);
    await g.moveBy(const Offset(10, 0));
    await g.moveBy(const Offset(10, 0));
    await g.up();
    await tester.pump();

    expect(navEvents, ['${BlNavKind.pan}:1:10:0', '${BlNavKind.pan}:2:20:0']);

    // Tap Zoom pill -> vertical drag sends running total Zoom.
    navEvents.clear();
    await tester.tap(find.text('Zoom'));
    await tester.pump();
    final g2 = await tester.startGesture(center);
    await g2.moveBy(const Offset(0, -15));
    await g2.moveBy(const Offset(0, -15));
    await g2.up();
    await tester.pump();

    expect(navEvents, ['${BlNavKind.zoom}:1:15:0', '${BlNavKind.zoom}:2:30:0']);
  });

  testWidgets('Remounting BlenderScreen advances orbit epoch monotonically', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final epochs = <int>[];
    final palette = TouchDeckTheme.paletteFor(
      TouchDeckThemeId.fieldStudio,
      Brightness.dark,
    );

    Widget screen(Key key) => MaterialApp(
      theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
      home: Scaffold(
        body: SafeArea(
          child: BlenderScreen(
            key: key,
            pcName: 'THUNDER',
            palette: palette,
            state: const BlenderState(
              connected: true,
              version: '5.2.0 LTS',
              mode: 'OBJECT',
            ),
            rttMedianUs: 8100,
            haptics: false,
            onBackToHome: () {},
            onSwitchToTrackpad: () {},
            onToggleOrientation: (_) {},
            onNavOverride: (k, e, s, a, b) {
              if (k == BlNavKind.orbit) epochs.add(e);
            },
            onCmdOverride: (_, _, _) {},
          ),
        ),
      ),
    );

    await tester.pumpWidget(screen(const ValueKey('bl-1')));
    await tester.pumpAndSettle();
    final c1 = tester.getCenter(find.text('3D Viewport'));
    final g1 = await tester.startGesture(c1);
    await g1.moveBy(const Offset(12, 0));
    await g1.up();
    await tester.pump();
    expect(epochs, isNotEmpty);
    final firstEpoch = epochs.last;

    // Simulate switching away and back (new State mount).
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(screen(const ValueKey('bl-2')));
    await tester.pumpAndSettle();
    epochs.clear();
    final c2 = tester.getCenter(find.text('3D Viewport'));
    final g2 = await tester.startGesture(c2);
    await g2.moveBy(const Offset(12, 0));
    await g2.up();
    await tester.pump();
    expect(epochs, isNotEmpty);
    expect(epochs.first, greaterThan(firstEpoch));
  });
}
