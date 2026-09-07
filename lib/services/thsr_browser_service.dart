import 'dart:async';
import 'dart:convert';
import 'package:puppeteer/puppeteer.dart';
import 'package:http/http.dart' as http;
import '../config/app_config.dart';
import '../models/booking_info.dart';
import 'booking_attempt_journal.dart';
import 'thsr_booking_page_parser.dart';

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
  final BookingAttemptJournal attemptJournal;
  bool _finalBookingSubmissionAttempted = false;
  bool _finalSubmissionDispatchCommitted = false;
  bool _completionInProgress = false;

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
  ThsrBrowserService({
    String? openAiApiKey,
    BookingAttemptJournal? attemptJournal,
  }) : openAiApiKey = openAiApiKey ?? AppConfig.openAiApiKey,
       attemptJournal = attemptJournal ?? BookingAttemptJournal.localAppData();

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
      return BookingResult(success: false, message: 'Invalid station name');
    }

    try {
      // Navigate to booking page
      print('[Browser] Navigating to THSR...');
      await _page!.goto(
        bookingUrl,
        wait: Until.networkIdle,
        timeout: Duration(seconds: 30),
      );

      // Accept cookie policy if shown
      try {
        final cookieBtn = await _page!.$('#cookieAccpetBtn');
        if (cookieBtn != null) {
          await cookieBtn.click();
          await Future.delayed(Duration(milliseconds: 500));
        }
      } catch (_) {}

      await _page!.waitForSelector(
        '#BookingS1Form',
        timeout: Duration(seconds: 10),
      );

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
      await _page!.evaluate(
        '''(dateStr) => {
        const dateInput = document.getElementById('toTimeInputField');
        dateInput.value = dateStr;
        dateInput.dispatchEvent(new Event('change', { bubbles: true }));
        if (dateInput._flatpickr) {
          dateInput._flatpickr.setDate(dateStr, true);
        }
      }''',
        args: [dateStr],
      );

      // Train number
      final trainInput = await _page!.$('input[name="toTrainIDInputField"]');
      await trainInput?.click();
      await trainInput?.type(
        info.trainNumber,
        delay: Duration(milliseconds: 80),
      );

      // Ticket count
      final ticketCount = info.ticketQuantities.total;
      await _page!.select('select[name="ticketPanel:rows:0:ticketAmount"]', [
        '${ticketCount}F',
      ]);

      print(
        '[Browser] Form filled: ${info.fromStation}→${info.toStation}, $dateStr, Train ${info.trainNumber}',
      );

      // Capture and recognize CAPTCHA
      print('[Browser] Processing CAPTCHA...');
      final captchaImg = await _page!.$('#BookingS1Form_homeCaptcha_passCode');
      if (captchaImg == null) {
        return BookingResult(
          success: false,
          message: 'CAPTCHA image not found',
        );
      }

      final captchaBytes = await captchaImg.screenshot();
      String? captchaText;

      captchaText = await _recognizeCaptchaWithOpenAI(captchaBytes);

      if (captchaText == null || captchaText.isEmpty) {
        return BookingResult(
          success: false,
          message: 'CAPTCHA recognition failed',
          shouldRetry: true,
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
        _page!.waitForNavigation(
          wait: Until.networkIdle,
          timeout: Duration(seconds: 30),
        ),
      ]);

      // Analyze result
      final content = await _page!.content ?? '';
      final url = _page!.url ?? '';

      // Check for CAPTCHA error
      if (content.contains('驗證碼錯誤') || content.contains('驗證碼輸入錯誤')) {
        return BookingResult(
          success: false,
          message: 'CAPTCHA incorrect',
          shouldRetry: true,
        );
      }

      // Check for no tickets
      if (ThsrBookingPageParser.indicatesNoTickets(content)) {
        return BookingResult(
          success: false,
          safeToRetry: true,
          message: 'No tickets available',
        );
      }

      // Check for success
      if (content.contains('BookingS2') ||
          content.contains('BookingS3') ||
          content.contains('確認車次') ||
          content.contains('訂位明細') ||
          content.contains('取票人資訊') ||
          content.contains('TWD') ||
          url.contains('BookingS2') ||
          url.contains('BookingS3')) {
        print('[Browser] Success! Tickets available');

        // Extract train info
        final priceMatch = RegExp(r'TWD\s*(\d+)').firstMatch(content);
        final timeMatch = RegExp(
          r'(\d{2}:\d{2})\s*[-–]\s*(\d{2}:\d{2})',
        ).firstMatch(content);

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

      return BookingResult(
        success: false,
        requiresManualReview: true,
        message:
            'THSR returned an unexpected page. Automatic monitoring stopped.',
      );
    } catch (e) {
      print('[Browser] Error: $e');
      return BookingResult(
        success: false,
        transientFailure: true,
        message: e.toString(),
      );
    }
  }

  /// Complete the booking with passenger info
  Future<BookingResult> completeBooking(
    BookingInfo info, {
    bool Function()? canContinue,
  }) async {
    // This synchronous gate protects against two callers entering before the
    // first asynchronous recovery read or journal write completes.
    if (_completionInProgress) {
      return BookingResult(
        success: false,
        requiresManualReview: true,
        message:
            'Another booking completion is already in progress. Automatic submission was blocked.',
      );
    }
    _completionInProgress = true;

    try {
      return await attemptJournal.runExclusive(
        () => _completeBookingExclusive(info, canContinue: canContinue),
      );
    } catch (e) {
      return BookingResult(
        success: false,
        requiresManualReview: _finalBookingSubmissionAttempted,
        message: !_finalBookingSubmissionAttempted
            ? 'Booking was not submitted because the local safety lock failed: $e'
            : _finalSubmissionDispatchCommitted
            ? 'Final submission crossed the irreversible dispatch boundary, but completion failed: $e. Check THSR before retrying.'
            : 'A durable safety claim exists, but final dispatch was not confirmed: $e. Check THSR before clearing it.',
      );
    } finally {
      _completionInProgress = false;
    }
  }

  Future<BookingResult> _completeBookingExclusive(
    BookingInfo info, {
    bool Function()? canContinue,
  }) async {
    String? attemptId;

    bool isCancelled() => canContinue != null && !canContinue();

    final recovery = await attemptJournal.read();
    if (recovery != null) {
      if (recovery.isCompleted) {
        return BookingResult(
          success: true,
          bookingCode: recovery.bookingCode,
          attemptId: recovery.attemptId,
          message: 'Recovered an unacknowledged completed booking',
        );
      }
      return BookingResult(
        success: false,
        requiresManualReview: true,
        attemptId: recovery.attemptId,
        message:
            'A previous final submission has an uncertain result. Check THSR before trying again.',
      );
    }

    if (_finalBookingSubmissionAttempted) {
      return BookingResult(
        success: false,
        requiresManualReview: true,
        message:
            'A final booking submission was already attempted. Check THSR before trying again.',
      );
    }

    if (isCancelled()) {
      return BookingResult(
        success: false,
        message: 'Booking was cancelled before final submission.',
      );
    }

    final page = _page;
    if (page == null) {
      return BookingResult(success: false, message: 'No active session');
    }

    try {
      var content = await page.content ?? '';
      final existingCode = ThsrBookingPageParser.extractBookingCode(content);
      if (existingCode != null) {
        try {
          final observed = await attemptJournal.markObservedCompleted(
            info,
            existingCode,
          );
          attemptId = observed.attemptId;
        } catch (_) {
          // The strict PNR is authoritative even if local recovery cannot be
          // added. The UI will refuse an unsafe stale acknowledgement.
        }
        return BookingResult(
          success: true,
          bookingCode: existingCode,
          attemptId: attemptId,
          message: 'Booking completed',
        );
      }

      if (!ThsrBookingPageParser.isPassengerInfoPage(content)) {
        return BookingResult(
          success: false,
          message:
              'Passenger information page not found; booking was not submitted.',
        );
      }

      await _fillPassengerDetails(info);
      if (isCancelled()) {
        return BookingResult(
          success: false,
          message: 'Booking was cancelled before final submission.',
        );
      }

      // An optional member-validation action is never clicked automatically.
      // Every selected BookingS3 submit is treated as potentially irreversible.
      final confirmationSelector = await _prepareFinalSubmitTarget();
      if (confirmationSelector == null) {
        return BookingResult(
          success: false,
          message: 'Final booking button not found; booking was not submitted.',
        );
      }

      if (isCancelled()) {
        return BookingResult(
          success: false,
          message: 'Booking was cancelled before final submission.',
        );
      }

      final attempt = await attemptJournal.markFinalSubmissionStarted(info);
      attemptId = attempt.attemptId;
      _finalBookingSubmissionAttempted = true;

      await _prepareFinalDispatch(confirmationSelector);

      // Stop/dispose may occur while the durable write is in progress. In that
      // case keep the conservative lock and do not dispatch mouse input.
      if (isCancelled()) {
        await _markNeedsAttentionBestEffort(info, attemptId);
        return BookingResult(
          success: false,
          requiresManualReview: true,
          attemptId: attemptId,
          message:
              'Monitoring stopped after the safety lock was written. Check THSR before clearing it.',
        );
      }

      // All element lookup, scrolling, and pointer movement completed above.
      // There is no await between this final cancellation check and committing
      // the dispatch boundary. From here on Stop cannot retract mouse input;
      // the durable journal remains the source of truth for reconciliation.
      _finalSubmissionDispatchCommitted = true;
      await _dispatchPreparedClickAndSettle();
      content = await page.content ?? '';

      final bookingCode = ThsrBookingPageParser.extractBookingCode(content);
      if (bookingCode != null) {
        try {
          await attemptJournal.markCompleted(
            info,
            bookingCode,
            attemptId: attemptId,
          );
        } catch (_) {
          // The PNR is authoritative even if updating local recovery fails.
          // The older finalSubmissionStarted record still fails closed.
        }
        return BookingResult(
          success: true,
          bookingCode: bookingCode,
          attemptId: attemptId,
          message: 'Booking completed',
        );
      }

      final errors = ThsrBookingPageParser.extractValidationErrors(content);
      await _markNeedsAttentionBestEffort(info, attemptId);
      return BookingResult(
        success: false,
        requiresManualReview: true,
        attemptId: attemptId,
        message: errors.isEmpty
            ? 'Final submission was sent, but no booking code was found. Check THSR before retrying.'
            : 'Final submission returned: ${errors.join(' ')} Check THSR before retrying.',
      );
    } catch (e) {
      if (attemptId != null) {
        await _markNeedsAttentionBestEffort(info, attemptId);
      }
      return BookingResult(
        success: false,
        requiresManualReview: attemptId != null,
        attemptId: attemptId,
        message: attemptId != null
            ? 'Final submission may have reached THSR, but confirmation failed: $e. Check THSR before retrying.'
            : 'Booking was not submitted: $e',
      );
    }
  }

  Future<void> _markNeedsAttentionBestEffort(
    BookingInfo info,
    String attemptId,
  ) async {
    try {
      await attemptJournal.markNeedsAttention(info, attemptId: attemptId);
    } catch (_) {
      // Keep the in-memory lock even when disk persistence is unavailable.
    }
  }

  Future<void> _fillPassengerDetails(BookingInfo info) async {
    await _replaceInputValue(
      'input[name="dummyId"]',
      info.idNumber,
      required: true,
    );
    await _replaceInputValue('input[name="dummyPhone"]', info.phone ?? '');
    await _replaceInputValue('input[name="email"]', info.email ?? '');
    await _ensurePassengerAgreementChecked();
  }

  Future<void> _replaceInputValue(
    String selector,
    String value, {
    bool required = false,
  }) async {
    final found = await _page!.evaluate<bool>(
      '''(selector, value) => {
        const forms = document.querySelectorAll(
          '#BookingS3Form, form[name="BookingS3Form"], form[action*="BookingS3Form"]'
        );
        if (forms.length !== 1) return false;
        const matches = forms[0].querySelectorAll(selector);
        if (matches.length !== 1) return false;
        const input = matches[0];
        const type = (input.getAttribute('type') || 'text').toLowerCase();
        if (input.tagName !== 'INPUT' || input.disabled ||
            !['text', 'email', 'tel'].includes(type)) return false;

        input.focus();
        input.value = value;
        input.dispatchEvent(new Event('input', { bubbles: true }));
        input.dispatchEvent(new Event('change', { bubbles: true }));
        return input.value === value;
      }''',
      args: [selector, value],
    );

    if (required && found != true) {
      throw StateError('Required field not found: $selector');
    }
  }

  Future<void> _ensurePassengerAgreementChecked() async {
    final checked = await _page!.evaluate<bool>('''() => {
        const forms = document.querySelectorAll(
          '#BookingS3Form, form[name="BookingS3Form"], form[action*="BookingS3Form"]'
        );
        if (forms.length !== 1) return false;
        const matches = forms[0].querySelectorAll('input[name="agree"]');
        if (matches.length !== 1) return false;
        const input = matches[0];
        if (input.tagName !== 'INPUT' || input.disabled ||
            (input.getAttribute('type') || '').toLowerCase() !== 'checkbox') {
          return false;
        }

        // Assigning the checked state has no submit default action. In
        // particular, never call click() on any control before journaling.
        if (!input.checked) input.checked = true;
        return input.checked === true;
      }''');
    if (checked != true) {
      throw StateError('A unique passenger agreement checkbox was not found');
    }
  }

  /// Marks the one live BookingS3 control Hermes may submit. Known back/cancel
  /// and member-validation actions are excluded; a generic value such as
  /// `check` is not trusted as evidence that a submit is reversible.
  Future<String?> _prepareFinalSubmitTarget() async {
    return _page!.evaluate<String?>('''() => {
        const form = document.querySelector(
          '#BookingS3Form, form[name="BookingS3Form"], form[action*="BookingS3Form"]'
        );
        if (!form) return null;

        const controls = Array.from(form.querySelectorAll(
          'button[type="submit"], input[type="submit"], button:not([type])'
        )).filter((element) => {
          const style = window.getComputedStyle(element);
          return !element.disabled && style.display !== 'none' &&
              style.visibility !== 'hidden';
        });

        const details = controls.map((element) => {
          const text = `\${element.innerText || ''} \${element.value || ''}`.trim();
          const name = (element.name || '').toLowerCase();
          const isBack = /返回|上一步|取消|重新查詢|back|cancel/i.test(text) ||
              /backhome|goback/.test(name);
          const isMemberValidation = name === 'memberact' ||
              /memberact|tgo/.test(name) ||
              (/(tgo|會員)/i.test(text) && /檢核|驗證|確認|check/i.test(text));
          return { element, text, isBack, isMemberValidation };
        }).filter((item) => !item.isBack && !item.isMemberValidation);

        const candidates = details.filter((item) =>
            /確認訂位|完成訂位|確認送出|送出訂位|立即訂位|confirm|submit/i.test(item.text)
          );
        if (candidates.length !== 1) return null;
        const target = candidates[0];

        document.querySelectorAll('[data-hermes-submit-target]')
            .forEach((element) => element.removeAttribute('data-hermes-submit-target'));
        if (!target) return null;

        target.element.setAttribute('data-hermes-submit-target', 'confirmation');
        return '[data-hermes-submit-target="confirmation"]';
      }''');
  }

  /// Completes element lookup, scrolling, and mouse positioning before the
  /// caller performs its last cancellation check.
  Future<void> _prepareFinalDispatch(String selector) async {
    final target = await _page!.$(selector);
    await target.hover();
  }

  /// Sends only the already-prepared mouse down/up sequence. Calling this
  /// method is the explicit irreversible dispatch boundary.
  Future<void> _dispatchPreparedClickAndSettle() async {
    final page = _page!;
    final Future<bool> navigated = page
        .waitForNavigation(
          wait: Until.networkIdle,
          timeout: const Duration(seconds: 20),
        )
        .then<bool>((_) => true, onError: (_, __) => false);

    await page.mouse.down();
    await page.mouse.up();
    if (!await navigated) {
      // Wicket may update or validate the page without a full navigation.
      await Future.delayed(const Duration(milliseconds: 800));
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
                  'text':
                      'This is a CAPTCHA image with 4 alphanumeric characters. Read the characters carefully - they may be distorted or have lines through them. Common confusions: 0/O, 1/I/L, 5/S, 8/B, 2/Z. Return ONLY the 4 characters in UPPERCASE with no spaces or punctuation.',
                },
                {
                  'type': 'image_url',
                  'image_url': {'url': 'data:image/png;base64,$base64Image'},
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
  final String? attemptId;
  final List<int>? captchaImage;
  final Map<String, String?>? trainInfo;
  final bool safeToRetry;
  final bool requiresManualReview;
  final bool transientFailure;

  BookingResult({
    required this.success,
    this.hasTickets = false,
    this.shouldRetry = false,
    this.message,
    this.bookingCode,
    this.attemptId,
    this.captchaImage,
    this.trainInfo,
    this.safeToRetry = false,
    this.requiresManualReview = false,
    this.transientFailure = false,
  });
}
