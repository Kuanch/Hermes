import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/main.dart';

void main() {
  testWidgets('App launches successfully', (WidgetTester tester) async {
    await tester.pumpWidget(const ThsrTicketHelperApp());
    expect(find.text('THSR Auto Booking Helper'), findsOneWidget);
  });
}
