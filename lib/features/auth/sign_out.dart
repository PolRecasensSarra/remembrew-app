import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/sync/library_sync.dart';

/// "Sign out", after a confirmation. Nothing on the phone is removed. What is
/// not in the cloud yet is sent first; if it cannot be, it asks again.
class SignOutButton extends ConsumerStatefulWidget {
  const SignOutButton({super.key});

  /// The longest the upload is waited for.
  static const uploadWait = Duration(seconds: 10);

  @override
  ConsumerState<SignOutButton> createState() => _SignOutButtonState();
}

class _SignOutButtonState extends ConsumerState<SignOutButton> {
  bool _busy = false;

  Future<bool> _confirm(String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Sign out?'),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Sign out')),
          ],
        ),
      ) ??
      false;

  Future<void> _signOut() async {
    final session = ref.read(sessionProvider);
    final sync = ref.read(librarySyncProvider);
    if (!await _confirm('Your library stays on this phone. It is there again '
        'when you sign back in with this account.')) {
      return;
    }
    if (sync != null) {
      if (!mounted) return;
      setState(() => _busy = true);
      final unsent = await _upload(sync);
      // Gone already: the upload found the session was over.
      if (!mounted) return;
      setState(() => _busy = false);
      if (unsent &&
          !await _confirm("Some changes aren't saved to your account yet. They stay on "
              'this phone and are saved when you sign back in here.')) {
        return;
      }
    }
    await session.signOut();
  }

  /// True when something could not be sent.
  Future<bool> _upload(LibrarySync sync) async {
    try {
      await sync
          .request(SyncTrigger.signOut)
          .timeout(SignOutButton.uploadWait, onTimeout: () {});
      return await sync.hasUnsent();
    } catch (e) {
      debugPrint('Library not checked: $e');
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(foregroundColor: error),
      onPressed: _busy ? null : _signOut,
      icon: _busy
          ? const SizedBox.square(
              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.logout),
      label: const Text('Sign out'),
    );
  }
}
