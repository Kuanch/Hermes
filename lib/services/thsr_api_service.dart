import 'package:http/http.dart' as http;
import 'package:html/parser.dart' as html_parser;
import '../models/booking_info.dart';
import 'captcha_service.dart';

class ThsrApiService {
  static const String baseUrl = 'https://irs.thsrc.com.tw/IMINT';
  final http.Client _client = http.Client();
  final Map<String, String> _cookies = {};
  final CaptchaService captchaService;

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

  ThsrApiService({required this.captchaService});

  /// Initialize session (obtain cookies)
  Future<void> initSession() async {
    try {
      final response = await _client.get(
        Uri.parse('$baseUrl/?locale=tw'),
      );
      _updateCookies(response);
    } catch (e) {
      // Session initialization failed, will retry in subsequent requests
    }
  }

  /// Get CAPTCHA image
  Future<List<int>?> getCaptchaImage() async {
    try {
      // Ensure session exists
      if (_cookies.isEmpty) {
        await initSession();
      }

      final response = await _client.get(
        Uri.parse('$baseUrl/?wicket:interface=:0:BookingS1Form:homeCaptcha:passCode::IResourceListener'),
        headers: {
          'Cookie': _cookieString,
        },
      );

      _updateCookies(response);

      if (response.statusCode == 200) {
        return response.bodyBytes;
      }
      return null;
    } catch (e) {
      return null;
    }
  }

  /// Check ticket availability (automatically handles CAPTCHA)
  Future<bool> checkTicketAvailability(BookingInfo info) async {
    try {
      // Ensure session exists
      if (_cookies.isEmpty) {
        await initSession();
      }

      // Get CAPTCHA image
      final captchaBytes = await getCaptchaImage();
      if (captchaBytes == null) {
        return false;
      }

      // Recognize CAPTCHA
      final captchaText = await captchaService.recognizeCaptcha(captchaBytes);
      if (captchaText == null || captchaText.isEmpty) {
        return false;
      }

      final dateStr = _formatDate(info.travelDate);

      // Query if the train has tickets (based on actual HAR format)
      final response = await _client.post(
        Uri.parse('$baseUrl/?wicket:interface=:0:BookingS1Form:1:IFormSubmitListener'),
        headers: {
          'Cookie': _cookieString,
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: {
          'BookingS1Form:hf:0': '',
          'tripCon:typesoftrip': '0',  // One-way
          'trainCon:trainRadioGroup': '0',
          'seatCon:seatRadioGroup': info.seatPreference == '商務' ? '1' : '0',
          'bookingMethod': 'radio100',
          'selectStartStation': stationCodes[info.fromStation] ?? '2',
          'selectDestinationStation': stationCodes[info.toStation] ?? '11',
          'toTimeInputField': dateStr,
          'toTrainIDInputField': info.trainNumber,
          'ticketPanel:rows:0:ticketAmount': '1F',
          'ticketPanel:rows:1:ticketAmount': '0H',
          'ticketPanel:rows:2:ticketAmount': '0W',
          'ticketPanel:rows:3:ticketAmount': '0E',
          'ticketPanel:rows:4:ticketAmount': '0P',
          'ticketTypeNum': '1F,0H,0W,0E,0P',
          'homeCaptcha:securityCode': captchaText,
          'SubmitButton': '開始查詢',
        },
      );

      _updateCookies(response);

      // Check if successfully entered BookingS3 page (has tickets)
      // 302 redirect to wicket:interface=:1:: means tickets available
      if (response.statusCode == 302) {
        final location = response.headers['location'];
        if (location != null && location.contains('wicket:interface=:1::')) {
          return true;
        }
      }

      // Or check response content
      final hasTicket = !response.body.contains('已額滿') &&
                        !response.body.contains('no ticket') &&
                        !response.body.contains('無座位') &&
                        !response.body.contains('驗證碼錯誤');

      return hasTicket;
    } catch (e) {
      // Query failed, return false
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

      // Step 2: Submit BookingS3 personal info form (based on HAR analysis)
      final response2 = await _client.post(
        Uri.parse('$baseUrl/?wicket:interface=:3:BookingS3Form:1:IFormSubmitListener'),
        headers: {
          'Cookie': _cookieString,
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: {
          'BookingS3FormSP:hf:0': '',
          'diffOver': '1',
          'isSPromotion': '1',
          'isEarlyBirdRegister': '1',
          'passengerCount': '1',
          'memberAct': '',
          'isGoBackM': '',
          'backHome': '',
          'TgoError': '1',
          'isMustBeCard': '1',
          'idInputRadio': '0',
          'dummyId': info.idNumber,
          'dummyPhone': '',
          'email': '',
          'TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup': 'radio47',
          'TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup:memberShipNumber': info.idNumber,
          'TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup:memberSystemShipCheckBox': 'on',
          'agree': 'on',
        },
      );

      _updateCookies(response2);

      // Check if successfully entered BookingS4 page
      if (response2.statusCode == 302) {
        final location = response2.headers['location'];
        if (location != null && location.contains('wicket:interface=:4::')) {
          // Success, get BookingS4 page content
          final response3 = await _client.get(
            Uri.parse('$baseUrl/$location'),
            headers: {'Cookie': _cookieString},
          );

          // Extract booking code
          final bookingCode = _extractBookingCode(response3.body);
          return bookingCode;
        }
      }

      // If not 302 redirect, try to parse response directly
      final bookingCode = _extractBookingCode(response2.body);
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
          _cookies[parts[0].trim()] = parts[1].trim();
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
