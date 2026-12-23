import 'dart:math';

import 'catalog_coffee.dart';
import 'duplicate_keys.dart';

/// The coffees of [catalog] that the text read on a bag can be, best first: at
/// most [max], and none when nothing fits well enough.
///
/// A coffee that is not in the catalog often looks like another of its roaster,
/// so these are only suggestions: never open one without asking.
List<CatalogEntry> matchLabel(
  String text,
  Iterable<CatalogEntry> catalog, {
  int max = 3,
}) {
  final label = LabelText(text);
  if (label.isEmpty) return const [];
  final scored =
      [
        for (final entry in catalog)
          (entry: entry, score: labelScore(label, entry)),
      ]..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : a.entry.id.compareTo(b.entry.id);
      });
  if (scored.isEmpty) return const [];
  final least = _max(minLabelScore, scored.first.score - labelScoreGap);
  return [
    for (final s in scored.take(max))
      if (s.score >= least) s.entry,
  ];
}

/// Below this a coffee is not suggested.
const minLabelScore = 2.2;

/// Nor when the best one has this much more.
const labelScoreGap = 1.0;

/// How much of [entry] is written on the label. The name counts 2, the roaster
/// 1.5, the country 0.5, the region and the producer 0.4 each, the altitude 0.3.
double labelScore(LabelText label, CatalogEntry entry) {
  final coffee = entry.coffee;
  final roaster = [
    for (final word in roasterNameKey(entry.roasterName ?? '').split(' '))
      if (word.isNotEmpty && !_articles.contains(word)) word,
  ];
  final byRoaster =
      1.5 * _average([for (final word in roaster) label.has(word)]);
  var score = byRoaster;

  final name = squash(coffee.name);
  if (_countryWords.contains(name)) {
    // "Colombia" is the name of a coffee of many roasters: it says something
    // only next to its own.
    if (byRoaster >= 1.4) score += label.has(name);
  } else {
    var byName = label.has(name) * min(1, name.length / 6);
    if (byName == 0) {
      final words = [
        for (final word in normalizeText(coffee.name).split(' '))
          if (word.length > 3 &&
              !_countryWords.contains(word) &&
              !_nameWords.contains(word))
            word,
      ];
      byName = 0.7 * _average([for (final word in words) label.has(word)]);
    }
    score += 2 * byName;
  }

  final origins = coffee.origins;
  score +=
      0.5 *
      _average([
        for (final o in origins)
          (countryNames[o.countryCode] ?? const []).any(
                (n) => label.has(n, exact: true) > 0,
              )
              ? 1
              : 0,
      ]);
  final first = origins.firstOrNull;
  if (first != null) {
    for (final value in [first.region, first.producer]) {
      final written = squash(value ?? '');
      score += 0.4 * label.has(written.substring(0, min(25, written.length)));
    }
    final altitude = first.altitudeMin ?? 0;
    if (altitude > 0 && label.has('$altitude', exact: true) > 0) score += 0.3;
  }
  return score;
}

/// The text of a label, ready to look for words in it. Without spaces: the
/// reader joins and splits words.
class LabelText {
  LabelText(String text) : _text = squash(text);

  final String _text;
  final _seen = <String, double>{};

  bool get isEmpty => _text.isEmpty;

  /// 1 when [phrase] is there, less with some wrong letters (one in five at
  /// most), 0 when it is not. Short ones have to be exact.
  double has(String phrase, {bool exact = false}) {
    if (phrase.isEmpty) return 0;
    if (_text.contains(phrase)) return 1;
    if (exact || phrase.length < 5) return 0;
    return _seen[phrase] ??= _close(phrase);
  }

