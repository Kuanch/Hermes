import 'package:flutter/material.dart';
import 'screens/home_screen.dart';

void main() {
  runApp(const ThsrTicketHelperApp());
}

class ThsrTicketHelperApp extends StatelessWidget {
  const ThsrTicketHelperApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'THSR Auto Booking Helper',
      theme: ThemeData(
        primarySwatch: Colors.orange,
        useMaterial3: true,
      ),
      home: const HomeScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}
