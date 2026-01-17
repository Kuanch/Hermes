# THSR Auto Booking Helper

A Flutter-based iOS application that automatically monitors Taiwan High Speed Rail (THSR) ticket availability and completes booking when tickets become available.

## Features

- 🔍 **Automatic Monitoring**: Continuously checks ticket availability for specified train numbers
- 🎫 **Auto-Booking**: Automatically completes booking when tickets are found
- 🔐 **CAPTCHA Support**: Flexible CAPTCHA recognition system with manual input
- 📱 **iOS Native**: Built with Flutter for iOS devices
- 💡 **Real-time Status**: Live monitoring status and booking progress updates

## How It Works

1. User specifies train details (train number, date, stations, ID number)
2. App monitors ticket availability every 5 seconds
3. When CAPTCHA appears, user manually enters the code
4. When tickets are found, app automatically completes the booking
5. Returns booking confirmation code

**Note**: This app only handles the booking process. Payment must be completed separately at convenience stores or THSR stations.

## Prerequisites

### Required
- **Flutter SDK**: Version 3.9.2 or higher
- **macOS**: For iOS development
- **Xcode**: Required for iOS Simulator or device deployment

### Optional
- **Physical iOS Device**: For real device testing
- **Apple Developer Account**: For deploying to physical devices

## Installation

### 1. Clone or Navigate to Project

```bash
cd /Users/guan/thsr_ticket_helper
```

### 2. Install Dependencies

```bash
flutter pub get
```

### 3. Check Flutter Environment

```bash
flutter doctor
```

Ensure all required components are installed. You may need to:
- Install Xcode from the App Store
- Run `sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer`
- Accept Xcode license: `sudo xcodebuild -license accept`
- Install CocoaPods: `sudo gem install cocoapods`

## Running the App

### Option 1: iOS Simulator (Recommended)

1. **Open iOS Simulator** (requires Xcode):
   ```bash
   open -a Simulator
   ```

2. **Run the app**:
   ```bash
   flutter run
   ```

### Option 2: Physical iOS Device

1. **Connect your iPhone/iPad** via USB
2. **Trust the computer** on your device
3. **Run with device**:
   ```bash
   flutter run
   ```

### Option 3: Web Browser (Testing Only)

```bash
flutter run -d chrome
```

**Note**: Web version has limitations with HTTP requests due to CORS policies.

### Option 4: macOS Desktop (Requires Xcode)

```bash
flutter run -d macos
```

## Usage

### 1. Launch the App

Start the app using one of the methods above.

### 2. Enter Booking Details

- **Train Number**: e.g., "123" or "853"
- **From/To Stations**: Select departure and arrival stations
- **Travel Date**: Choose your travel date (within 28 days)
- **Seat Preference**: Standard or Business class
- **ID Number**: Taiwan ID format (e.g., A123456789)

### 3. Start Monitoring

Tap "Start Monitoring and Auto-Booking" to begin.

### 4. Enter CAPTCHA

When prompted, enter the 4-digit CAPTCHA code displayed in the dialog.

### 5. Wait for Booking

The app will:
- Check ticket availability every 5 seconds
- Display real-time status updates
- Automatically complete booking when tickets are found
- Show your booking confirmation code

### 6. Complete Payment

After receiving your booking code:
1. Note down the 8-digit booking code
2. Pay at any convenience store or THSR station within the deadline
3. Pick up your tickets

## Project Structure

```
lib/
├── main.dart                          # App entry point
├── models/
│   ├── booking_info.dart             # Booking information model
│   └── booking_status.dart           # Booking state management
├── services/
│   ├── captcha_service.dart          # CAPTCHA recognition interfaces
│   ├── thsr_api_service.dart         # THSR API integration
│   └── booking_service.dart          # Booking logic and monitoring
├── screens/
│   ├── home_screen.dart              # Main booking form
│   └── monitor_screen.dart           # Monitoring and status display
└── widgets/
    └── captcha_dialog.dart           # CAPTCHA input dialog
```

## Configuration

### Check Interval

Default monitoring interval is 5 seconds. To modify:

```dart
// In lib/services/booking_service.dart
int _checkInterval = 5; // Change to desired seconds
```

