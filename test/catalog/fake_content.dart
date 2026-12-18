import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/content_client.dart';

import '../api/fake_tokens.dart';

/// A published coffee with every mandatory field; [extra] adds or replaces
/// (a null value removes the key).
Map<String, Object?> coffeeJson(
  String id, {
  String name = 'Kiamabara',
  String roaster = 'r1',
  bool verified = true,
  List<String> barcodes = const [],
  Map<String, Object?> extra = const {},
}) {
  final json = <String, Object?>{
    'id': id,
    'slug': id,
    'name': name,
    'roasterId': roaster,
    'verified': verified,
    'limitedEdition': false,
    'discontinued': false,
    'composition': 'singleOrigin',
    'bestFor': <String>[],
    'isDecaf': false,
    'isSpecialty': true,
    'roasterNotes': <String>[],
    'certifications': <String>[],
    'origins': [
      {'countryCode': 'KE', 'varieties': <String>[]},
    ],
    'packages': [
      if (barcodes.isEmpty) {'form': 'wholeBean', 'weightG': 250},
      for (final b in barcodes) {'form': 'wholeBean', 'barcode': b},
    ],
    'updatedAt': 1000,
    ...extra,
  };
  json.removeWhere((_, value) => value == null);
  return json;
}

Map<String, Object?> roasterJson(String id, String name, {bool verified = true}) => {
  'id': id,
  'name': name,
  'countryCode': 'ES',
  'verified': verified,
};

Map<String, Object?> patchJson(
  int from,
  int to, {
  List<Object?> upserts = const [],
  List<String> removals = const [],
  Map<String, String> merges = const {},
  List<Object?> roasterUpserts = const [],
  List<String> roasterRemovals = const [],
}) => {
  'from': from,
  'to': to,
  'upserts': upserts,
  'removals': removals,
  'merges': [
    for (final MapEntry(:key, :value) in merges.entries) {'id': key, 'into': value},
  ],
  'roasters': {'upserts': roasterUpserts, 'removals': roasterRemovals},
};

List<int> gz(Object? json) => gzip.encode(utf8.encode(jsonEncode(json)));

/// The content server in memory: what is published and what was asked for.
class FakeContent {
  final requests = <http.Request>[];
  final tokens = FakeTokens();
  final _files = <String, List<int>>{};
  final _patches = <({int from, int to, String file})>[];

  int version = 0;
  Map<String, Object?>? _versionFile;

  /// Answers instead of the files when it returns something.
  Future<http.Response?> Function(http.Request request)? answer;

  Iterable<String> get paths => requests.map((r) => r.url.path);

  late final client = ContentClient(
    Uri.parse('https://content.example'),
    MockClient((request) async {
      requests.add(request);
      final custom = await answer?.call(request);
      if (custom != null) return custom;
      final path = request.url.path;
      if (path == '/data/version.json' && _versionFile != null) {
        return http.Response(jsonEncode(_versionFile), 200);
      }
      final file = _files[path];
      return file == null ? http.Response('', 404) : http.Response.bytes(file, 200);
    }),
    tokens,
  );

  /// Publishes a whole catalog as version [v].
  void publish(
    int v,
    List<Object?> coffees, {
    List<Object?>? roasters,
    String? sha,
    int? extraBytes,
    List<String>? popular,
  }) {
    version = v;
    Map<String, Object?> add(String name, Object? json) {
      final bytes = gz(json);
      _files['/data/$name'] = bytes;
      return {
        'file': name,
        'bytes': bytes.length + (extraBytes ?? 0),
        'sha256': sha ?? sha256.convert(bytes).toString(),
      };
    }

    _versionFile = {
      'version': v,
      'schemaVersion': 3,
      'publishedAt': 1,
      'full': add('coffees-$v.json.gz', {'version': v, 'coffees': coffees}),
      'roasters': add('roasters-$v.json.gz', {
        'version': v,
        'roasters': roasters ?? [roasterJson('r1', 'Nomad')],
      }),
      'patches': [
        for (final p in _patches) {'from': p.from, 'to': p.to, 'file': p.file},
      ],
      ?(popular == null ? null : 'popular'): popular,
    };
  }

  /// Offers [patch] under its name, from the next [publish] on.
  void addPatch(int from, int to, Map<String, Object?> patch) {
    final file = 'patches/$from-$to.json.gz';
    _files['/data/$file'] = gz(patch);
    _patches.add((from: from, to: to, file: file));
  }

  void removeFile(String name) => _files.remove('/data/$name');
}
