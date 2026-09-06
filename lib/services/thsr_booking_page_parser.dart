import 'package:html/parser.dart' as html_parser;

/// Pure HTML parsing helpers for the THSR passenger and confirmation pages.
///
/// Booking codes are intentionally accepted only from a PNR-specific element
/// or text next to a booking-code label. A generic eight-digit match could be a
/// date, phone fragment, price, or another passenger's unrelated identifier.
class ThsrBookingPageParser {
  static final RegExp _eightDigitCode = RegExp(r'(?:^|\D)(\d{8})(?:\D|$)');
  static final RegExp _labelledCode = RegExp(
    r'(?:訂位代號|訂位編號|PNR|Booking\s*(?:Reference|Code)|Reservation\s*(?:Number|Code))\s*[:：#]?\s*(\d{8})(?!\d)',
    caseSensitive: false,
  );

  static const List<String> _errorSelectors = [
    '.feedbackPanelERROR',
    '.error',
    '.alert-danger',
    '[role="alert"]',
  ];

  static const List<String> _knownValidationErrors = [
    '身分證字號格式錯誤',
    '手機號碼格式錯誤',
    '電子郵件格式錯誤',
    '請勾選同意',
    '資料輸入錯誤',
    '系統忙碌中',
  ];

  static String? extractBookingCode(String html) {
    final document = html_parser.parse(html);

    for (final selector in const [
      '.pnr-code span',
      '.pnr-code',
      '[data-pnr]',
      '[data-booking-code]',
    ]) {
      for (final element in document.querySelectorAll(selector)) {
        final candidates = [
          element.text,
          element.attributes['data-pnr'],
          element.attributes['data-booking-code'],
        ];
        for (final candidate in candidates) {
          final code = _extractEightDigits(candidate);
          if (code != null) return code;
        }
      }
    }

    final bodyText = _normalize(document.body?.text ?? '');
    return _labelledCode.firstMatch(bodyText)?.group(1);
  }

  static bool isPassengerInfoPage(String html) {
    final document = html_parser.parse(html);
    final hasPassengerId =
        document.querySelector('input[name="dummyId"]') != null;
    final hasBookingForm =
        document.querySelector(
              '#BookingS3Form, form[name="BookingS3Form"], form[action*="BookingS3Form"]',
            ) !=
            null ||
        html.contains('BookingS3Form');
    return hasPassengerId && hasBookingForm;
  }

  static bool indicatesNoTickets(String html) {
    final text = _normalize(html_parser.parse(html).body?.text ?? '');
    return const ['已額滿', '無可售座位', '無座位', '已無空位', '車次已客滿'].any(text.contains);
  }

  static List<String> extractValidationErrors(String html) {
    final document = html_parser.parse(html);
    final errors = <String>{};

    for (final selector in _errorSelectors) {
      for (final element in document.querySelectorAll(selector)) {
        final text = _normalize(element.text);
        if (text.isNotEmpty) errors.add(text);
      }
    }

    final bodyText = _normalize(document.body?.text ?? '');
    for (final message in _knownValidationErrors) {
      if (bodyText.contains(message)) errors.add(message);
    }

    return errors.toList(growable: false);
  }

  static String? _extractEightDigits(String? value) {
    if (value == null) return null;
    return _eightDigitCode.firstMatch(value)?.group(1);
  }

  static String _normalize(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
