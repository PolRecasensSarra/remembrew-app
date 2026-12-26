import 'package:flutter/material.dart';

import '../../data/auth/auth_service.dart';
import '../../l10n/l10n.dart';
import '../common/wordmark.dart';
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
        ? l10n.typeEmail
        : (_looksLikeEmail(email) ? null : AuthProblem.invalidEmail.message);
    final passwordError = password.isEmpty
        ? l10n.typePassword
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
        question: _creating ? l10n.haveAccount : l10n.newHere,
        action: _creating ? l10n.signIn : l10n.createAnAccount,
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
              excludeFromSemantics: true,
            ),
          ),
        ),
        // 18 and 10 as seen: up to the letters, not to the box of the text.
        const SizedBox(height: 13.5),
        const Center(
          child: FittedBox(fit: BoxFit.scaleDown, child: Wordmark(size: 42.6)),
        ),
        const SizedBox(height: 5),
        Text(
          _creating ? l10n.createYourAccount : l10n.signIn,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            height: 24 / 16,
            fontWeight: FontWeight.w400,
            color: scheme.onSurfaceVariant,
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
                label: l10n.email,
                fieldKey: ValueKey(l10n.email),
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
              const SizedBox(height: 16),
              AuthField(
                label: l10n.password,
                fieldKey: ValueKey(l10n.password),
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
              ),
              if (!_creating)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: enabled ? _forgot : null,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      textStyle: const TextStyle(fontSize: 14),
                    ),
                    child: Text(l10n.forgotPassword),
                  ),
                )
              else ...[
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
                        l10n.atLeastCharacters(minPasswordLength),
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
              : Text(_creating ? l10n.createAccount : l10n.signIn),
        ),
        if (_creating) ...[
          const SizedBox(height: 12),
          Text(
            l10n.confirmByEmail,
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
          label: Text(l10n.continueWithGoogle),
        ),
      ],
    );
  }
}
