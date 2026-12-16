import '../api/api_client.dart';

/// One item as it is uploaded. [data] null means it was deleted.
class SyncItem {
  const SyncItem(this.kind, this.id, this.data);

  final String kind;
  final String id;
  final Map<String, Object?>? data;

  Map<String, Object?> toJson() => {'kind': kind, 'id': id, 'data': data};
}

/// One answer of `POST /v1/library/sync`.
class SyncPage {
  const SyncPage({
    required this.changes,
    required this.cursor,
    required this.more,
    required this.resync,
  });

  /// What changed in the cloud since the cursor, without what was just sent.
  final List<SyncItem> changes;
  final String cursor;

  /// There are more pages.
  final bool more;

  /// The cursor was too old: these pages are the whole library.
  final bool resync;
}

/// The user's library in the cloud.
class LibrarySyncApi {
  const LibrarySyncApi(this.client);

  final ApiClient client;

  /// Sends [changes] and asks for what is new since [cursor]. Throws an
  /// [ApiException].
  Future<SyncPage> sync(String? cursor, List<SyncItem> changes) async {
    final response = await client.send('POST', '/v1/library/sync', body: {
      'cursor': cursor,
      'changes': [for (final c in changes) c.toJson()],
    });
    final body = response.body;
    final list = body?['changes'];
    final next = body?['cursor'];
    final more = body?['more'];
    final resync = body?['resync'];
    if (list is! List || next is! String || more is! bool || resync is! bool) {
      throw const BadResponse();
    }
    return SyncPage(
      changes: [for (final c in list) _item(c)],
      cursor: next,
      more: more,
      resync: resync,
    );
  }

  static SyncItem _item(Object? json) {
    if (json is! Map<String, Object?>) throw const BadResponse();
    final kind = json['kind'];
    final id = json['id'];
    final data = json['data'];
    final deleted = json['deleted'];
    if (kind is! String ||
        id is! String ||
        deleted is! bool ||
        (!deleted && data is! Map<String, Object?>)) {
      throw const BadResponse();
    }
    return SyncItem(kind, id, deleted ? null : data as Map<String, Object?>);
  }
}
