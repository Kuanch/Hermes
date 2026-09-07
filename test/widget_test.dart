import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/main.dart';

void main() {
  testWidgets('App launches successfully', (WidgetTester tester) async {
    await tester.pumpWidget(const ThsrTicketHelperApp());
    expect(find.text('THSR Auto Booking Helper'), findsOneWidget);
  });

  testWidgets('Retry settings expose defaults and enforce safe ranges', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ThsrTicketHelperApp());

    final captchaField = tester.widget<TextFormField>(
      find.byKey(const Key('captchaFailureLimit')),
    );
    final transientField = tester.widget<TextFormField>(
      find.byKey(const Key('transientFailureLimit')),
    );
    final intervalField = tester.widget<TextFormField>(
      find.byKey(const Key('retryIntervalSeconds')),
    );
    final varianceField = tester.widget<TextFormField>(
      find.byKey(const Key('retryVarianceSeconds')),
    );

    expect(captchaField.controller!.text, '3');
    expect(transientField.controller!.text, '5');
    expect(intervalField.controller!.text, '30');
    expect(varianceField.controller!.text, '10');

    expect(captchaField.validator!('0'), isNotNull);
    expect(captchaField.validator!('3'), isNull);
    expect(captchaField.validator!('11'), isNotNull);
    expect(transientField.validator!('0'), isNotNull);
    expect(transientField.validator!('5'), isNull);
    expect(transientField.validator!('21'), isNotNull);
    expect(intervalField.validator!('9'), isNotNull);
    expect(intervalField.validator!('30'), isNull);
    expect(intervalField.validator!('3600'), isNull);
    expect(intervalField.validator!('3601'), isNotNull);
    expect(varianceField.validator!('0'), isNull);
    expect(varianceField.validator!('10'), isNull);
    expect(varianceField.validator!('20'), isNull);
    expect(varianceField.validator!('21'), isNotNull);
  });
}
