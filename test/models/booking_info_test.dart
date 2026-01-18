import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/models/booking_info.dart';
import 'package:thsr_ticket_helper/models/ticket_quantities.dart';

void main() {
  group('BookingInfo', () {
    test('default constructor creates valid booking info', () {
      final info = BookingInfo(
        trainNumber: '123',
        travelDate: DateTime(2026, 1, 20),
        idNumber: 'A123456789',
        fromStation: '台北',
        toStation: '台南',
      );

      expect(info.trainNumber, '123');
      expect(info.travelDate, DateTime(2026, 1, 20));
      expect(info.idNumber, 'A123456789');
      expect(info.fromStation, '台北');
      expect(info.toStation, '台南');
      expect(info.seatPreference, '標準');
      expect(info.phone, isNull);
      expect(info.email, isNull);
      expect(info.searchMethod, SearchMethod.byTrain);
      expect(info.seatPosition, SeatPosition.noPreference);
    });

    test('bookingMethodValue returns correct radio value', () {
      final byTrain = BookingInfo(
        trainNumber: '123',
        travelDate: DateTime(2026, 1, 20),
        idNumber: 'A123456789',
        fromStation: '台北',
        toStation: '台南',
        searchMethod: SearchMethod.byTrain,
      );

      final byTime = BookingInfo(
        trainNumber: '123',
        travelDate: DateTime(2026, 1, 20),
        idNumber: 'A123456789',
        fromStation: '台北',
        toStation: '台南',
        searchMethod: SearchMethod.byTime,
      );

      expect(byTrain.bookingMethodValue, 'radio17X');
      expect(byTime.bookingMethodValue, 'radio16X');
    });

    test('toJson and fromJson round-trip correctly', () {
      final original = BookingInfo(
        trainNumber: '456',
        travelDate: DateTime(2026, 2, 15),
        idNumber: 'B234567890',
        fromStation: '桃園',
        toStation: '左營',
        seatPreference: '商務',
        phone: '0912345678',
        email: 'test@example.com',
        searchMethod: SearchMethod.byTime,
        ticketQuantities: const TicketQuantities(fullFare: 2, child: 1),
        seatPosition: SeatPosition.window,
      );

      final json = original.toJson();
      final restored = BookingInfo.fromJson(json);

      expect(restored.trainNumber, original.trainNumber);
      expect(restored.travelDate, original.travelDate);
      expect(restored.idNumber, original.idNumber);
      expect(restored.fromStation, original.fromStation);
      expect(restored.toStation, original.toStation);
      expect(restored.seatPreference, original.seatPreference);
      expect(restored.phone, original.phone);
      expect(restored.email, original.email);
      expect(restored.searchMethod, original.searchMethod);
      expect(restored.ticketQuantities.fullFare, original.ticketQuantities.fullFare);
      expect(restored.ticketQuantities.child, original.ticketQuantities.child);
      expect(restored.seatPosition, original.seatPosition);
    });

    test('fromJson handles missing optional fields', () {
      final json = {
        'trainNumber': '789',
        'travelDate': '2026-03-01T00:00:00.000',
        'idNumber': 'C345678901',
        'fromStation': '新竹',
        'toStation': '台中',
      };

      final info = BookingInfo.fromJson(json);

      expect(info.trainNumber, '789');
      expect(info.seatPreference, '標準');
      expect(info.phone, isNull);
      expect(info.email, isNull);
      expect(info.searchMethod, SearchMethod.byTrain);
      expect(info.seatPosition, SeatPosition.noPreference);
    });

    test('copyWith creates modified copy without affecting original', () {
      final original = BookingInfo(
        trainNumber: '100',
        travelDate: DateTime(2026, 1, 25),
        idNumber: 'D456789012',
        fromStation: '台北',
        toStation: '高雄',
      );

      final modified = original.copyWith(
        trainNumber: '200',
        phone: '0987654321',
      );

      expect(original.trainNumber, '100');
      expect(original.phone, isNull);
      expect(modified.trainNumber, '200');
      expect(modified.phone, '0987654321');
      expect(modified.travelDate, original.travelDate);
      expect(modified.idNumber, original.idNumber);
    });
  });

  group('SearchMethod enum', () {
    test('has byTime and byTrain values', () {
      expect(SearchMethod.values, contains(SearchMethod.byTime));
      expect(SearchMethod.values, contains(SearchMethod.byTrain));
    });
  });

  group('SeatPosition enum', () {
    test('has all expected values', () {
      expect(SeatPosition.values, contains(SeatPosition.noPreference));
      expect(SeatPosition.values, contains(SeatPosition.window));
      expect(SeatPosition.values, contains(SeatPosition.aisle));
    });
  });
}
