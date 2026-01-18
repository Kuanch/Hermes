import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/models/booking_info.dart';
import 'package:thsr_ticket_helper/models/ticket_quantities.dart';
import 'package:thsr_ticket_helper/services/captcha_service.dart';
import 'package:thsr_ticket_helper/services/thsr_api_service.dart';

/// Mock CAPTCHA service that returns a dummy value for testing
/// In real scenario, this would need actual CAPTCHA solving
class TestCaptchaService implements CaptchaService {
  String? captchaResult;
  List<int>? lastCaptchaImage;

  @override
  Future<String?> recognizeCaptcha(List<int> imageBytes) async {
    lastCaptchaImage = imageBytes;
    print('[TEST] CAPTCHA image received: ${imageBytes.length} bytes');
    // Return a dummy CAPTCHA - this will likely fail validation
    // but we can test if the request flow is correct
    return captchaResult ?? 'TEST';
  }
}

void main() {
  group('THSR API Integration Test', () {
    late ThsrApiService apiService;
    late TestCaptchaService captchaService;

    setUp(() {
      captchaService = TestCaptchaService();
      apiService = ThsrApiService(captchaService: captchaService);
    });

    tearDown(() {
      apiService.dispose();
    });

    test('Session initialization should succeed', () async {
      print('\n========== TEST: Session Initialization ==========');

      await apiService.initSession();

      // Check if we got cookies (session was established)
      print('[TEST] Session initialization completed');
    }, timeout: Timeout(Duration(seconds: 60)));

    test('CAPTCHA image fetch should return valid image data', () async {
      print('\n========== TEST: CAPTCHA Fetch ==========');

      // Initialize session first
      await apiService.initSession();

      // Fetch CAPTCHA
      final captchaBytes = await apiService.getCaptchaImage();

      expect(captchaBytes, isNotNull, reason: 'CAPTCHA image should not be null');
      expect(captchaBytes!.length, greaterThan(100), reason: 'CAPTCHA should have valid image data');

      print('[TEST] CAPTCHA image fetched: ${captchaBytes.length} bytes');

      // Optionally save CAPTCHA for manual inspection
      final file = File('test_captcha.png');
      await file.writeAsBytes(captchaBytes);
      print('[TEST] CAPTCHA saved to: ${file.absolute.path}');
    }, timeout: Timeout(Duration(seconds: 30)));

    test('Ticket availability check - Train 673, 2/04, Taipei to Taoyuan', () async {
      print('\n========== TEST: Ticket Availability Check ==========');
      print('[TEST] Train: 673');
      print('[TEST] Date: 2026/02/04');
      print('[TEST] Route: 台北 -> 桃園');

      // Create booking info for test
      final bookingInfo = BookingInfo(
        trainNumber: '673',
        travelDate: DateTime(2026, 2, 4),
        fromStation: '台北',
        toStation: '桃園',
        idNumber: 'A123456789', // Dummy ID for testing
        seatPreference: '標準',
        ticketQuantities: TicketQuantities(fullFare: 1),
      );

      // Initialize session
      print('[TEST] Initializing session...');
      await apiService.initSession();

      // Check ticket availability
      print('[TEST] Checking ticket availability...');
      final hasTicket = await apiService.checkTicketAvailability(bookingInfo);

      print('[TEST] Result: hasTicket = $hasTicket');

      // Note: With a dummy CAPTCHA, this will likely return false
      // The important thing is that the request completes without errors
    }, timeout: Timeout(Duration(seconds: 60)));
  });
}
