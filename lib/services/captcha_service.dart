import 'dart:convert';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;

import '../config/app_config.dart';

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

/// Result used only for the immediate form submission and aggregate metrics.
/// The metrics store deliberately excludes [text] and the source image.
class CaptchaRecognitionResult {
  final String model;
  final String? text;
  final bool apiSucceeded;
  final int promptTokens;
  final int completionTokens;
  final int totalTokens;
  final Duration latency;

  const CaptchaRecognitionResult({
    required this.model,
    required this.text,
    required this.apiSucceeded,
    required this.latency,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.totalTokens = 0,
  });

  bool get hasValidFormat => text != null;
}

/// GPT/LLM API CAPTCHA recognition service
/// Uses OpenAI Vision API to recognize CAPTCHA images
class LLMCaptchaService implements CaptchaService {
  final String apiKey;
  final String model;
  final String apiEndpoint;
  final http.Client? _client;

  LLMCaptchaService({
    required this.apiKey,
    this.model = AppConfig.openAiModel,
    this.apiEndpoint = 'https://api.openai.com/v1/chat/completions',
    http.Client? client,
  }) : _client = client;

  @override
  Future<String?> recognizeCaptcha(List<int> imageBytes) async {
    return (await recognizeDetailed(imageBytes)).text;
  }

  Future<CaptchaRecognitionResult> recognizeDetailed(
    List<int> imageBytes,
  ) async {
    final stopwatch = Stopwatch()..start();
    if (apiKey.isEmpty) {
      developer.log(
        'OpenAI API key is empty',
        name: 'LLMCaptchaService',
        level: 1000,
      );
      return CaptchaRecognitionResult(
        model: model,
        text: null,
        apiSucceeded: false,
        latency: stopwatch.elapsed,
      );
    }

    try {
      developer.log(
        'Calling OpenAI Vision API for CAPTCHA recognition',
        name: 'LLMCaptchaService',
      );

      final client = _client ?? http.Client();
      late http.Response response;
      try {
        response = await client
            .post(
              Uri.parse(apiEndpoint),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $apiKey',
              },
              body: jsonEncode(buildRequestBody(imageBytes)),
            )
            .timeout(const Duration(seconds: AppConfig.requestTimeoutSeconds));
      } finally {
        if (_client == null) client.close();
      }

      developer.log(
        'OpenAI API response status: ${response.statusCode}',
        name: 'LLMCaptchaService',
      );

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Unexpected OpenAI response');
        }
        final content = decoded['choices']?[0]?['message']?['content'];
        final usage = decoded['usage'];
        final text = parseCaptchaText(content);
        developer.log(
          text == null
              ? 'OpenAI returned an invalid CAPTCHA format'
              : 'OpenAI returned a valid 4-character format',
          name: 'LLMCaptchaService',
        );
        return CaptchaRecognitionResult(
          model: model,
          text: text,
          apiSucceeded: true,
          promptTokens: _usageValue(usage, 'prompt_tokens'),
          completionTokens: _usageValue(usage, 'completion_tokens'),
          totalTokens: _usageValue(usage, 'total_tokens'),
          latency: stopwatch.elapsed,
        );
      } else {
        // Do not log the response body: provider errors can contain request
        // details and the application does not need them for retry decisions.
        developer.log(
          'OpenAI API request failed (${response.statusCode})',
          name: 'LLMCaptchaService',
          level: 1000,
        );
      }
    } catch (e) {
      developer.log(
        'OpenAI CAPTCHA recognition failed',
        name: 'LLMCaptchaService',
        error: e,
        level: 1000,
      );
    }

    return CaptchaRecognitionResult(
      model: model,
      text: null,
      apiSucceeded: false,
      latency: stopwatch.elapsed,
    );
  }

  Map<String, Object?> buildRequestBody(List<int> imageBytes) {
    final base64Image = base64Encode(imageBytes);
    return {
      'model': model,
      'reasoning_effort': AppConfig.openAiReasoningEffort,
      'max_completion_tokens': 32,
      'store': false,
      'messages': [
        {
          'role': 'developer',
          'content':
              'Transcribe the four visible alphanumeric characters. Use uppercase A-Z and digits 0-9. Return the best reading even when a character is uncertain.',
        },
        {
          'role': 'user',
          'content': [
            {
              'type': 'image_url',
              'image_url': {
                'url': 'data:image/png;base64,$base64Image',
                'detail': 'original',
              },
            },
          ],
        },
      ],
      'response_format': {
        'type': 'json_schema',
        'json_schema': {
          'name': 'captcha_transcription',
          'strict': true,
          'schema': {
            'type': 'object',
            'properties': {
              'text': {'type': 'string'},
            },
            'required': ['text'],
            'additionalProperties': false,
          },
        },
      },
    };
  }

  static String? parseCaptchaText(Object? content) {
    if (content is! String) return null;

    Object? candidate = content.trim();
    try {
      final decoded = jsonDecode(candidate as String);
      if (decoded is Map<String, dynamic>) candidate = decoded['text'];
    } on FormatException {
      // A strict four-character plain response remains accepted for backward
      // compatibility if structured output is unavailable for an account.
    }

    if (candidate is! String) return null;
    final normalized = candidate.trim().toUpperCase();
    return RegExp(r'^[A-Z0-9]{4}$').hasMatch(normalized) ? normalized : null;
  }

  static int _usageValue(Object? usage, String key) {
    if (usage is Map<String, dynamic> && usage[key] is num) {
      return (usage[key] as num).toInt();
    }
    return 0;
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
