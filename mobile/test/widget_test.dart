import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/main.dart';

void main() {
  testWidgets('Shows unpaired QR pairing screen when init fails safely', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const TouchDeckApp(initError: 'Test mode — no native library'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Touch Deck'), findsOneWidget);
    expect(find.text('Scan QR Code'), findsOneWidget);
    expect(find.text('Paste pairing text (fallback)'), findsOneWidget);
  });
}