  /// The fewest changes that turn [phrase] into some piece of the text.
  double _close(String phrase) {
    final allowed = phrase.length ~/ 5;
    var row = List<int>.generate(phrase.length + 1, (i) => i);
    var best = row.last;
    for (var t = 0; t < _text.length; t++) {
      final next = List<int>.filled(phrase.length + 1, 0);
      for (var p = 1; p <= phrase.length; p++) {
        final same = _text.codeUnitAt(t) == phrase.codeUnitAt(p - 1);
        next[p] = min(
          row[p - 1] + (same ? 0 : 1),
          min(row[p], next[p - 1]) + 1,
        );
      }
      row = next;
      best = min(best, row.last);
    }
    return best <= allowed ? 1 - best / phrase.length : 0;
  }
}

/// Lower case, without accents, spaces or punctuation.
String squash(String text) => normalizeText(text).replaceAll(' ', '');

double _average(List<double> values) =>
    values.isEmpty ? 0 : values.reduce((a, b) => a + b) / values.length;

double _max(double a, double b) => a > b ? a : b;

const _articles = {'el', 'la', 'los', 'las', 'the'};

/// Words of names that say nothing about which coffee it is.
const _nameWords = {
  'coffee',
  'blend',
  'roast',
  'espresso',
  'filter',
  'filtro',
  'finca',
  'decaf',
};

final _countryWords = {for (final names in countryNames.values) ...names};

/// How bags write each country of `countries.dart`: Spanish, Catalan, English
/// and, when it differs, French, Italian, Portuguese or German. Squashed.
const countryNames = <String?, List<String>>{
  'BI': ['burundi'],
  'CM': ['camerun', 'cameroon', 'cameroun', 'kamerun'],
  'CD': ['congo'],
  'ET': ['etiopia', 'ethiopia', 'ethiopie', 'athiopien'],
  'KE': ['kenia', 'kenya'],
  'MW': ['malawi', 'malaui'],
  'RW': ['ruanda', 'rwanda'],
  'TZ': ['tanzania', 'tanzanie', 'tansania'],
  'UG': ['uganda', 'ouganda'],
  'ZM': ['zambia', 'zambie', 'sambia'],
  'ZW': ['zimbabue', 'zimbabwe', 'simbabwe'],
  'CI': [
    'costademarfil',
    'costadivori',
    'ivorycoast',
    'cotedivoire',
    'costadavorio',
  ],
  'MG': ['madagascar', 'madagaskar'],
  'CR': ['costarica'],
  'SV': ['elsalvador', 'salvador'],
  'GT': ['guatemala'],
  'HN': ['honduras', 'hondures'],
  'MX': ['mexico', 'mexic', 'mejico', 'mexique', 'messico', 'mexiko'],
  'NI': ['nicaragua'],
  'PA': ['panama'],
  'CU': ['cuba', 'kuba'],
  'DO': ['republicadominicana', 'dominicanrepublic'],
  'HT': ['haiti'],
  'JM': ['jamaica', 'jamaique', 'jamaika'],
  'PR': ['puertorico', 'portorico'],
  'BO': ['bolivia', 'bolivie', 'bolivien'],
  'BR': ['brasil', 'brazil', 'bresil', 'brasile', 'brasilien'],
  'CO': ['colombia', 'colombie', 'kolumbien'],
  'EC': ['ecuador', 'equador', 'equateur'],
  'PE': ['peru', 'perou'],
  'VE': ['venezuela', 'venecuela'],
  'CN': ['china', 'xina', 'yunnan'],
  'IN': ['india', 'inde', 'indien'],
  'ID': ['indonesia', 'indonesie', 'indonesien', 'sumatra', 'sulawesi'],
  'LA': ['laos'],
  'MM': ['myanmar', 'birmania'],
  'NP': ['nepal'],
  'PH': ['filipinas', 'filipines', 'philippines'],
  'TH': ['tailandia', 'thailand', 'thailandia'],
  'TL': ['timor'],
  'VN': ['vietnam'],
  'YE': ['yemen', 'iemen'],
  'TW': ['taiwan'],
  'PG': ['papuanuevaguinea', 'papuanovaguinea', 'papuanewguinea', 'papua'],
  'AU': ['australia'],
  'US': ['hawai', 'hawaii', 'kona'],
};
