import 'dart:convert';
import 'dart:io';

import 'captcha_service.dart';

/// Persists aggregate CAPTCHA recognition diagnostics without retaining
/// images, recognized text, request IDs, passenger data, or timestamps.
class CaptchaMetricsStore {
  static const int currentVersion = 1;

  final File file;

  CaptchaMetricsStore(this.file);

  factory CaptchaMetricsStore.localAppData() {
    final root =
        Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['APPDATA'] ??
        Directory.systemTemp.path;
    final separator = Platform.pathSeparator;
    return CaptchaMetricsStore(
      File('$root${separator}THSRTicketHelper${separator}captcha_metrics.json'),
    );
  }

  Future<void> recordRecognition(CaptchaRecognitionResult result) {
    return _update((models) {
      final metrics = _modelMetrics(models, result.model);
      _increment(metrics, 'requestCount');
      if (!result.apiSucceeded) {
        _increment(metrics, 'apiFailureCount');
      } else if (result.hasValidFormat) {
        _increment(metrics, 'validFormatCount');
      } else {
        _increment(metrics, 'invalidFormatCount');
      }
      _increment(metrics, 'promptTokens', result.promptTokens);
      _increment(metrics, 'completionTokens', result.completionTokens);
      _increment(metrics, 'totalTokens', result.totalTokens);
      _increment(metrics, 'totalLatencyMs', result.latency.inMilliseconds);
    });
  }

  Future<void> recordSiteOutcome({
    required String model,
    required bool accepted,
  }) {
    return _update((models) {
      final metrics = _modelMetrics(models, model);
      _increment(
        metrics,
        accepted ? 'acceptedBySiteCount' : 'rejectedBySiteCount',
      );
    });
  }

  Future<Map<String, dynamic>> readSnapshot() async {
    try {
      if (!await file.exists()) return _emptySnapshot();
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic> ||
          decoded['version'] != currentVersion ||
          decoded['models'] is! Map<String, dynamic>) {
        return _emptySnapshot();
      }
      return decoded;
    } catch (_) {
      // Metrics must never interrupt monitoring. A malformed diagnostics file
      // starts a fresh aggregate rather than becoming a safety decision.
      return _emptySnapshot();
    }
  }

  Future<void> _update(
    void Function(Map<String, dynamic> models) mutate,
  ) async {
    RandomAccessFile? lockHandle;
    try {
      await file.parent.create(recursive: true);
      lockHandle = await File('${file.path}.lock').open(mode: FileMode.append);
      await lockHandle.lock(FileLock.blockingExclusive);

      final snapshot = await readSnapshot();
      final models = snapshot['models'] as Map<String, dynamic>;
      mutate(models);
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(jsonEncode(snapshot), flush: true);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    } catch (_) {
      // Diagnostics are best-effort and cannot change booking behavior.
    } finally {
      await lockHandle?.close();
    }
  }

  static Map<String, dynamic> _emptySnapshot() => {
    'version': currentVersion,
    'models': <String, dynamic>{},
  };

  static Map<String, dynamic> _modelMetrics(
    Map<String, dynamic> models,
    String model,
  ) {
    final existing = models[model];
    if (existing is Map<String, dynamic>) return existing;
    final metrics = <String, dynamic>{
      'requestCount': 0,
      'validFormatCount': 0,
      'invalidFormatCount': 0,
      'apiFailureCount': 0,
      'acceptedBySiteCount': 0,
      'rejectedBySiteCount': 0,
      'promptTokens': 0,
      'completionTokens': 0,
      'totalTokens': 0,
      'totalLatencyMs': 0,
    };
    models[model] = metrics;
    return metrics;
  }

  static void _increment(
    Map<String, dynamic> metrics,
    String key, [
    int amount = 1,
  ]) {
    final current = metrics[key];
    metrics[key] = (current is num ? current.toInt() : 0) + amount;
  }
}
