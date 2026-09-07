class MonitorRetryPolicy {
  final Duration normalInterval;
  final Duration retryVariance;
  final Duration maximumBackoff;
  final int maxConsecutiveTransientFailures;
  final int maxConsecutiveCaptchaFailures;

  const MonitorRetryPolicy({
    this.normalInterval = const Duration(seconds: 30),
    this.retryVariance = Duration.zero,
    this.maximumBackoff = const Duration(minutes: 5),
    this.maxConsecutiveTransientFailures = 5,
    this.maxConsecutiveCaptchaFailures = 3,
  });

  Duration backoffFor(int consecutiveFailures) {
    if (consecutiveFailures <= 1) return normalInterval;
    final exponent = consecutiveFailures - 1;
    final multiplier = 1 << exponent.clamp(0, 20);
    final milliseconds = normalInterval.inMilliseconds * multiplier;
    final maximumMilliseconds =
        maximumBackoff.inMilliseconds < normalInterval.inMilliseconds
        ? normalInterval.inMilliseconds
        : maximumBackoff.inMilliseconds;
    return Duration(
      milliseconds: milliseconds.clamp(
        normalInterval.inMilliseconds,
        maximumMilliseconds,
      ),
    );
  }

  /// Applies a uniform +/- variance around [average]. A 0.5 sample returns
  /// the average exactly, while 0 and 1 return the lower and upper bounds.
  Duration withRandomVariance(Duration average, double unitSample) {
    if (retryVariance <= Duration.zero) return average;

    final sample = unitSample.clamp(0.0, 1.0).toDouble();
    final offsetMilliseconds = ((sample * 2 - 1) * retryVariance.inMilliseconds)
        .round();
    final milliseconds = average.inMilliseconds + offsetMilliseconds;
    return Duration(milliseconds: milliseconds < 1 ? 1 : milliseconds);
  }

  MonitorRetryPolicy copyWith({
    Duration? normalInterval,
    Duration? retryVariance,
    Duration? maximumBackoff,
    int? maxConsecutiveTransientFailures,
    int? maxConsecutiveCaptchaFailures,
  }) {
    return MonitorRetryPolicy(
      normalInterval: normalInterval ?? this.normalInterval,
      retryVariance: retryVariance ?? this.retryVariance,
      maximumBackoff: maximumBackoff ?? this.maximumBackoff,
      maxConsecutiveTransientFailures:
          maxConsecutiveTransientFailures ??
          this.maxConsecutiveTransientFailures,
      maxConsecutiveCaptchaFailures:
          maxConsecutiveCaptchaFailures ?? this.maxConsecutiveCaptchaFailures,
    );
  }
}
