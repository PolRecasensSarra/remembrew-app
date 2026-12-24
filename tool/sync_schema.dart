// Brings the shared catalog schema into the app (Coffee DB plan, block 4.1).
//
// coffee-db/schema/catalog.json is the single source of the closed lists.
// The app keeps a copy pinned to a tag (schema/catalog.json) and generates
// Dart from it (lib/data/catalog/catalog_schema.g.dart). A test fails when
// the generated file does not match the copy. The shared test vectors
// (schema/test-vectors) come from the same tag: the Dart ports (duplicate
// keys, block 6) must give the same results as the API.
//
// Usage (from the app folder):
//   dart run tool/sync_schema.dart schema-v2          download tag schema-v2 and generate
//   dart run tool/sync_schema.dart --from <file>      copy a local catalog.json (and the
//                                                    test-vectors folder next to it) and generate
//   dart run tool/sync_schema.dart                    generate again from the copy
import 'dart:convert';
import 'dart:io';

const schemaPath = 'schema/catalog.json';
const generatedPath = 'lib/data/catalog/catalog_schema.g.dart';
const vectorsDir = 'schema/test-vectors';

/// Vector files of coffee-db's schema/test-vectors that the app runs.
const vectorFiles = ['normalization.json', 'gtin.json'];
const _repoRaw = 'https://raw.githubusercontent.com/PolRecasensSarra/coffee-db';

/// Dart names of the lists the app already has; new lists get PascalCase.
const _enumNames = {
  'form': 'CoffeeForm',
  'roastLevel': 'RoastLevel',
  'process': 'ProcessMethod',
  'species': 'Species',
  'composition': 'Composition',
  'bestFor': 'BrewTarget',
  'certification': 'Certification',
  'decafMethod': 'DecafMethod',
  'continent': 'Continent',
};

final _identifier = RegExp(r'^[a-z][A-Za-z0-9]*$');

Future<void> main(List<String> args) async {
  try {
    final String json;
    final vectors = <String, String>{};
    if (args.isEmpty) {
      json = File(schemaPath).readAsStringSync();
    } else if (args.first == '--from' && args.length == 2) {
      json = File(args[1]).readAsStringSync();
      final dir = File(args[1]).parent.path;
      for (final name in vectorFiles) {
        vectors[name] = File('$dir/test-vectors/$name').readAsStringSync();
      }
    } else if (args.length == 1 && args.first.startsWith('schema-v')) {
      json = await _download(args.first, 'catalog.json');
      checkTag(json, args.first);
      for (final name in vectorFiles) {
        vectors[name] = await _download(args.first, 'test-vectors/$name');
      }
    } else {
      stderr.writeln('Usage: dart run tool/sync_schema.dart [schema-vN | --from <file>]');
      exitCode = 64;
      return;
    }
    final dart = renderDart(json);
    File(schemaPath)
      ..createSync(recursive: true)
      ..writeAsStringSync(json);
    File(generatedPath)
      ..createSync(recursive: true)
      ..writeAsStringSync(dart);
    for (final MapEntry(key: name, value: body) in vectors.entries) {
      jsonDecode(body); // never write a file that is not JSON
      File('$vectorsDir/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(body);
    }
    stdout.writeln(
      'Wrote $schemaPath, $generatedPath'
      '${vectors.isEmpty ? '' : ' and ${vectors.length} vector file(s)'} (${tagOf(json)})',
    );
  } on FormatException catch (e) {
    stderr.writeln('Invalid catalog: ${e.message}');
    exitCode = 1;
  }
}

Future<String> _download(String tag, String path) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse('$_repoRaw/$tag/schema/$path'));
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    if (response.statusCode != 200) {
      throw FormatException('HTTP ${response.statusCode} for $path at tag $tag');
    }
    return body;
  } finally {
    client.close();
  }
}

/// The tag that publishes this schema version: `schema-vN`.
String tagOf(String json) => 'schema-v${_decode(json)['schemaVersion']}';

/// A tag must hold the schema version it is named after.
void checkTag(String json, String tag) {
  if (tagOf(json) != tag) {
    throw FormatException('$tag holds ${tagOf(json)}');
  }
}

Map<String, Object?> _decode(String json) {
  final data = jsonDecode(json);
  if (data is! Map<String, Object?> || data['schemaVersion'] is! int) {
    throw const FormatException('schemaVersion is missing');
  }
  return data;
}

