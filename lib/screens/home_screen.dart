import 'package:flutter/material.dart';
import '../models/booking_info.dart';
import '../models/ticket_quantities.dart';
import 'monitor_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _formKey = GlobalKey<FormState>();
  final _trainNumberController = TextEditingController();
  final _idNumberController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  final _apiKeyController = TextEditingController();

  DateTime _selectedDate = DateTime.now();
  String _fromStation = '台北';
  String _toStation = '台南';
  String _seatPreference = '標準';
  bool _useAutoCaptcha = true;  // Use OpenAI for CAPTCHA by default

  // Ticket quantities
  int _fullFareTickets = 1;
  int _childTickets = 0;
  int _disabledTickets = 0;
  int _seniorTickets = 0;
  int _studentTickets = 0;
  int _teenagerTickets = 0;

  final List<String> _stations = [
    '南港', '台北', '板橋', '桃園', '新竹', '苗栗',
    '台中', '彰化', '雲林', '嘉義', '台南', '左營'
  ];

  int get _totalTickets =>
      _fullFareTickets +
      _childTickets +
      _disabledTickets +
      _seniorTickets +
      _studentTickets +
      _teenagerTickets;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('THSR Auto Booking Helper'),
        backgroundColor: Colors.orange,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildInfoCard(),
              const SizedBox(height: 16),
              _buildStationSelector(),
              const SizedBox(height: 16),
              _buildTrainNumberField(),
              const SizedBox(height: 16),
              _buildDatePicker(),
              const SizedBox(height: 16),
              _buildSeatPreference(),
              const SizedBox(height: 16),
              _buildTicketQuantitySection(),
              const SizedBox(height: 16),
              _buildIdNumberField(),
              const SizedBox(height: 16),
              _buildPhoneField(),
              const SizedBox(height: 16),
              _buildEmailField(),
              const SizedBox(height: 16),
              _buildApiKeySection(),
              const SizedBox(height: 24),
              _buildStartButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoCard() {
    return Card(
      color: Colors.orange.shade50,
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          children: const [
            Icon(Icons.info_outline, color: Colors.orange),
            SizedBox(height: 8),
            Text(
              'This app periodically checks ticket availability for specified trains\nand automatically completes booking when tickets are found',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStationSelector() {
    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: _fromStation,
            decoration: const InputDecoration(
              labelText: 'From',
              border: OutlineInputBorder(),
            ),
            items: _stations.map((station) {
              return DropdownMenuItem(value: station, child: Text(station));
            }).toList(),
            onChanged: (value) => setState(() => _fromStation = value!),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8.0),
          child: Icon(Icons.arrow_forward),
        ),
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: _toStation,
            decoration: const InputDecoration(
              labelText: 'To',
              border: OutlineInputBorder(),
            ),
            items: _stations.map((station) {
              return DropdownMenuItem(value: station, child: Text(station));
            }).toList(),
            onChanged: (value) => setState(() => _toStation = value!),
          ),
        ),
      ],
    );
  }

  Widget _buildTrainNumberField() {
    return TextFormField(
      controller: _trainNumberController,
      decoration: const InputDecoration(
        labelText: 'Train Number',
        hintText: 'e.g., 123',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.train),
      ),
      keyboardType: TextInputType.number,
      validator: (value) {
        if (value == null || value.isEmpty) {
          return 'Please enter train number';
        }
        return null;
      },
    );
  }

  Widget _buildDatePicker() {
    return InkWell(
      onTap: _selectDate,
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Travel Date',
          border: OutlineInputBorder(),
          prefixIcon: Icon(Icons.calendar_today),
        ),
        child: Text(
          '${_selectedDate.year}/${_selectedDate.month}/${_selectedDate.day}',
          style: const TextStyle(fontSize: 16),
        ),
      ),
    );
  }

  Widget _buildSeatPreference() {
    return DropdownButtonFormField<String>(
      initialValue: _seatPreference,
      decoration: const InputDecoration(
        labelText: 'Seat Preference',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.airline_seat_recline_normal),
      ),
      items: const [
        DropdownMenuItem(value: '標準', child: Text('Standard')),
        DropdownMenuItem(value: '商務', child: Text('Business')),
      ],
      onChanged: (value) => setState(() => _seatPreference = value!),
    );
  }

  Widget _buildTicketQuantitySection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Ticket Quantities',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Total: $_totalTickets/10',
                  style: TextStyle(
                    color: _totalTickets > 10 || _totalTickets < 1
                        ? Colors.red
                        : Colors.grey,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildTicketCounter('Full Fare', _fullFareTickets, (v) {
              setState(() => _fullFareTickets = v);
            }),
            _buildTicketCounter('Child (6-11)', _childTickets, (v) {
              setState(() => _childTickets = v);
            }),
            _buildTicketCounter('Disabled', _disabledTickets, (v) {
              setState(() => _disabledTickets = v);
            }),
            _buildTicketCounter('Senior (65+)', _seniorTickets, (v) {
              setState(() => _seniorTickets = v);
            }),
            _buildTicketCounter('Student', _studentTickets, (v) {
              setState(() => _studentTickets = v);
            }),
            _buildTicketCounter('Teenager (12-17)', _teenagerTickets, (v) {
              setState(() => _teenagerTickets = v);
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildTicketCounter(String label, int value, ValueChanged<int> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: value > 0 ? () => onChanged(value - 1) : null,
                iconSize: 24,
                constraints: const BoxConstraints(),
                padding: const EdgeInsets.all(4),
              ),
              SizedBox(
                width: 30,
                child: Text(
                  '$value',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: _totalTickets < 10 ? () => onChanged(value + 1) : null,
                iconSize: 24,
                constraints: const BoxConstraints(),
                padding: const EdgeInsets.all(4),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildIdNumberField() {
    return TextFormField(
      controller: _idNumberController,
      decoration: const InputDecoration(
        labelText: 'ID Number',
        hintText: 'e.g., A123456789',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.person),
      ),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return 'Please enter ID number';
        }
        if (!RegExp(r'^[A-Z][12]\d{8}$').hasMatch(value.toUpperCase())) {
          return 'Invalid ID number format';
        }
        return null;
      },
    );
  }

  Widget _buildPhoneField() {
    return TextFormField(
      controller: _phoneController,
      decoration: const InputDecoration(
        labelText: 'Phone Number (Optional)',
        hintText: 'e.g., 0912345678',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.phone),
      ),
      keyboardType: TextInputType.phone,
      validator: (value) {
        if (value != null && value.isNotEmpty) {
          if (!RegExp(r'^09\d{8}$').hasMatch(value)) {
            return 'Invalid phone number format (09XXXXXXXX)';
          }
        }
        return null;
      },
    );
  }

  Widget _buildEmailField() {
    return TextFormField(
      controller: _emailController,
      decoration: const InputDecoration(
        labelText: 'Email (Optional)',
        hintText: 'e.g., user@example.com',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.email),
      ),
      keyboardType: TextInputType.emailAddress,
      validator: (value) {
        if (value != null && value.isNotEmpty) {
          if (!RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$').hasMatch(value)) {
            return 'Invalid email format';
          }
        }
        return null;
      },
    );
  }

  Widget _buildApiKeySection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Auto CAPTCHA (OpenAI)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Switch(
                  value: _useAutoCaptcha,
                  onChanged: (value) => setState(() => _useAutoCaptcha = value),
                  activeColor: Colors.orange,
                ),
              ],
            ),
            if (_useAutoCaptcha) ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _apiKeyController,
                decoration: const InputDecoration(
                  labelText: 'OpenAI API Key',
                  hintText: 'sk-...',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.key),
                ),
                obscureText: true,
                validator: (value) {
                  if (_useAutoCaptcha && (value == null || value.isEmpty)) {
                    return 'API key required for auto CAPTCHA';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Using o3-mini model for CAPTCHA recognition',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStartButton() {
    return ElevatedButton(
      onPressed: _startMonitoring,
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.orange,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      child: const Text(
        'Start Monitoring and Auto-Booking',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
      ),
    );
  }

  Future<void> _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 28)),
    );
    if (picked != null && picked != _selectedDate) {
      setState(() => _selectedDate = picked);
    }
  }

  void _startMonitoring() {
    if (_formKey.currentState!.validate()) {
      // Validate ticket count
      if (_totalTickets < 1 || _totalTickets > 10) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Total tickets must be between 1 and 10'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      final ticketQuantities = TicketQuantities(
        fullFare: _fullFareTickets,
        child: _childTickets,
        disabled: _disabledTickets,
        senior: _seniorTickets,
        student: _studentTickets,
        teenager: _teenagerTickets,
      );

      final bookingInfo = BookingInfo(
        trainNumber: _trainNumberController.text,
        travelDate: _selectedDate,
        idNumber: _idNumberController.text.toUpperCase(),
        fromStation: _fromStation,
        toStation: _toStation,
        seatPreference: _seatPreference,
        phone: _phoneController.text.isNotEmpty ? _phoneController.text : null,
        email: _emailController.text.isNotEmpty ? _emailController.text : null,
        ticketQuantities: ticketQuantities,
      );

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => MonitorScreen(
            bookingInfo: bookingInfo,
            useAutoCaptcha: _useAutoCaptcha,
            openAiApiKey: _apiKeyController.text,
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _trainNumberController.dispose();
    _idNumberController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }
}
