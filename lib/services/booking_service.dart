import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/booking_info.dart';
import '../models/booking_status.dart';
import 'booking_attempt_journal.dart';
import 'monitor_retry_policy.dart';
import 'thsr_browser_service.dart';

/// Service for monitoring and booking THSR tickets.
/// Uses browser automation (Puppeteer) to bypass anti-bot protection.
///
/// Note: Only works on desktop platforms (Windows, macOS, Linux).
class BookingService extends ChangeNotifier {
  ThsrBrowserService? _browserService;
  final BookingAttemptJournal _attemptJournal;
  MonitorRetryPolicy _retryPolicy;
  BookingStatus _status = BookingStatus(
    state: BookingState.idle,
    message: '尚未開始',
  );

  Timer? _monitorTimer;
  bool _isChecking = false;
  bool _stopped = true;
  int _consecutiveTransientFailures = 0;
  int _consecutiveCaptchaFailures = 0;

  BookingService({
    BookingAttemptJournal? attemptJournal,
    MonitorRetryPolicy? retryPolicy,
  }) : _attemptJournal = attemptJournal ?? BookingAttemptJournal.localAppData(),
       _retryPolicy = retryPolicy ?? const MonitorRetryPolicy();

  BookingStatus get status => _status;
  bool get isRunning => _status.isRunning;

  /// Set the normal interval. Transient failures still use bounded backoff.
  void setCheckInterval(int seconds) {
    _retryPolicy = _retryPolicy.copyWith(
      normalInterval: Duration(seconds: seconds),
    );
  }

  /// Start monitoring and auto-booking
  Future<void> startMonitoring(BookingInfo bookingInfo) async {
    if (!_stopped ||
        _isChecking ||
        (_monitorTimer != null && _monitorTimer!.isActive)) {
      return; // Already monitoring
    }

    final recovery = await _attemptJournal.read();
    if (recovery != null) {
      final fingerprint = _attemptJournal.fingerprint(bookingInfo);
      if (recovery.isCompleted && recovery.fingerprint == fingerprint) {
        _updateStatus(
          BookingStatus(
            state: BookingState.success,
            message: 'Recovered completed booking: ${recovery.bookingCode}',
            lastCheckTime: recovery.updatedAt,
            bookingCode: recovery.bookingCode,
          ),
        );
        return;
      }

      if (recovery.requiresManualReview) {
        _updateStatus(
          BookingStatus(
            state: BookingState.needsAttention,
            message:
                'A previous final submission has an uncertain result. Check the official THSR booking records before clearing the safety lock.',
            lastCheckTime: recovery.updatedAt,
          ),
        );
        return;
      }
    }

    _stopped = false;
    _consecutiveTransientFailures = 0;
    _consecutiveCaptchaFailures = 0;

    _updateStatus(
      BookingStatus(
        state: BookingState.monitoring,
        message: 'Initializing browser...',
        lastCheckTime: DateTime.now(),
      ),
    );

    // Initialize browser service
    _browserService = ThsrBrowserService(attemptJournal: _attemptJournal);

    try {
      await _browserService!.init(
        headless: false,
      ); // Show browser for debugging
    } catch (e) {
      _updateStatus(
        BookingStatus(
          state: BookingState.failed,
          message: 'Failed to launch browser: $e',
          lastCheckTime: DateTime.now(),
        ),
      );
      return;
    }

    _updateStatus(
      BookingStatus(
        state: BookingState.monitoring,
        message: 'Browser ready. Monitoring for tickets...',
        lastCheckTime: DateTime.now(),
      ),
    );

    // Execute first check immediately
    await _checkAndBook(bookingInfo);
  }

  /// Stop monitoring
  void stopMonitoring() {
    _stopped = true;
    _monitorTimer?.cancel();
    _monitorTimer = null;

    if (_status.state == BookingState.monitoring) {
      _updateStatus(
        BookingStatus(
          state: BookingState.idle,
          message: 'Monitoring stopped',
          lastCheckTime: DateTime.now(),
          checkCount: _status.checkCount,
        ),
      );
    }
  }

  /// Check and book
  Future<void> _checkAndBook(BookingInfo bookingInfo) async {
    if (_stopped) return;
    // Prevent concurrent checks
    if (_isChecking) return;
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

      // Query ticket availability using browser
      final result = await _browserService!.checkTicketAvailability(
        bookingInfo,
      );

      if (result.requiresManualReview) {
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
          nextDelay = _retryPolicy.backoffFor(_consecutiveCaptchaFailures);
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
          nextDelay = _retryPolicy.backoffFor(_consecutiveTransientFailures);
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

        // Execute booking
        await _executeBooking(bookingInfo, newCheckCount);
        if (!_stopped && _status.state == BookingState.monitoring) {
          nextDelay = _retryPolicy.normalInterval;
        }
      } else {
        _resetFailureCounters();
        nextDelay = _retryPolicy.normalInterval;
        _updateStatus(
          _status.copyWith(
            message:
                result.message ??
                'No tickets, continuing... (Attempt $newCheckCount)',
            lastCheckTime: now,
            checkCount: newCheckCount,
          ),
        );
      }
    } catch (e) {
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
        nextDelay = _retryPolicy.backoffFor(_consecutiveTransientFailures);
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
      if (!_stopped &&
          nextDelay != null &&
          _status.state == BookingState.monitoring) {
        _scheduleNextCheck(bookingInfo, nextDelay);
      }
    }
  }

  void _scheduleNextCheck(BookingInfo bookingInfo, Duration delay) {
    _monitorTimer?.cancel();
    _monitorTimer = Timer(delay, () {
      _monitorTimer = null;
      unawaited(_checkAndBook(bookingInfo));
    });
  }

  void _resetFailureCounters() {
    _consecutiveTransientFailures = 0;
    _consecutiveCaptchaFailures = 0;
  }

  /// Execute booking process
  Future<void> _executeBooking(BookingInfo bookingInfo, int checkCount) async {
    try {
      _updateStatus(
        BookingStatus(
          state: BookingState.booking,
          message: 'Booking in progress, please wait...',
          lastCheckTime: DateTime.now(),
          checkCount: checkCount,
        ),
      );

      final result = await _browserService!.completeBooking(bookingInfo);

      if (result.success && result.bookingCode != null) {
        // Booking successful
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
        // A final submit may already have created a reservation. Retrying here
        // could create a duplicate booking, so require a human to verify THSR.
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

  /// Clears a completed or manually verified attempt from local recovery state.
  Future<void> acknowledgeOutcome() async {
    await _attemptJournal.clear();
  }

  void _updateStatus(BookingStatus newStatus) {
    _status = newStatus;
    notifyListeners();
  }

  @override
  void dispose() {
    stopMonitoring();
    _browserService?.dispose();
    super.dispose();
  }
}
