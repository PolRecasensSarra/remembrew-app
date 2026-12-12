import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/gtin.dart';

/// The shared vectors of coffee-db (schema/test-vectors/gtin.json).
final _cases =
    ((jsonDecode(File('schema/test-vectors/gtin.json').readAsStringSync())
                as Map<String, dynamic>)['cases']
            as List)
        .cast<Map<String, dynamic>>();

void main() {
  group('shared vectors (schema/test-vectors/gtin.json)', () {
    for (final c in _cases) {
      test('${c['note']}: "${c['code']}"', () {
        expect(isValidGtin(c['code'] as String), c['valid']);
        expect(isCatalogBarcode(c['code'] as String), c['catalog']);
      });
    }
  });

  test('a UPC-A and its EAN-13 are the same code', () {
    expect(gtinForms('036000291452'), ['036000291452', '0036000291452']);
    expect(gtinForms('0036000291452'), ['0036000291452', '036000291452']);
    expect(gtinForms('4006381333931'), ['4006381333931']);
    expect(gtinForms('96385074'), ['96385074']);
  });
}
