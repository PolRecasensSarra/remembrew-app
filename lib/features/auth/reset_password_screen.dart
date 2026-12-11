import 'package:flutter/material.dart';

import '../../data/auth/auth_service.dart';
import 'auth_widgets.dart';

/// «Reset your password»: asks for the email, then says the same thing
/// whether or not an account exists.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({
    super.key,
    required this.auth,
    this.initialEmail = '',
  });

  final AuthService auth;
  final String initialEmail;

  /// What is shown after sending, the same for every address.
  static String sentMessage(String email) =>
      "If an account exists for $email, we've sent a link. "
      'Check your inbox and your spam folder.';

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  late final _email = TextEditingController(text: widget.initialEmail);
  var _busy = false;
  String? _sentTo;
  String? _error;
  String? _emailError;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send([String? again]) async {
    if (_busy) return;
    final email = again ?? _email.text.trim();
    if (email.isEmpty ||
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      setState(() {
        _emailError = email.isEmpty
            ? 'Type your email.'
            : AuthProblem.invalidEmail.message;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _emailError = null;
    });
    try {
      await widget.auth.sendPasswordReset(email);
      if (mounted) setState(() => _sentTo = email);
    } on AuthFailure catch (e) {
      if (mounted && e.problem != AuthProblem.cancelled) {
        setState(() => _error = e.problem.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sentTo = _sentTo;
    return AuthPage(
      topPadding: 8,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        leading: BackButton(onPressed: () => Navigator.of(context).maybePop()),
      ),
      children: [
        const Text(
          'Reset your password',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 24,
            height: 32 / 24,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          "Enter the email you signed up with and we'll send you a link to "
          'choose a new password.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 24),
        if (_error != null) ...[
          AuthBanner.error(_error!),
          const SizedBox(height: 16),
        ],
        if (sentTo != null) ...[
          AuthBanner.info(
            ResetPasswordScreen.sentMessage(sentTo),
            icon: Icons.mail_outline,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
            style: FilledButton.styleFrom(
              minimumSize: authButtonSize,
              shape: authButtonShape,
            ),
            child: const Text('Back to sign in'),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: _busy ? null : () => _send(sentTo),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: _busy
                  ? const ButtonSpinner()
                  : const Text("Didn't get it? Send again"),
            ),
          ),
        ] else ...[
          AuthField(
            label: 'Email',
            fieldKey: const ValueKey('ResetEmail'),
            controller: _email,
            enabled: !_busy,
            errorText: _emailError,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.email],
            onSubmitted: (_) => _send(),
            onChanged: (_) {
              if (_emailError != null) setState(() => _emailError = null);
            },
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _send,
            style: FilledButton.styleFrom(
              minimumSize: authButtonSize,
              shape: authButtonShape,
            ),
            child: _busy
                ? const ButtonSpinner()
                : const Text('Send reset link'),
          ),
        ],
      ],
    );
  }
}
