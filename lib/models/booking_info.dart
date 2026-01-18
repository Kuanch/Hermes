import 'ticket_quantities.dart';

/// Search method for THSR booking
enum SearchMethod {
  byTime,   // radio16X - Search by departure time
  byTrain,  // radio17X - Search by specific train number
}

/// Seat position preference
enum SeatPosition {
  noPreference,  // No specific preference
  window,        // Window seat
  aisle,         // Aisle seat
}

class BookingInfo {
  final String trainNumber;           // Train number
  final DateTime travelDate;          // Travel date
  final String idNumber;              // ID number
  final String fromStation;           // Departure station
  final String toStation;             // Arrival station
  final String seatPreference;        // Seat class (Standard/Business)
  final String? phone;                // Phone number (for booking confirmation)
  final String? email;                // Email (for booking confirmation)
  final SearchMethod searchMethod;    // Search by time or train number
  final TicketQuantities ticketQuantities;  // Ticket quantities by type
  final SeatPosition seatPosition;    // Seat position preference

  BookingInfo({
    required this.trainNumber,
    required this.travelDate,
    required this.idNumber,
    required this.fromStation,
    required this.toStation,
    this.seatPreference = '標準',
    this.phone,
    this.email,
    this.searchMethod = SearchMethod.byTrain,
    this.ticketQuantities = const TicketQuantities(),
    this.seatPosition = SeatPosition.noPreference,
  });

  /// Get booking method radio value for API
  String get bookingMethodValue {
    return searchMethod == SearchMethod.byTime ? 'radio16X' : 'radio17X';
  }

  Map<String, dynamic> toJson() => {
        'trainNumber': trainNumber,
        'travelDate': travelDate.toIso8601String(),
        'idNumber': idNumber,
        'fromStation': fromStation,
        'toStation': toStation,
        'seatPreference': seatPreference,
        'phone': phone,
        'email': email,
        'searchMethod': searchMethod.name,
        'ticketQuantities': ticketQuantities.toJson(),
        'seatPosition': seatPosition.name,
      };

  factory BookingInfo.fromJson(Map<String, dynamic> json) => BookingInfo(
        trainNumber: json['trainNumber'],
        travelDate: DateTime.parse(json['travelDate']),
        idNumber: json['idNumber'],
        fromStation: json['fromStation'],
        toStation: json['toStation'],
        seatPreference: json['seatPreference'] ?? '標準',
        phone: json['phone'],
        email: json['email'],
        searchMethod: json['searchMethod'] != null
            ? SearchMethod.values.byName(json['searchMethod'])
            : SearchMethod.byTrain,
        ticketQuantities: json['ticketQuantities'] != null
            ? TicketQuantities.fromJson(json['ticketQuantities'])
            : const TicketQuantities(),
        seatPosition: json['seatPosition'] != null
            ? SeatPosition.values.byName(json['seatPosition'])
            : SeatPosition.noPreference,
      );

  BookingInfo copyWith({
    String? trainNumber,
    DateTime? travelDate,
    String? idNumber,
    String? fromStation,
    String? toStation,
    String? seatPreference,
    String? phone,
    String? email,
    SearchMethod? searchMethod,
    TicketQuantities? ticketQuantities,
    SeatPosition? seatPosition,
  }) {
    return BookingInfo(
      trainNumber: trainNumber ?? this.trainNumber,
      travelDate: travelDate ?? this.travelDate,
      idNumber: idNumber ?? this.idNumber,
      fromStation: fromStation ?? this.fromStation,
      toStation: toStation ?? this.toStation,
      seatPreference: seatPreference ?? this.seatPreference,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      searchMethod: searchMethod ?? this.searchMethod,
      ticketQuantities: ticketQuantities ?? this.ticketQuantities,
      seatPosition: seatPosition ?? this.seatPosition,
    );
  }
}
