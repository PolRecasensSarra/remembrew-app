import 'package:flutter/material.dart';

import '../../data/auth/auth_service.dart';

/// The only screen without a session: sign in or create an account.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.auth, this.notice});

  static const resetSent = "If an account exists for that email, we've sent a link.";

  final AuthService auth;

  /// Something that happened to the last session ("Account deleted.").
  final String? notice;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  var _creating = false;
  var _busy = false;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _info = widget.notice;
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await action();
      if (mounted) setState(() => _info = done);
    } on AuthFailure catch (e) {
      if (mounted && e.problem != AuthProblem.cancelled) {
        setState(() => _error = e.problem.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _fail(String message) => setState(() {
        _error = message;
        _info = null;
      });

  void _submit() {
    if (_busy) return;
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      _fail('Type your email and password.');
    } else if (!_creating) {
      _run(() => widget.auth.signIn(email, password));
    } else if (password.length < minPasswordLength) {
      _fail(AuthProblem.weakPassword.message);
    } else if (password != _repeat.text) {
      _fail("The passwords don't match.");
    } else {
      _run(() => widget.auth.signUp(email, password));
    }
  }

  void _forgot() {
    final email = _email.text.trim();
    if (email.isEmpty) {
      _fail('Type your email first.');
    } else {
      _run(() => widget.auth.sendPasswordReset(email), done: WelcomeScreen.resetSent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Image.asset('assets/icon/icon.png',
                            width: 88, height: 88, semanticLabel: 'Remembrew'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('Remembrew',
                        textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
                    const SizedBox(height: 4),
                    Text(_creating ? 'Create your account' : 'Sign in to your coffee shelf',
                        textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _run(widget.auth.signInWithGoogle),
                      child: const Text('Continue with Google'),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(labelText: 'Email'),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      autofillHints: [
                        _creating ? AutofillHints.newPassword : AutofillHints.password
                      ],
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        helperText: _creating ? 'At least $minPasswordLength characters' : null,
                      ),
                    ),
                    if (_creating) ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: _repeat,
                        obscureText: true,
                        onSubmitted: (_) => _submit(),
                        decoration: const InputDecoration(labelText: 'Repeat password'),
                      ),
                    ],
                    if (_error != null || _info != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          _error ?? _info!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: _error != null
                                  ? theme.colorScheme.error
                                  : theme.colorScheme.primary),
                        ),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox.square(
                              dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_creating ? 'Create account' : 'Sign in'),
                    ),
                    if (!_creating)
                      TextButton(
                          onPressed: _busy ? null : _forgot,
                          child: const Text('Forgot password?')),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                                _creating = !_creating;
                                _error = null;
                                _info = null;
                              }),
                      child: Text(_creating
                          ? 'I already have an account'
                          : 'New here? Create an account'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
