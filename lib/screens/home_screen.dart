import 'package:flutter/material.dart';
import '../models/booking_info.dart';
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

  DateTime _selectedDate = DateTime.now();
  String _fromStation = '台北';
  String _toStation = '台南';
  String _seatPreference = '標準';

  final List<String> _stations = [
    '南港', '台北', '板橋', '桃園', '新竹', '苗栗',
    '台中', '彰化', '雲林', '嘉義', '台南', '左營'
  ];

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
              _buildIdNumberField(),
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
        if (!RegExp(r'^[A-Z][12]\d{8}$').hasMatch(value)) {
          return 'Invalid ID number format';
        }
        return null;
      },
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
      final bookingInfo = BookingInfo(
        trainNumber: _trainNumberController.text,
        travelDate: _selectedDate,
        idNumber: _idNumberController.text.toUpperCase(),
        fromStation: _fromStation,
        toStation: _toStation,
        seatPreference: _seatPreference,
      );

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => MonitorScreen(bookingInfo: bookingInfo),
        ),
      );
    }
  }

  @override
  void dispose() {
    _trainNumberController.dispose();
    _idNumberController.dispose();
    super.dispose();
  }
}
