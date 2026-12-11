import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/uuid_v7.dart';

void main() {
  final v7 = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

  test('has the shape of a UUID v7: version 7, variant 10, lower case', () {
    for (var i = 0; i < 200; i++) {
      final id = newUuidV7();
      expect(id, matches(v7));
      expect(id, id.toLowerCase());
      expect(isUuidV7(id), isTrue);
    }
  });

  test('the first 48 bits are the time in milliseconds', () {
    final at = DateTime.utc(2026, 12, 11, 18, 30, 15, 123);
    final id = newUuidV7(now: at);
    final hex = id.replaceAll('-', '').substring(0, 12);
    expect(int.parse(hex, radix: 16), at.millisecondsSinceEpoch);
  });

  test('two in a row are different, and later ones sort after earlier ones', () {
    final a = newUuidV7(now: DateTime.utc(2026, 1, 1));
    final b = newUuidV7(now: DateTime.utc(2026, 1, 1));
    expect(a, isNot(b));
    final ids = [
      for (var day = 1; day <= 30; day++) newUuidV7(now: DateTime.utc(2026, 6, day)),
    ];
    expect([...ids]..sort(), ids);
  });

  test('the random generator can be given (same seed, same random part)', () {
    final at = DateTime.utc(2026, 5, 5);
    expect(newUuidV7(now: at, random: Random(1)), newUuidV7(now: at, random: Random(1)));
  });

  test('isUuidV7 rejects other text and other versions', () {
    expect(isUuidV7(''), isFalse);
    expect(isUuidV7('not a uuid'), isFalse);
    expect(isUuidV7('01900000-0000-4000-8000-000000000001'), isFalse); // v4
    expect(isUuidV7('01900000-0000-7000-c000-000000000001'), isFalse); // other variant
    expect(isUuidV7('01900000-0000-7000-8000-00000000000A'), isFalse); // upper case
    expect(isUuidV7('01900000-0000-7000-8000-000000000001'), isTrue);
  });
}
