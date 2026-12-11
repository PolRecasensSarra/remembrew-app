import 'package:flutter/material.dart';

import '../../data/auth/auth_service.dart';

typedef Passwords = ({String current, String next});

/// Asks for the current password, and with [askNew] for a new one (twice).
/// Returns null when cancelled.
class PasswordDialog extends StatefulWidget {
  const PasswordDialog({super.key, required this.title, this.askNew = false});

  final String title;
  final bool askNew;

  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  void _done() {
    String? error;
    if (_current.text.isEmpty) {
      error = 'Type your password.';
    } else if (widget.askNew && _next.text.length < minPasswordLength) {
      error = AuthProblem.weakPassword.message;
    } else if (widget.askNew && _next.text != _repeat.text) {
      error = "The new passwords don't match.";
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, (current: _current.text, next: _next.text));
  }

  Widget _field(TextEditingController controller, String label) => TextField(
        controller: controller,
        obscureText: true,
        decoration: InputDecoration(labelText: label),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _field(_current, widget.askNew ? 'Current password' : 'Password'),
          if (widget.askNew) ...[
            _field(_next, 'New password'),
            _field(_repeat, 'Repeat new password'),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _done, child: const Text('Continue')),
      ],
    );
  }
}
