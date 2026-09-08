import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/services/captcha_metrics_store.dart';
import 'package:thsr_ticket_helper/services/captcha_service.dart';

void main() {
  late Directory directory;
  late CaptchaMetricsStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('captcha_metrics_test_');
    store = CaptchaMetricsStore(File('${directory.path}/metrics.json'));
  });

  tearDown(() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  test('stores aggregate quality, cost, and latency counters', () async {
    await store.recordRecognition(
      const CaptchaRecognitionResult(
        model: 'gpt-5.6-luna',
        text: 'A7B2',
        apiSucceeded: true,
        promptTokens: 100,
        completionTokens: 8,
        totalTokens: 108,
        latency: Duration(milliseconds: 250),
      ),
    );
    await store.recordSiteOutcome(model: 'gpt-5.6-luna', accepted: true);
    await store.recordRecognition(
      const CaptchaRecognitionResult(
        model: 'gpt-5.6-luna',
        text: null,
        apiSucceeded: true,
        promptTokens: 90,
        completionTokens: 5,
        totalTokens: 95,
        latency: Duration(milliseconds: 150),
      ),
    );
    await store.recordRecognition(
      const CaptchaRecognitionResult(
        model: 'gpt-5.6-luna',
        text: null,
        apiSucceeded: false,
        latency: Duration(milliseconds: 100),
      ),
    );
    await store.recordSiteOutcome(model: 'gpt-5.6-luna', accepted: false);

    final snapshot = await store.readSnapshot();
    final models = snapshot['models'] as Map<String, dynamic>;
    final metrics = models['gpt-5.6-luna'] as Map<String, dynamic>;

    expect(metrics['requestCount'], 3);
    expect(metrics['validFormatCount'], 1);
    expect(metrics['invalidFormatCount'], 1);
    expect(metrics['apiFailureCount'], 1);
    expect(metrics['acceptedBySiteCount'], 1);
    expect(metrics['rejectedBySiteCount'], 1);
    expect(metrics['promptTokens'], 190);
    expect(metrics['completionTokens'], 13);
    expect(metrics['totalTokens'], 203);
    expect(metrics['totalLatencyMs'], 500);
  });

  test(
    'does not persist images, recognized text, or per-attempt data',
    () async {
      await store.recordRecognition(
        const CaptchaRecognitionResult(
          model: 'gpt-5.6-luna',
          text: 'A7B2',
          apiSucceeded: true,
          latency: Duration(milliseconds: 1),
        ),
      );

      final persisted = await store.file.readAsString();
      expect(persisted, isNot(contains('A7B2')));
      expect(persisted, isNot(contains('image')));
      expect(persisted, isNot(contains('timestamp')));
      expect(persisted, isNot(contains('requestId')));
    },
  );

  test('malformed metrics are replaced without affecting callers', () async {
    await store.file.writeAsString('{broken');

    await store.recordSiteOutcome(model: 'gpt-5.6-luna', accepted: true);

    final snapshot = await store.readSnapshot();
    final models = snapshot['models'] as Map<String, dynamic>;
    expect(models['gpt-5.6-luna']['acceptedBySiteCount'], 1);
  });

  test('serializes concurrent aggregate updates', () async {
    final other = CaptchaMetricsStore(store.file);
    await Future.wait(
      List.generate(
        20,
        (index) => (index.isEven ? store : other).recordRecognition(
          const CaptchaRecognitionResult(
            model: 'gpt-5.6-luna',
            text: 'A7B2',
            apiSucceeded: true,
            latency: Duration(milliseconds: 1),
          ),
        ),
      ),
    );

    final snapshot = await store.readSnapshot();
    final models = snapshot['models'] as Map<String, dynamic>;
    expect(models['gpt-5.6-luna']['requestCount'], 20);
  });
}
