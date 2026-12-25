import 'package:flutter/material.dart';

import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';

/// Says that [coffee] is now in the library and asks whether to log a bag of
/// it; true when the answer is yes. Closing it any other way is a no: the
/// coffee is already saved.
Future<bool> showAddedSheet(BuildContext context, Coffee coffee) async =>
    await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) {
        final t = Theme.of(context).textTheme;
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CoffeeThumb(coffee: coffee, size: 96, radius: 20),
                const SizedBox(height: 16),
                Text(
                  l10n.addedToLibrary,
                  textAlign: TextAlign.center,
                  style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  l10n.logABagToo,
                  textAlign: TextAlign.center,
                  style: t.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(l10n.logABag),
                ),
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: () => Navigator.pop(context, false),
                  child: Text(l10n.notNow),
                ),
              ],
            ),
          ),
        );
      },
    ) ??
    false;
