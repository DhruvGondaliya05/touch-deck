import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/blender_models.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/main.dart';
import 'package:touch_deck_mobile/pairing_store.dart';
import 'package:touch_deck_mobile/settings_store.dart';
import 'package:touch_deck_mobile/ui/app_shell.dart';
import 'package:touch_deck_mobile/ui/hub_tabs.dart';

void main() {
  testWidgets(
    'AppShell navigates across Home, Controllers, Share, and Settings in portrait & landscape',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        const TouchDeckApp(initError: 'Test init failure'),
      );
      await tester.pumpAndSettle();

      // Home tab (unpaired)
      expect(tester.takeException(), isNull);
      expect(find.text('Pair your PC'), findsOneWidget);
      expect(find.text('Scan QR Code'), findsOneWidget);

      // Controllers tab
      await tester.tap(find.text('Controllers'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Presentation Remote'), findsOneWidget);
      expect(find.text('Drawing Tablet'), findsOneWidget);
      expect(find.text('Blender 5.2 Control'), findsOneWidget);
      await tester.tap(find.text('OBS & Video Presets'));
      await tester.pumpAndSettle();
      expect(find.text('Presets & Community Gallery'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      // Share tab
      await tester.tap(find.text('Share'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('1-Tap Clipboard Sync'), findsOneWidget);

      // Settings tab (theme switching works even unpaired!)
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Field Studio'), findsOneWidget);
      expect(find.text('Ultraviolet Lab'), findsOneWidget);
      await tester.tap(find.text('Amber Console'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Short landscape check (800x360)
      tester.view.physicalSize = const Size(800, 360);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('AppShellNavBar fits 4 tabs at 360 dp with 1.3x font scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final id in TouchDeckThemeId.values) {
      final p = TouchDeckTheme.paletteFor(id, Brightness.dark);
      await tester.pumpWidget(
        MaterialApp(
          theme: TouchDeckTheme.dark(id: id),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: Scaffold(
              body: const SizedBox.shrink(),
              bottomNavigationBar: AppShellNavBar(
                current: HubTab.home,
                palette: p,
                isLandscape: false,
                connected: true,
                haptics: false,
                onSelect: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Overflow in ${id.id}');
    }
  });

  testWidgets('Paired HubHomeTab shows Quick Launch and connects cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    ActiveController? launched;
    final p = TouchDeckTheme.paletteFor(
      TouchDeckThemeId.fieldStudio,
      Brightness.dark,
    );
    final ctrl = TextEditingController();
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: TouchDeckTheme.dark(id: TouchDeckThemeId.fieldStudio),
        home: Scaffold(
          body: SafeArea(
            child: HubHomeTab(
              palette: p,
              settings: const TouchDeckSettings(),
              pairedPc: const PairedPcRecord(
                pcName: 'THUNDER',
                pcFpHex: 'abcd',
                pcFpShort: 'ABCD-1234',
                lastAddr: '192.168.29.150:47830',
              ),
              connected: true,
              connecting: false,
              mdnsAddr: '192.168.29.150:47830',
              rttMedianUs: 8100,
              blenderState: const BlenderState(connected: true, mode: 'SCULPT'),
              error: null,
              initError: null,
              showManual: false,
              manualAddrController: ctrl,
              onScanQr: () {},
              onPasteQr: () {},
              onConnect: () {},
              onDisconnect: () {},
              onLaunchController: (c) => launched = c,
              onOpenDoctor: () {},
              onToggleManual: () {},
              onGoToTab: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('THUNDER'), findsOneWidget);
    expect(find.text('8.1 ms'), findsOneWidget);
    expect(find.text('SCULPT'), findsOneWidget);

    await tester.tap(find.text('Gamepad'));
    await tester.pump();
    expect(launched, ActiveController.gamepad);
  });
}
