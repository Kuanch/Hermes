# THSR Automation Reassessment and Astra Review Handoff

Date: 2026-09-06 (Asia/Taipei)

Status: hardened after two Astra review rounds; all five second-review findings
addressed and offline-tested; not live-booking verified

## Primary Astra review objective

The primary review target is unattended-operation safety and duplicate-booking
prevention. CAPTCHA accuracy and anti-bot compatibility are secondary inputs
only insofar as they can create timeouts, unexpected pages, or ambiguous
transaction results.

The intended guarantee must be described precisely:

- Hermes cannot provide server-side exactly-once booking because THSR does not
  expose an idempotency key or a booking-status reconciliation API to this app.
- Hermes instead aims for **at-most-once automatic final submission** within its
  durable local state, followed by **manual reconciliation** whenever the final
  result is not authoritative.
- Availability queries and known pre-submit failures may retry. An attempted
  final submit may never retry automatically unless the user first checks the
  official THSR booking record and explicitly clears the local safety lock.

Astra should attempt to find every code path, process race, persistence failure,
or UI action that can violate those statements.

## 1. Executive summary

Hermes is a Flutter Windows desktop application intended to monitor Taiwan High
Speed Rail (THSR) availability and reserve a ticket. The repository already
contained both direct HTTP experiments and Puppeteer-based browser automation.
Historical notes claimed that the browser route reached `BookingS3`, but the
retained tests did not prove that a reservation was created or that an actual
PNR was captured.

The current change set focuses on the two parts that can be made safer without
claiming to defeat THSR anti-automation controls:

1. Complete the passenger-information flow using the live Wicket form controls,
   distinguish optional validation from final submission, and extract a PNR only
   from PNR-specific page content.
2. Add unattended-operation safeguards: bounded retry/backoff, an explicit
   manual-review state, and a durable pre-submit journal that prevents a crash or
   lost response from causing an automatic duplicate reservation.

CAPTCHA automation is **not certified by this work**. A legacy OpenAI image call
already exists in `thsr_browser_service.dart`, but it was neither improved nor
validated here. The application must treat CAPTCHA failure, a challenge page,
or a changed site flow as a stop condition rather than escalating retries.

No real reservation was submitted during this work. No API key, HAR payload,
passenger ID, phone number, email address, browser cookie, or CAPTCHA image was
read or added to the commit.

## 2. Repository and historical evidence

The actual THSR project is `E:\workplace\Hermes`, not the Mercurius workspace.
It is a Flutter project with Windows runner output and THSR-specific services.

Relevant historical commits include:

- `7f4c8ad` - automatic CAPTCHA recognition using a Vision API
- `2d3e3f1` - automatic CAPTCHA support on the monitor screen
- `c938a2c` - browser-based THSR booking service
- `f30c943` - switch booking service to browser automation
- `754d416` - simplify UI for automatic CAPTCHA handling
- `cb6b4be` - THSR API integration tests

Important evidence limitations:

- `FEATURES.md` claims successful CAPTCHA recognition, ticket discovery, and a
  transition to `BookingS3`, but the referenced browser test files are not in
  the repository.
- The retained integration test uses the dummy CAPTCHA value `TEST`; it does not
  assert a successful query, final submit, or PNR.
- Existing Windows executables predate the browser-automation commits, so they
  are not evidence that the current browser flow works.
- The older feature notes call `BookingS3` a confirmation page. The HAR analysis
  correctly describes `BookingS3` as passenger information and `BookingS4` as
  the final confirmation page containing the PNR.

## 3. Live-site observations from 2026-09-06

A browser could load `https://irs.thsrc.com.tw/IMINT/`, select stations and time,
and submit the initial form. Submitting without a CAPTCHA produced the expected
server-side CAPTCHA error.

Observed characteristics:

- Apache Wicket session state, including a `JSESSIONID` in the navigation URL
- dynamically generated form actions
- a per-session CAPTCHA resource
- Akamai-related client scripts and sensor resources
- current search-mode values `radio31` (time) and `radio33` (train number)
- five visible ticket-quantity rows on the current form

