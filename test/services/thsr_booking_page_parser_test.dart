import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/services/thsr_booking_page_parser.dart';

void main() {
  group('ThsrBookingPageParser.extractBookingCode', () {
    test('extracts one exact code from a visible BookingS4 PNR element', () {
      const html = '''
        <html><body>
          <main id="BookingS4">
            <p class="pnr-code"><span>03542583</span></p>
          </main>
        </body></html>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), '03542583');
    });

    test('extracts a labelled code on a confirmation page', () {
      const html = '''
        <html><body>
          <section class="booking-confirmation">
            <h1>訂位成功</h1>
            <div>訂位代號： 12345678</div>
          </section>
        </body></html>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), '12345678');
    });

    test('extracts an exact data attribute value', () {
      const html = '''
        <div data-page="BookingS4">
          <span data-pnr="87654321">Reservation confirmed</span>
        </div>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), '87654321');
    });

    test('does not accept an unrelated eight-digit number', () {
      const html = '''
        <html><body>
          <main id="BookingS4">
            <div>查詢流水號 87654321</div>
            <div>尚未完成訂位</div>
          </main>
        </body></html>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('does not accept a malformed booking code', () {
      const html = '''
        <main id="BookingS4"><div>訂位代號：1234567</div></main>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('rejects PNR embedded in letters', () {
      const html = '''
        <main id="BookingS4">
          <div class="pnr-code">A12345678B</div>
          <div>PNR 12345678ABC</div>
        </main>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('rejects PNR followed by another numeric segment', () {
      const html = '''
        <main id="BookingS4"><div>PNR 12345678-9</div></main>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('requires confirmation-page context', () {
      const html = '''
        <html><body><div class="pnr-code">12345678</div></body></html>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('rejects hidden or example PNR content', () {
      const html = '''
        <main id="BookingS4">
          <div hidden class="pnr-code">12345678</div>
          <div style="display: none">PNR 87654321</div>
          <p>Example PNR 11223344</p>
        </main>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('rejects conflicting authoritative PNR values', () {
      const html = '''
        <main id="BookingS4">
          <div class="pnr-code">12345678</div>
          <div data-pnr="87654321"></div>
        </main>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('ignores confirmation and PNR text inside scripts', () {
      const html = '''
        <html><body>
          <script>
            window.example = 'Booking completed; PNR 12345678';
          </script>
        </body></html>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('rejects a PNR contained only in a hidden descendant', () {
      const html = '''
        <main id="BookingS4">
          <div class="pnr-code"><span hidden>12345678</span></div>
        </main>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('validates the complete visible PNR field', () {
      const html = '''
        <main id="BookingS4">
          <div class="pnr-code">A<span>12345678</span>B</div>
        </main>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('rejects punctuated example text in confirmation context', () {
      const html = '''
        <section class="booking-confirmation">
          <p>Example: PNR 12345678</p>
        </section>
      ''';

      expect(ThsrBookingPageParser.extractBookingCode(html), isNull);
    });

    test('negative confirmation prose cannot establish page context', () {
      const html = '''
        <html><body>
          <p>Booking completed: no</p>
          <p>Example: PNR 12345678</p>
        </body></html>
      ''';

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

    test('rejects a submit control masquerading as agreement input', () {
      const html = '''
        <form id="BookingS3Form">
          <input name="dummyId" type="text" />
          <input name="agree" type="submit" value="Agree and book" />
        </form>
      ''';

      expect(ThsrBookingPageParser.isPassengerInfoPage(html), isFalse);
    });

    test('rejects a page without the passenger fields', () {
      const html = '<html><body>BookingS3Form</body></html>';

      expect(ThsrBookingPageParser.isPassengerInfoPage(html), isFalse);
    });

    test('detects a visible CAPTCHA error beside BookingS1', () {
      const html = '''
        <main>
          <div class="feedbackPanelERROR">
            驗證碼輸入不正確，請重新輸入。
          </div>
          <form id="BookingS1Form"></form>
        </main>
      ''';

      expect(ThsrBookingPageParser.indicatesCaptchaError(html), isTrue);
    });

    test('detects the live THSR 檢測碼 wording', () {
      const html = '''
        <main>
          <span class="feedbackPanelERROR">
            檢測碼輸入錯誤，請確認後重新輸入，謝謝！
          </span>
          <form id="BookingS1Form"></form>
        </main>
      ''';

      expect(ThsrBookingPageParser.indicatesCaptchaError(html), isTrue);
    });

    test('ignores hidden or scripted CAPTCHA error text', () {
      const html = '''
        <form id="BookingS1Form">
          <script>window.error = '驗證碼錯誤';</script>
          <div hidden class="feedbackPanelERROR">驗證碼不正確</div>
        </form>
      ''';

      expect(ThsrBookingPageParser.indicatesCaptchaError(html), isFalse);
    });

    test('detects sold-out responses', () {
      const html = '''
        <form id="BookingS1Form">
          <div class="message">很抱歉，本車次已額滿</div>
        </form>
      ''';

      expect(ThsrBookingPageParser.indicatesNoTickets(html), isTrue);
    });

    test('retries the observed live sold-out message outside BookingS1', () {
      const html = '''
        <main>
          <div class="feedbackPanelERROR">
            去程查無可售車次或選購的車票已售完，請重新輸入訂票條件。
          </div>
          <form id="BookingS1Form"></form>
        </main>
      ''';

      expect(ThsrBookingPageParser.indicatesNoTickets(html), isTrue);
    });

    test('raw or hidden sold-out keywords are not retryable evidence', () {
      const html = '''
        <form id="BookingS1Form">
          <script>window.messages = {'soldOut': '已額滿', 'none': '無票'};</script>
          <div hidden class="message">查無資料</div>
        </form>
        <div class="message">本頁說明「無票」一詞的定義</div>
      ''';

      expect(ThsrBookingPageParser.indicatesNoTickets(html), isFalse);
    });

    test('similar external prose is not treated as safe to retry', () {
      const html = '''
        <form id="BookingS1Form"></form>
        <div class="feedbackPanelERROR">
          本頁說明：去程查無可售車次時，請稍後再試。
        </div>
      ''';

      expect(ThsrBookingPageParser.indicatesNoTickets(html), isFalse);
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

    test('ignores hidden validation text', () {
      const html = '''
        <html><body>
          <div hidden class="feedbackPanelERROR">資料輸入錯誤</div>
        </body></html>
      ''';

      expect(ThsrBookingPageParser.extractValidationErrors(html), isEmpty);
    });
  });
}
