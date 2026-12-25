import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';

/// The name of [language] as it is offered: its own, or the phone's.
String languageTitle(AppLanguage language) =>
    language == AppLanguage.system ? l10n.languageSystem : language.ownName;

/// The language that following the phone gives.
String get phoneLanguageName => AppLanguage.values
    .firstWhere((l) => l.code == AppLanguage.system.resolved)
    .ownName;

/// A sheet with the languages of the app. The one chosen, or null when it is
/// closed without a choice.
Future<AppLanguage?> pickLanguage(BuildContext context, {required AppLanguage selected}) {
  return showModalBottomSheet<AppLanguage>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) {
      final theme = Theme.of(context);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(l10n.language, style: theme.textTheme.titleLarge),
              ),
              for (final language in AppLanguage.values)
                ListTile(
                  key: ValueKey('language-${language.name}'),
                  selected: language == selected,
                  title: Text(languageTitle(language)),
                  subtitle: language == AppLanguage.system ? Text(phoneLanguageName) : null,
                  trailing: language == selected
                      ? Icon(Icons.check, color: theme.colorScheme.primary)
                      : null,
                  onTap: () => Navigator.pop(context, language),
                ),
            ],
          ),
        ),
      );
    },
  );
}
