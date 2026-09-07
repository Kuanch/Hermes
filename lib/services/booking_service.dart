import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/booking_info.dart';
import '../models/booking_status.dart';
import 'booking_attempt_journal.dart';
import 'monitor_retry_policy.dart';
import 'thsr_browser_service.dart';

typedef ThsrBrowserServiceFactory =
    ThsrBrowserService Function(BookingAttemptJournal journal);

/// Service for monitoring and booking THSR tickets.
/// Uses browser automation for the website flow.
///
/// Note: Only works on desktop platforms (Windows, macOS, Linux).
class BookingService extends ChangeNotifier {
  ThsrBrowserService? _browserService;
  final BookingAttemptJournal _attemptJournal;
  final ThsrBrowserServiceFactory _browserServiceFactory;
  MonitorRetryPolicy _retryPolicy;
  final Random _retryRandom;
  BookingStatus _status = BookingStatus(
    state: BookingState.idle,
    message: '尚未開始',
  );

  Timer? _monitorTimer;
  bool _isChecking = false;
  bool _startInProgress = false;
  bool _stopped = true;
  bool _disposed = false;
  int _operationGeneration = 0;
  int _consecutiveTransientFailures = 0;
  int _consecutiveCaptchaFailures = 0;
  String? _outcomeAttemptId;

  BookingService({
    BookingAttemptJournal? attemptJournal,
    MonitorRetryPolicy? retryPolicy,
    ThsrBrowserServiceFactory? browserServiceFactory,
    Random? retryRandom,
  }) : _attemptJournal = attemptJournal ?? BookingAttemptJournal.localAppData(),
       _retryPolicy = retryPolicy ?? const MonitorRetryPolicy(),
       _retryRandom = retryRandom ?? Random(),
       _browserServiceFactory =
           browserServiceFactory ??
           ((journal) => ThsrBrowserService(attemptJournal: journal));

  BookingStatus get status => _status;
  bool get isRunning => _status.isRunning;
  bool get hasOutcomeToAcknowledge => _outcomeAttemptId != null;

  /// Set the normal interval. Transient failures still use bounded backoff.
  void setCheckInterval(int seconds) {
    _retryPolicy = _retryPolicy.copyWith(
      normalInterval: Duration(seconds: seconds),
    );
  }

  /// Start monitoring and auto-booking.
  Future<void> startMonitoring(BookingInfo bookingInfo) async {
    if (_disposed ||
        _startInProgress ||
        !_stopped ||
        _isChecking ||
        (_monitorTimer != null && _monitorTimer!.isActive)) {
      return;
    }

    // Claim startup before the first await. A simultaneous start or a stop
    // during journal recovery cannot revive this operation later.
    _startInProgress = true;
    _stopped = false;
    final generation = ++_operationGeneration;

    try {
      final recovery = await _attemptJournal.read();
      if (!_isOperationActive(generation)) return;

      if (recovery != null) {
        _outcomeAttemptId = recovery.attemptId;
        _stopped = true;
        if (recovery.isCompleted) {
          _updateStatus(
            BookingStatus(
              state: BookingState.success,
              message:
                  'Recovered an unacknowledged completed booking: ${recovery.bookingCode}',
              lastCheckTime: recovery.updatedAt,
              bookingCode: recovery.bookingCode,
            ),
          );
        } else {
          _updateStatus(
            BookingStatus(
              state: BookingState.needsAttention,
              message:
                  'A previous final submission has an uncertain or invalid recovery state. Check the official THSR booking records before clearing the safety lock.',
              lastCheckTime: recovery.updatedAt,
            ),
          );
        }
        return;
      }

      _outcomeAttemptId = null;
      _consecutiveTransientFailures = 0;
      _consecutiveCaptchaFailures = 0;

      _updateStatus(
        BookingStatus(
          state: BookingState.monitoring,
          message: 'Initializing browser...',
          lastCheckTime: DateTime.now(),
        ),
      );

      final browser = _browserServiceFactory(_attemptJournal);
      _browserService = browser;

      try {
        await browser.init(headless: false);
      } catch (e) {
        if (_isOperationActive(generation)) {
          _stopped = true;
          _updateStatus(
            BookingStatus(
              state: BookingState.failed,
              message: 'Failed to launch browser: $e',
              lastCheckTime: DateTime.now(),
            ),
          );
        }
        if (identical(_browserService, browser)) _browserService = null;
        await _safeDisposeBrowser(browser);
        return;
      }

      if (!_isOperationActive(generation)) {
        if (identical(_browserService, browser)) _browserService = null;
        await _safeDisposeBrowser(browser);
        return;
      }

      _updateStatus(
        BookingStatus(
          state: BookingState.monitoring,
          message: 'Browser ready. Monitoring for tickets...',
          lastCheckTime: DateTime.now(),
        ),
      );

      if (_isOperationActive(generation)) {
        await _checkAndBook(bookingInfo, generation, browser);
      }
    } finally {
      _startInProgress = false;
    }
  }

