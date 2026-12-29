import 'package:flutter_test/flutter_test.dart';
import 'package:touch_deck_mobile/main.dart';

void main() {
  testWidgets('Shows Milestone 0 ready message', (WidgetTester tester) async {
    await tester.pumpWidget(const TouchDeckApp());

    expect(find.text('Touch Deck'), findsOneWidget);
    expect(find.text('Milestone 0 ready'), findsOneWidget);
  });
}