The legacy direct-HTTP implementation still uses older values such as
`radio16X` and `radio17X`, constructs Wicket counters manually, and sends a
sixth ticket row. It should be considered stale until separately repaired and
tested. The browser route remains the selected implementation path.

There is no public consumer booking API documented for this use case. Official
THSR material describes anti-robot controls and abnormal-source blocking. A
low-frequency, single-user workload lowers volume-related risk but does not
remove per-request CAPTCHA, session, behavioral, or site-change risk.

## 4. Why a durable safety lock is required

The lock is not based on evidence that THSR intentionally crashes the client.
It addresses a standard ambiguous-result window in any external transaction:

1. Hermes records `finalSubmissionStarted` locally.
2. Hermes clicks the final THSR booking submit control.
3. THSR may create the reservation.
4. Before Hermes receives or parses the PNR, Chrome can exit, Windows can
   restart, the network can drop, the request can time out, or THSR can return
   an unexpected page.
5. On restart, retrying as though nothing happened could create another
   reservation.

Only the irreversible final submit is protected this way. Availability checks
and pre-submit validation can be retried when their outcomes are known to be
safe.

### 4.1 Safety invariants

The implementation is intended to preserve all of these invariants:

1. The final submit control is never clicked until
   `markFinalSubmissionStarted` has completed successfully.
2. Once `finalSubmissionStarted` is durable, no automatic path may submit that
   booking again, navigate into a fresh attempt, or silently expire the lock.
3. A final response is successful only when an authoritative eight-digit PNR is
   extracted from PNR-specific content.
4. A timeout, browser exit, unexpected redirect, parser failure, or persistence
   error after the final click becomes `needsAttention`, never ordinary retry.
5. A completed PNR survives restart until the user acknowledges it.
6. An uncertain lock is cleared only after an explicit user action that tells
   the user to check the official THSR record first.
7. Timers cannot overlap availability checks or run while the service is stopped.
8. Corrupt recovery state fails closed: it blocks automatic booking.

### 4.2 Interruption and ambiguity matrix

| Interruption point | Server may have booked? | Required recovery behavior |
|---|---:|---|
| Before the journal write | No final request sent | Safe failure; no booking retry in the same call |
| After journal write, before click | No | Keep a conservative lock; manual review may clear it |
| During click/request transmission | Unknown | Keep `finalSubmissionStarted`/`needsAttention`; never auto-retry |
| Server commits, response is lost | Yes | Keep lock and require official-record reconciliation |
| Response arrives, PNR parsing fails | Yes | Mark `needsAttention`; never treat as sold out or retryable |
| PNR parsed, completed-journal write fails | Yes, PNR known in memory | Show success if possible; after a crash, fail closed on the older lock |
| Completed journal written, UI not updated | Yes | Recover and display the stored PNR on restart |
| User acknowledges a displayed PNR | Yes, user has seen outcome | Clear recovery state and permit a future intentional attempt |
| User clears an uncertain lock | Unknown, but user attests to checking | Permit a future attempt; UI warning must remain explicit |

The intentionally conservative case is a journal written before a click that
never reached THSR. It can cause a false-positive manual review, but that is
preferable to an automatic duplicate reservation.

### 4.3 Current threat and failure model

In-scope interruption sources include an application exception, Chrome process
exit, Windows restart or update, sleep/resume disruption, network loss, request
timeout, THSR 5xx response, Wicket session expiration, anti-bot challenge page,
DOM change, and PNR parser mismatch. None of these is assumed to be deliberate
client crashing by THSR.

The current journal serializes the irreversible completion transaction with an
OS-level blocking file lock. The Windows runner also rejects a second normal
Hermes process for the same user, and each browser service rejects re-entrant
completion calls. These are local at-most-once controls; Hermes still cannot
reconcile directly with THSR after an ambiguous result.

The durable journal is written before the final click. If a PNR is captured, it
is updated to `completed`. If the final response is ambiguous, it becomes
`needsAttention`. Both `finalSubmissionStarted` and `needsAttention` block
automatic resubmission across application restarts.

## 5. Implementation details

### 5.1 Booking and PNR

