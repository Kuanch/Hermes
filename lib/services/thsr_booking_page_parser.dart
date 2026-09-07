import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Pure HTML parsing helpers for the THSR passenger and confirmation pages.
///
/// A booking code is accepted only when the page has confirmation context and
/// exposes one unambiguous, exact eight-digit PNR in authoritative content.
/// Unknown or changed markup remains an ambiguous result.
class ThsrBookingPageParser {
  static final RegExp _exactEightDigitCode = RegExp(r'^\d{8}$');
  static final RegExp _labelledCode = RegExp(
    r'(?:訂位代號|訂位編號|PNR|Booking\s*(?:Reference|Code)|Reservation\s*(?:Number|Code))\s*[:：#]?\s*(\d{8})(?![A-Za-z0-9-])',
    caseSensitive: false,
  );

  static const List<String> _confirmationSelectors = [
    '#BookingS4',
    '#BookingS4Form',
    'form[name="BookingS4Form"]',
    'form[action*="BookingS4Form"]',
    '[data-page="BookingS4"]',
    '.booking-confirmation',
    '.reservation-confirmation',
  ];

  static const List<String> _confirmationText = [
    '訂位完成',
    '訂位成功',
    'Booking completed',
    'Reservation confirmed',
  ];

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
    if (!_isConfirmationPage(document)) return null;

    final codes = <String>{};
    for (final selector in const [
      '.pnr-code span',
      '.pnr-code',
      '[data-pnr]',
      '[data-booking-code]',
    ]) {
      for (final element in document.querySelectorAll(selector)) {
        if (_isHidden(element)) continue;
        final candidates = [
          element.text,
          element.attributes['data-pnr'],
          element.attributes['data-booking-code'],
        ];
        for (final candidate in candidates) {
          final code = _extractExactEightDigits(candidate);
          if (code != null) codes.add(code);
        }
      }
    }

    final bodyText = _visibleBodyText(document.body);
    for (final match in _labelledCode.allMatches(bodyText)) {
      final prefix = bodyText.substring(
        match.start > 32 ? match.start - 32 : 0,
        match.start,
      );
      if (RegExp(
        r'(?:example|sample|demo|範例|示例)\s*$',
        caseSensitive: false,
      ).hasMatch(prefix)) {
        continue;
      }
      final code = match.group(1);
      if (code != null) codes.add(code);
    }

    return codes.length == 1 ? codes.single : null;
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
        if (_isHidden(element)) continue;
        final text = _normalize(element.text);
        if (text.isNotEmpty) errors.add(text);
      }
    }

    final bodyText = _visibleBodyText(document.body);
    for (final message in _knownValidationErrors) {
      if (bodyText.contains(message)) errors.add(message);
    }

    return errors.toList(growable: false);
  }

  static bool _isConfirmationPage(dom.Document document) {
    for (final selector in _confirmationSelectors) {
      final element = document.querySelector(selector);
      if (element != null && !_isHidden(element)) return true;
    }
    final bodyText = _visibleBodyText(document.body);
    return _confirmationText.any(bodyText.contains);
  }

  static String? _extractExactEightDigits(String? value) {
    if (value == null) return null;
    final normalized = _normalize(value);
    return _exactEightDigitCode.hasMatch(normalized) ? normalized : null;
  }

  static bool _isHidden(dom.Element element) {
    dom.Element? current = element;
    while (current != null) {
      final style = (current.attributes['style'] ?? '')
          .replaceAll(RegExp(r'\s+'), '')
          .toLowerCase();
      final classes = current.classes.map((value) => value.toLowerCase());
      if (current.attributes.containsKey('hidden') ||
          current.attributes['aria-hidden']?.toLowerCase() == 'true' ||
          (current.localName == 'input' &&
              current.attributes['type']?.toLowerCase() == 'hidden') ||
          style.contains('display:none') ||
          style.contains('visibility:hidden') ||
          classes.contains('hidden') ||
          classes.contains('d-none')) {
        return true;
      }
      current = current.parent;
    }
    return false;
  }

  static String _visibleBodyText(dom.Element? body) {
    if (body == null) return '';
    final parts = <String>[];

    void visit(dom.Node node) {
      if (node is dom.Element && _isHidden(node)) return;
      if (node is dom.Text) parts.add(node.data);
      for (final child in node.nodes) {
        visit(child);
      }
    }

    visit(body);
    return _normalize(parts.join(' '));
  }

  static String _normalize(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
