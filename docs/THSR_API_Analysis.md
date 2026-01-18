# THSR Online Booking System API Analysis

> **Document Version:** 1.0
> **Analysis Date:** 2026-01-18
> **Source:** HAR file captured from live booking session
> **Target System:** https://irs.thsrc.com.tw/IMINT/

---

## Table of Contents

1. [Overview](#1-overview)
2. [System Architecture](#2-system-architecture)
3. [Session Management](#3-session-management)
4. [Booking Flow](#4-booking-flow)
5. [Step 1: Initial Search (BookingS1Form)](#5-step-1-initial-search-bookings1form)
6. [Step 2: Train Selection](#6-step-2-train-selection)
7. [Step 3: Passenger Information (BookingS3Form)](#7-step-3-passenger-information-bookings3form)
8. [Step 4: Booking Confirmation](#8-step-4-booking-confirmation)
9. [Reference Data](#9-reference-data)
10. [HTTP Headers](#10-http-headers)
11. [Error Handling](#11-error-handling)
12. [Implementation Notes for Hermes](#12-implementation-notes-for-hermes)

---

## 1. Overview

The Taiwan High Speed Rail (THSR) online booking system is a web-based ticket reservation platform that allows users to search for train availability and book tickets. The system uses the Apache Wicket framework for server-side rendering and form handling.

### 1.1 Base URL

```
https://irs.thsrc.com.tw/IMINT/
```

### 1.2 Key Characteristics

- **Framework:** Apache Wicket (Java-based web framework)
- **Session Management:** JSESSIONID cookie + URL path parameter
- **Form Handling:** Wicket's IFormSubmitListener interface
- **Response Type:** HTML pages with 302 redirects between steps
- **Bot Protection:** Akamai Bot Manager (sensor data collection)
- **CAPTCHA:** Required for initial search submission

---

## 2. System Architecture

### 2.1 URL Pattern

The Wicket framework uses a specific URL pattern for form submissions:

```
https://irs.thsrc.com.tw/IMINT/?wicket:interface=:PAGE_ID:FORM_NAME:SUBMIT_COUNT:IFormSubmitListener
```

| Component | Description | Example |
|-----------|-------------|---------|
| `PAGE_ID` | Incremental page counter | `3`, `5`, `6` |
| `FORM_NAME` | Name of the form being submitted | `BookingS1Form`, `BookingS3Form` |
| `SUBMIT_COUNT` | Form submission counter (0 or 1) | `0`, `1` |

### 2.2 Page Flow Diagram

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           THSR Booking Flow                                  │
└─────────────────────────────────────────────────────────────────────────────┘

    ┌──────────────┐     ┌──────────────┐     ┌──────────────┐     ┌──────────────┐
    │   Step 1     │     │   Step 2     │     │   Step 3     │     │   Step 4     │
    │              │     │              │     │              │     │              │
    │  Search Form │────▶│Train Select  │────▶│Passenger Info│────▶│ Confirmation │
    │              │     │              │     │              │     │              │
    │ BookingS1Form│     │ (Display)    │     │BookingS3Form │     │  (Display)   │
    └──────────────┘     └──────────────┘     └──────────────┘     └──────────────┘
           │                                         │
           │                                         │
           ▼                                         ▼
    ┌──────────────┐                          ┌──────────────┐
    │   CAPTCHA    │                          │  Two-Phase   │
    │   Required   │                          │   Submit     │
    └──────────────┘                          │ 1. Check TGo │
                                              │ 2. Confirm   │
                                              └──────────────┘
```

---

## 3. Session Management

### 3.1 JSESSIONID

The session is managed through a `JSESSIONID` that appears in both:
1. **Cookie:** Standard session cookie
2. **URL Path:** Embedded in the URL for stateless requests

**URL Format with Session:**
```
https://irs.thsrc.com.tw/IMINT/;jsessionid=XXXXXXXX.servernode
```

**Example:**
```
https://irs.thsrc.com.tw/IMINT/;jsessionid=0R4G1uPf8UwK-2cRW5lOnlFipG1YypfdWmxEHW7h.omcirsap7
```

### 3.2 Session Lifecycle

1. Session created on first page load
2. JSESSIONID assigned by server
3. Session maintained across all booking steps
4. Session expires after inactivity (typically 10-15 minutes)

### 3.3 Wicket Interface Counter

The Wicket framework maintains an interface counter that increments with each page navigation:

| Action | Interface Pattern |
|--------|-------------------|
| Initial page load | `:0::` |
| After Step 1 submit | `:3::` → `:4::` |
| After Step 2 (train select) | `:5::` |
| After Step 3 submit | `:6::` |

---

## 4. Booking Flow

### 4.1 Complete Flow Sequence

```
1. GET  /IMINT/?locale=tw                    → Load booking page
2. GET  /IMINT/...passCode::IResourceListener → Load CAPTCHA image
3. POST /IMINT/?wicket:interface=:N:BookingS1Form:1:IFormSubmitListener
                                              → Submit search (Step 1)
4. 302 Redirect → Train selection page        → Display available trains
5. POST /IMINT/?wicket:interface=:N:BookingS3Form::IFormSubmitListener
                                              → Submit passenger info (check)
6. 302 Redirect → Same page (validation)
7. POST /IMINT/?wicket:interface=:N:BookingS3Form:1:IFormSubmitListener
                                              → Submit passenger info (confirm)
8. 302 Redirect → Confirmation page           → Display booking code
```

### 4.2 Response Codes

| Code | Meaning |
|------|---------|
| 200 | Page/resource loaded successfully |
| 302 | Form submission successful, redirect to next page |
| 400 | Bad request (invalid form data) |
| 500 | Server error |

---

## 5. Step 1: Initial Search (BookingS1Form)

### 5.1 Endpoint

```
POST https://irs.thsrc.com.tw/IMINT/?wicket:interface=:N:BookingS1Form:1:IFormSubmitListener
```

### 5.2 Content Type

```
Content-Type: application/x-www-form-urlencoded
```

### 5.3 Form Fields

#### 5.3.1 Hidden Fields

| Field Name | URL Encoded | Value | Description |
|------------|-------------|-------|-------------|
| `BookingS1Form:hf:0` | `BookingS1Form%3Ahf%3A0` | `""` (empty) | Wicket hidden field |

#### 5.3.2 Trip Configuration

| Field Name | URL Encoded | Values | Description |
|------------|-------------|--------|-------------|
| `trainCon:trainRadioGroup` | `trainCon%3AtrainRadioGroup` | `0` = 標準車廂對號座<br>`1` = 商務車廂 | Car class selection |
| `tripCon:typesoftrip` | `tripCon%3Atypesoftrip` | `0` = 單程 (One-way)<br>`1` = 去回程 (Round-trip) | Trip type |
| `seatCon:seatRadioGroup` | `seatCon%3AseatRadioGroup` | `0` = 無座位偏好<br>`1` = 靠窗優先<br>`2` = 走道優先 | Seat preference |

#### 5.3.3 Search Method

| Field Name | URL Encoded | Values | Description |
|------------|-------------|--------|-------------|
| `bookingMethod` | `bookingMethod` | `radio16X` = Search by time<br>`radio17X` = Search by train number | Search method selector |

**Note:** The exact radio button ID (e.g., `radio167`) may vary per session. The pattern is:
- `radio16X` for time-based search
- `radio17X` for train number search

#### 5.3.4 Station Selection

| Field Name | URL Encoded | Values | Description |
|------------|-------------|--------|-------------|
| `selectStartStation` | `selectStartStation` | `1` - `12` | Departure station code |
| `selectDestinationStation` | `selectDestinationStation` | `1` - `12` | Arrival station code |

#### 5.3.5 Date and Time

| Field Name | URL Encoded | Format | Description |
|------------|-------------|--------|-------------|
| `toTimeInputField` | `toTimeInputField` | `YYYY/MM/DD` | Departure date |
| `backTimeInputField` | `backTimeInputField` | `YYYY/MM/DD` | Return date (round-trip only) |
| `toTimeTable` | `toTimeTable` | `HHMM` + `A`/`N`/`P` | Departure time (time search) |
| `toTrainIDInputField` | `toTrainIDInputField` | Train number | Train number (train search) |
| `backTimeTable` | `backTimeTable` | `HHMM` + `A`/`N`/`P` | Return time |
| `backTrainIDInputField` | `backTrainIDInputField` | Train number | Return train number |

**Time Format:**
- `A` = AM (00:00-11:59)
- `N` = Noon (12:00)
- `P` = PM (12:01-23:59)
- Example: `630P` = 18:30 (6:30 PM)

#### 5.3.6 Ticket Quantities

| Field Name | URL Encoded | Format | Description |
|------------|-------------|--------|-------------|
| `ticketPanel:rows:0:ticketAmount` | `ticketPanel%3Arows%3A0%3AticketAmount` | `NF` | 全票 (Full fare) |
| `ticketPanel:rows:1:ticketAmount` | `ticketPanel%3Arows%3A1%3AticketAmount` | `NH` | 孩童票 (Child 6-11) |
| `ticketPanel:rows:2:ticketAmount` | `ticketPanel%3Arows%3A2%3AticketAmount` | `NW` | 愛心票 (Disabled) |
| `ticketPanel:rows:3:ticketAmount` | `ticketPanel%3Arows%3A3%3AticketAmount` | `NE` | 敬老票 (Senior 65+) |
| `ticketPanel:rows:4:ticketAmount` | `ticketPanel%3Arows%3A4%3AticketAmount` | `NP` | 大學生票 (University student) |
| `ticketPanel:rows:5:ticketAmount` | `ticketPanel%3Arows%3A5%3AticketAmount` | `NT` | 少年票 (Teenager 12-18) |

**Format:** `{count}{type_code}`
- `N` = Number of tickets (0-10)
- Type codes: `F`, `H`, `W`, `E`, `P`, `T`

**Combined Field:**
| Field Name | URL Encoded | Format | Description |
|------------|-------------|--------|-------------|
| `ticketTypeNum` | `ticketTypeNum` | `NF,NH,NW,NE,NP,NT` | Comma-separated ticket counts |

#### 5.3.7 CAPTCHA

| Field Name | URL Encoded | Value | Description |
|------------|-------------|-------|-------------|
| `homeCaptcha:securityCode` | `homeCaptcha%3AsecurityCode` | 4 characters | CAPTCHA answer |

#### 5.3.8 Submit Button and Flags

| Field Name | URL Encoded | Value | Description |
|------------|-------------|-------|-------------|
| `SubmitButton` | `SubmitButton` | `開始查詢` (URL encoded) | Submit button text |
| `portalTag` | `portalTag` | `false` | Portal flag |
| `startTimeForTeenager` | `startTimeForTeenager` | `YYYY/MM/DD` | Teenager promo start date |
| `endTimeForTeenager` | `endTimeForTeenager` | `YYYY/MM/DD` | Teenager promo end date |
| `isShowTeenager` | `isShowTeenager` | `1` or `0` | Show teenager option |

### 5.4 Example Request Body

```
BookingS1Form%3Ahf%3A0=&
trainCon%3AtrainRadioGroup=0&
tripCon%3Atypesoftrip=0&
seatCon%3AseatRadioGroup=0&
bookingMethod=radio167&
selectStartStation=2&
selectDestinationStation=4&
toTimeInputField=2026%2F02%2F04&
backTimeInputField=2026%2F02%2F04&
toTimeTable=630P&
toTrainIDInputField=673&
backTimeTable=&
backTrainIDInputField=&
ticketPanel%3Arows%3A0%3AticketAmount=1F&
ticketPanel%3Arows%3A1%3AticketAmount=0H&
ticketPanel%3Arows%3A2%3AticketAmount=0W&
ticketPanel%3Arows%3A3%3AticketAmount=0E&
ticketPanel%3Arows%3A4%3AticketAmount=0P&
ticketPanel%3Arows%3A5%3AticketAmount=0T&
ticketTypeNum=1F%2C0H%2C0W%2C0E%2C0P%2C0T&
homeCaptcha%3AsecurityCode=TRTT&
SubmitButton=%E9%96%8B%E5%A7%8B%E6%9F%A5%E8%A9%A2&
portalTag=false&
startTimeForTeenager=2026%2F01%2F24&
endTimeForTeenager=2026%2F02%2F23&
isShowTeenager=1
```

### 5.5 CAPTCHA Image Request

**Endpoint:**
```
GET https://irs.thsrc.com.tw/IMINT/;jsessionid=XXX?wicket:interface=:N:BookingS1Form:homeCaptcha:passCode::IResourceListener&wicket:antiCache=TIMESTAMP
```

**Response:** PNG image (approximately 150x50 pixels)

**Characteristics:**
- 4 alphanumeric characters
- Distorted background
- Random noise/lines
- Case-sensitive

---

## 6. Step 2: Train Selection

### 6.1 Description

After submitting Step 1 with valid CAPTCHA, the server returns a page displaying available trains matching the search criteria.

### 6.2 Response Content

The HTML response contains:
- List of available trains with departure/arrival times
- Seat availability status
- Pricing information
- Radio buttons for train selection

### 6.3 No Additional Form Submission

Train selection is typically handled through JavaScript that populates hidden fields before proceeding to Step 3. The actual train selection data is embedded in the BookingS3Form submission.

---

## 7. Step 3: Passenger Information (BookingS3Form)

### 7.1 Two-Phase Submission

Step 3 requires **TWO form submissions**:

1. **Phase 1 (Check):** Validates TGo membership
2. **Phase 2 (Confirm):** Final booking submission

### 7.2 Endpoints

**Phase 1:**
```
POST https://irs.thsrc.com.tw/IMINT/?wicket:interface=:N:BookingS3Form::IFormSubmitListener
```

**Phase 2:**
```
POST https://irs.thsrc.com.tw/IMINT/?wicket:interface=:N:BookingS3Form:1:IFormSubmitListener
```

Note the difference: Phase 1 uses `::` while Phase 2 uses `:1:` in the interface pattern.

### 7.3 Form Fields

#### 7.3.1 Hidden Fields

| Field Name | URL Encoded | Value | Description |
|------------|-------------|-------|-------------|
| `BookingS3FormSP:hf:0` | `BookingS3FormSP%3Ahf%3A0` | `""` | Wicket hidden field |

#### 7.3.2 Booking Flags

| Field Name | URL Encoded | Value | Description |
|------------|-------------|-------|-------------|
| `diffOver` | `diffOver` | `1` | Difference over flag |
| `isSPromotion` | `isSPromotion` | `1` | S promotion applicable |
| `isEarlyBirdRegister` | `isEarlyBirdRegister` | `1` | Early bird registration |
| `passengerCount` | `passengerCount` | `1` - `10` | Number of passengers |
| `TgoError` | `TgoError` | `1` | TGo error flag |
| `isMustBeCard` | `isMustBeCard` | `1` | Card payment required |

#### 7.3.3 Member Action (KEY DIFFERENCE)

| Field Name | URL Encoded | Phase 1 Value | Phase 2 Value | Description |
|------------|-------------|---------------|---------------|-------------|
| `memberAct` | `memberAct` | `check` | `""` (empty) | Determines action type |

#### 7.3.4 Navigation Flags

| Field Name | URL Encoded | Value | Description |
|------------|-------------|-------|-------------|
| `isGoBackM` | `isGoBackM` | `""` | Go back flag |
| `backHome` | `backHome` | `""` | Back to home flag |

#### 7.3.5 Passenger Information

| Field Name | URL Encoded | Value | Description |
|------------|-------------|-------|-------------|
| `idInputRadio` | `idInputRadio` | `0` = 身分證<br>`1` = 護照 | ID document type |
| `dummyId` | `dummyId` | ID/Passport number | Primary ID number |
| `dummyPhone` | `dummyPhone` | Phone number | Contact phone |
| `email` | `email` | Email address | Contact email |

#### 7.3.6 TGo Membership

| Field Name | URL Encoded | Value | Description |
|------------|-------------|-------|-------------|
| `TicketMemberSystemInputPanel:TakerMemberSystemDataView:memberSystemRadioGroup` | (URL encoded) | `radio47` | TGo option selection |
| `...memberShipNumber` | (URL encoded) | ID number | TGo membership number |
| `...memberSystemShipCheckBox` | (URL encoded) | `on` | Use ID as TGo number |

#### 7.3.7 Agreement

| Field Name | URL Encoded | Value | Description |
|------------|-------------|-------|-------------|
| `agree` | `agree` | `on` | Terms agreement checkbox |

### 7.4 Example Request Body (Phase 1 - Check)

```
BookingS3FormSP%3Ahf%3A0=&
diffOver=1&
isSPromotion=1&
isEarlyBirdRegister=1&
passengerCount=1&
memberAct=check&
isGoBackM=&
backHome=&
TgoError=1&
isMustBeCard=1&
idInputRadio=0&
dummyId=F128566230&
dummyPhone=0926013083&
email=grimmq427532%40gmail.com&
TicketMemberSystemInputPanel%3ATakerMemberSystemDataView%3AmemberSystemRadioGroup=radio47&
TicketMemberSystemInputPanel%3ATakerMemberSystemDataView%3AmemberSystemRadioGroup%3AmemberShipNumber=F128566230&
TicketMemberSystemInputPanel%3ATakerMemberSystemDataView%3AmemberSystemRadioGroup%3AmemberSystemShipCheckBox=on&
agree=on
```

### 7.5 Example Request Body (Phase 2 - Confirm)

Same as Phase 1 except:
```
memberAct=
```
(empty value instead of `check`)

### 7.6 Response

Both phases return `302 Moved Temporarily` with a `Location` header:

**Phase 1 Response:**
```
HTTP/1.1 302 Moved Temporarily
Location: https://irs.thsrc.com.tw/IMINT/?wicket:interface=:5::
```

**Phase 2 Response:**
```
HTTP/1.1 302 Moved Temporarily
Location: https://irs.thsrc.com.tw/IMINT/?wicket:interface=:6::
```

---

## 8. Step 4: Booking Confirmation

### 8.1 Description

After successful Phase 2 submission, the user is redirected to the confirmation page displaying:
- Booking reference number (訂位代號)
- Trip details
- Payment deadline
- Ticket pickup instructions

### 8.2 Page Identification

The confirmation page loads `BookingS4GA.js` for Google Analytics tracking:
```
GET https://irs.thsrc.com.tw/IMINT/js/GA/BookingS4GA.js
```

### 8.3 Booking Code Format

The booking reference number (訂位代號) is typically:
- 8 alphanumeric characters
- Example: `A1B2C3D4`

---

## 9. Reference Data

### 9.1 Station Codes

| Code | Chinese Name | English Name | Code | Chinese Name | English Name |
|------|--------------|--------------|------|--------------|--------------|
| `1` | 南港 | Nangang | `7` | 台中 | Taichung |
| `2` | 台北 | Taipei | `8` | 彰化 | Changhua |
| `3` | 板橋 | Banqiao | `9` | 雲林 | Yunlin |
| `4` | 桃園 | Taoyuan | `10` | 嘉義 | Chiayi |
| `5` | 新竹 | Hsinchu | `11` | 台南 | Tainan |
| `6` | 苗栗 | Miaoli | `12` | 左營 | Zuoying |

### 9.2 Ticket Type Codes

| Code | Chinese Name | English Name | Eligibility |
|------|--------------|--------------|-------------|
| `F` | 全票 | Full Fare | Standard adult fare |
| `H` | 孩童票 | Child | Ages 6-11 |
| `W` | 愛心票 | Disabled | With disability certificate |
| `E` | 敬老票 | Senior | Ages 65+ (ROC citizens) |
| `P` | 大學生票 | University Student | With valid student ID |
| `T` | 少年票 | Teenager | Ages 12-18 |

### 9.3 Car Class Codes

| Code | Chinese Name | English Name |
|------|--------------|--------------|
| `0` | 標準車廂對號座 | Standard Car Reserved |
| `1` | 商務車廂 | Business Car |

### 9.4 Trip Type Codes

| Code | Chinese Name | English Name |
|------|--------------|--------------|
| `0` | 單程 | One-way |
| `1` | 去回程 | Round-trip |

### 9.5 Seat Preference Codes

| Code | Chinese Name | English Name |
|------|--------------|--------------|
| `0` | 無座位偏好 | No Preference |
| `1` | 靠窗優先 | Window Preferred |
| `2` | 走道優先 | Aisle Preferred |

### 9.6 ID Type Codes

| Code | Chinese Name | English Name |
|------|--------------|--------------|
| `0` | 身分證字號 | ROC ID Number |
| `1` | 護照號碼 | Passport Number |

---

## 10. HTTP Headers

### 10.1 Required Request Headers

```http
Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.7
Accept-Encoding: gzip, deflate, br, zstd
Accept-Language: en-US,en;q=0.9,zh-TW;q=0.8,zh;q=0.7
Cache-Control: max-age=0
Connection: keep-alive
Content-Type: application/x-www-form-urlencoded
Host: irs.thsrc.com.tw
Origin: https://irs.thsrc.com.tw
Referer: https://irs.thsrc.com.tw/IMINT/?wicket:interface=:N::
Sec-Fetch-Dest: document
Sec-Fetch-Mode: navigate
Sec-Fetch-Site: same-origin
Sec-Fetch-User: ?1
Upgrade-Insecure-Requests: 1
User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36
sec-ch-ua: "Google Chrome";v="143", "Chromium";v="143", "Not A(Brand";v="24"
sec-ch-ua-mobile: ?0
sec-ch-ua-platform: "Windows"
```

### 10.2 Important Header Notes

1. **Referer:** Must match the current page URL pattern
2. **Origin:** Must be `https://irs.thsrc.com.tw`
3. **User-Agent:** Should mimic a real browser
4. **Sec-Fetch-*:** Modern browser security headers (recommended)

---

## 11. Error Handling

### 11.1 Common Error Indicators in Response

| Error Text (Chinese) | English Meaning | Cause |
|---------------------|-----------------|-------|
| `驗證碼錯誤` | CAPTCHA Error | Invalid CAPTCHA |
| `已額滿` | Fully Booked | No seats available |
| `無座位` | No Seats | No matching seats |
| `系統忙碌` | System Busy | Server overload |
| `逾時` | Timeout | Session expired |
| `查無資料` | No Data Found | Invalid search criteria |

### 11.2 Detection Strategy

Check response body for error indicators:

```dart
bool hasError(String responseBody) {
  final errorPatterns = [
    '驗證碼錯誤',
    '已額滿',
    '無座位',
    '系統忙碌',
    '逾時',
    '查無資料',
  ];
  return errorPatterns.any((pattern) => responseBody.contains(pattern));
}
```

### 11.3 Empty Response Handling

An empty response body typically indicates:
- CORS blocking (in web context)
- Network timeout
- Server error

**Recommendation:** Always check `response.body.isNotEmpty` before parsing.

---

## 12. Implementation Notes for Hermes

### 12.1 Current Implementation Gap Analysis

Based on the HAR analysis, the current `thsr_api_service.dart` may need updates for:

| Area | Current | Required |
|------|---------|----------|
| Wicket Interface | Static pattern | Dynamic `:N:Form:M:` pattern |
| Step 3 Submission | Single submit | Two-phase (check + confirm) |
| Field Encoding | May vary | Strict URL encoding with `%3A` |
| Session Handling | Cookie only | Cookie + URL path JSESSIONID |

### 12.2 Recommended Implementation Flow

```dart
class ThsrBookingService {
  String? _sessionId;
  int _pageCounter = 0;

  // Step 1: Initialize session and get CAPTCHA
  Future<Uint8List> initSession() async {
    final response = await http.get(Uri.parse('$baseUrl?locale=tw'));
    _sessionId = _extractSessionId(response);
    _pageCounter = 0;
    return await _fetchCaptcha();
  }

  // Step 2: Submit search
  Future<SearchResult> submitSearch(BookingInfo info, String captcha) async {
    final response = await http.post(
      _buildWicketUrl('BookingS1Form', 1),
      body: _buildSearchBody(info, captcha),
    );
    _pageCounter++;
    return _parseSearchResult(response);
  }

  // Step 3a: Submit passenger info (check)
  Future<void> submitPassengerCheck(PassengerInfo info) async {
    await http.post(
      _buildWicketUrl('BookingS3Form', 0),
      body: _buildPassengerBody(info, memberAct: 'check'),
    );
  }

  // Step 3b: Submit passenger info (confirm)
  Future<BookingResult> submitPassengerConfirm(PassengerInfo info) async {
    final response = await http.post(
      _buildWicketUrl('BookingS3Form', 1),
      body: _buildPassengerBody(info, memberAct: ''),
    );
    return _parseBookingResult(response);
  }

  Uri _buildWicketUrl(String formName, int submitCount) {
    return Uri.parse(
      '$baseUrl;jsessionid=$_sessionId'
      '?wicket:interface=:$_pageCounter:$formName:$submitCount:IFormSubmitListener'
    );
  }
}
```

### 12.3 Critical Implementation Details

1. **URL Encoding:** Field names containing `:` must be encoded as `%3A`
2. **Session Persistence:** Maintain both cookie and URL-based session
3. **Page Counter:** Track and increment the Wicket page counter
4. **Two-Phase Step 3:** Always submit twice with different `memberAct` values
5. **Error Detection:** Check response body for Chinese error messages
6. **CAPTCHA Refresh:** Get new CAPTCHA if previous one expires

### 12.4 Bot Protection Considerations

The THSR system uses Akamai Bot Manager which sends sensor data through:
```
POST https://irs.thsrc.com.tw/1rAyly/1Ul/12Q/AWvbsw/.../
```

**Recommendations for desktop app:**
- Use native HTTP client (bypasses browser fingerprinting)
- Maintain consistent User-Agent
- Avoid rapid successive requests
- Implement reasonable delays between requests (2-5 seconds)

---

## Appendix A: Full Request Example

### A.1 Step 1 Complete Request

```http
POST /IMINT/?wicket:interface=:3:BookingS1Form:1:IFormSubmitListener HTTP/1.1
Host: irs.thsrc.com.tw
Content-Type: application/x-www-form-urlencoded
Content-Length: 792
Origin: https://irs.thsrc.com.tw
Referer: https://irs.thsrc.com.tw/IMINT/?wicket:interface=:3::
Cookie: JSESSIONID=0R4G1uPf8UwK-2cRW5lOnlFipG1YypfdWmxEHW7h.omcirsap7

BookingS1Form%3Ahf%3A0=&trainCon%3AtrainRadioGroup=0&tripCon%3Atypesoftrip=0&seatCon%3AseatRadioGroup=0&bookingMethod=radio167&selectStartStation=2&selectDestinationStation=4&toTimeInputField=2026%2F02%2F04&backTimeInputField=2026%2F02%2F04&toTimeTable=630P&toTrainIDInputField=673&backTimeTable=&backTrainIDInputField=&ticketPanel%3Arows%3A0%3AticketAmount=1F&ticketPanel%3Arows%3A1%3AticketAmount=0H&ticketPanel%3Arows%3A2%3AticketAmount=0W&ticketPanel%3Arows%3A3%3AticketAmount=0E&ticketPanel%3Arows%3A4%3AticketAmount=0P&ticketPanel%3Arows%3A5%3AticketAmount=0T&ticketTypeNum=1F%2C0H%2C0W%2C0E%2C0P%2C0T&homeCaptcha%3AsecurityCode=TRTT&SubmitButton=%E9%96%8B%E5%A7%8B%E6%9F%A5%E8%A9%A2&portalTag=false&startTimeForTeenager=2026%2F01%2F24&endTimeForTeenager=2026%2F02%2F23&isShowTeenager=1
```

### A.2 Step 3 Phase 1 Complete Request

```http
POST /IMINT/?wicket:interface=:5:BookingS3Form::IFormSubmitListener HTTP/1.1
Host: irs.thsrc.com.tw
Content-Type: application/x-www-form-urlencoded
Content-Length: 563
Origin: https://irs.thsrc.com.tw
Referer: https://irs.thsrc.com.tw/IMINT/?wicket:interface=:5::

BookingS3FormSP%3Ahf%3A0=&diffOver=1&isSPromotion=1&isEarlyBirdRegister=1&passengerCount=1&memberAct=check&isGoBackM=&backHome=&TgoError=1&isMustBeCard=1&idInputRadio=0&dummyId=F128566230&dummyPhone=0926013083&email=grimmq427532%40gmail.com&TicketMemberSystemInputPanel%3ATakerMemberSystemDataView%3AmemberSystemRadioGroup=radio47&TicketMemberSystemInputPanel%3ATakerMemberSystemDataView%3AmemberSystemRadioGroup%3AmemberShipNumber=F128566230&TicketMemberSystemInputPanel%3ATakerMemberSystemDataView%3AmemberSystemRadioGroup%3AmemberSystemShipCheckBox=on&agree=on
```

---

## Appendix B: Response Parsing

### B.1 Extracting Booking Code from Confirmation Page

The booking code can be found in the HTML response using patterns like:
- `訂位代號` followed by the code
- A specific HTML element with ID or class

### B.2 Train Selection Parsing

Train selection page contains radio buttons with attributes:
- `QueryCode` - Train number
- `QueryDeparture` - Departure time
- `QueryArrival` - Arrival time
- `QueryDepartureDate` - Date
- `QueryEstimatedTime` - Trip duration

---

**Document End**

*This analysis is based on observed network traffic and may change if THSR updates their system.*