Files:

- `lib/services/thsr_browser_service.dart`
- `lib/services/thsr_booking_page_parser.dart`
- `test/services/thsr_booking_page_parser_test.dart`

Changes:

- Verify that the current page actually contains `BookingS3Form` and
  `dummyId` before entering passenger data.
- Replace input values and dispatch normal `input` and `change` events.
- Never auto-click the optional TGo/member-validation submit because its
  non-booking semantics have not been proven from a current fixture.
- Use controls from the live form rather than synthesizing a Wicket URL.
- Exclude back, cancel, and member-check controls from final-submit selection.
- Require exactly one explicitly labelled final-booking control; do not fall back
  to an arbitrary last submit control.
- Treat the point after final submit as ambiguous unless an authoritative PNR
  is found.
- Extract a booking code only from `.pnr-code`, explicit PNR data attributes,
  or visible text adjacent to a booking-reference label on a recognized
  confirmation page.
- Reject unrelated, embedded, hidden/example, malformed, or conflicting PNRs.

Known limitation: final-submit selection remains a text/name-based heuristic
because a current authenticated `BookingS3` DOM snapshot was not captured. It
must be inspected in a user-supervised dry run before a real reservation test.

### 5.2 Cross-restart recovery and duplicate prevention

Files:

- `lib/services/booking_attempt_journal.dart`
- `test/services/booking_attempt_journal_test.dart`
- `lib/models/booking_status.dart`
- `lib/screens/monitor_screen.dart`

Changes:

- Store the journal under Windows Local App Data, with a temporary-file write
  before replacement.
- Store only a versioned schema, random immutable attempt ID, one-way itinerary
  fingerprint, phase, timestamp, and successful PNR. Passenger identity and
  credentials are excluded.
- Validate version, identifier, fingerprint, timestamp, phase, and phase-specific
  PNR requirements. Malformed, unsupported, inaccessible, or partially written
  state fails closed as manual review.
- Block automatic submission while any record exists, including a completed PNR
  for a different selected itinerary, until that outcome is acknowledged.
- Hold a blocking OS file lock across recovery inspection, local claim, final
  click, and response persistence. A second completion waits, then observes the
  first process's record instead of submitting.
- Reject a second normal Windows desktop instance with a named mutex.
- Bind acknowledgement to the exact immutable attempt ID displayed by that UI;
  a stale screen cannot clear a newer record.

Known limitation: independent journal instances were proven to serialize in a
Windows unit test, but a packaged two-executable crash/restart test has not yet
been performed. Abrupt power-loss durability of directory metadata after the
temporary-file replacement also remains unproven.

### 5.3 Bounded unattended retry

Files:

- `lib/services/monitor_retry_policy.dart`
- `test/services/monitor_retry_policy_test.dart`
- `lib/services/booking_service.dart`

Changes:

- Replace `Timer.periodic` with a one-shot timer scheduled only after the current
  attempt finishes, preventing overlapping browser operations.
- Use a 30-second normal interval rather than the previous fixed 10 seconds.
- Exponentially back off transient failures up to five minutes.
- Stop after five consecutive network/browser failures.
- Stop for manual review after three consecutive CAPTCHA failures.
- Stop immediately on unexpected/manual-review page states.
- Continue monitoring only when a result is explicitly classified safe to retry.

## 6. Test and build evidence

Successful checks:

- PNR/parser tests: confirmation context, exact visible PNR fields, labelled PNR,
  unrelated/embedded/hyphenated/hidden/example/conflicting value rejection,
  passenger-form detection, sold-out detection, and visible validation errors.
- Journal tests: versioned schema, immutable attempt IDs, pre-submit persistence,
  completed PNR recovery, identity-free fingerprinting, itinerary
  differentiation, malformed/unsupported-state blocking, interrupted temporary
  recovery, invalid-PNR rejection, stale acknowledgement, and lock serialization.
- Booking-service tests: completed-record blocking across itinerary changes,
  stop during recovery and availability awaits, unknown-result stopping,
  known-safe no-ticket retry, and stale acknowledgement refusal.
