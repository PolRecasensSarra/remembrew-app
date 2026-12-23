import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../common/widgets.dart';

/// Turns the freshness reminders on, asking Android for its permission first.
/// Without it they stay off, and a message says why.
Future<void> turnOnReminders(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!await container.read(reminderPermissionProvider).request()) {
    if (context.mounted) {
      showAppMessage(context, 'Notifications are blocked. Allow them in Android settings.',
          icon: Icons.notifications_off_outlined);
    }
    return;
  }
  await container.read(settingsProvider.notifier).setFreshnessNotifications(true);
}

/// Offers the freshness reminders after saving [bag], once per account and
/// only while they are off and the bag has some reminder left. Closing the
/// sheet without an answer is a no.
Future<void> offerReminders(BuildContext context, Purchase bag) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final settings = container.read(settingsProvider);
  if (!container.read(reminderPermissionProvider).supported ||
      settings.freshnessNotifications ||
      settings.reminderAsked) {
    return;
  }
  final coffee = await container.read(repositoryProvider).getCoffee(bag.coffeeId);
  if (coffee == null || !context.mounted) return;
  final freshness = Freshness.of(coffee,
      form: bag.form,
      roastDate: bag.roastDate,
      openedDate: bag.openedDate,
      finishedDate: bag.finishedDate);
  if (freshness == null || !freshness.useSoonFrom.isAfter(DateTime.now())) return;

  final answer = _showReminderSheet(context, coffee);
  // Noted when it opens, not when it is answered.
  await container.read(settingsProvider.notifier).markReminderAsked();
  if (await answer == true && context.mounted) await turnOnReminders(context);
}

Future<bool?> _showReminderSheet(BuildContext context, Coffee coffee) =>
    showModalBottomSheet<bool>(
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
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: CoffeeThumb(coffee: coffee, size: 96, radius: 16)),
                const SizedBox(height: 16),
                Text(
                  'Remind you when it’s at its best?',
                  textAlign: TextAlign.center,
                  style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  'One reminder when a bag is ready to brew, and one a week before it fades.',
                  textAlign: TextAlign.center,
                  style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Remind me'),
                ),
                const SizedBox(height: 6),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Not now'),
                ),
              ],
            ),
          ),
        );
      },
    );
