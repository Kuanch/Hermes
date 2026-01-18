# Hermes THSR Booking - Feature Improvements Tracking

This document tracks the implementation progress of improvements based on HAR file analysis documented in `docs/THSR_API_Analysis.md`.

---

## Phase 2: Critical API Fixes (Priority: HIGH)

### 2.1 Fix Two-Phase Step 3 Submission
- [x] Implement first POST with `memberAct=check` for TGo validation
- [x] Implement second POST with `memberAct=` (empty) for confirmation
- [ ] Add unit tests for two-phase submission

**File:** `lib/services/thsr_api_service.dart`
**Status:** COMPLETED

### 2.2 Add Wicket Page Counter Tracking
- [x] Add `_pageCounter` instance variable
- [x] Track and increment counter after each navigation
- [x] Update all URL patterns to use dynamic `:N:FormName:M:` format
- [x] Update CAPTCHA URL (uses page counter)
- [x] Update Step 1 form URL (uses page counter)
- [x] Update Step 3 form URL (uses page counter)

**File:** `lib/services/thsr_api_service.dart`
**Status:** COMPLETED

### 2.3 Fix Session Handling (JSESSIONID in URL)
- [x] Extract JSESSIONID from cookies
- [x] Include JSESSIONID in URL path: `/IMINT/;jsessionid=XXX`
- [x] Update all API request URLs via `_buildUrl()` helper

**File:** `lib/services/thsr_api_service.dart`
**Status:** COMPLETED

### 2.4 Fix Empty Response Detection
- [x] Add `response.body.isNotEmpty` check before string matching
- [x] Return `false` for empty responses (CORS/network error)
- [ ] Add unit test with empty response

**File:** `lib/services/thsr_api_service.dart`
**Status:** COMPLETED

---

## Phase 3: Fix Form Field Names (Priority: HIGH)

### 3.1 Fix bookingMethod Field
- [x] Change from `radio100` to `radio17X` (search by train number)
- [x] Add support for `radio16X` (search by time) via `BookingInfo.bookingMethodValue`

**File:** `lib/services/thsr_api_service.dart`
**Status:** COMPLETED

### 3.2 Add Missing Step 1 Fields
- [x] Add `ticketPanel:rows:5:ticketAmount` (teenager ticket - `0T`)
- [x] Add `portalTag` = `false`
- [x] Add `startTimeForTeenager` field
- [x] Add `endTimeForTeenager` field
- [x] Add `isShowTeenager` field
- [x] Update `ticketTypeNum` to include `,0T` suffix

**File:** `lib/services/thsr_api_service.dart`
**Status:** COMPLETED

### 3.3 Fix URL Encoding
- [x] URL encode colons (`:` -> `%3A`) in wicket interface URLs
- [x] Applied to CAPTCHA URL, Step 1 URL, Step 3 URL

**File:** `lib/services/thsr_api_service.dart`
**Status:** COMPLETED

---

## Phase 4: Data Model Enhancement (Priority: MEDIUM)

### 4.1 Extend BookingInfo Model
- [x] Add `phone` field (String?)
- [x] Add `email` field (String?)
- [x] Add `searchMethod` field (enum: byTime, byTrain)
- [x] Add `ticketQuantities` field (TicketQuantities class)
- [x] Add `seatPosition` field (enum: noPreference, window, aisle)
- [x] Update `toJson()` method
- [x] Update `fromJson()` factory
- [x] Add `copyWith()` method
- [x] Add `bookingMethodValue` getter

**File:** `lib/models/booking_info.dart`
**Status:** COMPLETED

### 4.2 Create TicketQuantities Class
- [x] Create new file `lib/models/ticket_quantities.dart`
- [x] Add `fullFare` (int) - Full fare ticket
- [x] Add `child` (int) - Child ticket
- [x] Add `disabled` (int) - Disabled ticket
- [x] Add `senior` (int) - Senior ticket
- [x] Add `student` (int) - University student ticket
- [x] Add `teenager` (int) - Teenager ticket
- [x] Add `toFormData()` method for API submission
- [x] Add `ticketTypeNum` getter
- [x] Add validation (`isValid` getter for 1-10 tickets)
- [x] Add `total` getter
- [x] Add `copyWith()` method

