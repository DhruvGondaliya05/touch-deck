import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/ui/keys.dart';
import 'package:touch_deck_mobile/ui/presentation_screen.dart';

void main() {
  for (final sz in const [Size(360, 780), Size(800, 360)]) {
    testWidgets(
      'PresentationScreen renders cleanly at ${sz.width}x${sz.height} with 1.3x scale',
      (tester) async {
        tester.view.physicalSize = sz;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final p = TouchDeckTheme.paletteFor(
          TouchDeckThemeId.fieldStudio,
          Brightness.dark,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
              child: Scaffold(
                body: PresentationScreen(
                  pcName: 'Studio-PC',
                  palette: p,
                  rttMedianUs: 8100,
                  haptics: false,
                  onBackToHome: () {},
                  onToggleOrientation: (_) {},
                  onKeyTapOverride: (_) {},
                  onPointerMoveOverride: (_, _, _, _) {},
                  onPointerEndOverride: (_, _, _, _) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byKey(const Key('pres_back_btn')), findsOneWidget);
        expect(find.byKey(const Key('pres_next_btn')), findsOneWidget);
        expect(find.byKey(const Key('pres_prev_btn')), findsOneWidget);
      },
    );
  }

  testWidgets('PresentationScreen sends slide keys, timer ticks, & spotlight', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final keys = <int>[];
    final moves = <(int, int, int, int)>[];
    final ends = <(int, int, int, int)>[];
    var backCalls = 0;
    final p = TouchDeckTheme.paletteFor(
      TouchDeckThemeId.amberConsole,
      Brightness.dark,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: TouchDeckTheme.dark(id: TouchDeckThemeId.amberConsole),
        home: Scaffold(
          body: PresentationScreen(
            pcName: 'Deck-PC',
            palette: p,
            rttMedianUs: 7600,
            haptics: false,
            onBackToHome: () => backCalls += 1,
            onToggleOrientation: (_) {},
            onKeyTapOverride: keys.add,
            onPointerMoveOverride: (e, s, x, y) => moves.add((e, s, x, y)),
            onPointerEndOverride: (e, s, x, y) => ends.add((e, s, x, y)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('pres_next_btn')));
    await tester.tap(find.byKey(const Key('pres_prev_btn')));
    await tester.tap(find.byKey(const Key('pres_start_btn')));
    await tester.tap(find.byKey(const Key('pres_esc_btn')));
    await tester.tap(find.byKey(const Key('pres_black_btn')));
    await tester.tap(find.byKey(const Key('pres_white_btn')));
    await tester.pumpAndSettle();
    expect(keys, [
      TdKey.arrowRight,
      TdKey.arrowLeft,
      TdKey.f5,
      TdKey.escape,
      TdKey.keyB,
      TdKey.keyW,
    ]);

    // Timer countdown preset 5m
    await tester.tap(find.text('5m'));
    await tester.pumpAndSettle();
    expect(find.text('05:00'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pres_timer_toggle')));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('04:58'), findsOneWidget);

    // Spotlight pad drag & lift
    final toggle = find.byKey(const Key('pres_spot_toggle'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final pad = find.byKey(const Key('pres_spot_pad'));
    await tester.ensureVisible(pad);
    await tester.drag(pad, const Offset(30, -10));
    await tester.pumpAndSettle();
    expect(moves, isNotEmpty);
    expect(ends, isNotEmpty);

    await tester.tap(find.byKey(const Key('pres_back_btn')));
    await tester.pumpAndSettle();
    expect(backCalls, 1);
  });
}
