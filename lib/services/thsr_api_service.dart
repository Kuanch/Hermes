import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:html/parser.dart' as html_parser;
import '../models/booking_info.dart';
import 'captcha_service.dart';

class ThsrApiService {
  static const String baseUrl = 'https://irs.thsrc.com.tw/IMINT';
  late final http.Client _client;
  final Map<String, String> _cookies = {};
  final CaptchaService captchaService;

  // Wicket page counter - increments after each form submission/navigation
  int _pageCounter = 0;
  // JSESSIONID for URL path
  String? _jsessionId;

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

  ThsrApiService({required this.captchaService}) {
    // Create HTTP client with proper settings
    final httpClient = HttpClient();
    httpClient.autoUncompress = true;
    // Allow untrusted certificates (THSR sometimes has cert issues)
    httpClient.badCertificateCallback = (cert, host, port) => true;
    _client = IOClient(httpClient);
  }

  /// Initialize session (obtain cookies and reset counters)
  Future<void> initSession() async {
    try {
      // Reset page counter for new session
      _pageCounter = 0;
      _jsessionId = null;
      _cookies.clear();

      print('[DEBUG] Initializing session...');

      // Use HttpClient directly for better control over redirects
      final httpClient = HttpClient();
      // Set connection timeout
      httpClient.connectionTimeout = const Duration(seconds: 15);
      // Allow self-signed or untrusted certificates (for testing)
      httpClient.badCertificateCallback = (cert, host, port) => true;

      print('[DEBUG] Connecting to $baseUrl/?locale=tw ...');
      final request = await httpClient.getUrl(Uri.parse('$baseUrl/?locale=tw')).timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          throw Exception('Connection timeout after 15 seconds');
        },
      );

      // Add headers
      request.headers.set('User-Agent', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36');
      request.headers.set('Accept', 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8');
      request.headers.set('Accept-Language', 'zh-TW,zh;q=0.9,en;q=0.8');

      print('[DEBUG] Sending request...');
      final response = await request.close().timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          throw Exception('Response timeout after 15 seconds');
        },
      );

      print('[DEBUG] Session response status: ${response.statusCode}');
      print('[DEBUG] Session response headers: ${response.headers}');

      // Extract cookies from response
      final cookies = response.cookies;
      for (var cookie in cookies) {
        _cookies[cookie.name] = cookie.value;
        if (cookie.name == 'JSESSIONID') {
          _jsessionId = cookie.value;
        }
        print('[DEBUG] Cookie: ${cookie.name}=${cookie.value}');
      }

      // Also check Set-Cookie header directly
      response.headers.forEach((name, values) {
        if (name.toLowerCase() == 'set-cookie') {
          for (var value in values) {
            print('[DEBUG] Set-Cookie header: $value');
          }
        }
      });

      httpClient.close();

