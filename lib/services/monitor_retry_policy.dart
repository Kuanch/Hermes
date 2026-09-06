class MonitorRetryPolicy {
  final Duration normalInterval;
  final Duration maximumBackoff;
  final int maxConsecutiveTransientFailures;
  final int maxConsecutiveCaptchaFailures;

  const MonitorRetryPolicy({
    this.normalInterval = const Duration(seconds: 30),
    this.maximumBackoff = const Duration(minutes: 5),
    this.maxConsecutiveTransientFailures = 5,
    this.maxConsecutiveCaptchaFailures = 3,
  });

  Duration backoffFor(int consecutiveFailures) {
    if (consecutiveFailures <= 1) return normalInterval;
    final exponent = consecutiveFailures - 1;
    final multiplier = 1 << exponent.clamp(0, 20);
    final milliseconds = normalInterval.inMilliseconds * multiplier;
    return Duration(
      milliseconds: milliseconds.clamp(
        normalInterval.inMilliseconds,
        maximumBackoff.inMilliseconds,
      ),
    );
  }

  MonitorRetryPolicy copyWith({
    Duration? normalInterval,
    Duration? maximumBackoff,
    int? maxConsecutiveTransientFailures,
    int? maxConsecutiveCaptchaFailures,
  }) {
    return MonitorRetryPolicy(
      normalInterval: normalInterval ?? this.normalInterval,
      maximumBackoff: maximumBackoff ?? this.maximumBackoff,
      maxConsecutiveTransientFailures:
          maxConsecutiveTransientFailures ??
          this.maxConsecutiveTransientFailures,
      maxConsecutiveCaptchaFailures:
          maxConsecutiveCaptchaFailures ?? this.maxConsecutiveCaptchaFailures,
    );
  }
}
