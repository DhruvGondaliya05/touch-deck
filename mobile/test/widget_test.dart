import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/main.dart';
import 'package:touch_deck_mobile/settings_store.dart';
import 'package:touch_deck_mobile/ui/controller_nav.dart';
import 'package:touch_deck_mobile/ui/sheets.dart';
import 'package:touch_deck_mobile/ui/trackpad_screen.dart';

void main() {
  testWidgets('Shows unpaired QR pairing screen when init fails safely', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const TouchDeckApp(initError: 'Test init failure'));
    await tester.pumpAndSettle();

    expect(find.text('Touch Deck'), findsOneWidget);
    expect(find.text('Pair your PC'), findsOneWidget);
    expect(find.text('Scan QR Code'), findsOneWidget);
    expect(find.text('Test init failure'), findsOneWidget);
  });

  testWidgets('Unpaired screen renders cleanly in landscape', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const TouchDeckApp(initError: 'Test init failure'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Pair your PC'), findsOneWidget);
    expect(find.text('Scan QR Code'), findsOneWidget);
  });

  testWidgets('TrackpadScreen adapts cleanly to portrait and landscape', (
    WidgetTester tester,
  ) async {
    final palette = TouchDeckTheme.paletteFor(
      TouchDeckThemeId.fieldStudio,
      Brightness.dark,
    );
    bool? lastOrientationRequest;

    Widget buildAt(String pcName) => MaterialApp(
      theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
      home: Scaffold(
        body: SafeArea(
          child: TrackpadScreen(
            pcName: pcName,
            pcFpShort: '5C19-6199',
            palette: palette,
            settings: const TouchDeckSettings(),
            metrics: null,
            nativeProbe: const {},
            onSettingsChanged: (_) {},
            onDisconnect: () {},
            onResetProbes: () {},
            onToggleOrientation: (toLand) => lastOrientationRequest = toLand,
            onOpenDecks: () {},
          ),
        ),
      ),
    );

    // Narrow portrait with a long PC name
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(buildAt('WORKSTATION-GAMING-LONG-NAME'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Rotate to wide landscape'), findsOneWidget);
    expect(
      find.textContaining('Tip: tap rotate above for wide landscape'),
      findsOneWidget,
    );
    expect(find.text('tap'), findsOneWidget);
    expect(find.text('hold'), findsNWidgets(3));

    await tester.tap(find.byTooltip('Rotate to wide landscape'));
    await tester.pump();
    expect(lastOrientationRequest, isTrue);

    // Short landscape (800x360)
    tester.view.physicalSize = const Size(800, 360);
    await tester.pumpWidget(buildAt('DESKTOP-HOME'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Switch to portrait'), findsOneWidget);
    await tester.tap(find.byTooltip('Switch to portrait'));
    await tester.pump();
    expect(lastOrientationRequest, isFalse);
  });

  testWidgets(
    'Keyboard and Settings sheets render cleanly in short landscape',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 360);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final palette = TouchDeckTheme.paletteFor(
        TouchDeckThemeId.fieldStudio,
        Brightness.dark,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  TextButton(
                    onPressed: () => showKeyboardSheet(
                      context: ctx,
                      palette: palette,
                      haptics: false,
                      onTypeUnicode: (_) {},
                      onTapKey: (_) {},
                      onShortcut: (_, _) {},
                    ),
                    child: const Text('Open Keys'),
                  ),
                  TextButton(
                    onPressed: () => showSettingsSheet(
                      context: ctx,
                      initial: const TouchDeckSettings(),
                      onChanged: (_) {},
                    ),
                    child: const Text('Open Settings'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Keys'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Win Start'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Settings'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Field Studio'), findsOneWidget);
      expect(find.text('Ultraviolet Lab'), findsOneWidget);
    },
  );

  test('Settings JSON round-trips theme and trackpad options', () {
    const original = TouchDeckSettings(
      themeId: TouchDeckThemeId.amberConsole,
      themeMode: ThemeMode.light,
      sensitivity: 2.2,
      acceleration: false,
      naturalScroll: false,
      leftHanded: true,
      haptics: false,
    );
    final decoded = TouchDeckSettings.fromJson(original.toJson());
    expect(decoded.themeId, TouchDeckThemeId.amberConsole);
    expect(decoded.themeMode, ThemeMode.light);
    expect(decoded.sensitivity, 2.2);
    expect(decoded.acceleration, false);
    expect(decoded.naturalScroll, false);
    expect(decoded.leftHanded, true);
    expect(decoded.haptics, false);
  });

  testWidgets('ControllerNavBar fits 4 tabs with large font scaling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final palette = TouchDeckTheme.paletteFor(
      TouchDeckThemeId.fieldStudio,
      Brightness.dark,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: Scaffold(
            body: const SizedBox.shrink(),
            bottomNavigationBar: ControllerNavBar(
              current: ControllerTab.trackpad,
              palette: palette,
              isLandscape: false,
              blenderConnected: true,
              haptics: false,
              onSelect: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Trackpad'), findsOneWidget);
    expect(find.text('Decks'), findsOneWidget);
    expect(find.text('Blender'), findsOneWidget);
    expect(find.text('Gamepad'), findsOneWidget);
  });
}
