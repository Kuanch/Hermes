import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/booking_info.dart';

enum BookingAttemptPhase { finalSubmissionStarted, needsAttention, completed }

class BookingAttemptRecord {
  static const int currentVersion = 2;

  final String attemptId;
  final String fingerprint;
  final BookingAttemptPhase phase;
  final DateTime updatedAt;
  final String? bookingCode;

  const BookingAttemptRecord({
    required this.attemptId,
    required this.fingerprint,
    required this.phase,
    required this.updatedAt,
    this.bookingCode,
  });

  bool get requiresManualReview => !isCompleted;

  bool get isCompleted =>
      phase == BookingAttemptPhase.completed &&
      bookingCode != null &&
      RegExp(r'^\d{8}$').hasMatch(bookingCode!);

  Map<String, Object?> toJson() => {
    'version': currentVersion,
    'attemptId': attemptId,
    'fingerprint': fingerprint,
    'phase': phase.name,
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'bookingCode': bookingCode,
  };

  factory BookingAttemptRecord.fromJson(Map<String, dynamic> json) {
    if (json['version'] != currentVersion) {
      throw const FormatException('Unsupported booking journal version');
    }

    final attemptId = json['attemptId'];
    final fingerprint = json['fingerprint'];
    final phaseName = json['phase'];
    final updatedAtValue = json['updatedAt'];
    final bookingCode = json['bookingCode'];

    if (attemptId is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(attemptId) ||
        fingerprint is! String ||
        !RegExp(r'^[a-f0-9]{16}$').hasMatch(fingerprint) ||
        phaseName is! String ||
        updatedAtValue is! String ||
        (bookingCode != null && bookingCode is! String)) {
      throw const FormatException('Invalid booking journal schema');
    }

    final phase = BookingAttemptPhase.values.byName(phaseName);
    final updatedAt = DateTime.tryParse(updatedAtValue);
    if (updatedAt == null) {
      throw const FormatException('Invalid booking journal timestamp');
    }

    final hasValidPnr =
        bookingCode is String && RegExp(r'^\d{8}$').hasMatch(bookingCode);
    if (phase == BookingAttemptPhase.completed) {
      if (!hasValidPnr) {
        throw const FormatException('Completed journal is missing a valid PNR');
      }
    } else if (bookingCode != null) {
      throw const FormatException(
        'Incomplete journal unexpectedly contains a PNR',
      );
    }

    return BookingAttemptRecord(
      attemptId: attemptId,
      fingerprint: fingerprint,
      phase: phase,
      updatedAt: updatedAt.toUtc(),
      bookingCode: bookingCode as String?,
    );
  }

  factory BookingAttemptRecord.corrupt([String source = 'unknown']) {
    return BookingAttemptRecord(
      attemptId: _fnv1a128('corrupt:$source'),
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
  static final Random _secureRandom = Random.secure();

  final File file;

  BookingAttemptJournal(this.file);

  File get lockFile => File('${file.path}.lock');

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
    String? raw;
    try {
      final source = await _readableJournalFile();
      if (source == null) return null;
      raw = await source.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return BookingAttemptRecord.corrupt(raw);
      }
      return BookingAttemptRecord.fromJson(decoded);
    } catch (_) {
      // Corrupt, inaccessible, or partially written state is conservative. The
      // app must not assume the final submission never happened.
      return BookingAttemptRecord.corrupt(raw ?? 'journal-read-error');
    }
  }

