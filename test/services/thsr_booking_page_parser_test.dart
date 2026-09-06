import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/services/thsr_booking_page_parser.dart';

void main() {
  group('ThsrBookingPageParser.extractBookingCode', () {
    test('extracts the code from the THSR pnr element', () {
      const html = '''
        <html><body>
          <p class="pnr-code"><span>03542583</span></p>
        </body></html>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), '03542583');
    });

    test('extracts a code next to a booking reference label', () {
      const html = '''
        <html><body>
          <div>訂位代號： 12345678</div>
        </body></html>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), '12345678');
    });

    test('does not accept an unrelated eight-digit number', () {
      const html = '''
        <html><body>
          <div>查詢流水號 87654321</div>
          <div>尚未完成訂位</div>
        </body></html>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('does not accept a malformed booking code', () {
      const html = '<div>訂位代號：1234567</div>';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });
  });

  group('ThsrBookingPageParser page classification', () {
    test('recognizes the passenger information form', () {
      const html = '''
        <form id="BookingS3Form" action="?wicket:interface=:3:BookingS3Form::IFormSubmitListener">
          <input name="dummyId" />
          <input name="agree" type="checkbox" />
        </form>
      ''';

      expect(ThsrBookingPageParser.isPassengerInfoPage(html), isTrue);
    });

    test('rejects a page without the passenger fields', () {
      const html = '<html><body>BookingS3Form</body></html>';

      expect(ThsrBookingPageParser.isPassengerInfoPage(html), isFalse);
    });

    test('detects sold-out responses', () {
      const html = '<div class="message">很抱歉，本車次已額滿</div>';

      expect(ThsrBookingPageParser.indicatesNoTickets(html), isTrue);
    });
  });

  group('ThsrBookingPageParser.extractValidationErrors', () {
    test('extracts visible validation errors without duplicates', () {
      const html = '''
        <html><body>
          <div class="feedbackPanelERROR">身分證字號格式錯誤</div>
          <div role="alert">請勾選同意</div>
          <div>身分證字號格式錯誤</div>
        </body></html>
      ''';

      final errors = ThsrBookingPageParser.extractValidationErrors(html);

      expect(errors, contains('身分證字號格式錯誤'));
      expect(errors, contains('請勾選同意'));
      expect(errors.where((e) => e == '身分證字號格式錯誤'), hasLength(1));
    });
  });
}
