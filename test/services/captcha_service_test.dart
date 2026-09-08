import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:thsr_ticket_helper/config/app_config.dart';
import 'package:thsr_ticket_helper/services/captcha_service.dart';

void main() {
  test('uses Luna with low-cost reasoning and OCR image detail', () {
    final service = LLMCaptchaService(apiKey: 'test-key');
    final request = service.buildRequestBody([1, 2, 3]);

    expect(AppConfig.openAiModel, 'gpt-5.6-luna');
    expect(request['model'], 'gpt-5.6-luna');
    expect(request['reasoning_effort'], 'none');
    expect(request['max_completion_tokens'], 32);
    expect(request.containsKey('max_tokens'), isFalse);
    expect(request['store'], isFalse);

    final messages = request['messages'] as List<Object?>;
    final user = messages[1] as Map<String, Object?>;
    final content = user['content'] as List<Object?>;
    final image = content.single as Map<String, Object?>;
    final imageUrl = image['image_url'] as Map<String, Object?>;
    expect(imageUrl['detail'], 'original');

    final responseFormat = request['response_format'] as Map<String, Object?>;
    expect(responseFormat['type'], 'json_schema');
  });

  group('strict CAPTCHA output parsing', () {
    test('accepts exact structured uppercase alphanumeric text', () {
      expect(LLMCaptchaService.parseCaptchaText('{"text":"A7B2"}'), 'A7B2');
    });

    test(
      'normalizes lowercase but keeps the exact four-character contract',
      () {
        expect(LLMCaptchaService.parseCaptchaText('a7b2'), 'A7B2');
      },
    );

    test('rejects explanations instead of stripping them into an answer', () {
      expect(LLMCaptchaService.parseCaptchaText('The code is A7B2'), isNull);
    });

    test('rejects wrong-length and non-alphanumeric values', () {
      expect(LLMCaptchaService.parseCaptchaText('{"text":"A7B"}'), isNull);
      expect(LLMCaptchaService.parseCaptchaText('{"text":"A7B2C"}'), isNull);
      expect(LLMCaptchaService.parseCaptchaText('{"text":"A7-2"}'), isNull);
    });

    test('rejects missing or non-string structured values', () {
      expect(LLMCaptchaService.parseCaptchaText('{"value":"A7B2"}'), isNull);
      expect(LLMCaptchaService.parseCaptchaText('{"text":1234}'), isNull);
      expect(LLMCaptchaService.parseCaptchaText(null), isNull);
    });
  });

  test(
    'returns token usage without logging or persisting the answer',
    () async {
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['model'], 'gpt-5.6-luna');
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': '{"text":"A7B2"}'},
              },
            ],
            'usage': {
              'prompt_tokens': 100,
              'completion_tokens': 8,
              'total_tokens': 108,
            },
          }),
          200,
        );
      });
      final service = LLMCaptchaService(apiKey: 'test-key', client: client);

      final result = await service.recognizeDetailed([1, 2, 3]);

      expect(result.text, 'A7B2');
      expect(result.apiSucceeded, isTrue);
      expect(result.promptTokens, 100);
      expect(result.completionTokens, 8);
      expect(result.totalTokens, 108);
    },
  );
}