  /// Stop monitoring and invalidate every continuation already awaiting I/O.
  void stopMonitoring() {
    if (_disposed) return;
    _stopped = true;
    _operationGeneration++;
    _monitorTimer?.cancel();
    _monitorTimer = null;

    if (_status.state == BookingState.monitoring ||
        _status.state == BookingState.ticketFound) {
      _updateStatus(
        BookingStatus(
          state: BookingState.idle,
          message: 'Monitoring stopped',
          lastCheckTime: DateTime.now(),
          checkCount: _status.checkCount,
        ),
      );
    } else if (_status.state == BookingState.booking) {
      _updateStatus(
        BookingStatus(
          state: BookingState.needsAttention,
          message:
              'Monitoring was stopped during booking. A final submission that reached the dispatch boundary cannot be cancelled; check THSR before starting another attempt.',
          lastCheckTime: DateTime.now(),
          checkCount: _status.checkCount,
        ),
      );
    }
  }

  Future<void> _checkAndBook(
    BookingInfo bookingInfo,
    int generation,
    ThsrBrowserService browser,
  ) async {
    if (!_isOperationActive(generation) || _isChecking) return;
    _isChecking = true;
    Duration? nextDelay;

    try {
      final now = DateTime.now();
      final newCheckCount = _status.checkCount + 1;

      _updateStatus(
        _status.copyWith(
          lastCheckTime: now,
          checkCount: newCheckCount,
          message: 'Checking availability... (Attempt $newCheckCount)',
        ),
      );

      final result = await browser.checkTicketAvailability(bookingInfo);
      if (!_isOperationActive(generation)) return;

      if (result.requiresManualReview) {
        _outcomeAttemptId = result.attemptId;
        _updateStatus(
          BookingStatus(
            state: BookingState.needsAttention,
            message:
                result.message ??
                'THSR returned an unexpected page. Automatic monitoring stopped.',
            lastCheckTime: now,
            checkCount: newCheckCount,
          ),
        );
        stopMonitoring();
      } else if (result.shouldRetry) {
        _consecutiveTransientFailures = 0;
        _consecutiveCaptchaFailures++;
        if (_consecutiveCaptchaFailures >=
            _retryPolicy.maxConsecutiveCaptchaFailures) {
          _updateStatus(
            BookingStatus(
              state: BookingState.needsAttention,
              message:
                  'CAPTCHA failed $_consecutiveCaptchaFailures times in a row. Monitoring stopped for manual review.',
              lastCheckTime: now,
              checkCount: newCheckCount,
            ),
          );
          stopMonitoring();
        } else {
          nextDelay = _withRetryVariance(
            _retryPolicy.backoffFor(_consecutiveCaptchaFailures),
          );
          _updateStatus(
            _status.copyWith(
              message:
                  'CAPTCHA failed. Retrying in ${nextDelay.inSeconds} seconds '
                  '($_consecutiveCaptchaFailures/${_retryPolicy.maxConsecutiveCaptchaFailures}).',
              lastCheckTime: now,
              checkCount: newCheckCount,
            ),
          );
        }
      } else if (result.transientFailure) {
        _consecutiveCaptchaFailures = 0;
        _consecutiveTransientFailures++;
        if (_consecutiveTransientFailures >=
            _retryPolicy.maxConsecutiveTransientFailures) {
          _updateStatus(
            BookingStatus(
              state: BookingState.failed,
              message:
                  'THSR or the network failed $_consecutiveTransientFailures times in a row. Monitoring stopped.',
              lastCheckTime: now,
              checkCount: newCheckCount,
            ),
          );
          stopMonitoring();
        } else {
          nextDelay = _withRetryVariance(
            _retryPolicy.backoffFor(_consecutiveTransientFailures),
          );
          _updateStatus(
            _status.copyWith(
              message:
                  '${result.message ?? "Temporary connection failure"}. Retrying in ${nextDelay.inSeconds} seconds.',
              lastCheckTime: now,
              checkCount: newCheckCount,
            ),
          );
        }
      } else if (result.success && result.hasTickets) {
        _resetFailureCounters();
        _updateStatus(
          BookingStatus(
            state: BookingState.ticketFound,
            message: 'Tickets found! Preparing to book...',
            lastCheckTime: now,
            checkCount: newCheckCount,
          ),
        );

        if (_isOperationActive(generation)) {
          await _executeBooking(
            bookingInfo,
            newCheckCount,
            generation,
            browser,
          );
        }
        if (_isOperationActive(generation) &&
            _status.state == BookingState.monitoring) {
          nextDelay = _withRetryVariance(_retryPolicy.normalInterval);
        }
      } else if (result.safeToRetry) {
        _resetFailureCounters();
        nextDelay = _withRetryVariance(_retryPolicy.normalInterval);
        final resultMessage = result.message ?? 'No tickets, continuing';
        _updateStatus(
          _status.copyWith(
            message:
                '$resultMessage. Retrying in ${nextDelay.inSeconds} seconds.',
            lastCheckTime: now,
            checkCount: newCheckCount,
          ),
        );
      } else {
        _updateStatus(
          BookingStatus(
            state: BookingState.needsAttention,
            message:
                result.message ??
                'Unclassified THSR response. Automatic monitoring stopped.',
            lastCheckTime: now,
            checkCount: newCheckCount,
          ),
        );
        stopMonitoring();
      }
    } catch (e) {
      if (!_isOperationActive(generation)) return;
      _consecutiveCaptchaFailures = 0;
      _consecutiveTransientFailures++;
      if (_consecutiveTransientFailures >=
          _retryPolicy.maxConsecutiveTransientFailures) {
        _updateStatus(
          BookingStatus(
            state: BookingState.failed,
            message: 'Repeated monitoring failure: $e',
            lastCheckTime: DateTime.now(),
            checkCount: _status.checkCount,
          ),
        );
        stopMonitoring();
      } else {
        nextDelay = _withRetryVariance(
          _retryPolicy.backoffFor(_consecutiveTransientFailures),
        );
        _updateStatus(
          _status.copyWith(
            message:
                'Temporary monitoring failure. Retrying in ${nextDelay.inSeconds} seconds.',
            lastCheckTime: DateTime.now(),
          ),
        );
      }
    } finally {
      _isChecking = false;
      if (_isOperationActive(generation) &&
          nextDelay != null &&
          _status.state == BookingState.monitoring) {
        _scheduleNextCheck(bookingInfo, nextDelay, generation, browser);
      }
    }
  }