- Retry-policy tests: base interval, exponential delay, maximum cap,
  non-positive input, and configuration copying.
- The broader tracked offline suite passed 92/92 tests. Live integration and the
  user's uncommitted TLS experiment were intentionally excluded.
- Model and widget tests were also run successfully.
- The focused unattended suite passed 61/61 tests.

The browser service still reports pre-existing lints for production `print`
calls and unnecessary null checks. There were no new compiler errors from the
feature work.

Windows build status:

- `flutter build windows --debug` currently fails in the pre-existing
  `rhttp_plus` Cargokit target.
- `rhttp_plus` belongs to an uncommitted TLS-fingerprint experiment and requires
  a Rust toolchain that is not installed on this machine.
- The new Dart feature code compiles through the Flutter test runner.
- Do not silently delete the TLS experiment. Decide explicitly whether to
  remove `rhttp_plus` from the main application dependency graph or install and
  support Rust.

## 7. CAPTCHA status and boundary

The active browser path now uses `gpt-5.6-luna` exclusively for the narrow
image-to-text step. The request uses `reasoning_effort: none`,
`max_completion_tokens`, structured output, `store: false`, and
`detail: original`. The returned value must match `^[A-Z0-9]{4}$`; malformed,
verbose, short, or long output is rejected locally and is never submitted to
THSR. The configured three-consecutive-failure policy remains the operational
guardrail. A locally malformed response is retried once against the same image
with Luna; there is no automatic escalation to a more expensive model.

The application no longer prints the recognized text. It persists only
aggregate counters per model: API requests/failures, valid/invalid format,
site acceptance/rejection, token totals, and total latency. The metrics file is
`%LOCALAPPDATA%/THSRTicketHelper/captcha_metrics.json`; it contains no CAPTCHA
images or answers, request IDs, timestamps, passenger data, cookies, or API
keys. Metrics failure cannot stop or alter booking behavior.

This work still does not certify accuracy or authorization to bypass a site
control. CAPTCHA handling remains bounded, and no image-retention or local
training-data collection was added. Long-term collection or model training
requires a separate legal/terms review and explicit authorization from the
site operator before implementation.

## 8. Security and privacy findings not fixed in this commit

- `gpt_key.txt` is a plaintext local secret mechanism. Prefer Windows Credential
  Manager or another OS-backed secret store.
- Some direct HTTP/TLS experiments disable certificate validation. Production
  code must not use permissive certificate callbacks.
- Some experimental logging can expose session URLs or cookies. Logs should be
  structured and redacted.
- `irs.thsrc.com.tw.har` may contain personal/session data. It was intentionally
  not opened during this work and must not be committed.
- The legacy Chrome 120 user-agent string and automation flags are stale.
  Updating them to evade detection is not part of this feature.

## 9. Astra review checklist

Review the committed diff and this document. Treat the following as the primary
review, in order:

1. Can any path after a durable `finalSubmissionStarted`, or after the final
   click, return to monitoring, clear state implicitly, or submit twice?
2. Is the journal write ordered strictly before the final click, and does every
   ambiguous final outcome preserve a durable manual-review state?
3. What happens if journal creation, temporary-file replacement, deletion,
   rename, completed-state persistence, or recovery parsing fails at each line?
4. Can two application windows/processes, two timers, re-entrant UI actions, or
   restart timing bypass the at-most-once automatic-submit guarantee?
5. Can UI acknowledgement clear a lock without sufficient evidence that the
   user reconciled the result with official THSR records?
6. Can a false-positive PNR parse incorrectly mark an attempt completed, or can
   a valid `BookingS4` PNR be missed and leave an avoidable ambiguous state?
7. Does one-shot scheduling actually prevent overlap across success, sold-out,
   CAPTCHA, transient network, thrown exception, stop, and dispose paths?
8. Can an outcome currently classified `safeToRetry` have reached the final
   submit or created a reservation?

Then review these secondary questions:

9. Does PNR parsing exclude plausible false positives while accepting the
   actual `BookingS4` markup?
10. Can the submit-control heuristic click a back, validation, or unrelated
   button on a changed `BookingS3` page?
