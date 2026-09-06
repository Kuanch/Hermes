enum BookingState {
  idle, // Idle
  monitoring, // Monitoring
  ticketFound, // Tickets found
  booking, // Booking in progress
  success, // Booking successful
  needsAttention, // Submission outcome is uncertain; do not retry automatically
  failed, // Booking failed
}

class BookingStatus {
  final BookingState state;
  final String message;
  final DateTime? lastCheckTime;
  final int checkCount;
  final String? bookingCode; // Booking code

  BookingStatus({
    required this.state,
    required this.message,
    this.lastCheckTime,
    this.checkCount = 0,
    this.bookingCode,
  });

  BookingStatus copyWith({
    BookingState? state,
    String? message,
    DateTime? lastCheckTime,
    int? checkCount,
    String? bookingCode,
  }) {
    return BookingStatus(
      state: state ?? this.state,
      message: message ?? this.message,
      lastCheckTime: lastCheckTime ?? this.lastCheckTime,
      checkCount: checkCount ?? this.checkCount,
      bookingCode: bookingCode ?? this.bookingCode,
    );
  }

  bool get isRunning =>
      state == BookingState.monitoring || state == BookingState.booking;
  bool get isSuccess => state == BookingState.success;
  bool get needsAttention => state == BookingState.needsAttention;
  bool get isFailed => state == BookingState.failed;
}
