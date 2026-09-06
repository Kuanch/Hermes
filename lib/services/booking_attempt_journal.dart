import 'dart:convert';
import 'dart:io';

import '../models/booking_info.dart';

enum BookingAttemptPhase { finalSubmissionStarted, needsAttention, completed }

class BookingAttemptRecord {
  final String fingerprint;
  final BookingAttemptPhase phase;
  final DateTime updatedAt;
  final String? bookingCode;

  const BookingAttemptRecord({
    required this.fingerprint,
    required this.phase,
    required this.updatedAt,
    this.bookingCode,
  });

  bool get requiresManualReview =>
      phase == BookingAttemptPhase.finalSubmissionStarted ||
      phase == BookingAttemptPhase.needsAttention;

  bool get isCompleted =>
      phase == BookingAttemptPhase.completed && bookingCode != null;

  Map<String, Object?> toJson() => {
    'version': 1,
    'fingerprint': fingerprint,
    'phase': phase.name,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'bookingCode': bookingCode,
  };

  factory BookingAttemptRecord.fromJson(Map<String, dynamic> json) {
    return BookingAttemptRecord(
      fingerprint: json['fingerprint'] as String,
      phase: BookingAttemptPhase.values.byName(json['phase'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      bookingCode: json['bookingCode'] as String?,
    );
  }

  factory BookingAttemptRecord.corrupt() {
    return BookingAttemptRecord(
      fingerprint: 'unknown',
      phase: BookingAttemptPhase.needsAttention,
      updatedAt: DateTime.now().toUtc(),
    );
  }
}

/// Durable safety lock around the irreversible final booking submission.
///
/// The journal intentionally stores only a one-way itinerary fingerprint,
/// state, timestamp, and (after success) the PNR. It never stores passenger ID,
/// phone, email, browser cookies, CAPTCHA images, or API keys.
class BookingAttemptJournal {
  final File file;

  BookingAttemptJournal(this.file);

  factory BookingAttemptJournal.localAppData() {
    final root =
        Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['APPDATA'] ??
        Directory.systemTemp.path;
    final separator = Platform.pathSeparator;
    return BookingAttemptJournal(
      File('$root${separator}THSRTicketHelper${separator}booking_attempt.json'),
    );
  }

  String fingerprint(BookingInfo info) {
    final date =
        '${info.travelDate.year.toString().padLeft(4, '0')}-'
        '${info.travelDate.month.toString().padLeft(2, '0')}-'
        '${info.travelDate.day.toString().padLeft(2, '0')}';
    final source = jsonEncode({
      'date': date,
      'from': info.fromStation,
      'to': info.toStation,
      'train': info.trainNumber,
      'searchMethod': info.searchMethod.name,
      'tickets': info.ticketQuantities.toJson(),
      'seat': info.seatPreference,
      'position': info.seatPosition.name,
    });
    return _fnv1a64(source);
  }

  Future<BookingAttemptRecord?> read() async {
    final source = await _readableJournalFile();
    if (source == null) return null;

    try {
      final decoded = jsonDecode(await source.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return BookingAttemptRecord.corrupt();
      }
      return BookingAttemptRecord.fromJson(decoded);
    } catch (_) {
      // Corrupt or partially written state is treated conservatively. The app
      // must not assume the final submission never happened.
      return BookingAttemptRecord.corrupt();
    }
  }

  Future<void> markFinalSubmissionStarted(BookingInfo info) {
    return _write(
      BookingAttemptRecord(
        fingerprint: fingerprint(info),
        phase: BookingAttemptPhase.finalSubmissionStarted,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<void> markNeedsAttention(BookingInfo info) {
    return _write(
      BookingAttemptRecord(
        fingerprint: fingerprint(info),
        phase: BookingAttemptPhase.needsAttention,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<void> markCompleted(BookingInfo info, String bookingCode) {
    if (!RegExp(r'^\d{8}$').hasMatch(bookingCode)) {
      throw ArgumentError.value(bookingCode, 'bookingCode', 'Expected 8 digits');
    }
    return _write(
      BookingAttemptRecord(
        fingerprint: fingerprint(info),
        phase: BookingAttemptPhase.completed,
        updatedAt: DateTime.now().toUtc(),
        bookingCode: bookingCode,
      ),
    );
  }

  Future<void> clear() async {
    if (await file.exists()) await file.delete();
    final temporary = _temporaryFile;
    if (await temporary.exists()) await temporary.delete();
  }

  Future<File?> _readableJournalFile() async {
    if (await file.exists()) return file;
    final temporary = _temporaryFile;
    if (await temporary.exists()) return temporary;
    return null;
  }

  Future<void> _write(BookingAttemptRecord record) async {
    await file.parent.create(recursive: true);
    final temporary = _temporaryFile;
    await temporary.writeAsString(jsonEncode(record.toJson()), flush: true);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }

  File get _temporaryFile => File('${file.path}.tmp');

  static String _fnv1a64(String value) {
    const offsetBasis = 0xcbf29ce484222325;
    const prime = 0x100000001b3;
    const mask = 0xffffffffffffffff;
    var hash = offsetBasis;
    for (final byte in utf8.encode(value)) {
      hash ^= byte;
      hash = (hash * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}
