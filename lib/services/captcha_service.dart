/// CAPTCHA service interface
/// Provides flexibility to switch between different CAPTCHA recognition methods
abstract class CaptchaService {
  /// Recognize CAPTCHA image and return the result
  /// [imageBytes] Binary data of the CAPTCHA image
  /// Returns the recognized CAPTCHA text
  Future<String?> recognizeCaptcha(List<int> imageBytes);
}

/// Manual CAPTCHA input service
/// Allows users to manually input CAPTCHA through a callback function
class ManualCaptchaService implements CaptchaService {
  final Future<String?> Function(List<int> imageBytes) onCaptchaRequired;

  ManualCaptchaService({required this.onCaptchaRequired});

  @override
  Future<String?> recognizeCaptcha(List<int> imageBytes) async {
    return await onCaptchaRequired(imageBytes);
  }
}

/// GPT/LLM API CAPTCHA recognition service
/// Reserved for future implementation
class LLMCaptchaService implements CaptchaService {
  final String apiKey;
  final String apiEndpoint;

  LLMCaptchaService({
    required this.apiKey,
    this.apiEndpoint = 'https://api.openai.com/v1/chat/completions',
  });

  @override
  Future<String?> recognizeCaptcha(List<int> imageBytes) async {
    // TODO: Implement GPT Vision API call
    // 1. Convert image to base64
    // 2. Call GPT-4 Vision API
    // 3. Parse returned CAPTCHA text
    throw UnimplementedError('LLM CAPTCHA recognition not yet implemented');
  }
}

/// OCR CAPTCHA recognition service
/// Reserved for future implementation
class OcrCaptchaService implements CaptchaService {
  @override
  Future<String?> recognizeCaptcha(List<int> imageBytes) async {
    // TODO: Implement OCR recognition
    // Can use tesseract, google_ml_kit, etc.
    throw UnimplementedError('OCR CAPTCHA recognition not yet implemented');
  }
}