### CAPTCHA Recognition

The app currently uses **manual input**. Future implementations can integrate:

- **GPT Vision API**: Automatic CAPTCHA recognition using AI
- **OCR Services**: Local or cloud-based OCR

To implement, modify the `CaptchaService` in `lib/services/captcha_service.dart`.

## API Documentation

Full API analysis and implementation details are available in:
- `THSR_API_ANALYSIS.md` - Complete THSR API reverse engineering documentation

## Station Codes

| Station | Code | Station | Code |
|---------|------|---------|------|
| 南港 (Nangang) | 1 | 台中 (Taichung) | 7 |
| 台北 (Taipei) | 2 | 彰化 (Changhua) | 8 |
| 板橋 (Banqiao) | 3 | 雲林 (Yunlin) | 9 |
| 桃園 (Taoyuan) | 4 | 嘉義 (Chiayi) | 10 |
| 新竹 (Hsinchu) | 5 | 台南 (Tainan) | 11 |
| 苗栗 (Miaoli) | 6 | 左營 (Zuoying) | 12 |

## Troubleshooting

### "Xcode not found" Error

**Problem**: `xcrun: error: unable to find utility "xcodebuild"`

**Solution**:
```bash
# Install Xcode from App Store, then:
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -license accept
```

### No Devices Available

**Problem**: `No devices found`

**Solution**:
```bash
# Open iOS Simulator
open -a Simulator

# Or connect a physical iOS device via USB
```

### CAPTCHA Recognition Failed

**Problem**: Cannot recognize CAPTCHA code

**Solution**:
- Ensure you enter exactly 4 characters
- Try refreshing by canceling and retrying
- Characters may be case-sensitive

### Booking Failed

**Problem**: Booking completed but no code received

**Solution**:
- Check network connection
- Verify ID number format (must be valid Taiwan ID)
- Ensure ticket is still available
- Check THSR website for any service disruptions

### Session Expired

**Problem**: "Session expired" or "Invalid session" errors

**Solution**:
- Stop monitoring and restart
- App automatically reinitializes session on restart

## Development

### Building for Production

#### iOS (Release Mode)

```bash
flutter build ios --release
```

Then open `ios/Runner.xcworkspace` in Xcode to archive and distribute.

#### macOS (Release Mode)

```bash
flutter build macos --release
```

### Running Tests

```bash
flutter test
```

## Dependencies

- `flutter`: SDK
- `provider`: ^6.0.0 - State management
- `http`: ^1.0.0 - HTTP client
- `html`: ^0.15.0 - HTML parsing

See `pubspec.yaml` for complete dependency list.

## Legal Disclaimer

This application is for **educational and personal use only**. Users are responsible for:
- Complying with THSR terms of service
- Using the app ethically and responsibly
- Not overloading THSR servers with excessive requests
- Paying for booked tickets within the specified timeframe

**The developers are not responsible for**:
- Failed bookings or missed tickets
- Account suspensions by THSR
- Any financial losses
- Changes to THSR API or booking system

## Known Limitations

- Manual CAPTCHA input required (automatic recognition not yet implemented)
- iOS/macOS only (Android support can be added)
- Requires stable network connection
- 5-second polling interval (not real-time)
- Single train monitoring at a time

## Future Enhancements

- [ ] GPT Vision API integration for automatic CAPTCHA recognition
- [ ] OCR-based CAPTCHA recognition
- [ ] Multi-train monitoring
- [ ] Push notifications for booking success
- [ ] Booking history
- [ ] Dynamic interval adjustment
- [ ] Android support
- [ ] Ticket payment integration

## Contributing

This is a personal project. Feel free to fork and modify for your own use.

## Support

For issues or questions:
1. Check `THSR_API_ANALYSIS.md` for API details
2. Review troubleshooting section above
3. Check Flutter documentation: https://flutter.dev/docs

## Version History

- **v1.0.0** (2025-10-05)
  - Initial release
  - Basic booking automation
  - Manual CAPTCHA input
  - iOS support

## License

This project is provided as-is for educational purposes.

---

**Built with ❤️ using Flutter**