      print('[DEBUG] Session initialized. JSESSIONID: $_jsessionId');
      print('[DEBUG] Cookies: ${_cookies.keys.join(', ')}');
    } catch (e) {
      print('[ERROR] Session initialization failed: $e');
    }
  }

  /// Build URL with optional JSESSIONID in path
  String _buildUrl(String path) {
    if (_jsessionId != null) {
      return '$baseUrl/;jsessionid=$_jsessionId/$path';
    }
    return '$baseUrl/$path';
  }

  /// Get CAPTCHA image
  Future<List<int>?> getCaptchaImage() async {
    try {
      // Ensure session exists
      if (_cookies.isEmpty) {
        await initSession();
      }

      // Use current page counter for CAPTCHA URL
      final captchaUrl = _buildUrl(
        '?wicket%3Ainterface=%3A$_pageCounter%3ABookingS1Form%3AhomeCaptcha%3ApassCode%3A%3AIResourceListener'
      );

      print('[DEBUG] Fetching CAPTCHA from: $captchaUrl');

      final response = await _client.get(
        Uri.parse(captchaUrl),
        headers: {
          'Cookie': _cookieString,
        },
      );

      _updateCookies(response);

      print('[DEBUG] CAPTCHA response status: ${response.statusCode}');
      print('[DEBUG] CAPTCHA response size: ${response.bodyBytes.length} bytes');

      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
      print('[ERROR] CAPTCHA fetch failed with status: ${response.statusCode}');
      return null;
    } catch (e) {
      print('[ERROR] CAPTCHA fetch exception: $e');
      return null;
    }
  }

  /// Check ticket availability (automatically handles CAPTCHA)
  Future<bool> checkTicketAvailability(BookingInfo info) async {
    try {
      print('[DEBUG] ========== CHECK TICKET AVAILABILITY ==========');
      print('[DEBUG] Train: ${info.trainNumber}, Date: ${info.travelDate}');
      print('[DEBUG] From: ${info.fromStation} -> To: ${info.toStation}');

      // Ensure session exists
      if (_cookies.isEmpty) {
        await initSession();
      }

      // Get CAPTCHA image
      final captchaBytes = await getCaptchaImage();
      if (captchaBytes == null) {
        print('[ERROR] Failed to get CAPTCHA image');
        return false;
      }

      // Recognize CAPTCHA
      final captchaText = await captchaService.recognizeCaptcha(captchaBytes);
      if (captchaText == null || captchaText.isEmpty) {
        print('[ERROR] CAPTCHA recognition failed or empty');
        return false;
      }
      print('[DEBUG] CAPTCHA text: $captchaText');

      final dateStr = _formatDate(info.travelDate);
      print('[DEBUG] Formatted date: $dateStr');

      // Build Step 1 form URL with page counter (URL encoded)
      final step1Url = _buildUrl(
        '?wicket%3Ainterface=%3A$_pageCounter%3ABookingS1Form%3A1%3AIFormSubmitListener'
      );
      print('[DEBUG] Step 1 URL: $step1Url');

      // Build form data with ticket quantities from BookingInfo
      final ticketFormData = info.ticketQuantities.toFormData();

      final formBody = {
        'BookingS1Form:hf:0': '',
        'tripCon:typesoftrip': '0',  // One-way
        'trainCon:trainRadioGroup': '0',
        'seatCon:seatRadioGroup': info.seatPreference == '商務' ? '1' : '0',
        'bookingMethod': info.bookingMethodValue,  // Use value from BookingInfo
        'selectStartStation': stationCodes[info.fromStation] ?? '2',
        'selectDestinationStation': stationCodes[info.toStation] ?? '11',
        'toTimeInputField': dateStr,
        'toTrainIDInputField': info.trainNumber,
        ...ticketFormData,  // Spread ticket quantities from TicketQuantities
        'ticketTypeNum': info.ticketQuantities.ticketTypeNum,
        'portalTag': 'false',
        'startTimeForTeenager': '',
        'endTimeForTeenager': '',
        'isShowTeenager': '1',
        'homeCaptcha:securityCode': captchaText,
        'SubmitButton': '開始查詢',
      };

      print('[DEBUG] Form body keys: ${formBody.keys.join(', ')}');
      print('[DEBUG] bookingMethod: ${formBody['bookingMethod']}');
      print('[DEBUG] toTrainIDInputField: ${formBody['toTrainIDInputField']}');

      // Query if the train has tickets (based on HAR analysis)
      final response = await _client.post(
        Uri.parse(step1Url),
        headers: {
          'Cookie': _cookieString,
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: formBody,
      );

      _updateCookies(response);

      print('[DEBUG] Response status: ${response.statusCode}');
      print('[DEBUG] Response headers: ${response.headers.keys.join(', ')}');

      if (response.headers['location'] != null) {
        print('[DEBUG] Location header: ${response.headers['location']}');
      }

      // Check if successfully entered next page (has tickets)
      // 302 redirect means navigation to next step
      if (response.statusCode == 302) {
        final location = response.headers['location'];
        if (location != null && location.contains('wicket:interface=:')) {
          // Extract new page counter from redirect URL
          final match = RegExp(r'wicket:interface=:(\d+)::').firstMatch(location);
          if (match != null) {
            _pageCounter = int.parse(match.group(1)!);
            print('[DEBUG] New page counter: $_pageCounter');
          }
          print('[DEBUG] SUCCESS - Redirected to next step!');
          return true;
        }
      }

      // Check for empty response (CORS blocking or network error)
      if (response.body.isEmpty) {
        print('[ERROR] Empty response body!');
        return false;
      }

      print('[DEBUG] Response body length: ${response.body.length}');
      print('[DEBUG] Response body preview: ${response.body.substring(0, response.body.length > 500 ? 500 : response.body.length)}');

      // Check response content for error indicators
      final hasNoTicket = response.body.contains('已額滿');
      final hasNoTicketEn = response.body.contains('no ticket');
      final hasNoSeat = response.body.contains('無座位');
      final hasCaptchaError = response.body.contains('驗證碼錯誤');

      print('[DEBUG] 已額滿: $hasNoTicket, no ticket: $hasNoTicketEn, 無座位: $hasNoSeat, 驗證碼錯誤: $hasCaptchaError');

      final hasTicket = !hasNoTicket && !hasNoTicketEn && !hasNoSeat && !hasCaptchaError;
      print('[DEBUG] Has ticket: $hasTicket');

      return hasTicket;
    } catch (e) {
      print('[ERROR] Exception in checkTicketAvailability: $e');
      return false;
    }
  }

  /// Execute booking (complete flow)
  Future<String?> bookTicket(BookingInfo info) async {
    try {
      // Step 1: Check ticket availability
      final hasTicket = await checkTicketAvailability(info);
      if (!hasTicket) {
        return null; // No tickets, return null
      }

      // Build Step 3 form URL with dynamic page counter
      final step3Url = _buildUrl(
        '?wicket%3Ainterface=%3A$_pageCounter%3ABookingS3Form%3A1%3AIFormSubmitListener'
      );

      // Common form data for Step 3
      final baseFormData = {
        'BookingS3FormSP:hf:0': '',
        'diffOver': '1',
        'isSPromotion': '1',
        'isEarlyBirdRegister': '1',
        'passengerCount': '1',
        'isGoBackM': '',
        'backHome': '',
        'TgoError': '1',
        'isMustBeCard': '1',
        'idInputRadio': '0',
        'dummyId': info.idNumber,
        'dummyPhone': info.phone ?? '',
        'email': info.email ?? '',
        'TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup': 'radio47',
        'TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup:memberShipNumber': info.idNumber,
        'TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup:memberSystemShipCheckBox': 'on',
        'agree': 'on',
      };

      // Phase 1: Submit with memberAct=check (TGo membership validation)
      final checkFormData = Map<String, String>.from(baseFormData);
      checkFormData['memberAct'] = 'check';

      final responseCheck = await _client.post(
        Uri.parse(step3Url),
        headers: {
          'Cookie': _cookieString,
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: checkFormData,
      );

      _updateCookies(responseCheck);

      // Update page counter if redirected
      if (responseCheck.statusCode == 302) {
        final location = responseCheck.headers['location'];
        if (location != null) {
          final match = RegExp(r'wicket:interface=:(\d+)::').firstMatch(location);
          if (match != null) {
            _pageCounter = int.parse(match.group(1)!);
          }
        }
      }

      // Rebuild URL with potentially updated page counter
      final step3ConfirmUrl = _buildUrl(
        '?wicket%3Ainterface=%3A$_pageCounter%3ABookingS3Form%3A1%3AIFormSubmitListener'
      );

      // Phase 2: Submit with memberAct= (empty) to confirm booking
      final confirmFormData = Map<String, String>.from(baseFormData);
      confirmFormData['memberAct'] = '';

      final responseConfirm = await _client.post(
        Uri.parse(step3ConfirmUrl),
        headers: {
          'Cookie': _cookieString,
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: confirmFormData,
      );

      _updateCookies(responseConfirm);

      // Check if successfully entered BookingS4 page
      if (responseConfirm.statusCode == 302) {
        final location = responseConfirm.headers['location'];
        if (location != null && location.contains('wicket:interface=:')) {
          // Extract new page counter
          final match = RegExp(r'wicket:interface=:(\d+)::').firstMatch(location);
          if (match != null) {
            _pageCounter = int.parse(match.group(1)!);
          }

          // Success, get BookingS4 page content
          final step4Url = _buildUrl(location);
          final response4 = await _client.get(
            Uri.parse(step4Url),
            headers: {'Cookie': _cookieString},
          );

          // Extract booking code
          final bookingCode = _extractBookingCode(response4.body);
          return bookingCode;
        }
      }

      // If not 302 redirect, try to parse response directly
      final bookingCode = _extractBookingCode(responseConfirm.body);
      return bookingCode;
    } catch (e) {
      // Booking failed, return null
      return null;
    }
  }

  String _formatDate(DateTime date) {
    return '${date.year}/${date.month.toString().padLeft(2, '0')}/${date.day.toString().padLeft(2, '0')}';
  }

  void _updateCookies(http.Response response) {
    final setCookie = response.headers['set-cookie'];
    if (setCookie != null) {
      final cookies = setCookie.split(',');
      for (var cookie in cookies) {
        final parts = cookie.split(';')[0].split('=');
        if (parts.length == 2) {
          final key = parts[0].trim();
          final value = parts[1].trim();
          _cookies[key] = value;

          // Extract JSESSIONID for URL path
          if (key == 'JSESSIONID') {
            _jsessionId = value;
          }
        }
      }
    }
  }

  String get _cookieString {
    return _cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  String? _extractBookingCode(String htmlContent) {
    // Extract booking code from HTML (based on HAR analysis)
    // Booking code format: <p class="pnr-code"><span>03542583</span></p>
    try {
      // Method 1: Use HTML parser
      final document = html_parser.parse(htmlContent);
      final pnrElement = document.querySelector('.pnr-code span');
      if (pnrElement != null) {
        return pnrElement.text.trim();
      }

      // Method 2: Use regex as fallback
      final regex = RegExp(r'<p class="pnr-code"><span>(\d{8})</span></p>');
      final match = regex.firstMatch(htmlContent);
      if (match != null) {
        return match.group(1);
      }

      return null;
    } catch (e) {
      return null;
    }
  }

  void dispose() {
    _client.close();
  }
}
