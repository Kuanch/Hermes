import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/booking_info.dart';
import '../models/booking_status.dart';
import 'thsr_api_service.dart';
import 'captcha_service.dart';

class BookingService extends ChangeNotifier {
  late final ThsrApiService _apiService;
  BookingStatus _status = BookingStatus(
    state: BookingState.idle,
    message: '尚未開始',
  );

  Timer? _monitorTimer;
  int _checkInterval = 5; // Default: check every 5 seconds

  BookingService({required CaptchaService captchaService}) {
    _apiService = ThsrApiService(captchaService: captchaService);
  }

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
      message: 'Initializing...',
      lastCheckTime: DateTime.now(),
    ));

    // Initialize session
    await _apiService.initSession();

    _updateStatus(BookingStatus(
      state: BookingState.monitoring,
      message: 'Monitoring, waiting for tickets...',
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
    try {
      final now = DateTime.now();
      final newCheckCount = _status.checkCount + 1;

      _updateStatus(_status.copyWith(
        lastCheckTime: now,
        checkCount: newCheckCount,
        message: 'Checking... (Attempt $newCheckCount)',
      ));

      // Query ticket availability
      final hasTicket = await _apiService.checkTicketAvailability(bookingInfo);

      if (hasTicket) {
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
          message: 'No tickets, continuing to monitor... (Attempt $newCheckCount)',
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

      final bookingCode = await _apiService.bookTicket(bookingInfo);

      if (bookingCode != null && bookingCode.isNotEmpty) {
        // Booking successful
        _updateStatus(BookingStatus(
          state: BookingState.success,
          message: 'Booking successful! Code: $bookingCode',
          lastCheckTime: DateTime.now(),
          checkCount: checkCount,
          bookingCode: bookingCode,
        ));
        stopMonitoring();
      } else {
        // Booking failed (possibly taken by others)
        _updateStatus(BookingStatus(
          state: BookingState.monitoring,
          message: 'Booking failed, continuing to monitor...',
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
    _apiService.dispose();
    super.dispose();
  }
}
