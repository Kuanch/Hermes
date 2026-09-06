import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/models/booking_info.dart';
import 'package:thsr_ticket_helper/services/booking_attempt_journal.dart';

void main() {
  late Directory directory;
  late BookingAttemptJournal journal;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('thsr_journal_test_');
    journal = BookingAttemptJournal(
      File('${directory.path}${Platform.pathSeparator}attempt.json'),
    );
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  BookingInfo bookingInfo({String idNumber = 'A123456789'}) {
    return BookingInfo(
      trainNumber: '673',
      travelDate: DateTime(2026, 9, 30),
      idNumber: idNumber,
      fromStation: '台北',
      toStation: '台中',
    );
  }

  test('writes the safety lock before final submission', () async {
    final info = bookingInfo();

    await journal.markFinalSubmissionStarted(info);
    final recovered = await BookingAttemptJournal(journal.file).read();

    expect(recovered, isNotNull);
    expect(recovered!.phase, BookingAttemptPhase.finalSubmissionStarted);
    expect(recovered.requiresManualReview, isTrue);
    expect(recovered.fingerprint, journal.fingerprint(info));
    expect(await journal.file.readAsString(), isNot(contains(info.idNumber)));
  });

  test('persists a successful PNR for crash recovery', () async {
    final info = bookingInfo();

    await journal.markCompleted(info, '03542583');
    final recovered = await journal.read();

    expect(recovered, isNotNull);
    expect(recovered!.isCompleted, isTrue);
    expect(recovered.bookingCode, '03542583');
  });

  test('rejects an invalid PNR', () async {
    expect(
      () => journal.markCompleted(bookingInfo(), 'not-a-pnr'),
      throwsArgumentError,
    );

    expect(await journal.read(), isNull);
  });

  test('fingerprint excludes passenger identity', () {
    final first = bookingInfo(idNumber: 'A123456789');
    final second = bookingInfo(idNumber: 'B223456789');

    expect(journal.fingerprint(first), journal.fingerprint(second));
  });

  test('different itinerary has a different fingerprint', () {
    final first = bookingInfo();
    final second = BookingInfo(
      trainNumber: '675',
      travelDate: DateTime(2026, 9, 30),
      idNumber: 'A123456789',
      fromStation: '台北',
      toStation: '台中',
    );

    expect(journal.fingerprint(first), isNot(journal.fingerprint(second)));
  });

  test('corrupt state blocks automatic retry', () async {
    await journal.file.parent.create(recursive: true);
    await journal.file.writeAsString('{not-json');

    final recovered = await journal.read();

    expect(recovered, isNotNull);
    expect(recovered!.requiresManualReview, isTrue);
  });

  test('recovers a temporary journal left by an interrupted rename', () async {
    final temporary = File('${journal.file.path}.tmp');
    final record = BookingAttemptRecord(
      fingerprint: 'abc',
      phase: BookingAttemptPhase.needsAttention,
      updatedAt: DateTime.utc(2026, 9, 6),
    );
    await temporary.parent.create(recursive: true);
    await temporary.writeAsString(jsonEncode(record.toJson()));

    final recovered = await journal.read();

    expect(recovered, isNotNull);
    expect(recovered!.requiresManualReview, isTrue);
    expect(recovered.phase, BookingAttemptPhase.needsAttention);
  });

  test('clear removes durable state', () async {
    await journal.markNeedsAttention(bookingInfo());

    await journal.clear();

    expect(await journal.read(), isNull);
  });
}
