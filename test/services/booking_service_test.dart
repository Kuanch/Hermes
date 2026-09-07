import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thsr_ticket_helper/models/booking_info.dart';
import 'package:thsr_ticket_helper/models/booking_status.dart';
import 'package:thsr_ticket_helper/services/booking_attempt_journal.dart';
import 'package:thsr_ticket_helper/services/booking_service.dart';
import 'package:thsr_ticket_helper/services/monitor_retry_policy.dart';
import 'package:thsr_ticket_helper/services/thsr_browser_service.dart';

class _FakeBrowserService extends ThsrBrowserService {
  _FakeBrowserService(
    BookingAttemptJournal journal, {
    required this.availabilityResult,
    this.availabilityCompleter,
    this.availabilityResults,
  }) : super(attemptJournal: journal, openAiApiKey: '');

  final BookingResult availabilityResult;
  final Completer<BookingResult>? availabilityCompleter;
  final List<BookingResult>? availabilityResults;
  final Completer<void> checkStarted = Completer<void>();
  int checkCalls = 0;
  int completeCalls = 0;
  int disposeCalls = 0;

  @override
  Future<void> init({bool headless = true}) async {}

  @override
  Future<BookingResult> checkTicketAvailability(BookingInfo info) {
    checkCalls++;
    if (!checkStarted.isCompleted) checkStarted.complete();
    final results = availabilityResults;
    if (results != null && results.isNotEmpty) {
      final index = checkCalls - 1;
      return Future.value(
        results[index < results.length ? index : results.length - 1],
      );
    }
    return availabilityCompleter?.future ?? Future.value(availabilityResult);
  }

  @override
  Future<BookingResult> completeBooking(
    BookingInfo info, {
    bool Function()? canContinue,
  }) async {
    completeCalls++;
    return BookingResult(
      success: false,
      message: 'Fake completion should not have been reached',
    );
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
  }
}

class _BlockingReadJournal extends BookingAttemptJournal {
  _BlockingReadJournal(super.file);

  final Completer<void> readStarted = Completer<void>();
  final Completer<BookingAttemptRecord?> readResult =
      Completer<BookingAttemptRecord?>();

  @override
  Future<BookingAttemptRecord?> read() {
    if (!readStarted.isCompleted) readStarted.complete();
    return readResult.future;
  }
}

