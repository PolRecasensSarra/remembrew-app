import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/api/api_client.dart';
import '../../data/auth/auth_service.dart';
import '../../domain/account.dart';
import '../common/widgets.dart';
import '../settings/export_backup.dart';
import 'password_dialog.dart';
import 'sign_out.dart';

/// Settings › Account.
class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key});

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  /// "Email notices"; null until read from the API.
  bool? _notices;
  var _noticesFailed = false;
  var _saving = false;
  var _deleting = false;

  @override
  void initState() {
    super.initState();
    // The only API call of this screen, made when it opens.
    _loadNotices();
  }

  Future<void> _loadNotices() async {
    try {
      final me = await ref.read(accountApiProvider).getMe();
      if (mounted) setState(() => _notices = me.notifyByEmail);
    } on SessionExpired {
      if (mounted) await ref.read(sessionProvider).sessionGone();
    } on ApiException {
      if (mounted) setState(() => _noticesFailed = true);
    }
  }

  Future<void> _setNotices(bool value) async {
    final before = _notices;
    setState(() {
      _notices = value;
      _saving = true;
    });
    try {
      final me = await ref.read(accountApiProvider).setNotifyByEmail(value);
      if (mounted) setState(() => _notices = me.notifyByEmail);
    } on SessionExpired {
      if (mounted) await ref.read(sessionProvider).sessionGone();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _notices = before);
      _message(e is ApiOffline ? 'Not available offline' : "Couldn't save. Try again later.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String text, {IconData icon = Icons.error_outline}) =>
      showAppMessage(context, text, icon: icon);

  /// Runs a sign-in action and shows why it failed.
  Future<bool> _try(Future<void> Function() action) async {
    try {
      await action();
      return true;
    } on AuthFailure catch (e) {
      if (!mounted) return false;
      if (e.problem == AuthProblem.accountGone) {
        await ref.read(sessionProvider).sessionGone();
      } else if (e.problem != AuthProblem.cancelled) {
        _message(e.problem.message);
      }
      return false;
    }
  }

  Future<void> _resend() async {
    final auth = ref.read(authServiceProvider);
    if (await _try(auth.sendVerification) && mounted) {
      _message('Verification email sent.', icon: Icons.mark_email_read_outlined);
    }
  }

  Future<void> _checkVerified() async {
    await ref.read(sessionProvider).refresh();
    if (!mounted) return;
    final account = ref.read(accountProvider);
    if (account is SignedInAccount && !account.emailVerified) {
      _message('Not verified yet. Open the link in the email we sent you.');
    }
  }

  Future<void> _changePassword() async {
    final auth = ref.read(authServiceProvider);
    final passwords = await showDialog<Passwords>(
      context: context,
      builder: (_) => const PasswordDialog(title: 'Change password', askNew: true),
    );
    if (passwords == null || !mounted) return;
    if (await _try(() => auth.changePassword(passwords.current, passwords.next)) && mounted) {
      _message('Password changed.', icon: Icons.check_circle_outline);
    }
  }

  Future<void> _delete(SignedInAccount account) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete account?'),
        scrollable: true,
        content: const Text(
            'This permanently deletes your account, its library on this phone '
            '(photos included) and anything it has in the cloud. Coffees you added '
            'to the public database stay, without your name on them.\n\n'
            'This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => exportBackup(context, ref),
              child: const Text('Export backup first')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(d, true), child: const Text('Delete account')),
        ],
      ),
    );
    if (sure != true || !mounted) return;

    final auth = ref.read(authServiceProvider);
    final session = ref.read(sessionProvider);
    // Deleting needs a sign-in made just now.
    if (account.hasPassword) {
      final passwords = await showDialog<Passwords>(
        context: context,
        builder: (_) => const PasswordDialog(title: "Confirm it's you"),
      );
      if (passwords == null || !mounted) return;
      if (!await _try(() => auth.reauthenticateWithPassword(passwords.current))) return;
    } else {
      if (!await _try(auth.reauthenticateWithGoogle)) return;
    }
    if (!mounted) return;
    setState(() => _deleting = true);
    try {
      await session.deleteAccount();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      _message(e is ApiOffline
          ? 'No connection. Nothing was removed from this phone.'
          : "Couldn't delete the account. Nothing was removed from this phone. "
              'Try again later.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(accountProvider);
    if (account is! SignedInAccount) return const Scaffold();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.alternate_email),
            title: Text(account.email),
            subtitle: Text(account.emailVerified ? 'Email verified' : 'Email not verified'),
          ),
          if (!account.emailVerified)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Verify your email', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 4),
                    const Text('Open the link we sent you. You need it to add coffees to '
                        'the public database.'),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(onPressed: _resend, child: const Text('Resend')),
                        FilledButton.tonal(
                            onPressed: _checkVerified, child: const Text("I've verified it")),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (account.hasPassword)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.password),
              title: const Text('Change password'),
              onTap: _changePassword,
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.mail_outline),
            title: const Text('Email notices'),
            subtitle: Text(_noticesFailed
                ? 'Not available offline'
                : 'News about the coffees you add to the public database.'),
            value: _notices ?? false,
            onChanged: _notices == null || _saving ? null : _setNotices,
          ),
          const SizedBox(height: 32),
          const SignOutButton(),
          const SizedBox(height: 32),
          if (_deleting)
            const Center(child: CircularProgressIndicator())
          else
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: scheme.error),
              onPressed: () => _delete(account),
              icon: const Icon(Icons.delete_forever_outlined),
              label: const Text('Delete account'),
            ),
        ],
      ),
    );
  }
}
