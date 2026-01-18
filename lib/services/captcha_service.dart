import 'dart:convert';
import 'dart:io';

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
/// Uses OpenAI Vision API to recognize CAPTCHA images
class LLMCaptchaService implements CaptchaService {
  final String apiKey;
  final String model;
  final String apiEndpoint;

  LLMCaptchaService({
    required this.apiKey,
    this.model = 'o3-mini',  // Use o3-mini by default
    this.apiEndpoint = 'https://api.openai.com/v1/chat/completions',
  });

  @override
  Future<String?> recognizeCaptcha(List<int> imageBytes) async {
    if (apiKey.isEmpty) {
      print('[ERROR] OpenAI API key is empty');
      return null;
    }

    try {
      print('[DEBUG] Calling OpenAI Vision API for CAPTCHA recognition...');

      // Convert image to base64
      final base64Image = base64Encode(imageBytes);

      // Prepare the request body
      final requestBody = {
        'model': model,
        'messages': [
          {
            'role': 'user',
            'content': [
              {
                'type': 'text',
                'text': 'This is a CAPTCHA image from Taiwan High Speed Rail booking website. Please read and return ONLY the characters/numbers shown in the image. Return just the text, nothing else. The CAPTCHA is typically 4-6 alphanumeric characters.',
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
        'max_tokens': 50,
      };

      // Make the API request
      final httpClient = HttpClient();
      httpClient.badCertificateCallback = (cert, host, port) => true;

      final request = await httpClient.postUrl(Uri.parse(apiEndpoint));
      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Authorization', 'Bearer $apiKey');

      request.write(jsonEncode(requestBody));

      final response = await request.close();
      final responseBody = await response.transform(utf8.decoder).join();

      print('[DEBUG] OpenAI API response status: ${response.statusCode}');

      if (response.statusCode == 200) {
        final jsonResponse = jsonDecode(responseBody);
        final content = jsonResponse['choices']?[0]?['message']?['content'];

        if (content != null) {
          // Clean up the response - remove whitespace and get just the CAPTCHA text
          final captchaText = content.toString().trim().replaceAll(RegExp(r'\s+'), '');
          print('[DEBUG] Recognized CAPTCHA: $captchaText');
          return captchaText;
        }
      } else {
        print('[ERROR] OpenAI API error: $responseBody');
      }

      httpClient.close();
      return null;
    } catch (e) {
      print('[ERROR] OpenAI CAPTCHA recognition failed: $e');
      return null;
    }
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
