import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/booking_info.dart';
import '../models/booking_status.dart';
import '../services/booking_service.dart';
import '../services/monitor_retry_policy.dart';

/// Monitor screen for tracking booking progress.
/// Uses browser automation with automatic CAPTCHA recognition.
class MonitorScreen extends StatefulWidget {
  final BookingInfo bookingInfo;
  final MonitorRetryPolicy retryPolicy;

  const MonitorScreen({
    super.key,
    required this.bookingInfo,
    this.retryPolicy = const MonitorRetryPolicy(),
  });

  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen> {
  late BookingService _bookingService;

  @override
  void initState() {
    super.initState();

    // Create booking service (uses browser automation with OpenAI CAPTCHA)
    _bookingService = BookingService(retryPolicy: widget.retryPolicy);

    // Start monitoring
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bookingService.startMonitoring(widget.bookingInfo);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider.value(
      value: _bookingService,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          final shouldPop = await _onWillPop();
          if (shouldPop && context.mounted) {
            Navigator.of(context).pop();
          }
        },
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Monitoring Booking'),
            backgroundColor: Colors.orange,
          ),
          body: Consumer<BookingService>(
            builder: (context, service, child) {
              return Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildBookingInfoCard(),
                    const SizedBox(height: 16),
                    _buildStatusCard(service.status),
                    const SizedBox(height: 16),
                    _buildStatistics(service.status),
                    const Spacer(),
                    _buildActionButton(service),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBookingInfoCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Booking Information',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const Divider(),
            _buildInfoRow('Train', widget.bookingInfo.trainNumber),
            _buildInfoRow('Date', _formatDate(widget.bookingInfo.travelDate)),
            _buildInfoRow(
              'Route',
              '${widget.bookingInfo.fromStation} → ${widget.bookingInfo.toStation}',
            ),
            _buildInfoRow('Seat', widget.bookingInfo.seatPreference),
            _buildInfoRow(
              'Retry',
              '${widget.retryPolicy.normalInterval.inSeconds}s '
                  '±${widget.retryPolicy.retryVariance.inSeconds}s · '
                  'CAPTCHA ${widget.retryPolicy.maxConsecutiveCaptchaFailures} · '
                  'Network ${widget.retryPolicy.maxConsecutiveTransientFailures}',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusCard(BookingStatus status) {
    return Card(
      color: _getStatusColor(status.state),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Icon(_getStatusIcon(status.state), size: 48, color: Colors.white),
            const SizedBox(height: 12),
            Text(
              _getStatusTitle(status.state),
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              status.message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, color: Colors.white),
            ),
            if (status.bookingCode != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Booking Code: ${status.bookingCode}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStatistics(BookingStatus status) {
    return Row(
      children: [
        Expanded(
          child: _buildStatCard(
            'Attempts',
            status.checkCount.toString(),
            Icons.refresh,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildStatCard(
            'Last Check',
            status.lastCheckTime != null
                ? _formatTime(status.lastCheckTime!)
                : '--:--',
            Icons.access_time,
          ),
        ),
      ],
    );
  }

  Widget _buildStatCard(String label, String value, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Icon(icon, color: Colors.orange),
            const SizedBox(height: 8),
            Text(
              value,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButton(BookingService service) {
    if (service.status.state == BookingState.success) {
      return ElevatedButton(
        onPressed: () async {
          final acknowledged = await service.acknowledgeOutcome();
          if (acknowledged && mounted) Navigator.pop(context);
        },
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.green,
          padding: const EdgeInsets.symmetric(vertical: 16),
        ),
        child: const Text('Done', style: TextStyle(fontSize: 18)),
      );
    }

    if (service.status.state == BookingState.needsAttention) {
      if (!service.hasOutcomeToAcknowledge) {
        return ElevatedButton(
          onPressed: () => Navigator.pop(context),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.amber.shade800,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: const Text('Back', style: TextStyle(fontSize: 18)),
        );
      }

      return ElevatedButton(
        onPressed: () => _acknowledgeUncertainOutcome(service),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.amber.shade800,
          padding: const EdgeInsets.symmetric(vertical: 16),
        ),
        child: const Text('I Checked THSR', style: TextStyle(fontSize: 18)),
      );
    }

    if (service.status.state == BookingState.failed) {
      return ElevatedButton(
        onPressed: () => Navigator.pop(context),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.red,
          padding: const EdgeInsets.symmetric(vertical: 16),
        ),
        child: const Text('Back', style: TextStyle(fontSize: 18)),
      );
    }

    return ElevatedButton(
      onPressed: () => _stopMonitoring(service),
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.grey.shade700,
        padding: const EdgeInsets.symmetric(vertical: 16),
      ),
      child: const Text('Stop Monitoring', style: TextStyle(fontSize: 18)),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        children: [
          SizedBox(
            width: 60,
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade700,
              ),
            ),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 16))),
        ],
      ),
    );
  }

  Color _getStatusColor(BookingState state) {
    switch (state) {
      case BookingState.idle:
        return Colors.grey;
      case BookingState.monitoring:
        return Colors.blue;
      case BookingState.ticketFound:
        return Colors.orange;
      case BookingState.booking:
        return Colors.deepOrange;
      case BookingState.success:
        return Colors.green;
      case BookingState.needsAttention:
        return Colors.amber.shade800;
      case BookingState.failed:
        return Colors.red;
    }
  }

  IconData _getStatusIcon(BookingState state) {
    switch (state) {
      case BookingState.idle:
        return Icons.pause_circle_outline;
      case BookingState.monitoring:
        return Icons.radar;
      case BookingState.ticketFound:
        return Icons.confirmation_number;
      case BookingState.booking:
        return Icons.shopping_cart;
      case BookingState.success:
        return Icons.check_circle;
      case BookingState.needsAttention:
        return Icons.priority_high;
      case BookingState.failed:
        return Icons.error;
    }
  }

  String _getStatusTitle(BookingState state) {
    switch (state) {
      case BookingState.idle:
        return 'Idle';
      case BookingState.monitoring:
        return 'Monitoring';
      case BookingState.ticketFound:
        return 'Tickets Found';
      case BookingState.booking:
        return 'Booking';
      case BookingState.success:
        return 'Booking Successful';
      case BookingState.needsAttention:
        return 'Manual Check Required';
      case BookingState.failed:
        return 'Booking Failed';
    }
  }

  String _formatDate(DateTime date) {
    return '${date.year}/${date.month}/${date.day}';
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  Future<bool> _onWillPop() async {
    if (_bookingService.isRunning) {
      final shouldStop = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Confirm Exit'),
          content: const Text(
            'Monitoring is in progress. Are you sure you want to stop and exit?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );

      if (shouldStop == true) {
        _bookingService.stopMonitoring();
        return true;
      }
      return false;
    }
    return true;
  }

  void _stopMonitoring(BookingService service) async {
    final shouldStop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm Stop'),
        content: const Text('Are you sure you want to stop monitoring?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

    if (shouldStop == true) {
      service.stopMonitoring();
      if (mounted) Navigator.pop(context);
    }
  }

  Future<void> _acknowledgeUncertainOutcome(BookingService service) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear Safety Lock?'),
        content: const Text(
          'Only continue after checking your booking records on the official THSR website. '
          'Clearing the lock allows this trip to be submitted again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('I Checked'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final acknowledged = await service.acknowledgeOutcome();
      if (acknowledged && mounted) Navigator.pop(context);
    }
  }

  @override
  void dispose() {
    _bookingService.stopMonitoring();
    _bookingService.dispose();
    super.dispose();
  }
}
