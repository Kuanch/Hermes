import 'dart:io';

/// Application configuration
/// API keys should be set via environment variables or a local config file.
class AppConfig {
  // OpenAI API key for CAPTCHA recognition
  // Set via OPENAI_API_KEY environment variable or place in gpt_key.txt
  static String get openAiApiKey {
    // First try environment variable
    final envKey = Platform.environment['OPENAI_API_KEY'];
    if (envKey != null && envKey.isNotEmpty) {
      return envKey;
    }

    // Then try reading from local file (not committed to git)
    try {
      final file = File('gpt_key.txt');
      if (file.existsSync()) {
        return file.readAsStringSync().trim();
      }
    } catch (_) {}

    // Return empty if not configured
    return '';
  }

  // OpenAI model for CAPTCHA recognition
  // Using gpt-4o for better accuracy
  static const String openAiModel = 'gpt-4o';

  // THSR booking URL
  static const String thsrBookingUrl = 'https://irs.thsrc.com.tw/IMINT/?locale=tw';

  // Default settings
  static const int maxCaptchaRetries = 3;
  static const int requestTimeoutSeconds = 30;
}
