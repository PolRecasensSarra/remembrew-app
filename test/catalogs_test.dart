import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/countries.dart';
import 'package:remembrew/domain/currencies.dart';
import 'package:remembrew/domain/enum_labels.dart';
import 'package:remembrew/domain/flavor_wheel.dart';
import 'package:remembrew/domain/tasting_words.dart';

void main() {
  group('flavor wheel', () {
    test('a descriptor belongs to exactly one category', () {
      final seen = <String, FlavorCategory>{};
      for (final c in FlavorCategory.values) {
        for (final d in c.descriptors) {
          final key = d.toLowerCase();
          expect(seen.containsKey(key), isFalse,
              reason: '"$d" is in ${seen[key]?.label} and ${c.label}');
          seen[key] = c;
        }
      }
    });

    test('every category has a label and descriptors', () {
      for (final c in FlavorCategory.values) {
        expect(c.label, isNotEmpty);
        expect(c.descriptors, isNotEmpty, reason: c.label);
        expect(c.descriptors.every((d) => d.trim() == d && d.isNotEmpty), isTrue,
            reason: c.label);
      }
    });

    test('categoryOfTag ignores case and spaces', () {
      expect(categoryOfTag('Bergamot'), FlavorCategory.fruity);
      expect(categoryOfTag('  dark CHOCOLATE '), FlavorCategory.nuttyCocoa);
      expect(categoryOfTag('Cane sugar'), FlavorCategory.sweet);
      expect(categoryOfTag('Earl grey'), FlavorCategory.floral);
      expect(categoryOfTag('Pomegranate'), FlavorCategory.fruity);
      expect(categoryOfTag('Malic acid'), FlavorCategory.sourFermented);
      expect(categoryOfTag('Hay-like'), FlavorCategory.greenVegetative);
      expect(categoryOfTag('Brown roast'), FlavorCategory.roasted);
    });

    test('custom tags have no category', () {
      expect(categoryOfTag('Bubblegum'), isNull);
      expect(categoryOfTag(''), isNull);
    });
  });

  group('countries', () {
    test('codes are unique, upper-case ISO alpha-2', () {
      final codes = coffeeCountries.map((c) => c.code).toList();
      expect(codes.toSet().length, codes.length);
      for (final c in codes) {
        expect(RegExp(r'^[A-Z]{2}$').hasMatch(c), isTrue, reason: c);
      }
    });

    test('lookup by code ignores case', () {
      expect(countryByCode('ke')!.name, 'Kenya');
      expect(countryByCode('KE')!.continent.label, 'Africa');
      expect(countryByCode(null), isNull);
      expect(countryByCode('XX'), isNull);
    });

    test('countryName falls back to the code', () {
      expect(countryName('CO'), 'Colombia');
      expect(countryName('XX'), 'XX');
    });

    test('flags are regional indicator pairs', () {
      expect(countryByCode('BR')!.flag, '\u{1F1E7}\u{1F1F7}');
    });

    test('detects countries in free text', () {
      expect(detectCountries('Brazil and Ethiopia'), unorderedEquals(['BR', 'ET']));
      expect(detectCountries('costa rica'), ['CR']);
      // "(Hawaii)" is not needed to recognise the United States.
      expect(detectCountries('Made in the United States'), ['US']);
      expect(detectCountries('Nowhere'), isEmpty);
    });
  });

  group('currencies', () {
    test('codes are unique ISO 4217', () {
      final codes = currencies.map((c) => c.code).toList();
      expect(codes.toSet().length, codes.length);
      for (final c in codes) {
        expect(RegExp(r'^[A-Z]{3}$').hasMatch(c), isTrue, reason: c);
      }
    });

    test('common currencies are all in the list', () {
      for (final code in commonCurrencyCodes) {
        expect(currencies.any((c) => c.code == code), isTrue, reason: code);
      }
    });

    test('currencyFor finds known codes', () {
      final eur = currencyFor('EUR');
      expect(eur.name, 'Euro');
      expect(eur.flag, '\u{1F1EA}\u{1F1FA}');
      expect(eur.symbol, '€');
      expect(currencyFor('USD').symbol, r'$');
      expect(currencyFor('GBP').symbol, '£');
    });

    test('unknown codes (old backups) never crash', () {
      final x = currencyFor('XYZ');
      expect(x.code, 'XYZ');
      expect(x.name, 'XYZ');
      expect(x.flag, '');
      expect(() => x.symbol, returnsNormally);
    });

    test('every currency has a flag and a symbol', () {
      for (final c in currencies) {
        expect(c.flag, isNotEmpty, reason: c.code);
        expect(c.symbol, isNotEmpty, reason: c.code);
      }
    });
  });
}
