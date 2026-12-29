import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/deck_models.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/ui/deck_screen.dart';

const _sampleBundleJson = '''
{
  "schemaVersion": 1,
  "defaultDeckId": "desktop",
  "decks": [
    {
      "id": "desktop",
      "name": "Desktop",
      "appMatch": null,
      "autoSwitch": false,
      "approved": true,
      "controls": [
        {
          "id": "copy",
          "label": "Copy",
          "description": "Copies selected item",
          "shortcutLabel": "Ctrl+C",
          "actionKind": "key",
          "kind": "button",
          "col": 0,
          "row": 0,
          "colSpan": 1,
          "rowSpan": 1,
          "unit": ""
        },
        {
          "id": "vol_dial",
          "label": "Volume",
          "description": "Adjusts volume",
          "shortcutLabel": "Volume",
          "actionKind": "dial",
          "kind": "dial",
          "col": 2,
          "row": 0,
          "colSpan": 1,
          "rowSpan": 2,
          "unit": "%"
        },
        {
          "id": "scroll_fader",
          "label": "Scroll",
          "description": "Scrolls active window",
          "shortcutLabel": "Scroll",
          "actionKind": "dial",
          "kind": "slider",
          "col": 3,
          "row": 0,
          "colSpan": 1,
          "rowSpan": 2,
          "unit": "%"
        }
      ]
    },
    {
      "id": "blender-shortcuts",
      "name": "Blender · Edit",
      "appMatch": "blender.exe",
      "autoSwitch": true,
      "approved": true,
      "controls": [
        {
          "id": "bevel",
          "label": "Bevel",
          "description": "Rounds selected edges inside Blender Edit Mode",
          "shortcutLabel": "Ctrl+B",
          "actionKind": "key",
          "kind": "button",
          "col": 0,
          "row": 0,
          "colSpan": 1,
          "rowSpan": 1,
          "unit": ""
        },
        {
          "id": "xray",
          "label": "X-Ray",
          "description": "Toggles X-Ray shading",
          "shortcutLabel": "Alt+Z",
          "actionKind": "key",
          "kind": "toggle",
          "col": 1,
          "row": 0,
          "colSpan": 1,
          "rowSpan": 1,
          "unit": ""
        }
      ]
    }
  ]
}
''';

void main() {
  test('PhoneDeckBundle parses valid JSON and ignores invalid payloads', () {
    expect(PhoneDeckBundle.tryParse('not-json'), isNull);
    expect(PhoneDeckBundle.tryParse('{}'), isNull);
    final bundle = PhoneDeckBundle.tryParse(_sampleBundleJson)!;
    expect(bundle.decks.length, 2);
    expect(bundle.defaultDeckId, 'desktop');
    expect(bundle.decks[1].controls[0].label, 'Bevel');
  });

  testWidgets('DeckScreen renders across all 6 themes in short landscape', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final bundle = PhoneDeckBundle.tryParse(_sampleBundleJson)!;
    for (final id in TouchDeckThemeId.values) {
      for (final br in [Brightness.dark, Brightness.light]) {
        final palette = TouchDeckTheme.paletteFor(id, br);
        await tester.pumpWidget(
          MaterialApp(
            theme: br == Brightness.dark
                ? TouchDeckTheme.dark(id: id)
                : TouchDeckTheme.light(id: id),
            home: Scaffold(
              body: SafeArea(
                child: DeckScreen(
                  pcName: 'Test-PC',
                  palette: palette,
                  bundle: bundle,
                  activeDeckId: 'desktop',
                  activeApp: 'blender.exe',
                  rttMedianUs: 8100,
                  haptics: false,
                  onBackToHome: () {},
                  onSwitchToTrackpad: () {},
                  onToggleOrientation: (_) {},
                  onTriggerOverride: (_, _, _, _) {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
    'DeckScreen renders cleanly in narrow portrait and rotates on tap',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final bundle = PhoneDeckBundle.tryParse(_sampleBundleJson)!;
      bool? rotatedTo;

      for (final id in TouchDeckThemeId.values) {
        final palette = TouchDeckTheme.paletteFor(id, Brightness.dark);
        await tester.pumpWidget(
          MaterialApp(
            theme: TouchDeckTheme.dark(id: id),
            home: Scaffold(
              body: SafeArea(
                child: DeckScreen(
                  pcName: 'THUNDER-LONG-PC-NAME',
                  palette: palette,
                  bundle: bundle,
                  activeDeckId: 'desktop',
                  activeApp: 'blender.exe',
                  rttMedianUs: 8100,
                  haptics: false,
                  onBackToHome: () {},
                  onSwitchToTrackpad: () {},
                  onToggleOrientation: (toLand) => rotatedTo = toLand,
                  onTriggerOverride: (_, _, _, _) {},
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
      }

      expect(find.byTooltip('Rotate to wide landscape'), findsOneWidget);
      await tester.tap(find.byTooltip('Rotate to wide landscape'));
      await tester.pump();
      expect(rotatedTo, isTrue);

      // Long-press Show me in portrait works without covering tiles.
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Copy')),
      );
      await tester.pump(const Duration(milliseconds: 650));
      expect(find.text('Show me · Copy'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Show me · Copy'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Long-press shows Show me strip without firing action and Lock blocks auto-switch',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(915, 412);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final bundle = PhoneDeckBundle.tryParse(_sampleBundleJson)!;
      final palette = TouchDeckTheme.paletteFor(
        TouchDeckThemeId.fieldStudio,
        Brightness.dark,
      );
      final triggers = <String>[];

      Widget wrap(String activeDeckId) => MaterialApp(
        theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
        home: Scaffold(
          body: SafeArea(
            child: DeckScreen(
              pcName: 'Test-PC',
              palette: palette,
              bundle: bundle,
              activeDeckId: activeDeckId,
              activeApp: 'desktop',
              rttMedianUs: 8100,
              haptics: false,
              onBackToHome: () {},
              onSwitchToTrackpad: () {},
              onToggleOrientation: (_) {},
              onTriggerOverride: (d, c, p, v) => triggers.add('$d:$c:$p:$v'),
            ),
          ),
        ),
      );

      await tester.pumpWidget(wrap('desktop'));
      await tester.pumpAndSettle();

      // Long-press Copy -> shows "Show me" bar without triggering PC action.
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Copy')),
      );
      await tester.pump(const Duration(milliseconds: 650));
      expect(find.text('Show me · Copy'), findsOneWidget);
      expect(triggers, isEmpty);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.text('Show me · Copy'), findsNothing);
      expect(triggers, isEmpty);

      // Quick tap Copy -> fires trigger once.
      await tester.tap(find.text('Copy'));
      await tester.pump();
      expect(triggers, ['desktop:copy:0:0']);

      // Lock deck blocks incoming auto-switch to Blender.
      await tester.tap(find.text('Lock deck'));
      await tester.pumpAndSettle();
      expect(find.text('Locked'), findsOneWidget);

      await tester.pumpWidget(wrap('blender-shortcuts'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Bevel'), findsNothing);

      // Unlocking resumes following the active deck from PC.
      await tester.tap(find.text('Locked'));
      await tester.pumpAndSettle();
      expect(find.text('Bevel'), findsOneWidget);
    },
  );
}
