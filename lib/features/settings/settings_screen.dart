
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../data/problem_email.dart';
import '../../domain/account.dart';
import '../../domain/currencies.dart';
import '../../l10n/l10n.dart';
import '../auth/sign_out.dart';
import '../common/widgets.dart';
import '../detail/reminder_sheet.dart';
import 'export_backup.dart';
import 'currency_picker.dart';
import 'language_picker.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFile(dialogTitle: l10n.chooseBackup);
    if (picked == null || !context.mounted) return;
    final replace = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(l10n.importBackup),
        content: Text(
            l10n.importExplained),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(l10n.cancel)),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(l10n.replace)),
          FilledButton(onPressed: () => Navigator.pop(d, false), child: Text(l10n.merge)),
        ],
      ),
    );
    if (replace == null || !context.mounted) return;
    try {
      final bytes = await picked.readAsBytes();
      final n = await ref.read(backupServiceProvider).restore(bytes, replace: replace);
      if (context.mounted) showAppMessage(context, l10n.imported(n), icon: Icons.check_circle_outline);
    } on FormatException catch (e) {
      if (context.mounted) showAppMessage(context, e.message, icon: Icons.error_outline);
    } catch (e) {
      if (context.mounted) showAppMessage(context, l10n.importFailed('$e'), icon: Icons.error_outline);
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
      showAppMessage(context, l10n.noEmailApp(supportEmail),
          icon: Icons.error_outline);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final reminders = ref.watch(reminderPermissionProvider);
    final cur = currencyFor(s.currency);
    final account = ref.watch(accountProvider);
    final version = ref.watch(appInfoProvider).value?.version ?? '';

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          if (account is SignedInAccount) ...[
            SectionLabel(l10n.account),
            Card(
              child: ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(account.email),
                subtitle: Text(account.emailVerified ? l10n.signedIn : l10n.verifyYourEmail),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/settings/account'),
              ),
            ),
          ],
          SectionLabel(l10n.appearance),
          SegmentedButton<ThemeMode>(
            segments: [
              ButtonSegment(
                  value: ThemeMode.system, label: _fitted(l10n.themeSystem), icon: Icon(Icons.brightness_auto)),
              ButtonSegment(
                  value: ThemeMode.light, label: _fitted(l10n.themeLight), icon: Icon(Icons.light_mode)),
              ButtonSegment(
                  value: ThemeMode.dark, label: _fitted(l10n.themeDark), icon: Icon(Icons.dark_mode)),
            ],
            selected: {s.themeMode},
            onSelectionChanged: (v) => notifier.setThemeMode(v.first),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: CircleAvatar(
                radius: 18,
                backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                child: Icon(
                  Icons.language,
                  size: 20,
                  color: Theme.of(context).colorScheme.onSecondaryContainer,
                ),
              ),
              title: Text(l10n.language),
              subtitle: Text([
                languageTitle(s.language),
                if (s.language == AppLanguage.system) phoneLanguageName,
              ].join(' · ')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final language = await pickLanguage(context, selected: s.language);
                if (language != null) await notifier.setLanguage(language);
              },
            ),
          ),
          SectionLabel(l10n.freshness),
          Card(
            child: Column(children: [
                SwitchListTile(
                  title: Text(l10n.freshnessReminders),
                  subtitle: Text(reminders.supported
                      ? l10n.freshnessRemindersInfo
                      : l10n.availableOnAndroid),
                  value: s.freshnessNotifications,
                  onChanged: !reminders.supported
                      ? null
                      : (v) async {
                          if (v) {
                            await turnOnReminders(context);
                          } else {
                            await notifier.setFreshnessNotifications(false);
                          }
                        },
                ),
            ]),
          ),
          SectionLabel(l10n.purchases),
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
              title: Text(l10n.currency),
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
              l10n.currencyDefault,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          SectionLabel(l10n.backup),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.upload_file),
            title: Text(l10n.exportLibrary),
            subtitle: Text(l10n.exportLibraryInfo),
            onTap: () => exportBackup(context, ref),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.download),
            title: Text(l10n.importBackup),
            subtitle: Text(l10n.importBackupInfo),
            onTap: () => _import(context, ref),
          ),
          SectionLabel(l10n.about),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.flag_outlined),
            title: Text(l10n.reportProblem),
            onTap: () => _reportProblem(context, ref),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.info_outline),
            title: Text(l10n.licenses),
            onTap: () => showLicensePage(
                context: context, applicationName: 'Remembrew', applicationVersion: version),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.tag),
            title: Text(l10n.version),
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

/// One line that gets smaller on a narrow phone instead of breaking the word.
Widget _fitted(String text) =>
    FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1, softWrap: false));
