import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';

/// "Sign out", after a confirmation. Nothing on the phone is removed.
class SignOutButton extends ConsumerWidget {
  const SignOutButton({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final session = ref.read(sessionProvider);
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text('Your library stays on this phone. It is there again '
            'when you sign back in with this account.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (sure == true) await session.signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = Theme.of(context).colorScheme.error;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(foregroundColor: error),
      onPressed: () => _signOut(context, ref),
      icon: const Icon(Icons.logout),
      label: const Text('Sign out'),
    );
  }
}
