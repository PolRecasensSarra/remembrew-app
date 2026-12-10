// Duplicate keys of the Coffee DB (plan block 6.1).
//
// The API always recomputes them; the app only uses them to warn before
// sending, also without connection. This is a port of coffee-db's
// packages/core-ts/src/normalize.ts and must give exactly the same results:
// test/duplicate_keys_test.dart runs the shared vectors
// (schema/test-vectors/normalization.json, synced with the catalog).
import 'package:unorm_dart/unorm_dart.dart' as unorm;

final _marks = RegExp(r'\p{M}+', unicode: true);
final _keep = RegExp(r'[\p{L}\p{N}\p{Extended_Pictographic}]+', unicode: true);

/// Letters that do not decompose into base + accent.
const _letters = {'ß': 'ss', 'ø': 'o', 'æ': 'ae', 'œ': 'oe', 'ł': 'l', 'đ': 'd'};

/// Unicode NFC, lower case, no accents, no punctuation, single spaces.
/// Letters of any alphabet, digits and emoji are kept.
String normalizeText(String input) {
  var text = _lowerCase(unorm.nfc(unorm.nfd(input).replaceAll(_marks, '')));
  _letters.forEach((from, to) => text = text.replaceAll(from, to));
  return _keep.allMatches(text).map((m) => m[0]).join(' ');
}

/// JavaScript's toLowerCase, which turns a word-final Σ into ς. Dart always
/// gives σ, so the final ones are fixed here.
String _lowerCase(String text) {
  if (!text.contains('Σ')) return text.toLowerCase();
  final out = StringBuffer();
  final chars = text.runes.toList();
  for (var i = 0; i < chars.length; i++) {
    final c = String.fromCharCode(chars[i]);
    if (c == 'Σ' && _isFinalSigma(chars, i)) {
      out.write('ς');
    } else {
      out.write(c.toLowerCase());
    }
  }
  return out.toString();
}

final _letter = RegExp(r'\p{L}', unicode: true);
final _caseIgnorable = RegExp(r'[\p{Mn}\p{Me}\p{Cf}\p{Lm}\p{Sk}\x27\xB7’]', unicode: true);

/// Unicode Final_Sigma: a letter before (skipping case-ignorable characters)
/// and no letter after.
bool _isFinalSigma(List<int> chars, int at) {
  bool letterAt(int i) => _letter.hasMatch(String.fromCharCode(chars[i]));
  bool ignorable(int i) => _caseIgnorable.hasMatch(String.fromCharCode(chars[i]));
  var i = at - 1;
  while (i >= 0 && ignorable(i)) {
    i--;
  }
  if (i < 0 || !letterAt(i)) return false;
  var j = at + 1;
  while (j < chars.length && ignorable(j)) {
    j++;
  }
  return j >= chars.length || !letterAt(j);
}

/// Words that say nothing about which roaster it is (plan 6.1).
const roasterGenericWords = {
  'coffee',
  'coffees',
  'roasters',
  'roaster',
  'roastery',
  'roasting',
  'cafe',
  'cafes',
  'tostadores',
  'tostador',
  'tostaderos',
  'torrefactors',
  'torrefactor',
  'co',
  'company',
};

/// Removes words, unless that would leave nothing (then the text stays).
String _withoutWords(String text, bool Function(String word) drop) {
  final words = text.split(' ').where((w) => w.isNotEmpty).toList();
  final kept = words.where((w) => !drop(w)).toList();
  return (kept.isNotEmpty ? kept : words).join(' ');
}

String roasterNameKey(String name) => _withoutWords(normalizeText(name), roasterGenericWords.contains);

/// "1,5 kg" / "2.5 lb": the decimal is joined before normalizing. Only next
/// to a unit, so "Lot 1.2" keeps its two numbers.
final _decimalWeight = RegExp(
  r'(\d)[.,](\d+)(?= ?(?:g|gr|grs|gramos|grams|kg|kilo|kilos|oz|lb|lbs)(?![\p{L}\p{N}]))',
  caseSensitive: false,
  unicode: true,
);

/// Weights printed on the bag: 250g, 1 kg, 12 oz, 2lb, 500 gr.
final _weight = RegExp(r'(?:^| )\d+ ?(?:g|gr|grs|gramos|grams|kg|kilo|kilos|oz|lb|lbs)(?= |$)');