  /// Runs [action] while holding an OS-level lock shared by all Hermes
  /// processes. The lock covers recovery inspection, submission claiming, and
  /// the final response so a second process cannot race the irreversible click.
  Future<T> runExclusive<T>(Future<T> Function() action) async {
    await file.parent.create(recursive: true);
    final handle = await lockFile.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.blockingExclusive);
      return await action();
    } finally {
      // Closing the handle atomically releases its Windows region lock. An
      // explicit unlock can race a waiter and fail with ERROR_NOT_LOCKED.
      await handle.close();
    }
  }

  Future<BookingAttemptRecord> markFinalSubmissionStarted(
    BookingInfo info,
  ) async {
    if (await read() != null) {
      throw StateError('An unresolved booking attempt already exists');
    }
    final record = BookingAttemptRecord(
      attemptId: _newAttemptId(),
      fingerprint: fingerprint(info),
      phase: BookingAttemptPhase.finalSubmissionStarted,
      updatedAt: DateTime.now().toUtc(),
    );
    await _write(record);
    return record;
  }

  Future<BookingAttemptRecord> markNeedsAttention(
    BookingInfo info, {
    required String attemptId,
  }) {
    return _replaceAttempt(
      BookingAttemptRecord(
        attemptId: attemptId,
        fingerprint: fingerprint(info),
        phase: BookingAttemptPhase.needsAttention,
        updatedAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<BookingAttemptRecord> markCompleted(
    BookingInfo info,
    String bookingCode, {
    required String attemptId,
  }) {
    if (!RegExp(r'^\d{8}$').hasMatch(bookingCode)) {
      throw ArgumentError.value(
        bookingCode,
        'bookingCode',
        'Expected 8 digits',
      );
    }
    return _replaceAttempt(
      BookingAttemptRecord(
        attemptId: attemptId,
        fingerprint: fingerprint(info),
        phase: BookingAttemptPhase.completed,
        updatedAt: DateTime.now().toUtc(),
        bookingCode: bookingCode,
      ),
    );
  }

  /// Persists a PNR observed on an already-loaded confirmation page without
  /// implying that Hermes performed another submission.
  Future<BookingAttemptRecord> markObservedCompleted(
    BookingInfo info,
    String bookingCode,
  ) async {
    if (!RegExp(r'^\d{8}$').hasMatch(bookingCode)) {
      throw ArgumentError.value(
        bookingCode,
        'bookingCode',
        'Expected 8 digits',
      );
    }
    if (await read() != null) {
      throw StateError('An unresolved booking attempt already exists');
    }
    final record = BookingAttemptRecord(
      attemptId: _newAttemptId(),
      fingerprint: fingerprint(info),
      phase: BookingAttemptPhase.completed,
      updatedAt: DateTime.now().toUtc(),
      bookingCode: bookingCode,
    );
    await _write(record);
    return record;
  }

  /// Clears only the exact outcome shown to the user. A stale screen cannot
  /// delete a newer process's unresolved attempt.
  Future<bool> clearIfAttemptMatches(String attemptId) {
    return runExclusive(() async {
      final current = await read();
      if (current == null || current.attemptId != attemptId) return false;
      await _clearFiles();
      return true;
    });
  }

  Future<BookingAttemptRecord> _replaceAttempt(
    BookingAttemptRecord replacement,
  ) async {
    final current = await read();
    if (current == null || current.attemptId != replacement.attemptId) {
      throw StateError('Booking attempt changed before journal update');
    }
    if (current.fingerprint != replacement.fingerprint) {
      throw StateError('Booking itinerary changed before journal update');
    }
    await _write(replacement);
    return replacement;
  }

  Future<void> _clearFiles() async {
    if (await file.exists()) await file.delete();
    final temporary = _temporaryFile;
    if (await temporary.exists()) await temporary.delete();
  }

  Future<File?> _readableJournalFile() async {
    final temporary = _temporaryFile;
    final mainExists = await file.exists();
    final temporaryExists = await temporary.exists();
    if (mainExists && temporaryExists) {
      // This should only be a transition snapshot. Treating either copy as
      // authoritative could conceal a newer attempt after an interrupted or
      // externally modified write.
      throw StateError('Conflicting booking journal files');
    }
    if (mainExists) return file;
    if (temporaryExists) return temporary;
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

  static String _newAttemptId() {
    final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }
}

String _fnv1a128(String value) {
  final first = _fnv1a64('a:$value');
  final second = _fnv1a64('b:$value');
  return '$first$second';
}

String _fnv1a64(String value) {
  final offsetBasis = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = BigInt.parse('ffffffffffffffff', radix: 16);
  var hash = offsetBasis;
  for (final byte in utf8.encode(value)) {
    hash ^= BigInt.from(byte);
    hash = (hash * prime) & mask;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}
