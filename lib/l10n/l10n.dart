import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

/// The languages of the app, and the choice of following the phone.
enum AppLanguage {
  system(null, ''),
  english('en', 'English'),
  catalan('ca', 'Català'),
  spanish('es', 'Español');

  const AppLanguage(this.code, this.ownName);

  /// The language code; null when it is the one of the phone.
  final String? code;

  /// How each language calls itself.
  final String ownName;

  /// Belongs to the phone, like the theme: the same for every account.
  static const prefsKey = 'language';

  static AppLanguage read(SharedPreferences prefs) {
    final saved = prefs.getString(prefsKey);
    return values.firstWhere((l) => l.name == saved, orElse: () => system);
  }

  /// The language to show: the chosen one, or the first of the phone's that
  /// the app has.
  String get resolved {
    if (code case final code?) return code;
    for (final locale in WidgetsBinding.instance.platformDispatcher.locales) {
      if (values.any((l) => l.code == locale.languageCode)) return locale.languageCode;
    }
    return 'en';
  }
}

AppLocalizations _current = lookupAppLocalizations(const Locale('en'));

/// The texts in the language in use. Not from a [BuildContext], as the
/// reminders and the names of the lists need them outside of the screens;
/// `LanguageHost` draws the screens again when it changes.
AppLocalizations get l10n => _current;

/// Changes the language of the texts, the dates and the numbers.
void useLanguage(String code) {
  _current = lookupAppLocalizations(Locale(code));
  Intl.defaultLocale = code == 'en' ? 'en_US' : code;
}

/// The one of these in the language in use. For lists of names, kept next to
/// what they name; everything else goes in the .arb files.
String inLanguage({required String en, required String ca, required String es}) =>
    switch (l10n.localeName) {
      'ca' => ca,
      'es' => es,
      _ => en,
    };

/// A text with "el {date}" in it. In Catalan the article changes before the
/// first and the eleventh: "l'1 de gen.", "fins a l'11 de gen.".
String withDay(String text) => l10n.localeName != 'ca'
    ? text
    : text
          .replaceAllMapped(RegExp(r'\b(a|de)l (?=(1|11) )'), (m) => "${m[1]} l'")
          .replaceAll(RegExp(r'\bel (?=(1|11) )'), "l'");

/// 4.5 as "4.5" or "4,5", with exactly [digits] decimals, or only the needed
/// ones without it.
String decimalText(num value, [int? digits]) {
  final text = digits != null
      ? value.toStringAsFixed(digits)
      : value == value.roundToDouble()
      ? value.round().toString()
      : value.toString();
  return l10n.localeName == 'en' ? text : text.replaceFirst('.', ',');
}

/// 69500 as "69,500" or "69.500".
String thousands(int value) => NumberFormat('#,##0').format(value);
