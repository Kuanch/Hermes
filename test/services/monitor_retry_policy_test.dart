import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/services/monitor_retry_policy.dart';

void main() {
  const policy = MonitorRetryPolicy(
    normalInterval: Duration(seconds: 30),
    maximumBackoff: Duration(minutes: 3),
  );

  test('uses the normal interval for the first failure', () {
    expect(policy.backoffFor(1), const Duration(seconds: 30));
  });

  test('backs off exponentially for repeated failures', () {
    expect(policy.backoffFor(2), const Duration(minutes: 1));
    expect(policy.backoffFor(3), const Duration(minutes: 2));
  });

  test('caps repeated failure delay', () {
    expect(policy.backoffFor(4), const Duration(minutes: 3));
    expect(policy.backoffFor(20), const Duration(minutes: 3));
  });

  test('non-positive failure count remains at normal interval', () {
    expect(policy.backoffFor(0), const Duration(seconds: 30));
  });

  test('applies symmetric random variance around the average', () {
    const randomized = MonitorRetryPolicy(
      normalInterval: Duration(seconds: 30),
      retryVariance: Duration(seconds: 10),
    );

    expect(
      randomized.withRandomVariance(randomized.normalInterval, 0),
      const Duration(seconds: 20),
    );
    expect(
      randomized.withRandomVariance(randomized.normalInterval, 0.5),
      const Duration(seconds: 30),
    );
    expect(
      randomized.withRandomVariance(randomized.normalInterval, 1),
      const Duration(seconds: 40),
    );
  });

  test('never caps backoff below a one-hour base interval', () {
    const hourly = MonitorRetryPolicy(
      normalInterval: Duration(hours: 1),
      maximumBackoff: Duration(minutes: 5),
    );

    expect(hourly.backoffFor(2), const Duration(hours: 1));
  });

  test('copyWith changes only selected values', () {
    final changed = policy.copyWith(
      normalInterval: const Duration(seconds: 45),
      retryVariance: const Duration(seconds: 5),
      maxConsecutiveCaptchaFailures: 2,
    );

    expect(changed.normalInterval, const Duration(seconds: 45));
    expect(changed.retryVariance, const Duration(seconds: 5));
    expect(changed.maximumBackoff, policy.maximumBackoff);
    expect(
      changed.maxConsecutiveTransientFailures,
      policy.maxConsecutiveTransientFailures,
    );
    expect(changed.maxConsecutiveCaptchaFailures, 2);
  });
}
