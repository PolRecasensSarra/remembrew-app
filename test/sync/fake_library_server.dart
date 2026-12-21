import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/sync/library_sync_api.dart';

import '../api/fake_tokens.dart';

typedef _Item = ({Map<String, Object?>? data, int updatedAt});

/// `POST /v1/library/sync` as the API does it: last write wins with the
/// server's time, cursors, pages and full resync. One user per instance.
class FakeLibraryServer {
  static const page = 500;
  static const tombstoneMs = 90 * 24 * 60 * 60 * 1000;

  final items = <(String, String), _Item>{};

  /// The body of every request.
  final requests = <Map<String, Object?>>[];
  final sizes = <int>[];

  /// Answers this instead, while set. Null means no network.
  http.Response? Function()? fail;

  /// Past the day's maximum: uploads are a 429, downloads go on.
  bool limited = false;

  /// Runs before a request is answered: what happens meanwhile.
  Future<void> Function()? meanwhile;

  int now = DateTime(2026, 12, 16).millisecondsSinceEpoch;

  LibrarySyncApi api() => LibrarySyncApi(
    ApiClient(
      Uri.parse('https://api.test'),
      MockClient(_handle),
      FakeTokens(),
      sleeper: (_) async {},
    ),
  );

  /// Purges the deletions, as the daily job does after 90 days.
  void purge() => items.removeWhere((_, item) => item.data == null);

  Future<http.Response> _handle(http.Request request) async {
    if (fail case final answer?) {
      return answer() ?? (throw http.ClientException('offline'));
    }
    await meanwhile?.call();
    sizes.add(request.bodyBytes.length);
    final body =
        jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, Object?>;
    requests.add(body);
    if (limited && (body['changes'] as List).isNotEmpty) {
      return http.Response(
        jsonEncode({
          'error': {'code': 'rateLimited', 'message': ''},
        }),
        429,
      );
    }
    now += 1000;

    final changes = (body['changes'] as List).cast<Map<String, Object?>>();
    assert(changes.length <= page);
    var stamp = now;
    for (final item in items.values) {
      if (item.updatedAt >= stamp) stamp = item.updatedAt + 1;
    }
    final written = <(String, String)>{};
    for (final c in changes) {
      final key = (c['kind'] as String, c['id'] as String);
      assert(written.add(key));
      items[key] = (data: c['data'] as Map<String, Object?>?, updatedAt: stamp);
    }

    final given = (body['cursor'] as String?)?.split('|');
    final resync = given != null && int.parse(given[3]) < now - tombstoneMs;
    final fresh = given == null || resync;
    final after = fresh
        ? (0, '', '')
        : (int.parse(given[0]), given[1], given[2]);
    final safe = fresh ? now : int.parse(given[3]);
    int compare((int, String, String) a, (int, String, String) b) =>
        a.$1 != b.$1
        ? a.$1.compareTo(b.$1)
        : a.$2 != b.$2
        ? a.$2.compareTo(b.$2)
        : a.$3.compareTo(b.$3);
    final rows = [
      for (final MapEntry(:key, :value) in items.entries)
        if (!written.contains(key) &&
            compare((value.updatedAt, key.$1, key.$2), after) > 0)
          (at: (value.updatedAt, key.$1, key.$2), data: value.data),
    ]..sort((a, b) => compare(a.at, b.at));
    final sent = rows.take(page).toList();
    final more = sent.length == page;
    final String cursor;
    if (more) {
      final last = sent.last.at;
      cursor = '${last.$1}|${last.$2}|${last.$3}|$safe';
    } else if (changes.isNotEmpty) {
      cursor = '$stamp|~||$now';
    } else if (sent.isNotEmpty) {
      final last = sent.last.at;
      cursor = '${last.$1}|${last.$2}|${last.$3}|$now';
    } else {
      cursor = fresh ? '0|~||$now' : '${after.$1}|${after.$2}|${after.$3}|$now';
    }
    return http.Response.bytes(
      utf8.encode(
        jsonEncode({
          'changes': [
            for (final row in sent)
              {
                'kind': row.at.$2,
                'id': row.at.$3,
                'data': row.data,
                'updatedAt': row.at.$1,
                'deleted': row.data == null,
              },
          ],
          'cursor': cursor,
          'more': more,
          'resync': resync,
          'accepted': changes.length,
          'stamp': changes.isEmpty ? null : stamp,
        }),
      ),
      200,
    );
  }
}