  Duration _withRetryVariance(Duration average) {
    return _retryPolicy.withRandomVariance(average, _retryRandom.nextDouble());
  }

  void _scheduleNextCheck(
    BookingInfo bookingInfo,
    Duration delay,
    int generation,
    ThsrBrowserService browser,
  ) {
    _monitorTimer?.cancel();
    _monitorTimer = Timer(delay, () {
      _monitorTimer = null;
      if (_isOperationActive(generation)) {
        unawaited(_checkAndBook(bookingInfo, generation, browser));
      }
    });
  }

  void _resetFailureCounters() {
    _consecutiveTransientFailures = 0;
    _consecutiveCaptchaFailures = 0;
  }

  Future<void> _executeBooking(
    BookingInfo bookingInfo,
    int checkCount,
    int generation,
    ThsrBrowserService browser,
  ) async {
    if (!_isOperationActive(generation)) return;

    try {
      _updateStatus(
        BookingStatus(
          state: BookingState.booking,
          message: 'Booking in progress, please wait...',
          lastCheckTime: DateTime.now(),
          checkCount: checkCount,
        ),
      );

      if (!_isOperationActive(generation)) return;
      final result = await browser.completeBooking(
        bookingInfo,
        canContinue: () => _isOperationActive(generation),
      );
      if (!_isOperationActive(generation)) return;

      if (result.success && result.bookingCode != null) {
        _outcomeAttemptId = result.attemptId;
        _updateStatus(
          BookingStatus(
            state: BookingState.success,
            message: 'Booking successful! Code: ${result.bookingCode}',
            lastCheckTime: DateTime.now(),
            checkCount: checkCount,
            bookingCode: result.bookingCode,
          ),
        );
        stopMonitoring();
      } else if (result.requiresManualReview) {
        _outcomeAttemptId = result.attemptId;
        _updateStatus(
          BookingStatus(
            state: BookingState.needsAttention,
            message:
                result.message ??
                'The booking may have been submitted. Check THSR before trying again.',
            lastCheckTime: DateTime.now(),
            checkCount: checkCount,
          ),
        );
        stopMonitoring();
      } else if (result.safeToRetry) {
        _updateStatus(
          BookingStatus(
            state: BookingState.monitoring,
            message:
                result.message ??
                'Ticket was no longer available. Monitoring continues...',
            lastCheckTime: DateTime.now(),
            checkCount: checkCount,
          ),
        );
      } else {
        _updateStatus(
          BookingStatus(
            state: BookingState.failed,
            message: 'Booking stopped: ${result.message ?? "Unknown error"}',
            lastCheckTime: DateTime.now(),
            checkCount: checkCount,
          ),
        );
        stopMonitoring();
      }
    } catch (e) {
      if (!_isOperationActive(generation)) return;
      _updateStatus(
        BookingStatus(
          state: BookingState.failed,
          message: 'Booking error: $e',
          lastCheckTime: DateTime.now(),
          checkCount: checkCount,
        ),
      );
      stopMonitoring();
    }
  }

