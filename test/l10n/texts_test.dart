import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:remembrew/domain/duplicate_keys.dart';
import 'package:remembrew/domain/tasting_words.dart';
import 'package:remembrew/l10n/l10n.dart';

Map<String, Object?> _arb(String code) =>
    jsonDecode(File('lib/l10n/app_$code.arb').readAsStringSync()) as Map<String, Object?>;

/// What goes inside a text: {name}, {count}…
Set<String> _parts(Object? text) => {
  for (final m in RegExp(r'(?<!one|other|=\d)\{(\w+)[,}]').allMatches('$text')) m[1]!,
};

void main() {
  setUpAll(initializeDateFormatting);
  tearDown(() => useLanguage('en'));

  group('texts', () {
    final english = _arb('en');
    final keys = english.keys.where((k) => !k.startsWith('@')).toList();

    for (final code in ['ca', 'es']) {
      test('$code has every text, with the same parts', () {
        final other = _arb(code);
        expect(other.keys.where((k) => !k.startsWith('@')).toSet(), keys.toSet());
        for (final key in keys) {
          expect('${other[key]}'.trim(), isNotEmpty, reason: key);
          expect(_parts(other[key]), _parts(english[key]), reason: key);
        }
      });
    }
  });

  group('numbers and dates', () {
    test('decimals and thousands', () {
      expect((decimalText(4.5), decimalText(4), decimalText(4, 1)), ('4.5', '4', '4.0'));
      expect(thousands(69500), '69,500');
      for (final code in ['ca', 'es']) {
        useLanguage(code);
        expect((decimalText(4.5), decimalText(4), decimalText(4, 1)), ('4,5', '4', '4,0'));
        expect(thousands(69500), '69.500');
      }
    });

    test('the Catalan article before the days 1 and 11', () {
      expect(withDay('until el 1 de gen.'), 'until el 1 de gen.');
      useLanguage('ca');
      expect(withDay('Oberta el 1 de gen.'), "Oberta l'1 de gen.");
      expect(withDay('Oberta el 11 de gen.'), "Oberta l'11 de gen.");
      expect(withDay('fins al 11 de gen.'), "fins a l'11 de gen.");
      expect(withDay('Oberta el 10 de gen.'), 'Oberta el 10 de gen.');
      expect(withDay('Oberta el 21 de gen.'), 'Oberta el 21 de gen.');
    });
  });

  group('tasting words', () {
    test('no spelling means two words', () {
      final owner = <String, String>{};
      for (final MapEntry(key: family, value: words) in tastingWords.entries) {
        for (final word in words) {
          for (final spelling in word.spellings) {
            final me = '${word.en} (${family.name})';
            final other = owner.putIfAbsent(normalizeText(spelling), () => me);
            expect(other, me, reason: spelling);
          }
        }
      }
    });

    test('a note is shown in the language in use and saved in English', () {
      expect(noteLabel('Dark chocolate'), 'Dark chocolate');
      useLanguage('ca');
      expect(noteLabel('dark chocolate'), 'Xocolata negra');
      expect(savedNote('xocolata negra'), 'Dark chocolate');
      useLanguage('es');
      expect(noteLabel('Dark chocolate'), 'Chocolate negro');
      expect(noteLabel('Something of its own'), 'Something of its own');
      expect(noteKey('Chocolate negro'), noteKey('dark chocolate'));
    });

    test('a note has the same family in the three languages', () {
      for (final MapEntry(key: family, value: words) in tastingWords.entries) {
        for (final w in words) {
          for (final text in [w.en, w.ca, w.es]) {
            expect(familiesOf([text]), {family}, reason: text);
          }
        }
      }
    });
  });
}
