import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/models/ticket_quantities.dart';

void main() {
  group('TicketQuantities', () {
    test('default constructor creates valid single full fare ticket', () {
      const quantities = TicketQuantities();

      expect(quantities.fullFare, 1);
      expect(quantities.child, 0);
      expect(quantities.disabled, 0);
      expect(quantities.senior, 0);
      expect(quantities.student, 0);
      expect(quantities.teenager, 0);
      expect(quantities.total, 1);
      expect(quantities.isValid, true);
    });

    test('total calculates sum of all ticket types', () {
      const quantities = TicketQuantities(
        fullFare: 2,
        child: 1,
        disabled: 1,
        senior: 1,
        student: 1,
        teenager: 1,
      );

      expect(quantities.total, 7);
    });

    test('isValid returns true for 1-10 tickets', () {
      const valid1 = TicketQuantities(fullFare: 1);
      const valid10 = TicketQuantities(fullFare: 10);
      const valid5 = TicketQuantities(fullFare: 3, child: 2);

      expect(valid1.isValid, true);
      expect(valid10.isValid, true);
      expect(valid5.isValid, true);
    });

    test('isValid returns false for 0 or >10 tickets', () {
      const zero = TicketQuantities(fullFare: 0);
      const eleven = TicketQuantities(fullFare: 11);
      const tooMany = TicketQuantities(fullFare: 5, child: 3, student: 3);

      expect(zero.isValid, false);
      expect(eleven.isValid, false);
      expect(tooMany.isValid, false);
    });

    test('toFormData generates correct form field map', () {
      const quantities = TicketQuantities(
        fullFare: 2,
        child: 1,
        disabled: 0,
        senior: 0,
        student: 0,
        teenager: 0,
      );

      final formData = quantities.toFormData();

      expect(formData['ticketPanel:rows:0:ticketAmount'], '2F');
      expect(formData['ticketPanel:rows:1:ticketAmount'], '1H');
      expect(formData['ticketPanel:rows:2:ticketAmount'], '0W');
      expect(formData['ticketPanel:rows:3:ticketAmount'], '0E');
      expect(formData['ticketPanel:rows:4:ticketAmount'], '0P');
      expect(formData['ticketPanel:rows:5:ticketAmount'], '0T');
    });

    test('ticketTypeNum generates correct string', () {
      const quantities = TicketQuantities(
        fullFare: 2,
        child: 1,
        disabled: 0,
        senior: 1,
        student: 0,
        teenager: 0,
      );

      expect(quantities.ticketTypeNum, '2F,1H,0W,1E,0P,0T');
    });

    test('toJson and fromJson round-trip correctly', () {
      const original = TicketQuantities(
        fullFare: 2,
        child: 1,
        disabled: 1,
        senior: 0,
        student: 1,
        teenager: 0,
      );

      final json = original.toJson();
      final restored = TicketQuantities.fromJson(json);

      expect(restored.fullFare, original.fullFare);
      expect(restored.child, original.child);
      expect(restored.disabled, original.disabled);
      expect(restored.senior, original.senior);
      expect(restored.student, original.student);
      expect(restored.teenager, original.teenager);
    });

    test('fromJson handles missing fields with defaults', () {
      final json = <String, dynamic>{'fullFare': 3};
      final quantities = TicketQuantities.fromJson(json);

      expect(quantities.fullFare, 3);
      expect(quantities.child, 0);
      expect(quantities.disabled, 0);
      expect(quantities.senior, 0);
      expect(quantities.student, 0);
      expect(quantities.teenager, 0);
    });

    test('copyWith creates modified copy', () {
      const original = TicketQuantities(fullFare: 1);
      final modified = original.copyWith(fullFare: 3, child: 2);

      expect(original.fullFare, 1);
      expect(original.child, 0);
      expect(modified.fullFare, 3);
      expect(modified.child, 2);
    });
  });
}