/// Forms (plan 6.1), longest first.
const _forms = ['whole beans', 'whole bean', 'en grano', 'en gra', 'grano', 'beans', 'molido', 'molt', 'ground'];

/// "Café de Burundi" → "Burundi": the name is the origin, not the shop title.
final _leading = RegExp(r'^(?:cafe|coffee)(?: de| del| from)? ');

String coffeeNameKey(String name, [String roasterName = '']) {
  final full = normalizeText(name.replaceAllMapped(_decimalWeight, (m) => '${m[1]}${m[2]}'));
  var key = ' $full ';
  for (final part in [normalizeText(roasterName), roasterNameKey(roasterName)]) {
    if (part.isNotEmpty) key = key.split(' $part ').join(' ');
  }
  key = key.replaceAll(_weight, ' ');
  for (final form in _forms) {
    key = key.split(' $form ').join(' ');
  }
  key = key.replaceAll(RegExp(' +'), ' ').trim().replaceFirst(_leading, '');
  return key.isNotEmpty ? key : full;
}

String dedupeKey(String roasterId, String nameKey) => '$roasterId|$nameKey';

/// Trigrams of each word, padded like pg_trgm ("  w", " wo", "wor", "rd ").
/// Counted in code points, like JavaScript's Array.from.
Set<String> trigrams(String text) {
  final grams = <String>{};
  for (final word in text.split(' ')) {
    if (word.isEmpty) continue;
    final chars = '  $word '.runes.toList();
    for (var i = 0; i + 3 <= chars.length; i++) {
      grams.add(String.fromCharCodes(chars.sublist(i, i + 3)));
    }
  }
  return grams;
}

/// Shared trigrams over all trigrams (0–1); 1 means the same words.
double trigramSimilarity(String a, String b) {
  final left = trigrams(a);
  final right = trigrams(b);
  if (left.isEmpty && right.isEmpty) return a == b ? 1 : 0;
  final shared = left.where(right.contains).length;
  return shared / (left.length + right.length - shared);
}

/// Plan 6.3: "trigramas ≥ 0,6".
const similarNameThreshold = 0.6;

/// The composition as a comparable key: the set of (country, process) pairs,
/// order ignored (plan 6.3). Empty when there are no origins.
String componentsKey(Iterable<({String countryCode, String? process})> origins) =>
    ({for (final o in origins) '${o.countryCode}:${o.process ?? ''}'}.toList()..sort()).join(',');

class SimilarCandidate {
  const SimilarCandidate({required this.id, required this.nameKey, this.components});

  final String id;
  final String nameKey;

  /// `country:process` pairs joined by commas, in any order.
  final String? components;
}

enum SimilarReason { name, components }

class Similar {
  const Similar(this.id, this.reason, {this.dismissed = false});

  final String id;
  final SimilarReason reason;
  final bool dismissed;

  @override
  bool operator ==(Object other) =>
      other is Similar && other.id == id && other.reason == reason && other.dismissed == dismissed;

  @override
  int get hashCode => Object.hash(id, reason, dismissed);

  @override
  String toString() => 'Similar($id, ${reason.name}, dismissed: $dismissed)';
}

/// Block 6.3: which candidates of the same roaster look like this coffee, by
/// name (trigram similarity ≥ [similarNameThreshold]) or by the same set of
/// components. The API repeats it on submit and stores the result.
List<Similar> findSimilar(
  String nameKey,
  String components,
  Iterable<SimilarCandidate> candidates,
  Set<String> dismissed,
  int max,
) {
  final found = <Similar>[];
  for (final candidate in candidates) {
    final theirs = ((candidate.components ?? '').split(',').where((p) => p.isNotEmpty).toList()..sort()).join(',');
    final SimilarReason? reason;
    if (trigramSimilarity(nameKey, candidate.nameKey) >= similarNameThreshold) {
      reason = SimilarReason.name;
    } else if (components.isNotEmpty && components == theirs) {
      reason = SimilarReason.components;
    } else {
      reason = null;
    }
    if (reason != null) found.add(Similar(candidate.id, reason, dismissed: dismissed.contains(candidate.id)));
    if (found.length >= max) break;
  }
  return found;
}
