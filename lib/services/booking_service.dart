import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/booking_info.dart';
import '../models/booking_status.dart';
import 'thsr_browser_service.dart';

/// Service for monitoring and booking THSR tickets.
/// Uses browser automation (Puppeteer) to bypass anti-bot protection.
///
/// Note: Only works on desktop platforms (Windows, macOS, Linux).
class BookingService extends ChangeNotifier {
  ThsrBrowserService? _browserService;
  BookingStatus _status = BookingStatus(
    state: BookingState.idle,
    message: '尚未開始',
  );

  Timer? _monitorTimer;
  int _checkInterval = 10; // Default: check every 10 seconds (browser needs more time)
  bool _isChecking = false;

  BookingService();

  BookingStatus get status => _status;
  bool get isRunning => _status.isRunning;

  /// Set check interval (in seconds)
  void setCheckInterval(int seconds) {
    _checkInterval = seconds;
  }

  /// Start monitoring and auto-booking
  Future<void> startMonitoring(BookingInfo bookingInfo) async {
    if (_monitorTimer != null && _monitorTimer!.isActive) {
      return; // Already monitoring
    }

    _updateStatus(BookingStatus(
      state: BookingState.monitoring,
      message: 'Initializing browser...',
      lastCheckTime: DateTime.now(),
    ));

    // Initialize browser service
    _browserService = ThsrBrowserService();

    try {
      await _browserService!.init(headless: false); // Show browser for debugging
    } catch (e) {
      _updateStatus(BookingStatus(
        state: BookingState.failed,
        message: 'Failed to launch browser: $e',
        lastCheckTime: DateTime.now(),
      ));
      return;
    }

    _updateStatus(BookingStatus(
      state: BookingState.monitoring,
      message: 'Browser ready. Monitoring for tickets...',
      lastCheckTime: DateTime.now(),
    ));

    // Start periodic checking
    _monitorTimer = Timer.periodic(
      Duration(seconds: _checkInterval),
      (_) async => await _checkAndBook(bookingInfo),
    );

    // Execute first check immediately
    await _checkAndBook(bookingInfo);
  }

  /// Stop monitoring
  void stopMonitoring() {
    _monitorTimer?.cancel();
    _monitorTimer = null;

    if (_status.state == BookingState.monitoring) {
      _updateStatus(BookingStatus(
        state: BookingState.idle,
        message: 'Monitoring stopped',
        lastCheckTime: DateTime.now(),
        checkCount: _status.checkCount,
      ));
    }
  }

  /// Check and book
  Future<void> _checkAndBook(BookingInfo bookingInfo) async {
    // Prevent concurrent checks
    if (_isChecking) return;
    _isChecking = true;

    try {
      final now = DateTime.now();
      final newCheckCount = _status.checkCount + 1;

      _updateStatus(_status.copyWith(
        lastCheckTime: now,
        checkCount: newCheckCount,
        message: 'Checking availability... (Attempt $newCheckCount)',
      ));

      // Query ticket availability using browser
      final result = await _browserService!.checkTicketAvailability(bookingInfo);

      if (result.shouldRetry) {
        // CAPTCHA error, will retry on next interval
        _updateStatus(_status.copyWith(
          message: 'CAPTCHA incorrect, will retry... (Attempt $newCheckCount)',
          lastCheckTime: now,
          checkCount: newCheckCount,
        ));
      } else if (result.success && result.hasTickets) {
        _updateStatus(BookingStatus(
          state: BookingState.ticketFound,
          message: 'Tickets found! Preparing to book...',
          lastCheckTime: now,
          checkCount: newCheckCount,
        ));

        // Execute booking
        await _executeBooking(bookingInfo, newCheckCount);
      } else {
        _updateStatus(_status.copyWith(
          message: result.message ?? 'No tickets, continuing... (Attempt $newCheckCount)',
          lastCheckTime: now,
          checkCount: newCheckCount,
        ));
      }
    } catch (e) {
      _updateStatus(BookingStatus(
        state: BookingState.failed,
        message: 'Check failed: $e',
        lastCheckTime: DateTime.now(),
        checkCount: _status.checkCount,
      ));
      stopMonitoring();
    } finally {
      _isChecking = false;
    }
  }

  /// Execute booking process
  Future<void> _executeBooking(BookingInfo bookingInfo, int checkCount) async {
    try {
      _updateStatus(BookingStatus(
        state: BookingState.booking,
        message: 'Booking in progress, please wait...',
        lastCheckTime: DateTime.now(),
        checkCount: checkCount,
      ));

      final result = await _browserService!.completeBooking(bookingInfo);

      if (result.success && result.bookingCode != null) {
        // Booking successful
        _updateStatus(BookingStatus(
          state: BookingState.success,
          message: 'Booking successful! Code: ${result.bookingCode}',
          lastCheckTime: DateTime.now(),
          checkCount: checkCount,
          bookingCode: result.bookingCode,
        ));
        stopMonitoring();
      } else {
        // Booking failed (possibly taken by others)
        _updateStatus(BookingStatus(
          state: BookingState.monitoring,
          message: 'Booking failed: ${result.message ?? "Unknown error"}, continuing...',
          lastCheckTime: DateTime.now(),
          checkCount: checkCount,
        ));
      }
    } catch (e) {
      _updateStatus(BookingStatus(
        state: BookingState.failed,
        message: 'Booking error: $e',
        lastCheckTime: DateTime.now(),
        checkCount: checkCount,
      ));
      stopMonitoring();
    }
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
