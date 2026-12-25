import 'countries.dart';
import 'duplicate_keys.dart';
import 'models.dart';
import 'tasting_words.dart';

/// What is typed in the library search. A coffee matches when it has every
/// word somewhere (name, roaster, origin, notes...), whatever the accents and
/// the capitals, or when the text is one of its barcodes.
class CoffeeSearch {
  CoffeeSearch(String text)
      : _code = text.trim(),
        _words = normalizeText(text).split(' ').where((w) => w.isNotEmpty).toList();

  final String _code;
  final List<String> _words;

  bool matches(Coffee c) {
    if (_code.isEmpty) return true;
    if (c.barcodes.contains(_code)) return true;
    if (_words.isEmpty) return false;
    final text = normalizeText([
      c.name,
      c.roaster,
      c.edition,
      c.importer,
      for (final n in [...c.roasterNotes, ...c.flavorTags, ...c.aromaTags]) ...noteSpellings(n),
      c.flavorNotes,
      c.aromaNotes,
      c.personalNotes,
      for (final o in c.origins) ...[
        o.region,
        o.producer,
        o.washingStation,
        ...o.varieties,
      ],
    ].nonNulls.join(' '));
    final countries = normalizeText([
      for (final o in c.origins)
        if (countryByCode(o.countryCode) case final country?) ...country.names,
    ].join(' '));
    // Two letters are in too many country names.
    return _words.every((w) => text.contains(w) || (w.length > 2 && countries.contains(w)));
  }
}