**File:** `lib/models/ticket_quantities.dart`
**Status:** COMPLETED

---

## Phase 5: UI Updates (Priority: MEDIUM)

### 5.1 Add Phone/Email Fields
- [x] Add phone number input field
- [x] Add phone number validation (Taiwan mobile format: 09XXXXXXXX)
- [x] Add email input field
- [x] Add email validation

**File:** `lib/screens/home_screen.dart`
**Status:** COMPLETED

### 5.2 Add Ticket Type Selectors
- [x] Add counter for full fare tickets
- [x] Add counter for child tickets
- [x] Add counter for disabled tickets
- [x] Add counter for senior tickets
- [x] Add counter for student tickets
- [x] Add counter for teenager tickets
- [x] Add total ticket validation (1-10)
- [x] Visual feedback for invalid total

**File:** `lib/screens/home_screen.dart`
**Status:** COMPLETED

### 5.3 Add Search Method Selector
- [ ] Add toggle/dropdown for search by time vs train number
- [ ] Conditionally show time fields when "by time" selected

**File:** `lib/screens/home_screen.dart`
**Status:** NOT STARTED (Low priority - current implementation defaults to train number search)

### 5.4 Add OpenAI CAPTCHA Integration
- [x] Add API key input field in home screen
- [x] Add toggle switch for auto/manual CAPTCHA mode
- [x] Implement LLMCaptchaService with OpenAI Vision API (o3-mini model)
- [x] Update MonitorScreen to accept useAutoCaptcha and openAiApiKey parameters
- [x] Conditionally use LLMCaptchaService or ManualCaptchaService

**Files:** `lib/services/captcha_service.dart`, `lib/screens/home_screen.dart`, `lib/screens/monitor_screen.dart`
**Status:** COMPLETED

---

## Phase 6: Testing (Priority: MEDIUM)

### 6.1 Add ThsrApiService Unit Tests
- [x] Create test file `test/services/thsr_api_service_test.dart`
- [x] Test URL building (base URL, JSESSIONID, wicket interface encoding)
- [x] Test page counter extraction from redirect URLs
- [x] Test error detection (sold out indicators, empty response)
- [x] Test station codes validation
- [x] Test date formatting
- [x] Test cookie handling and JSESSIONID extraction
- [x] Test booking code extraction from HTML

**File:** `test/services/thsr_api_service_test.dart`
**Status:** COMPLETED (15 tests)

### 6.2 Add Model Tests
- [x] Create test file `test/models/booking_info_test.dart`
- [x] Test JSON serialization/deserialization
- [x] Test bookingMethodValue getter
- [x] Test copyWith method
- [x] Test enum values
- [x] Create test file `test/models/ticket_quantities_test.dart`
- [x] Test TicketQuantities class (total, isValid, toFormData, ticketTypeNum)

**File:** `test/models/booking_info_test.dart`, `test/models/ticket_quantities_test.dart`
**Status:** COMPLETED (16 tests)

---

## Phase 7: Browser Automation (Priority: CRITICAL)

### 7.1 Anti-Bot Protection Bypass
**Problem:** THSR website uses sophisticated anti-bot protection:
- TLS fingerprinting (detects non-browser HTTP clients)
- JavaScript challenges
- Behavioral analysis

**Solution:** Use Puppeteer to control a real Chrome browser

- [x] Add `puppeteer` package to dependencies
- [x] Create `ThsrBrowserService` class
- [x] Implement browser initialization with anti-detection flags
- [x] Implement form filling (stations, date, train number, tickets)
- [x] Implement CAPTCHA capture
- [x] Integrate OpenAI Vision API (gpt-4o-mini) for CAPTCHA recognition
- [x] Implement result detection (success, no tickets, CAPTCHA error)
- [x] Create automated integration test