11. Are sold-out, CAPTCHA, network, anti-bot/challenge, validation, and ambiguous
   final-submit outcomes classified correctly?
12. What is the safest resolution for the `rhttp_plus`/Rust build blocker while
   preserving the TLS experiment?
13. What minimum changes are required for a supervised dry run that stops
    before final submission?

Review constraints:

- Do not perform a real booking or click a final external submit without
  explicit action-time user confirmation.
- Do not read `gpt_key.txt` or the HAR file.
- Preserve unrelated working-tree changes, especially `FEATURES.md`,
  `pubspec.yaml`, `pubspec.lock`, generated plugin files, and TLS experiments.
- Do not treat a successful transition to `BookingS3` as a completed booking.
- Do not claim full unattended readiness until live `BookingS3`/`BookingS4`
  behavior and Windows packaging are verified.

## 10. Recommended next steps

1. Have the same Astra task perform a second read-only review of the hardened
   diff and attempt to disprove the local at-most-once guarantee again.
2. Resolve the Windows build choice: detach `rhttp_plus` from the main browser
   build or install/support Rust for the experiment.
3. Add a supervised dry-run mode that reaches `BookingS3`, records a redacted DOM
   fixture, verifies selectors, and stops before final submit.
4. Add fixture tests using that current redacted `BookingS3` and `BookingS4` HTML.
5. Perform a packaged two-process and forced-termination recovery test on Windows.
6. Replace plaintext API-key storage and remove permissive TLS callbacks from any
   production path.
7. Only after the above, perform one explicitly confirmed, user-supervised live
   reservation and verify the returned PNR against official THSR records.

## 11. First Astra review findings and disposition

Astra's first review of commit `ab23eaf` returned a **not ready for unattended
use** verdict. All seven findings were reproduced or confirmed and addressed:

| Finding | Disposition |
|---|---|
| P1: concurrent callers/processes could both submit; stale UI could clear another attempt | Added synchronous in-process completion gate, blocking OS file lease, Windows named mutex, immutable attempt IDs, and compare-before-clear acknowledgement. |
| P1: a control with `value="check"` could be clicked as unjournaled validation | Removed automated validation clicks. Generic `check` is no longer treated as reversible; the only accepted final control is journalled first. |
| P1: structurally invalid JSON records could fail open | Added journal schema version 2 and strict phase-specific validation. Every invalid/unsupported record becomes manual review. |
| P1: changing itinerary bypassed an unacknowledged completed PNR | Any existing completed record is displayed and blocks browser startup regardless of the newly selected fingerprint. |
| P1: stop/dispose could resume after awaited startup or availability work | Startup is claimed synchronously; operation generations and disposed checks invalidate continuations after every relevant await and immediately around the journal/final-click boundary. |
| P2: PNR parser accepted embedded or non-authoritative values | PNR requires confirmation context, a visible exact eight-digit value, and no conflicts; embedded, hidden, example, and malformed forms are rejected. |
| P2: unexpected availability results retried indefinitely | Only explicit `safeToRetry` results schedule another check; unknown pages stop for manual inspection. |

The repair tests also found and fixed two Windows/Dart-specific implementation
issues: the original integer FNV calculation could produce signed hexadecimal
strings, and `FileLock.exclusive` is non-blocking on Windows. Fingerprints now
use explicit unsigned `BigInt` arithmetic, and the transaction lease uses
`FileLock.blockingExclusive` with handle-close release.

## 12. Second Astra review findings and disposition

The same Astra task reviewed commit `789b040` with reasoning effort reduced to
`medium`. It ran offline against an isolated snapshot, including the existing
40 focused tests, synthetic DOM probes, and a separate two-process Windows lock
probe. It confirmed that the exclusive lease spans recovery, claim, final
submission, parsing, and persistence without a release/re-entry gap, and that a
forced lease-owner termination leaves a recoverable pending claim. It nevertheless
returned a **not ready for unattended production** verdict with five remaining
findings.

