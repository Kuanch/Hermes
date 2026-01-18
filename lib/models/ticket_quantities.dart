/// Represents the quantity of each ticket type for THSR booking.
class TicketQuantities {
  final int fullFare;   // F - Full fare ticket
  final int child;      // H - Child ticket (6-11 years)
  final int disabled;   // W - Disabled ticket
  final int senior;     // E - Senior ticket (65+)
  final int student;    // P - University student ticket
  final int teenager;   // T - Teenager ticket (12-17 years)

  const TicketQuantities({
    this.fullFare = 1,
    this.child = 0,
    this.disabled = 0,
    this.senior = 0,
    this.student = 0,
    this.teenager = 0,
  });

  /// Total number of tickets
  int get total => fullFare + child + disabled + senior + student + teenager;

  /// Validate ticket quantities (1-10 total)
  bool get isValid => total >= 1 && total <= 10;

  /// Convert to form data format for API submission
  Map<String, String> toFormData() {
    return {
      'ticketPanel:rows:0:ticketAmount': '${fullFare}F',
      'ticketPanel:rows:1:ticketAmount': '${child}H',
      'ticketPanel:rows:2:ticketAmount': '${disabled}W',
      'ticketPanel:rows:3:ticketAmount': '${senior}E',
      'ticketPanel:rows:4:ticketAmount': '${student}P',
      'ticketPanel:rows:5:ticketAmount': '${teenager}T',
    };
  }

  /// Get ticketTypeNum string for API (e.g., "1F,0H,0W,0E,0P,0T")
  String get ticketTypeNum =>
      '${fullFare}F,${child}H,${disabled}W,${senior}E,${student}P,${teenager}T';

  Map<String, dynamic> toJson() => {
        'fullFare': fullFare,
        'child': child,
        'disabled': disabled,
        'senior': senior,
        'student': student,
        'teenager': teenager,
      };

  factory TicketQuantities.fromJson(Map<String, dynamic> json) =>
      TicketQuantities(
        fullFare: json['fullFare'] ?? 1,
        child: json['child'] ?? 0,
        disabled: json['disabled'] ?? 0,
        senior: json['senior'] ?? 0,
        student: json['student'] ?? 0,
        teenager: json['teenager'] ?? 0,
      );

  TicketQuantities copyWith({
    int? fullFare,
    int? child,
    int? disabled,
    int? senior,
    int? student,
    int? teenager,
  }) {
    return TicketQuantities(
      fullFare: fullFare ?? this.fullFare,
      child: child ?? this.child,
      disabled: disabled ?? this.disabled,
      senior: senior ?? this.senior,
      student: student ?? this.student,
      teenager: teenager ?? this.teenager,
    );
  }
}
