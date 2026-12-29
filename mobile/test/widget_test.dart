import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/design/tokens.dart';
import 'package:touch_deck_mobile/main.dart';
import 'package:touch_deck_mobile/settings_store.dart';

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
}
