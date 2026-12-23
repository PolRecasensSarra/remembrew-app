
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../data/freshness_notifications.dart';
import '../../data/problem_email.dart';
import '../../domain/account.dart';
import '../../domain/currencies.dart';
import '../auth/sign_out.dart';
import '../common/widgets.dart';
import 'export_backup.dart';
import 'currency_picker.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFile(dialogTitle: 'Choose a backup file');
    if (picked == null || !context.mounted) return;
    final replace = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Import backup'),
        content: const Text(
            'Merge adds the coffees from the backup and skips the ones you already have (same name and roaster).\n\n'
            'Replace permanently deletes your current library, on this phone and in your account, and restores the backup. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Replace')),
          FilledButton(onPressed: () => Navigator.pop(d, false), child: const Text('Merge')),
        ],
      ),
    );
    if (replace == null || !context.mounted) return;
    try {
      final bytes = await picked.readAsBytes();
      final n = await ref.read(backupServiceProvider).restore(bytes, replace: replace);
      if (context.mounted) showAppMessage(context, 'Imported ${plural(n, 'coffee')}', icon: Icons.check_circle_outline);
    } on FormatException catch (e) {
      if (context.mounted) showAppMessage(context, e.message, icon: Icons.error_outline);
    } catch (e) {
      if (context.mounted) showAppMessage(context, 'Import failed: $e', icon: Icons.error_outline);
    }
  }

  Future<void> _reportProblem(BuildContext context, WidgetRef ref) async {
    var opened = false;
    try {
      final email = problemEmail(await ref.read(appInfoProvider.future), await phoneName());
      opened = await ref.read(openLinkProvider)(email);
    } on Exception {
      // No email app: said below.
    }
    if (!opened && context.mounted) {
      showAppMessage(context, 'No email app found. Write to $supportEmail',
          icon: Icons.error_outline);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final cur = currencyFor(s.currency);
    final account = ref.watch(accountProvider);
    final version = ref.watch(appInfoProvider).value?.version ?? '';

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          if (account is SignedInAccount) ...[
            const SectionLabel('Account'),
            Card(
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(account.email),
                subtitle: Text(account.emailVerified ? 'Signed in' : 'Verify your email'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/settings/account'),
              ),
            ),
          ],
          const SectionLabel('Appearance'),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(
                  value: ThemeMode.system, label: Text('System'), icon: Icon(Icons.brightness_auto)),
              ButtonSegment(
                  value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode)),
              ButtonSegment(
                  value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode)),
            ],
            selected: {s.themeMode},
            onSelectionChanged: (v) => notifier.setThemeMode(v.first),
          ),
          const SectionLabel('Freshness'),
          Card(
            child: Column(children: [
                SwitchListTile(
                  title: const Text('Freshness reminders'),
                  subtitle: Text(FreshnessNotifications.supported
                      ? 'At most two per bag: when it is ready to brew and when it has '
                          'about a week left at its best.'
                      : 'Available on Android.'),
                  value: s.freshnessNotifications,
                  onChanged: !FreshnessNotifications.supported
                      ? null
                      : (v) async {
                          if (v && !await FreshnessNotifications.requestPermission()) {
                            if (context.mounted) {
                              showAppMessage(context,
                                  'Notifications are blocked. Allow them in Android settings.',
                                  icon: Icons.notifications_off_outlined);
                            }
                            return;
                          }
                          await notifier.setFreshnessNotifications(v);
                        },
                ),
            ]),
          ),
          const SectionLabel('Purchases'),
          Card(
            child: ListTile(
              leading: CircleAvatar(
                radius: 18,
                backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                child: Text(
                  cur.symbol,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              title: const Text('Currency'),
              subtitle: Text('${cur.name} · ${cur.code}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final code = await pickCurrency(context, selected: s.currency);
                if (code != null) await notifier.setCurrency(code);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Text(
              'Default for new purchases.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          const SectionLabel('Backup'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.upload_file),
            title: const Text('Export library'),
            subtitle: const Text('JSON file with photos · save it to Drive, email…'),
            onTap: () => exportBackup(context, ref),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.download),
            title: const Text('Import backup'),
            subtitle: const Text('Merge or replace from a JSON backup'),
            onTap: () => _import(context, ref),
          ),
          const SectionLabel('About'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.flag_outlined),
            title: const Text('Report a problem'),
            onTap: () => _reportProblem(context, ref),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.info_outline),
            title: const Text('Licenses'),
            onTap: () => showLicensePage(
                context: context, applicationName: 'Remembrew', applicationVersion: version),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.tag),
            title: const Text('Version'),
            trailing: Text(version, style: Theme.of(context).textTheme.bodyMedium),
          ),
          if (account is SignedInAccount) ...[
            const SizedBox(height: 32),
            const SignOutButton(),
          ],
        ],
      ),
    );
  }
}
