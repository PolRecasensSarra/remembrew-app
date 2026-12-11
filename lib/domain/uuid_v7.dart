import 'dart:math';

final _secure = Random.secure();

final _uuidV7 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

/// A new UUID v7 (RFC 9562): 48 bits of Unix milliseconds, version `7`,
/// variant `10`, and the rest random. Lower case, with hyphens. Ids made
/// later sort after earlier ones.
String newUuidV7({DateTime? now, Random? random}) {
  final rng = random ?? _secure;
  final ms = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  for (var i = 0; i < 6; i++) {
    bytes[i] = (ms >> (8 * (5 - i))) & 0xff;
  }
  bytes[6] = 0x70 | (bytes[6] & 0x0f);
  bytes[8] = 0x80 | (bytes[8] & 0x3f);
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// True when [s] is a UUID v7 as written by [newUuidV7].
bool isUuidV7(String s) => _uuidV7.hasMatch(s);