String _str(Object? value) {
  final s = value as String;
  final escaped = s
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$')
      .replaceAll('\n', r'\n');
  return "'$escaped'";
}

String _pascal(String key) => key[0].toUpperCase() + key.substring(1);

String _checked(Object? value) {
  final name = value as String;
  if (!_identifier.hasMatch(name)) {
    throw FormatException('"$name" is not a valid camelCase value');
  }
  return name;
}

/// The Dart source generated from a catalog.json.
String renderDart(String json) {
  final data = _decode(json);
  final version = data['schemaVersion'] as int;
  final enums = data['enums'] as Map<String, Object?>;
  final out = StringBuffer()
    ..writeln('// GENERATED by tool/sync_schema.dart from schema/catalog.json '
        '(coffee-db tag schema-v$version). Do not edit.')
    ..writeln()
    ..writeln('/// Version of the shared catalog schema this app was built with.')
    ..writeln('const int catalogSchemaVersion = $version;');

  for (final entry in enums.entries) {
    final type = _enumNames[entry.key] ?? _pascal(entry.key);
    out
      ..writeln()
      ..writeln('enum $type {');
    final values = entry.value as List<Object?>;
    for (final (i, raw) in values.indexed) {
      final item = raw as Map<String, Object?>;
      final end = i == values.length - 1 ? ';' : ',';
      out.writeln('  ${_checked(item['value'])}(${_str(item['label'])})$end');
    }
    out
      ..writeln()
      ..writeln('  const $type(this.english);')
      ..writeln()
      ..writeln('  /// Its English name. The app shows `label`, in its own language.')
      ..writeln('  final String english;')
      ..writeln('}');
  }

  out
    ..writeln()
    ..writeln('class CatalogCountry {')
    ..writeln('  const CatalogCountry(this.code, this.name, this.continent);')
    ..writeln('  final String code;')
    ..writeln('  final String name;')
    ..writeln('  final Continent continent;')
    ..writeln('}')
    ..writeln()
    ..writeln('const List<CatalogCountry> catalogCountries = [');
  for (final raw in data['countries'] as List<Object?>) {
    final c = raw as Map<String, Object?>;
    out.writeln('  CatalogCountry(${_str(c['code'])}, ${_str(c['name'])}, '
        'Continent.${_checked(c['continent'])}),');
  }
  out
    ..writeln('];')
    ..writeln()
    ..writeln('const List<String> catalogVarieties = [');
  for (final v in data['varieties'] as List<Object?>) {
    out.writeln('  ${_str(v)},');
  }
  out
    ..writeln('];')
    ..writeln()
    ..writeln('class CatalogFlavorCategory {')
    ..writeln('  const CatalogFlavorCategory(this.value, this.label, this.color, this.descriptors);')
    ..writeln('  final String value;')
    ..writeln('  final String label;')
    ..writeln()
    ..writeln('  /// ARGB, ready for `Color(color)`.')
    ..writeln('  final int color;')
    ..writeln('  final List<String> descriptors;')
    ..writeln('}')
    ..writeln()
    ..writeln('const List<CatalogFlavorCategory> catalogFlavorWheel = [');
  for (final raw in data['flavorWheel'] as List<Object?>) {
    final c = raw as Map<String, Object?>;
    final hex = c['color'] as String;
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(hex)) {
      throw FormatException('"$hex" is not a #RRGGBB color');
    }
    final color = '0xFF${hex.substring(1).toUpperCase()}';
    out.writeln('  CatalogFlavorCategory(${_str(c['value'])}, ${_str(c['label'])}, $color, [');
    for (final d in c['descriptors'] as List<Object?>) {
      out.writeln('    ${_str(d)},');
    }
    out.writeln('  ]),');
  }
  out
    ..writeln('];')
    ..writeln()
    ..writeln('/// Maximum sizes (text in characters, lists in items) the API accepts.')
    ..writeln('abstract final class CatalogLimits {');
  for (final entry in (data['limits'] as Map<String, Object?>).entries) {
    if (entry.key.startsWith(r'$')) continue;
    out.writeln('  static const int ${_checked(entry.key)} = ${entry.value as int};');
  }
  out.writeln('}');
  return out.toString();
}
