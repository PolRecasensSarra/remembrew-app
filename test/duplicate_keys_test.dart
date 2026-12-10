import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/duplicate_keys.dart';

/// The shared vectors (coffee-db schema/test-vectors, synced with the
/// catalog by tool/sync_schema.dart). The API runs the same ones.
final Map<String, dynamic> _v =
    jsonDecode(File('schema/test-vectors/normalization.json').readAsStringSync()) as Map<String, dynamic>;

List<Map<String, dynamic>> _cases(String section) => (_v[section] as List).cast<Map<String, dynamic>>();

void main() {
  group('shared vectors (schema/test-vectors/normalization.json)', () {
    for (final c in _cases('text')) {
      test('text "${c['in']}" → "${c['out']}"', () => expect(normalizeText(c['in'] as String), c['out']));
    }
    for (final c in _cases('roaster')) {
      test('roaster "${c['in']}" → "${c['out']}"', () => expect(roasterNameKey(c['in'] as String), c['out']));
    }
    for (final c in _cases('coffee')) {
      test(
        'coffee "${c['name']}" of "${c['roaster']}" → "${c['out']}"',
        () => expect(coffeeNameKey(c['name'] as String, c['roaster'] as String), c['out']),
      );
    }
    for (final c in _cases('similarity')) {
      test('"${c['a']}" ~ "${c['b']}": ${c['similar']}', () {
        expect(trigramSimilarity(c['a'] as String, c['b'] as String) >= similarNameThreshold, c['similar']);
      });
    }
    for (final c in _cases('components')) {
      test('components "${c['out']}"', () {
        final origins = [
          for (final o in (c['in'] as List).cast<Map<String, dynamic>>())
            (countryCode: o['countryCode'] as String, process: o['process'] as String?),
        ];
        expect(componentsKey(origins), c['out']);
      });
    }
    for (final c in _cases('findSimilar')) {
      test('findSimilar "${c['nameKey']}" (max ${c['max']})', () {
        final candidates = [
          for (final x in (c['candidates'] as List).cast<Map<String, dynamic>>())
            SimilarCandidate(
              id: x['id'] as String,
              nameKey: x['name_key'] as String,
              components: x['components'] as String?,
            ),
        ];
        final expected = [
          for (final x in (c['out'] as List).cast<Map<String, dynamic>>())
            Similar(
              x['id'] as String,
              SimilarReason.values.byName(x['reason'] as String),
              dismissed: x['dismissed'] as bool,
            ),
        ];
        expect(
          findSimilar(
            c['nameKey'] as String,
            c['components'] as String,
            candidates,
            (c['dismissed'] as List).cast<String>().toSet(),
            c['max'] as int,
          ),
          expected,
        );
      });
    }
  });

  group('keys', () {
    test('dedupe key is roaster id | name key', () => expect(dedupeKey('r1', 'burundi'), 'r1|burundi'));

    test('a name of only punctuation stays empty (the API answers 400)', () {
      expect(coffeeNameKey('!!!', 'Nomad'), '');
      expect(roasterNameKey('...'), '');
    });

    test('similarity is symmetric and 1 for equal texts', () {
      expect(trigramSimilarity('a b', 'a b'), 1);
      expect(trigramSimilarity('kenya', 'kenia'), trigramSimilarity('kenia', 'kenya'));
      expect(trigramSimilarity('', ''), 1);
      expect(trigramSimilarity('', 'x'), 0);
    });

    test('a Σ inside a word stays σ, only the last one is ς', () {
      expect(normalizeText('ΣΟΣ ΣΑ'), 'σος σα');
    });
  });

  test('the vectors cover every section the port implements', () {
    expect(_v.keys, containsAll(['text', 'roaster', 'coffee', 'similarity', 'components', 'findSimilar']));
  });
}