| Second-review finding | Final disposition |
|---|---|
| P1: `input[name="agree"]` could be a submit control clicked before the durable claim | Passenger-page recognition and the live helper now require exactly one enabled checkbox inside the single verified `BookingS3` form. The helper assigns its checked property and never invokes `click()` before journaling. Passenger text fields are also scoped to that form and restricted to non-submit input types. |
| P1: a rejected stale acknowledgement adopted the newer attempt ID, allowing a second tap to clear it | A compare failure now invalidates the UI acknowledgement token. It does not adopt the newer record. A repeated acknowledgement remains false and the newer journal is preserved. |
| P2: scripts, hidden descendants, split malformed fields, examples, or negative prose could yield a false PNR | PNR extraction is now limited to structural confirmation containers. It validates the complete visible authoritative field, skips hidden and non-rendered descendants, removes document-wide confirmation/PNR text fallbacks, and still rejects conflicting values. |
| P2: Stop could occur while Puppeteer prepared an element click after the last cancellation check | Element lookup, scrolling, and pointer positioning now finish first. Hermes performs one last cancellation check, then synchronously marks an explicit irreversible dispatch boundary and sends only mouse down/up. The UI states that Stop after this boundary cannot retract the attempt; the durable journal remains locked for reconciliation. |
| P2: raw sold-out words in scripts or hidden templates could mark an unexpected page safe to retry | `safeToRetry` is assigned only when a visible result-message element inside a verified `BookingS1`/`BookingS2` result context contains a known no-ticket message. Raw or hidden keywords now fall through to manual review. |

The five reproduced PNR/visibility cases, the repeated stale-acknowledgement
sequence, unsafe agreement-control markup, and hidden/raw no-ticket cases are
now permanent regression tests. Recovery also treats simultaneous main and
temporary journal files as conflicting state and fails closed, rather than
choosing one as authoritative.

## 13. Current safety claim and remaining work

The implementation now supports a credible **local at-most-once automatic final
dispatch** claim for cooperating Hermes processes:

- every accepted final control is claimed durably before mouse dispatch;
- the OS lease serializes recovery, claim, dispatch, response parsing, and
  persistence across processes;
- all post-claim errors retain manual-reconciliation state and never return
  `safeToRetry`;
- stale screens cannot clear records they did not display; and
- changed/unknown page markup is biased toward stopping rather than retrying.

This is still not server-side exactly-once. THSR supplies no idempotency key or
reconciliation API to Hermes, so a lost response after dispatch must remain a
manual check. Before calling the application fully unattended-production ready,
the remaining evidence gaps are:

1. fixture tests from current, redacted live `BookingS3` and `BookingS4` pages;
2. an adapter-level test of preparation, cancellation, and mouse dispatch;
3. fault injection for journal write/delete/rename failures and abrupt reboot or
   power-loss durability;
4. packaged Windows mutex/error-path and forced-termination testing; and
5. resolution of the unrelated `rhttp_plus`/Rust Windows build blocker.

No live reservation, CAPTCHA bypass validation, key access, HAR inspection, or
unrelated TLS experiment change was performed while resolving either review.

## 14. First user integration feedback

On 2026-09-08, a supervised user run observed this live THSR response:

> 去程查無可售車次或選購的車票已售完，請重新輸入訂票條件。

The page placed the visible feedback outside the result form, so the hardened
parser conservatively treated it as unknown and stopped. This outcome occurs
before passenger details and final submission, and is a legitimate monitoring
condition. The parser now recognizes that exact visible message when a verified
`BookingS1` or `BookingS2` context is also present, then returns `safeToRetry`.
Loose sold-out words in scripts, hidden templates, help text, or pages without a
verified booking context remain non-retryable. The monitor therefore continues
at its normal interval for this specific sold-out response without weakening the
post-submit duplicate-booking lock.

## 15. Configurable retry limits and CAPTCHA integration feedback

A subsequent supervised run showed that one rejected CAPTCHA could still stop
monitoring. The retry policy already defaulted to three consecutive CAPTCHA
failures, but the live result page can place its visible feedback beside the
`BookingS1` form and use text variants other than the two raw strings previously
checked by the browser service. Those pages therefore fell through to the
unknown-page/manual-review branch before the retry limit could take effect.