**Files:** `lib/services/thsr_browser_service.dart`, `pubspec.yaml`
**Status:** COMPLETED

### 7.2 Integration Testing
- [x] Test Train 673, 2026/02/04, 台北→桃園
- [x] Verify form filling works correctly
- [x] Verify CAPTCHA recognition with OpenAI Vision
- [x] Verify ticket availability detection
- [x] Verify reaching confirmation page (BookingS3)

**Test Files:** `test_browser_full.dart`, `test_browser_auto.dart`
**Status:** COMPLETED - Successfully found tickets for Train 673!

**Test Results:**
- Puppeteer successfully bypasses anti-bot protection
- OpenAI gpt-4o-mini accurately recognizes THSR CAPTCHAs
- Full booking flow works: form → CAPTCHA → submit → confirmation page

---

## Verification Checklist

After each implementation phase:
- [x] Run `flutter analyze` - no lint errors
- [x] Run `flutter test` - all tests pass (32 tests)
- [x] Run `flutter build windows` - compilation succeeds

---

## Implementation Status Summary

| Phase | Description | Status |
|-------|-------------|--------|
| 2.1 | Two-Phase Step 3 Submission | COMPLETED |
| 2.2 | Wicket Page Counter | COMPLETED |
| 2.3 | JSESSIONID in URL | COMPLETED |
| 2.4 | Empty Response Detection | COMPLETED |
| 3.1 | Fix bookingMethod | COMPLETED |
| 3.2 | Missing Step 1 Fields | COMPLETED |
| 3.3 | URL Encoding | COMPLETED |
| 4.1 | Extend BookingInfo | COMPLETED |
| 4.2 | TicketQuantities Class | COMPLETED |
| 5.1 | Phone/Email UI | COMPLETED |
| 5.2 | Ticket Type Selectors | COMPLETED |
| 5.3 | Search Method Selector | Not Started (low priority) |
| 5.4 | OpenAI CAPTCHA Integration | COMPLETED |
| 6.1 | API Service Tests | COMPLETED (15 tests) |
| 6.2 | Model Tests | COMPLETED (16 tests) |
| 7.1 | Browser Automation (Puppeteer) | COMPLETED |
| 7.2 | Integration Testing | COMPLETED |

---

## Files Changed

| File | Changes |
|------|---------|
| `lib/services/thsr_api_service.dart` | Two-phase submission, page counter, JSESSIONID URL, empty response detection, field fixes |
| `lib/services/captcha_service.dart` | Added LLMCaptchaService with OpenAI Vision API support (o3-mini model) |
| `lib/models/booking_info.dart` | Added phone, email, searchMethod, ticketQuantities, seatPosition, copyWith |
| `lib/models/ticket_quantities.dart` | NEW - Ticket type quantities with form data generation |
| `lib/screens/home_screen.dart` | Added phone, email, ticket quantity inputs, OpenAI API key field with toggle |
| `lib/screens/monitor_screen.dart` | Added useAutoCaptcha and openAiApiKey parameters, conditional CAPTCHA service |
| `test/models/booking_info_test.dart` | NEW - BookingInfo model tests (7 tests) |
| `test/models/ticket_quantities_test.dart` | NEW - TicketQuantities model tests (9 tests) |
| `test/services/thsr_api_service_test.dart` | NEW - API service logic tests (15 tests) |
| `test/widget_test.dart` | Updated app title expectation |
| `lib/services/thsr_browser_service.dart` | NEW - Browser-based booking service using Puppeteer with OpenAI CAPTCHA |
| `test_browser_full.dart` | NEW - Fully automated browser integration test |
| `pubspec.yaml` | Added puppeteer dependency |
| `FEATURES.md` | Progress tracking document |

---

*Last Updated: 2026-01-18*
