class BookingInfo {
  final String trainNumber;      // Train number
  final DateTime travelDate;     // Travel date
  final String idNumber;         // ID number
  final String fromStation;      // Departure station
  final String toStation;        // Arrival station
  final String seatPreference;   // Seat preference (Standard/Business)

  BookingInfo({
    required this.trainNumber,
    required this.travelDate,
    required this.idNumber,
    required this.fromStation,
    required this.toStation,
    this.seatPreference = '標準',
  });

  Map<String, dynamic> toJson() => {
    'trainNumber': trainNumber,
    'travelDate': travelDate.toIso8601String(),
    'idNumber': idNumber,
    'fromStation': fromStation,
    'toStation': toStation,
    'seatPreference': seatPreference,
  };

  factory BookingInfo.fromJson(Map<String, dynamic> json) => BookingInfo(
    trainNumber: json['trainNumber'],
    travelDate: DateTime.parse(json['travelDate']),
    idNumber: json['idNumber'],
    fromStation: json['fromStation'],
    toStation: json['toStation'],
    seatPreference: json['seatPreference'] ?? '標準',
  );
}
