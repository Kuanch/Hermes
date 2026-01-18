import 'dart:async';
import 'dart:convert';
import 'package:puppeteer/puppeteer.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import '../models/booking_info.dart';

/// Browser-based THSR service using Puppeteer.
/// Bypasses anti-bot protection by using a real Chrome browser.
///
/// Note: This service only works on desktop platforms (Windows, macOS, Linux).
/// Web platform cannot use Puppeteer due to browser sandbox restrictions.
class ThsrBrowserService {
  static const String bookingUrl = AppConfig.thsrBookingUrl;

  Browser? _browser;
  Page? _page;
  final String openAiApiKey;

  // Station code mapping
  static const Map<String, String> stationCodes = {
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

  /// Create a new ThsrBrowserService.
  /// If no API key is provided, uses the default from AppConfig.
  ThsrBrowserService({String? openAiApiKey})
      : openAiApiKey = openAiApiKey ?? AppConfig.openAiApiKey;

  /// Initialize browser instance
  Future<void> init({bool headless = true}) async {
    print('[Browser] Launching Chrome (headless: $headless)...');

    _browser = await puppeteer.launch(
      headless: headless,
      defaultViewport: DeviceViewport(width: 1280, height: 900),
      args: [
        '--no-sandbox',
        '--disable-setuid-sandbox',
        '--disable-blink-features=AutomationControlled',
        '--lang=zh-TW',
      ],
    );

    _page = await _browser!.newPage();
    await _page!.setUserAgent(
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    );

    print('[Browser] Chrome ready');
  }

  /// Check ticket availability using browser automation
  Future<BookingResult> checkTicketAvailability(BookingInfo info) async {
    if (_page == null) {
      await init(headless: false);
    }

    final fromCode = stationCodes[info.fromStation];
    final toCode = stationCodes[info.toStation];

    if (fromCode == null || toCode == null) {
      return BookingResult(
        success: false,
        message: 'Invalid station name',
      );
    }

    try {
      // Navigate to booking page
      print('[Browser] Navigating to THSR...');
      await _page!.goto(bookingUrl, wait: Until.networkIdle, timeout: Duration(seconds: 30));

      // Accept cookie policy if shown
      try {
        final cookieBtn = await _page!.$('#cookieAccpetBtn');
        if (cookieBtn != null) {
          await cookieBtn.click();
          await Future.delayed(Duration(milliseconds: 500));
        }
      } catch (_) {}

      await _page!.waitForSelector('#BookingS1Form', timeout: Duration(seconds: 10));

      // Fill form
      print('[Browser] Filling booking form...');

      // Select "by train number" mode
      await _page!.click('input[name="bookingMethod"][value="radio33"]');
      await Future.delayed(Duration(milliseconds: 300));

      // Stations
      await _page!.select('select[name="selectStartStation"]', [fromCode]);
      await _page!.select('select[name="selectDestinationStation"]', [toCode]);

      // Date
      final dateStr = _formatDate(info.travelDate);
      await _page!.evaluate('''(dateStr) => {
        const dateInput = document.getElementById('toTimeInputField');
        dateInput.value = dateStr;
        dateInput.dispatchEvent(new Event('change', { bubbles: true }));
        if (dateInput._flatpickr) {
          dateInput._flatpickr.setDate(dateStr, true);
        }
      }''', args: [dateStr]);

      // Train number
      final trainInput = await _page!.$('input[name="toTrainIDInputField"]');
      await trainInput?.click();
      await trainInput?.type(info.trainNumber, delay: Duration(milliseconds: 80));

      // Ticket count
      final ticketCount = info.ticketQuantities.total;
      await _page!.select(
        'select[name="ticketPanel:rows:0:ticketAmount"]',
        ['${ticketCount}F'],
      );

      print('[Browser] Form filled: ${info.fromStation}→${info.toStation}, $dateStr, Train ${info.trainNumber}');

      // Capture and recognize CAPTCHA
      print('[Browser] Processing CAPTCHA...');
      final captchaImg = await _page!.$('#BookingS1Form_homeCaptcha_passCode');
      if (captchaImg == null) {
        return BookingResult(success: false, message: 'CAPTCHA image not found');
      }

      final captchaBytes = await captchaImg.screenshot();
      String? captchaText;

      captchaText = await _recognizeCaptchaWithOpenAI(captchaBytes);

      if (captchaText == null || captchaText.isEmpty) {
        return BookingResult(
          success: false,
          message: 'CAPTCHA recognition failed',
          captchaImage: captchaBytes,
        );
      }

      // Enter CAPTCHA
      print('[Browser] Entering CAPTCHA: $captchaText');
      final captchaInput = await _page!.$('#securityCode');
      await captchaInput?.click();
      await captchaInput?.type(captchaText, delay: Duration(milliseconds: 50));

      // Submit
      print('[Browser] Submitting...');
      await Future.wait([
        _page!.click('#SubmitButton'),
        _page!.waitForNavigation(wait: Until.networkIdle, timeout: Duration(seconds: 30)),
      ]);

      // Analyze result
      final content = await _page!.content ?? '';
      final url = _page!.url ?? '';

      // Check for CAPTCHA error
      if (content.contains('驗證碼錯誤') || content.contains('驗證碼輸入錯誤')) {
        return BookingResult(success: false, message: 'CAPTCHA incorrect', shouldRetry: true);
      }

      // Check for no tickets
      if (content.contains('已額滿') || content.contains('無票') || content.contains('查無資料')) {
        return BookingResult(success: false, message: 'No tickets available');
      }

      // Check for success
      if (content.contains('BookingS2') || content.contains('BookingS3') ||
          content.contains('確認車次') || content.contains('訂位明細') ||
          content.contains('取票人資訊') || content.contains('TWD') ||
          url.contains('BookingS2') || url.contains('BookingS3')) {
        print('[Browser] Success! Tickets available');

        // Extract train info
        final priceMatch = RegExp(r'TWD\s*(\d+)').firstMatch(content);
        final timeMatch = RegExp(r'(\d{2}:\d{2})\s*[-–]\s*(\d{2}:\d{2})').firstMatch(content);

        return BookingResult(
          success: true,
          hasTickets: true,
          message: 'Tickets available',
          trainInfo: {
            'price': priceMatch?.group(1),
            'departureTime': timeMatch?.group(1),
            'arrivalTime': timeMatch?.group(2),
          },
        );
      }

      return BookingResult(success: false, message: 'Unknown result');
    } catch (e) {
      print('[Browser] Error: $e');
      return BookingResult(success: false, message: e.toString());
    }
  }

  /// Complete the booking with passenger info
  Future<BookingResult> completeBooking(BookingInfo info) async {
    if (_page == null) {
      return BookingResult(success: false, message: 'No active session');
    }

    try {
      // Enter passenger ID
      final idInput = await _page!.$('input[name="dummyId"]');
      if (idInput != null) {
        await idInput.type(info.idNumber, delay: Duration(milliseconds: 50));
      }

      // Enter phone if provided
      if (info.phone != null && info.phone!.isNotEmpty) {
        final phoneInput = await _page!.$('input[name="dummyPhone"]');
        if (phoneInput != null) {
          await phoneInput.type(info.phone!, delay: Duration(milliseconds: 50));
        }
      }

      // Enter email if provided
      if (info.email != null && info.email!.isNotEmpty) {
        final emailInput = await _page!.$('input[name="email"]');
        if (emailInput != null) {
          await emailInput.type(info.email!, delay: Duration(milliseconds: 50));
        }
      }

      // Check agreement
      final agreeCheckbox = await _page!.$('input[name="agree"]');
      if (agreeCheckbox != null) {
        await agreeCheckbox.click();
      }

      // Submit
      final submitBtn = await _page!.$('input[type="submit"]');
      if (submitBtn != null) {
        await Future.wait([
          submitBtn.click(),
          _page!.waitForNavigation(wait: Until.networkIdle, timeout: Duration(seconds: 30)),
        ]);
      }

      // Check for booking code
      final content = await _page!.content ?? '';

      if (content.contains('pnr-code') || content.contains('訂位代號')) {
        final codeMatch = RegExp(r'(\d{8})').firstMatch(content);
        return BookingResult(
          success: true,
          bookingCode: codeMatch?.group(1),
          message: 'Booking completed',
        );
      }

      return BookingResult(success: false, message: 'Booking confirmation not found');
    } catch (e) {
      return BookingResult(success: false, message: e.toString());
    }
  }

  /// Recognize CAPTCHA using OpenAI Vision API
  Future<String?> _recognizeCaptchaWithOpenAI(List<int> imageBytes) async {
    if (openAiApiKey.isEmpty) {
      print('[Browser] No OpenAI API key configured');
      return null;
    }

    try {
      final base64Image = base64Encode(imageBytes);

      final response = await http.post(
        Uri.parse('https://api.openai.com/v1/chat/completions'),
        headers: {
          'Authorization': 'Bearer $openAiApiKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'model': AppConfig.openAiModel,
          'messages': [
            {
              'role': 'user',
              'content': [
                {
                  'type': 'text',
                  'text': 'This is a CAPTCHA image with 4 alphanumeric characters. Read the characters carefully - they may be distorted or have lines through them. Common confusions: 0/O, 1/I/L, 5/S, 8/B, 2/Z. Return ONLY the 4 characters in UPPERCASE with no spaces or punctuation.',
                },
                {
                  'type': 'image_url',
                  'image_url': {
                    'url': 'data:image/png;base64,$base64Image',
                  },
                },
              ],
            },
          ],
          'max_tokens': 20,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final text = data['choices'][0]['message']['content'] as String;
        return text.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
      }
    } catch (e) {
      print('[Browser] OpenAI error: $e');
    }
    return null;
  }

  /// Take a screenshot
  Future<List<int>> takeScreenshot() async {
    if (_page == null) throw StateError('Browser not initialized');
    return await _page!.screenshot();
  }

  /// Close browser
  Future<void> dispose() async {
    if (_browser != null) {
      await _browser!.close();
      _browser = null;
      _page = null;
      print('[Browser] Closed');
    }
  }

  String _formatDate(DateTime date) {
    return '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
  }
}

/// Result of a booking operation
class BookingResult {
  final bool success;
  final bool hasTickets;
  final bool shouldRetry;
  final String? message;
  final String? bookingCode;
  final List<int>? captchaImage;
  final Map<String, String?>? trainInfo;

  BookingResult({
    required this.success,
    this.hasTickets = false,
    this.shouldRetry = false,
    this.message,
    this.bookingCode,
    this.captchaImage,
    this.trainInfo,
  });
}
