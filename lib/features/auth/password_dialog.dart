import 'package:flutter/material.dart';

import '../../data/auth/auth_service.dart';
import '../../l10n/l10n.dart';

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
      error = l10n.typePassword;
    } else if (widget.askNew && _next.text.length < minPasswordLength) {
      error = AuthProblem.weakPassword.message;
    } else if (widget.askNew && _next.text != _repeat.text) {
      error = l10n.passwordsDontMatch;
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
          _field(_current, widget.askNew ? l10n.currentPassword : l10n.password),
          if (widget.askNew) ...[
            _field(_next, l10n.newPassword),
            _field(_repeat, l10n.repeatPassword),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.cancel)),
        FilledButton(onPressed: _done, child: Text(l10n.continueAction)),
      ],
    );
  }
}
