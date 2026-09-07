import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Pure HTML parsing helpers for the THSR passenger and confirmation pages.
///
/// A booking code is accepted only when the page has confirmation context and
/// exposes one unambiguous, exact eight-digit PNR in authoritative content.
/// Unknown or changed markup remains an ambiguous result.
class ThsrBookingPageParser {
  static final RegExp _exactEightDigitCode = RegExp(r'^\d{8}$');
  static final RegExp _exactLabelledCode = RegExp(
    r'^(?:訂位代號|訂位編號|PNR|Booking\s*(?:Reference|Code)|Reservation\s*(?:Number|Code))\s*[:：#]?\s*(\d{8})$',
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

  static const String _passengerFormSelector =
      '#BookingS3Form, form[name="BookingS3Form"], form[action*="BookingS3Form"]';

  static const List<String> _availabilityResultSelectors = [
    '#BookingS1Form',
    '#BookingS2',
    '#BookingS2Form',
    'form[name="BookingS2Form"]',
    'form[action*="BookingS2Form"]',
    '[data-page="BookingS2"]',
  ];

  static const String _resultMessageSelector =
      '.feedbackPanelERROR, .feedbackPanelINFO, .message, .alert, '
      '[role="alert"], .booking-result, .result-message';

  static const List<String> _noTicketText = [
    '已額滿',
    '無票',
    '查無資料',
    '無可售座位',
    '無座位',
    '已無空位',
    '車次已客滿',
  ];

  static final RegExp _knownExternalNoTicketMessage = RegExp(
    r'^(?:error\s*)?去程查無可售車次或選購的車票已售完[，,]\s*請重新輸入訂票條件[。.]*$',
    caseSensitive: false,
  );

  static const List<String> _captchaErrorText = [
    '驗證碼錯誤',
    '驗證碼輸入錯誤',
    '驗證碼輸入不正確',
    '驗證碼不正確',
    '驗證碼不符',
    '驗證碼驗證失敗',
    '驗證碼已失效',
    '驗證碼已過期',
    '驗證碼逾時',
    '檢測碼錯誤',
    '檢測碼輸入錯誤',
    '檢測碼輸入不正確',
    '檢核碼錯誤',
    '檢核碼輸入錯誤',
    '檢核碼輸入不正確',
  ];

  static const Set<String> _nonRenderedTags = {
    'script',
    'style',
    'template',
    'noscript',
  };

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
    final roots = _visibleRoots(document, _confirmationSelectors);
    if (roots.isEmpty) return null;

    final codes = <String>{};
    for (final root in roots) {
      // The complete visible value of a PNR field must be exactly eight
      // digits. Never select its descendants separately: doing so could turn
      // A<span>12345678</span>B into a false success.
      for (final element in root.querySelectorAll('.pnr-code')) {
        if (_isHidden(element)) continue;
        final code = _extractExactEightDigits(_visibleElementText(element));
        if (code != null) codes.add(code);
      }

      for (final element in root.querySelectorAll(
        '[data-pnr], [data-booking-code]',
      )) {
        if (_isHidden(element)) continue;
        for (final attribute in const ['data-pnr', 'data-booking-code']) {
          final code = _extractExactEightDigits(element.attributes[attribute]);
          if (code != null) codes.add(code);
        }
      }

      // Labelled fallback is limited to a complete visible field inside the
      // verified confirmation container. It is not a document-wide search.
      for (final element in root.querySelectorAll(
        'div, p, span, li, dd, dt, td, th',
      )) {
        if (_isHidden(element)) continue;
        final field = _visibleElementText(element);
        final match = _exactLabelledCode.firstMatch(field);
        final code = match?.group(1);
        if (code != null) codes.add(code);
      }
    }

    return codes.length == 1 ? codes.single : null;
  }

  static bool isPassengerInfoPage(String html) {
    final document = html_parser.parse(html);
    final form = _singleVisiblePassengerForm(document);
    if (form == null) return false;

    final passengerIds = form.querySelectorAll('input[name="dummyId"]');
    if (passengerIds.length != 1 || !_isSafeTextInput(passengerIds.single)) {
      return false;
    }

    final agreements = form.querySelectorAll('input[name="agree"]');
    if (agreements.length != 1) return false;
    final agreement = agreements.single;
    return !_isHidden(agreement) &&
        !agreement.attributes.containsKey('disabled') &&
        (agreement.attributes['type'] ?? '').toLowerCase() == 'checkbox';
  }

  static bool indicatesCaptchaError(String html) {
    final document = html_parser.parse(html);
    final roots = _visibleRoots(document, _availabilityResultSelectors);
    if (roots.isEmpty) return false;

    for (final message in document.querySelectorAll(_resultMessageSelector)) {
      if (_isHidden(message)) continue;
      final text = _visibleElementText(message);
      if (_captchaErrorText.any(text.contains)) return true;
    }
    return false;
  }

  static bool indicatesNoTickets(String html) {
    final document = html_parser.parse(html);
    final roots = _visibleRoots(document, _availabilityResultSelectors);
    for (final root in roots) {
      for (final message in root.querySelectorAll(_resultMessageSelector)) {
        if (_isHidden(message)) continue;
        final text = _visibleElementText(message);
        if (_noTicketText.any(text.contains)) return true;
      }
    }

    // The live site may render its feedback panel as a sibling of BookingS1
    // instead of inside the form. Permit only the exact observed response in
    // that position; loose keywords outside a verified result container remain
    // insufficient because scripts, help text, and hidden templates contain
    // the same words.
    if (roots.isNotEmpty) {
      for (final message in document.querySelectorAll(_resultMessageSelector)) {
        if (_isHidden(message)) continue;
        if (_knownExternalNoTicketMessage.hasMatch(
          _visibleElementText(message),
        )) {
          return true;
        }
      }
    }
    return false;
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

  static List<dom.Element> _visibleRoots(
    dom.Document document,
    List<String> selectors,
  ) {
    final roots = <dom.Element>[];
    for (final selector in selectors) {
      for (final element in document.querySelectorAll(selector)) {
        if (!_isHidden(element) && !roots.contains(element)) roots.add(element);
      }
    }
    return roots;
  }

  static dom.Element? _singleVisiblePassengerForm(dom.Document document) {
    final forms = document
        .querySelectorAll(_passengerFormSelector)
        .where((element) => !_isHidden(element))
        .toList(growable: false);
    return forms.length == 1 ? forms.single : null;
  }

  static bool _isSafeTextInput(dom.Element element) {
    if (_isHidden(element) || element.attributes.containsKey('disabled')) {
      return false;
    }
    final type = (element.attributes['type'] ?? 'text').toLowerCase();
    return const {'text', 'email', 'tel'}.contains(type);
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

  static String _visibleElementText(dom.Element element) {
    final parts = <String>[];

    void visit(dom.Node node) {
      if (node is dom.Element) {
        if (_nonRenderedTags.contains(node.localName) || _isHidden(node)) {
          return;
        }
      }
      if (node is dom.Text) parts.add(node.data);
      for (final child in node.nodes) {
        visit(child);
      }
    }

    visit(element);
    return _normalize(parts.join(' '));
  }

  static String _visibleBodyText(dom.Element? body) {
    if (body == null) return '';
    return _visibleElementText(body);
  }

  static String _normalize(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
