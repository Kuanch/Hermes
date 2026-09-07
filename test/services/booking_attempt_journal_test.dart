import 'dart:async';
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

  BookingInfo bookingInfo({
    String idNumber = 'A123456789',
    String trainNumber = '673',
  }) {
    return BookingInfo(
      trainNumber: trainNumber,
      travelDate: DateTime(2026, 9, 30),
      idNumber: idNumber,
      fromStation: '台北',
      toStation: '台中',
    );
  }

  test('writes a versioned safety lock with an immutable attempt ID', () async {
    final info = bookingInfo();

    final written = await journal.markFinalSubmissionStarted(info);
    final recovered = await BookingAttemptJournal(journal.file).read();

    expect(recovered, isNotNull);
    expect(recovered!.phase, BookingAttemptPhase.finalSubmissionStarted);
    expect(recovered.requiresManualReview, isTrue);
    expect(recovered.attemptId, written.attemptId);
    expect(recovered.attemptId, matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(recovered.fingerprint, journal.fingerprint(info));
    expect(await journal.file.readAsString(), isNot(contains(info.idNumber)));
  });

  test('persists a successful PNR for crash recovery', () async {
    final info = bookingInfo();
    final attempt = await journal.markFinalSubmissionStarted(info);

    await journal.markCompleted(info, '03542583', attemptId: attempt.attemptId);
    final recovered = await journal.read();

    expect(recovered, isNotNull);
    expect(recovered!.isCompleted, isTrue);
    expect(recovered.requiresManualReview, isFalse);
    expect(recovered.attemptId, attempt.attemptId);
    expect(recovered.bookingCode, '03542583');
  });

  test('rejects an invalid PNR without replacing the safety lock', () async {
    final info = bookingInfo();
    final attempt = await journal.markFinalSubmissionStarted(info);

    expect(
      () => journal.markCompleted(
        info,
        'not-a-pnr',
        attemptId: attempt.attemptId,
      ),
      throwsArgumentError,
    );

    final recovered = await journal.read();
    expect(recovered!.phase, BookingAttemptPhase.finalSubmissionStarted);
  });

  test('fingerprint excludes passenger identity', () {
    final first = bookingInfo(idNumber: 'A123456789');
    final second = bookingInfo(idNumber: 'B223456789');

    expect(journal.fingerprint(first), journal.fingerprint(second));
  });

  test('different itinerary has a different fingerprint', () {
    final first = bookingInfo();
    final second = bookingInfo(trainNumber: '675');

    expect(journal.fingerprint(first), isNot(journal.fingerprint(second)));
  });

  test('malformed JSON blocks automatic retry', () async {
    await journal.file.parent.create(recursive: true);
    await journal.file.writeAsString('{not-json');

    final recovered = await journal.read();

    expect(recovered, isNotNull);
    expect(recovered!.requiresManualReview, isTrue);
    expect(recovered.attemptId, matches(RegExp(r'^[a-f0-9]{32}$')));
  });

  test('completed record without PNR fails closed', () async {
    await journal.file.parent.create(recursive: true);
    await journal.file.writeAsString(
      jsonEncode({
        'version': BookingAttemptRecord.currentVersion,
        'attemptId': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        'fingerprint': 'bbbbbbbbbbbbbbbb',
        'phase': 'completed',
        'updatedAt': '2026-09-06T00:00:00.000Z',
        'bookingCode': null,
      }),
    );

    final recovered = await journal.read();

    expect(recovered, isNotNull);
    expect(recovered!.requiresManualReview, isTrue);
    expect(recovered.isCompleted, isFalse);
  });

  test('completed record with malformed PNR fails closed', () async {
    await journal.file.parent.create(recursive: true);
    await journal.file.writeAsString(
      jsonEncode({
        'version': BookingAttemptRecord.currentVersion,
        'attemptId': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        'fingerprint': 'bbbbbbbbbbbbbbbb',
        'phase': 'completed',
        'updatedAt': '2026-09-06T00:00:00.000Z',
        'bookingCode': 'A12345678B',
      }),
    );

    final recovered = await journal.read();

    expect(recovered, isNotNull);
    expect(recovered!.requiresManualReview, isTrue);
  });

  test('unsupported journal version fails closed', () async {
    await journal.file.parent.create(recursive: true);
    await journal.file.writeAsString(
      jsonEncode({
        'version': 1,
        'fingerprint': 'bbbbbbbbbbbbbbbb',
        'phase': 'completed',
        'updatedAt': '2026-09-06T00:00:00.000Z',
        'bookingCode': '03542583',
      }),
    );

    final recovered = await journal.read();

    expect(recovered, isNotNull);
    expect(recovered!.requiresManualReview, isTrue);
  });

  test('recovers a temporary journal left by an interrupted rename', () async {
    final temporary = File('${journal.file.path}.tmp');
    final record = BookingAttemptRecord(
      attemptId: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      fingerprint: 'bbbbbbbbbbbbbbbb',
      phase: BookingAttemptPhase.needsAttention,
      updatedAt: DateTime.utc(2026, 9, 6),
    );
    await temporary.parent.create(recursive: true);
    await temporary.writeAsString(jsonEncode(record.toJson()));

    final recovered = await journal.read();

    expect(recovered, isNotNull);
    expect(recovered!.requiresManualReview, isTrue);
    expect(recovered.phase, BookingAttemptPhase.needsAttention);
    expect(recovered.attemptId, record.attemptId);
  });

  test('conflicting main and temporary journals fail closed', () async {
    final original = await journal.markFinalSubmissionStarted(bookingInfo());
    final temporary = File('${journal.file.path}.tmp');
    final conflicting = BookingAttemptRecord(
      attemptId: 'cccccccccccccccccccccccccccccccc',
      fingerprint: 'dddddddddddddddd',
      phase: BookingAttemptPhase.needsAttention,
      updatedAt: DateTime.utc(2026, 9, 7),
    );
    await temporary.writeAsString(jsonEncode(conflicting.toJson()));

    final firstRead = await journal.read();
    final secondRead = await journal.read();

    expect(firstRead, isNotNull);
    expect(firstRead!.requiresManualReview, isTrue);
    expect(firstRead.isCompleted, isFalse);
    expect(firstRead.attemptId, isNot(original.attemptId));
    expect(firstRead.attemptId, isNot(conflicting.attemptId));
    expect(secondRead!.attemptId, firstRead.attemptId);
  });

  test('refuses to overwrite an unresolved attempt', () async {
    await journal.markFinalSubmissionStarted(bookingInfo());

    expect(
      () => journal.markFinalSubmissionStarted(bookingInfo(trainNumber: '675')),
      throwsStateError,
    );
  });

  test('stale acknowledgement cannot clear a newer attempt', () async {
    final first = await journal.markFinalSubmissionStarted(bookingInfo());
    expect(await journal.clearIfAttemptMatches(first.attemptId), isTrue);

    final second = await journal.markFinalSubmissionStarted(
      bookingInfo(trainNumber: '675'),
    );
    expect(await journal.clearIfAttemptMatches(first.attemptId), isFalse);

    final recovered = await journal.read();
    expect(recovered!.attemptId, second.attemptId);
  });

  test('exclusive journal lease serializes independent instances', () async {
    final firstEntered = Completer<void>();
    final releaseFirst = Completer<void>();
    final secondEntered = Completer<void>();
    final other = BookingAttemptJournal(journal.file);

    final first = journal.runExclusive(() async {
      firstEntered.complete();
      await releaseFirst.future;
    });
    await firstEntered.future;

    final second = other.runExclusive(() async {
      secondEntered.complete();
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(secondEntered.isCompleted, isFalse);

    releaseFirst.complete();
    await first;
    await second.timeout(const Duration(seconds: 2));
    expect(secondEntered.isCompleted, isTrue);
  });

  test(
    'matching acknowledgement clears durable state but keeps lock file',
    () async {
      final attempt = await journal.markFinalSubmissionStarted(bookingInfo());

      expect(await journal.clearIfAttemptMatches(attempt.attemptId), isTrue);

      expect(await journal.read(), isNull);
      expect(await journal.lockFile.exists(), isTrue);
    },
  );
}
