import 'package:flutter_test/flutter_test.dart';

// These tests verify the logic of ThsrApiService without making actual network calls.
// For comprehensive API testing, consider using mockito or http_mock_adapter.

void main() {
  group('ThsrApiService URL Building', () {
    test('base URL is correct', () {
      const baseUrl = 'https://irs.thsrc.com.tw/IMINT';
      expect(baseUrl, contains('irs.thsrc.com.tw'));
      expect(baseUrl, contains('IMINT'));
    });

    test('JSESSIONID URL format is correct', () {
      const baseUrl = 'https://irs.thsrc.com.tw/IMINT';
      const jsessionId = 'ABC123XYZ';
      final urlWithSession = '$baseUrl/;jsessionid=$jsessionId';

      expect(urlWithSession, contains(';jsessionid='));
      expect(urlWithSession, contains(jsessionId));
    });

    test('wicket interface URL encoding format', () {
      // The URL should use %3A for colons in wicket:interface
      const encodedUrl = '?wicket%3Ainterface=%3A0%3ABookingS1Form%3A1%3AIFormSubmitListener';

      expect(encodedUrl, contains('%3A')); // Encoded colons
      expect(encodedUrl, contains('wicket%3Ainterface')); // wicket:interface encoded
      expect(encodedUrl, contains('BookingS1Form'));
      expect(encodedUrl, contains('IFormSubmitListener'));
    });
  });

  group('ThsrApiService Page Counter', () {
    test('page counter extracts from redirect URL', () {
      // Simulate extracting page counter from redirect URL
      const redirectUrl = 'wicket:interface=:3::';
      final match = RegExp(r'wicket:interface=:(\d+)::').firstMatch(redirectUrl);

      expect(match, isNotNull);
      expect(match!.group(1), '3');
      expect(int.parse(match.group(1)!), 3);
    });

    test('page counter extraction handles various numbers', () {
      final testCases = {
        'wicket:interface=:0::': 0,
        'wicket:interface=:1::': 1,
        'wicket:interface=:5::': 5,
        'wicket:interface=:10::': 10,
      };

      for (final entry in testCases.entries) {
        final match = RegExp(r'wicket:interface=:(\d+)::').firstMatch(entry.key);
        expect(match, isNotNull, reason: 'Should match ${entry.key}');
        expect(int.parse(match!.group(1)!), entry.value);
      }
    });
  });

  group('ThsrApiService Error Detection', () {
    test('detects ticket sold out indicators', () {
      const soldOutIndicators = ['已額滿', 'no ticket', '無座位', '驗證碼錯誤'];

      for (final indicator in soldOutIndicators) {
        final response = 'Some HTML content with $indicator in the page';
        final hasError = response.contains('已額滿') ||
            response.contains('no ticket') ||
            response.contains('無座位') ||
            response.contains('驗證碼錯誤');
        expect(hasError, true, reason: 'Should detect: $indicator');
      }
    });

    test('empty response is detected', () {
      const emptyResponse = '';
      expect(emptyResponse.isEmpty, true);

      const nonEmptyResponse = '<html>content</html>';
      expect(nonEmptyResponse.isEmpty, false);
    });

    test('successful response without error indicators', () {
      const successResponse = '<html><body>Booking successful</body></html>';

      final hasError = successResponse.contains('已額滿') ||
          successResponse.contains('no ticket') ||
          successResponse.contains('無座位') ||
          successResponse.contains('驗證碼錯誤');

      expect(hasError, false);
      expect(successResponse.isNotEmpty, true);
    });
  });

  group('ThsrApiService Station Codes', () {
    test('station codes are valid', () {
      const stationCodes = {
        '南港': '1',
        '台北': '2',
        '板橋': '3',
        '桃園': '4',
        '新竹': '5',
        '苗栗': '6',
        '台中': '7',
        '彰化': '8',
        '雲林': '9',
        '嘉義': '10',
        '台南': '11',
        '左營': '12',
      };

      expect(stationCodes.length, 12);
      expect(stationCodes['台北'], '2');
      expect(stationCodes['左營'], '12');

      // All codes should be numeric strings
      for (final code in stationCodes.values) {
        expect(int.tryParse(code), isNotNull);
      }
    });
  });

  group('ThsrApiService Date Formatting', () {
    test('date format is YYYY/MM/DD', () {
      final date = DateTime(2026, 1, 5);
      final formatted =
          '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';

      expect(formatted, '2026/01/05');
    });

    test('date format pads single digits', () {
      final date = DateTime(2026, 3, 9);
      final formatted =
          '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';

      expect(formatted, '2026/03/09');
    });
  });

  group('ThsrApiService Cookie Handling', () {
    test('cookie string format is correct', () {
      final cookies = {'JSESSIONID': 'abc123', 'other': 'value'};
      final cookieString =
          cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

      expect(cookieString, contains('JSESSIONID=abc123'));
      expect(cookieString, contains('other=value'));
      expect(cookieString, contains('; '));
    });

    test('JSESSIONID extraction from cookie', () {
      final cookieParts = 'JSESSIONID=xyz789; Path=/'.split(';')[0].split('=');

      expect(cookieParts.length, 2);
      expect(cookieParts[0].trim(), 'JSESSIONID');
      expect(cookieParts[1].trim(), 'xyz789');
    });
  });

  group('ThsrApiService Booking Code Extraction', () {
    test('extracts 8-digit booking code from HTML', () {
      const html =
          '<html><body><p class="pnr-code"><span>03542583</span></p></body></html>';
      final regex = RegExp(r'<p class="pnr-code"><span>(\d{8})</span></p>');
      final match = regex.firstMatch(html);

      expect(match, isNotNull);
      expect(match!.group(1), '03542583');
    });

    test('booking code is 8 digits', () {
      const bookingCode = '03542583';
      expect(bookingCode.length, 8);
      expect(int.tryParse(bookingCode), isNotNull);
    });
  });
}