CAPTCHA classification now requires both a visible, verified `BookingS1` or
`BookingS2` context and a visible result-message element containing a known
CAPTCHA error variant. Hidden elements, scripts, and pages without booking
context do not qualify. A recognized CAPTCHA rejection returns `shouldRetry`,
so the monitor stops only when the configured consecutive limit is reached.
The default is three: failures one and two retry, while failure three stops for
manual review.

The home screen now exposes per-run retry settings:

| Setting | Default | Accepted range | Behavior |
|---|---:|---:|---|
| CAPTCHA consecutive failures | 3 | 1-10 | Stops for manual review at the limit. |
| Network/browser consecutive failures | 5 | 1-20 | Stops as failed at the limit. |
| Base retry interval | 30 seconds | 10-3600 seconds | Average no-ticket delay and starting average for failure backoff. |
| Random retry variance | 10 seconds | 0 to base minus 10 seconds | Uniform random plus/minus offset around each average delay. |

Repeated CAPTCHA and network/browser failures use exponential backoff whose
average is capped at one hour. A valid no-ticket response continues at a
uniformly randomized delay around the selected base interval and does not
consume either failure budget. "Consecutive" is category-specific: a CAPTCHA
failure resets the network/browser counter, a network/browser failure resets
the CAPTCHA counter, and a valid no-ticket or
successful availability response resets both. This prevents unrelated errors
from accumulating into a misleading stop condition.

Regression coverage verifies the exact configured stop thresholds, both
cross-category resets, visible sibling CAPTCHA feedback, rejection of hidden or
scripted CAPTCHA text, UI defaults, and all four input ranges. The focused
unattended suite passes 61/61 tests and the complete tracked offline suite passes
92/92 tests. No live reservation or final-submit action was performed for this
change.

### 15.1 Second CAPTCHA integration correction

The next supervised run was confirmed to use commit `762116f`, but a single
CAPTCHA rejection still stopped as an unknown page. The live feedback uses the
term `檢測碼` (for example, `檢測碼輸入錯誤，請確認後重新輸入，謝謝！`), while the
first correction covered only `驗證碼` variants. The classifier now accepts
visible `檢測碼` and `檢核碼` error variants in the same verified
`BookingS1`/`BookingS2` context. The exact observed sentence is a regression
fixture and reaches the existing consecutive CAPTCHA retry budget.

Retry scheduling now applies a fresh uniform random offset to every scheduled
check. If the base interval is 300 seconds and variance is 60 seconds, each
normal no-ticket delay is drawn from 240 through 360 seconds, with an expected
average of 300 seconds. The UI constrains variance so the shortest normal delay
cannot fall below ten seconds. Failure backoff retains its exponentially
increasing average, capped at one hour, and applies the same plus/minus variance.
The monitor status displays the concrete delay selected for the next no-ticket
check so randomized behavior can be verified during integration testing.
This scheduling jitter reduces fixed-cadence polling; it is not evidence or a
guarantee that THSR's automated-traffic controls will accept the requests.

### 15.2 Luna cost and output-contract correction

The live implementation previously called `gpt-4o`; UI and older service notes
named other models. All tracked CAPTCHA recognition paths now default to
`gpt-5.6-luna`. The intent is to minimize total cost while relying on the
existing consecutive-failure budget rather than maximizing the probability of
one successful transcription. Luna is never automatically replaced with
Terra.

Requests use the current Chat Completions parameter names and disable reasoning
for this narrow transcription. OCR-sensitive image input explicitly requests
original detail. A strict local four-character alphanumeric validator protects
the THSR request boundary even if the API returns an explanation or malformed
structured value. Such a result consumes the same CAPTCHA retry budget as an
API error after one same-image Luna retry, but does not create an avoidable THSR
submission.

Aggregate diagnostics allow later comparison of cost per accepted result and
the observed consecutive-failure rate without creating a CAPTCHA corpus. Unit
coverage checks the Luna request contract, strict parsing, counter aggregation,
and absence of image/text/per-attempt data in persisted metrics. No live OpenAI
or THSR request is performed by these tests.