  /// Clears only the exact completed or manually reconciled attempt displayed
  /// by this service. Returns false if another process changed the journal.
  Future<bool> acknowledgeOutcome() async {
    final attemptId = _outcomeAttemptId;
    if (attemptId == null) {
      _updateStatus(
        BookingStatus(
          state: BookingState.needsAttention,
          message:
              'No matching local safety record is available to clear. Close this screen and inspect THSR before another attempt.',
          lastCheckTime: DateTime.now(),
          checkCount: _status.checkCount,
          bookingCode: _status.bookingCode,
        ),
      );
      return false;
    }

    try {
      final cleared = await _attemptJournal.clearIfAttemptMatches(attemptId);
      if (!cleared) {
        _outcomeAttemptId = null;
        _updateStatus(
          BookingStatus(
            state: BookingState.needsAttention,
            message:
                'The local booking record changed after this result was shown. Nothing was cleared; check THSR and reopen the monitor.',
            lastCheckTime: DateTime.now(),
            checkCount: _status.checkCount,
            bookingCode: _status.bookingCode,
          ),
        );
        return false;
      }
      _outcomeAttemptId = null;
      return true;
    } catch (e) {
      _updateStatus(
        BookingStatus(
          state: BookingState.needsAttention,
          message:
              'The safety record could not be cleared: $e. It remains locked.',
          lastCheckTime: DateTime.now(),
          checkCount: _status.checkCount,
          bookingCode: _status.bookingCode,
        ),
      );
      return false;
    }
  }

  bool _isOperationActive(int generation) {
    return !_disposed && !_stopped && generation == _operationGeneration;
  }

  void _updateStatus(BookingStatus newStatus) {
    if (_disposed) return;
    _status = newStatus;
    notifyListeners();
  }

  Future<void> _safeDisposeBrowser(ThsrBrowserService browser) async {
    try {
      await browser.dispose();
    } catch (_) {
      // Shutdown is best effort; operation generation still prevents submits.
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stopped = true;
    _operationGeneration++;
    _monitorTimer?.cancel();
    _monitorTimer = null;
    final browser = _browserService;
    _browserService = null;
    if (browser != null) unawaited(_safeDisposeBrowser(browser));
    super.dispose();
  }
}
