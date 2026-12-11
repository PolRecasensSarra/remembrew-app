import 'package:flutter/material.dart';

import '../../data/auth/auth_service.dart';
import 'auth_widgets.dart';
import 'google_logo.dart';
import 'reset_password_screen.dart';

/// The only screen without a session: sign in or create an account.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.auth, this.notice});

  final AuthService auth;

  /// Something that happened to the last session ("Account deleted.").
  final String? notice;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

/// Which button was pressed, to show the spinner on that one.
enum _Busy { none, submit, google }

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  var _creating = false;
  var _busy = _Busy.none;
  String? _error;
  String? _info;
  String? _emailError;
  String? _passwordError;

  bool get _working => _busy != _Busy.none;

  @override
  void initState() {
    super.initState();
    _info = widget.notice;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(_Busy button, Future<void> Function() action) async {
    setState(() {
      _busy = button;
      _error = null;
      _info = null;
    });
    try {
      await action();
    } on AuthFailure catch (e) {
      if (mounted && e.problem != AuthProblem.cancelled) {
        setState(() => _error = e.problem.message);
      }
    } finally {
      if (mounted) setState(() => _busy = _Busy.none);
    }
  }

  static bool _looksLikeEmail(String email) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);

  void _submit() {
    if (_working) return;
    final email = _email.text.trim();
    final password = _password.text;
    final emailError = email.isEmpty
        ? 'Type your email.'
        : (_looksLikeEmail(email) ? null : AuthProblem.invalidEmail.message);
    final passwordError = password.isEmpty
        ? 'Type your password.'
        : (_creating && password.length < minPasswordLength
              ? AuthProblem.weakPassword.message
              : null);
    setState(() {
      _error = null;
      _info = null;
      _emailError = emailError;
      _passwordError = passwordError;
    });
    if (emailError != null || passwordError != null) return;
    _run(
      _Busy.submit,
      () => _creating
          ? widget.auth.signUp(email, password)
          : widget.auth.signIn(email, password),
    );
  }

  void _forgot() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ResetPasswordScreen(
          auth: widget.auth,
          initialEmail: _email.text.trim(),
        ),
      ),
    );
  }

  void _switchMode() => setState(() {
    _creating = !_creating;
    _error = null;
    _info = null;
    _emailError = null;
    _passwordError = null;
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = !_working;
    final longEnough = _password.text.length >= minPasswordLength;
    return AuthPage(
      footer: AuthFooterBox(
        question: _creating ? 'Already have an account?' : 'New to Remembrew?',
        action: _creating ? 'Sign in' : 'Create an account',
        onPressed: enabled ? _switchMode : null,
      ),
      children: [
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.asset(
              'assets/icon/icon.png',
              width: 64,
              height: 64,
              semanticLabel: 'Remembrew',
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          _creating ? 'Create your account' : 'Sign in to Remembrew',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 24,
            height: 32 / 24,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 24),
        if (_error != null) ...[
          AuthBanner.error(_error!),
          const SizedBox(height: 16),
        ] else if (_info != null) ...[
          AuthBanner.info(_info!),
          const SizedBox(height: 16),
        ],
        AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AuthField(
                label: 'Email',
                fieldKey: const ValueKey('Email'),
                controller: _email,
                enabled: enabled,
                errorText: _emailError,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.email],
                onChanged: (_) {
                  if (_emailError != null) setState(() => _emailError = null);
                },
              ),
              // The label row is 48 px tall in both modes (room for the
              // «Forgot password?» link), so the gap is the same.
              const SizedBox(height: 2),
              AuthField(
                label: 'Password',
                labelRowHeight: 48,
                fieldKey: const ValueKey('Password'),
                controller: _password,
                enabled: enabled,
                secret: true,
                errorText: _passwordError,
                textInputAction: TextInputAction.done,
                autofillHints: [
                  _creating
                      ? AutofillHints.newPassword
                      : AutofillHints.password,
                ],
                onSubmitted: (_) => _submit(),
                onChanged: (_) => setState(() => _passwordError = null),
                trailingLabel: _creating
                    ? null
                    : TextButton(
                        onPressed: enabled ? _forgot : null,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          textStyle: const TextStyle(fontSize: 14),
                        ),
                        child: const Text('Forgot password?'),
                      ),
              ),
              if (_creating) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      longEnough ? Icons.check : Icons.circle_outlined,
                      size: 16,
                      color: longEnough
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'At least $minPasswordLength characters',
                        style: TextStyle(
                          fontSize: 13,
                          color: longEnough
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: enabled ? _submit : null,
          style: FilledButton.styleFrom(
            minimumSize: authButtonSize,
            shape: authButtonShape,
          ),
          child: _busy == _Busy.submit
              ? const ButtonSpinner()
              : Text(_creating ? 'Create account' : 'Sign in'),
        ),
        if (_creating) ...[
          const SizedBox(height: 12),
          Text(
            "We'll email you a link to confirm your address.",
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 24),
        const OrDivider(),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: enabled
              ? () => _run(_Busy.google, widget.auth.signInWithGoogle)
              : null,
          style: OutlinedButton.styleFrom(
            minimumSize: authButtonSize,
            shape: authButtonShape,
            side: BorderSide(color: scheme.outline),
            backgroundColor: scheme.surfaceContainerLowest,
            foregroundColor: scheme.onSurface,
          ),
          icon: _busy == _Busy.google
              ? const ButtonSpinner()
              : const GoogleLogo(size: 18),
          label: const Text('Continue with Google'),
        ),
      ],
    );
  }
}
