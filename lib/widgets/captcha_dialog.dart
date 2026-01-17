import 'package:flutter/material.dart';
import 'dart:typed_data';

/// CAPTCHA input dialog
class CaptchaDialog extends StatefulWidget {
  final Uint8List captchaImage;

  const CaptchaDialog({super.key, required this.captchaImage});

  @override
  State<CaptchaDialog> createState() => _CaptchaDialogState();
}

class _CaptchaDialogState extends State<CaptchaDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Please Enter CAPTCHA'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Display CAPTCHA image
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Image.memory(
              widget.captchaImage,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: 16),
          // CAPTCHA input field
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 4,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              letterSpacing: 8,
            ),
            decoration: const InputDecoration(
              hintText: 'Enter CAPTCHA',
              counterText: '',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (value) {
              if (value.length == 4) {
                Navigator.of(context).pop(value);
              }
            },
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () {
            final text = _controller.text.trim();
            if (text.length == 4) {
              Navigator.of(context).pop(text);
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Please enter 4-digit CAPTCHA')),
              );
            }
          },
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}