void main() {
  late Directory directory;
  late BookingAttemptJournal journal;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('booking_service_test_');
    journal = BookingAttemptJournal(
      File('${directory.path}${Platform.pathSeparator}attempt.json'),
    );
  });

  tearDown(() async {
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  BookingInfo bookingInfo({String trainNumber = '673'}) {
    return BookingInfo(
      trainNumber: trainNumber,
      travelDate: DateTime(2026, 9, 30),
      idNumber: 'A123456789',
      fromStation: '台北',
      toStation: '台中',
    );
  }

  MonitorRetryPolicy slowPolicy() => const MonitorRetryPolicy(
    normalInterval: Duration(hours: 1),
    maximumBackoff: Duration(hours: 1),
  );

  test(
    'unacknowledged completed booking blocks a different itinerary',
    () async {
      final original = bookingInfo();
      final attempt = await journal.markFinalSubmissionStarted(original);
      await journal.markCompleted(
        original,
        '03542583',
        attemptId: attempt.attemptId,
      );
      var browserFactoryCalls = 0;
      final service = BookingService(
        attemptJournal: journal,
        browserServiceFactory: (journal) {
          browserFactoryCalls++;
          return _FakeBrowserService(
            journal,
            availabilityResult: BookingResult(success: false),
          );
        },
      );
      addTearDown(service.dispose);

      await service.startMonitoring(bookingInfo(trainNumber: '675'));

      expect(service.status.state, BookingState.success);
      expect(service.status.bookingCode, '03542583');
      expect(service.hasOutcomeToAcknowledge, isTrue);
      expect(browserFactoryCalls, 0);
    },
  );

  test('stop during journal recovery cannot revive startup', () async {
    final blockingJournal = _BlockingReadJournal(journal.file);
    var browserFactoryCalls = 0;
    final service = BookingService(
      attemptJournal: blockingJournal,
      browserServiceFactory: (journal) {
        browserFactoryCalls++;
        return _FakeBrowserService(
          journal,
          availabilityResult: BookingResult(success: false),
        );
      },
    );
    addTearDown(service.dispose);

    final start = service.startMonitoring(bookingInfo());
    await blockingJournal.readStarted.future;
    service.stopMonitoring();
    blockingJournal.readResult.complete(null);
    await start;

    expect(browserFactoryCalls, 0);
    expect(service.status.state, BookingState.idle);
  });

  test('stop during availability prevents booking continuation', () async {
    final availability = Completer<BookingResult>();
    final browserCreated = Completer<_FakeBrowserService>();
    final service = BookingService(
      attemptJournal: journal,
      retryPolicy: slowPolicy(),
      browserServiceFactory: (journal) {
        final browser = _FakeBrowserService(
          journal,
          availabilityResult: BookingResult(success: false),
          availabilityCompleter: availability,
        );
        browserCreated.complete(browser);
        return browser;
      },
    );
    addTearDown(service.dispose);

    final start = service.startMonitoring(bookingInfo());
    final browser = await browserCreated.future;
    await browser.checkStarted.future;
    service.stopMonitoring();
    availability.complete(BookingResult(success: true, hasTickets: true));
    await start;

    expect(browser.completeCalls, 0);
    expect(service.status.state, BookingState.idle);
  });

  test('unclassified availability response stops for review', () async {
    late _FakeBrowserService browser;
    final service = BookingService(
      attemptJournal: journal,
      retryPolicy: slowPolicy(),
      browserServiceFactory: (journal) {
        browser = _FakeBrowserService(
          journal,
          availabilityResult: BookingResult(
            success: false,
            message: 'Unknown result',
          ),
        );
        return browser;
      },
    );
    addTearDown(service.dispose);

    await service.startMonitoring(bookingInfo());

    expect(browser.completeCalls, 0);
    expect(service.status.state, BookingState.needsAttention);
    expect(service.hasOutcomeToAcknowledge, isFalse);
  });

  test('known no-ticket result remains safe to monitor', () async {
    final service = BookingService(
      attemptJournal: journal,
      retryPolicy: slowPolicy(),
      browserServiceFactory: (journal) => _FakeBrowserService(
        journal,
        availabilityResult: BookingResult(
          success: false,
          safeToRetry: true,
          message: 'No tickets available',
        ),
      ),
    );
    addTearDown(service.dispose);

    await service.startMonitoring(bookingInfo());

    expect(service.status.state, BookingState.monitoring);
    expect(
      service.status.message,
      'No tickets available. Retrying in 3600 seconds.',
    );
  });

  test('CAPTCHA stops only at the configured consecutive limit', () async {
    late _FakeBrowserService browser;
    final stopped = Completer<void>();
    final service = BookingService(
      attemptJournal: journal,
      retryPolicy: const MonitorRetryPolicy(
        normalInterval: Duration(milliseconds: 1),
        maximumBackoff: Duration(milliseconds: 2),
        maxConsecutiveCaptchaFailures: 3,
      ),
      browserServiceFactory: (journal) {
        browser = _FakeBrowserService(
          journal,
          availabilityResult: BookingResult(
            success: false,
            shouldRetry: true,
            message: 'CAPTCHA incorrect',
          ),
        );
        return browser;
      },
    );
    addTearDown(service.dispose);
    service.addListener(() {
      if (service.status.state == BookingState.needsAttention &&
          !stopped.isCompleted) {
        stopped.complete();
      }
    });

    await service.startMonitoring(bookingInfo());
    await stopped.future.timeout(const Duration(seconds: 1));

    expect(browser.checkCalls, 3);
    expect(service.status.message, contains('3 times in a row'));
  });

  test('a network result resets the consecutive CAPTCHA count', () async {
    late _FakeBrowserService browser;
    final stopped = Completer<void>();
    final captchaFailure = BookingResult(
      success: false,
      shouldRetry: true,
      message: 'CAPTCHA incorrect',
    );
    final service = BookingService(
      attemptJournal: journal,
      retryPolicy: const MonitorRetryPolicy(
        normalInterval: Duration(milliseconds: 1),
        maximumBackoff: Duration(milliseconds: 2),
        maxConsecutiveCaptchaFailures: 3,
        maxConsecutiveTransientFailures: 5,
      ),
      browserServiceFactory: (journal) {
        browser = _FakeBrowserService(
          journal,
          availabilityResult: captchaFailure,
          availabilityResults: [
            captchaFailure,
            BookingResult(success: false, transientFailure: true),
            captchaFailure,
            captchaFailure,
            captchaFailure,
          ],
        );
        return browser;
      },
    );
    addTearDown(service.dispose);
    service.addListener(() {
      if (service.status.state == BookingState.needsAttention &&
          !stopped.isCompleted) {
        stopped.complete();
      }
    });

    await service.startMonitoring(bookingInfo());
    await stopped.future.timeout(const Duration(seconds: 1));

    expect(browser.checkCalls, 5);
    expect(service.status.message, contains('3 times in a row'));
  });

  test(
    'network failures stop only at the configured consecutive limit',
    () async {
      late _FakeBrowserService browser;
      final stopped = Completer<void>();
      final service = BookingService(
        attemptJournal: journal,
        retryPolicy: const MonitorRetryPolicy(
          normalInterval: Duration(milliseconds: 1),
          maximumBackoff: Duration(milliseconds: 2),
          maxConsecutiveTransientFailures: 3,
        ),
        browserServiceFactory: (journal) {
          browser = _FakeBrowserService(
            journal,
            availabilityResult: BookingResult(
              success: false,
              transientFailure: true,
              message: 'Temporary connection failure',
            ),
          );
          return browser;
        },
      );
      addTearDown(service.dispose);
      service.addListener(() {
        if (service.status.state == BookingState.failed &&
            !stopped.isCompleted) {
          stopped.complete();
        }
      });

      await service.startMonitoring(bookingInfo());
      await stopped.future.timeout(const Duration(seconds: 1));

      expect(browser.checkCalls, 3);
      expect(service.status.message, contains('3 times in a row'));
    },
  );

  test('a CAPTCHA result resets the consecutive network count', () async {
    late _FakeBrowserService browser;
    final stopped = Completer<void>();
    final networkFailure = BookingResult(
      success: false,
      transientFailure: true,
      message: 'Temporary connection failure',
    );
    final service = BookingService(
      attemptJournal: journal,
      retryPolicy: const MonitorRetryPolicy(
        normalInterval: Duration(milliseconds: 1),
        maximumBackoff: Duration(milliseconds: 2),
        maxConsecutiveCaptchaFailures: 5,
        maxConsecutiveTransientFailures: 3,
      ),
      browserServiceFactory: (journal) {
        browser = _FakeBrowserService(
          journal,
          availabilityResult: networkFailure,
          availabilityResults: [
            networkFailure,
            BookingResult(success: false, shouldRetry: true),
            networkFailure,
            networkFailure,
            networkFailure,
          ],
        );
        return browser;
      },
    );
    addTearDown(service.dispose);
    service.addListener(() {
      if (service.status.state == BookingState.failed && !stopped.isCompleted) {
        stopped.complete();
      }
    });

    await service.startMonitoring(bookingInfo());
    await stopped.future.timeout(const Duration(seconds: 1));

    expect(browser.checkCalls, 5);
    expect(service.status.message, contains('3 times in a row'));
  });

  test('stale acknowledgement refuses to clear a newer record', () async {
    final original = bookingInfo();
    final first = await journal.markFinalSubmissionStarted(original);
    await journal.markCompleted(
      original,
      '03542583',
      attemptId: first.attemptId,
    );
    final service = BookingService(attemptJournal: journal);
    addTearDown(service.dispose);
    await service.startMonitoring(original);

    expect(await journal.clearIfAttemptMatches(first.attemptId), isTrue);
    final newer = await journal.markFinalSubmissionStarted(
      bookingInfo(trainNumber: '675'),
    );

    expect(await service.acknowledgeOutcome(), isFalse);
    expect(service.hasOutcomeToAcknowledge, isFalse);
    expect(service.status.state, BookingState.needsAttention);
    expect((await journal.read())!.attemptId, newer.attemptId);

    // A stale screen must never adopt B's token and clear it on a second tap.
    expect(await service.acknowledgeOutcome(), isFalse);
    expect((await journal.read())!.attemptId, newer.attemptId);
  });
}
