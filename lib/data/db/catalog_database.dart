import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../../domain/catalog_coffee.dart';
import '../../domain/catalog_facets.dart';
import '../../domain/catalog_files.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/duplicate_keys.dart';
import '../../domain/enums.dart';
import '../../domain/gtin.dart';
import '../../domain/varieties.dart';

/// Version of the copy and when it was last checked against the server. A
/// null `version` means there is no copy yet.
typedef CatalogMeta = ({int? version, DateTime? checkedAt});

/// What [CatalogDatabase.search] found: the first matches of each group and
/// how many there are in all.
class CatalogSearchResult {
  const CatalogSearchResult({
    this.verified = const [],
    this.unverified = const [],
    this.verifiedCount = 0,
    this.unverifiedCount = 0,
  });

  final List<CatalogEntry> verified;
  final List<CatalogEntry> unverified;
  final int verifiedCount;
  final int unverifiedCount;
}

/// The copy of the published catalog on this phone: `catalog.db`, one for all
/// accounts. It is only a copy, so anything wrong with it (another schema, a
/// damaged file) is solved by starting empty and downloading it again.
class CatalogDatabase {
  CatalogDatabase._(this._factory, this.path, this._db);

  static const fileName = 'catalog.db';
  static const schemaVersion = 3;

  final DatabaseFactory _factory;
  final String path;
  Database _db;

  /// Called after a copy found damaged while in use was replaced by an empty
  /// one.
  void Function()? onReset;

  Future<void>? _rebuilding;

  /// Opens the copy at [path], emptying it when it cannot be read.
  static Future<CatalogDatabase> open(DatabaseFactory factory, String path) async =>
      CatalogDatabase._(factory, path, await _openHealthy(factory, path));

  Future<void> close() => _db.close();

  static const _tables = {
    'catalog_coffees':
        'id TEXT PRIMARY KEY, roaster_id TEXT, name TEXT, verified INTEGER, '
        'name_key TEXT, roaster_key TEXT, search_text TEXT, data TEXT, '
        // What the filters look at, so that searching does not decode `data`.
        // Lists are written as ",a,b," (notes as "|a|b|").
        'countries TEXT, processes TEXT, varieties TEXT, variety_names TEXT, '
        'best_for TEXT, notes TEXT, is_specialty INTEGER, is_decaf INTEGER, '
        'composition TEXT, sca_score REAL, altitude INTEGER, altitude_min INTEGER',
    'catalog_barcodes': 'barcode TEXT, coffee_id TEXT, PRIMARY KEY (barcode, coffee_id)',
    'catalog_roasters': 'id TEXT PRIMARY KEY, name TEXT, data TEXT',
    'catalog_merges': 'id TEXT PRIMARY KEY, into_id TEXT',
    'catalog_meta': 'key TEXT PRIMARY KEY, value TEXT',
  };

  static Future<Database> _openHealthy(DatabaseFactory factory, String path) async {
    Database? db;
    try {
      db = await _openFile(factory, path);
      final check = await db.rawQuery('PRAGMA quick_check');
      if (check.first.values.first != 'ok') throw StateError('damaged');
      for (final table in _tables.keys) {
        await db.query(table, limit: 1);
      }
      return db;
    } catch (_) {
      await db?.close();
      await factory.deleteDatabase(path);
      return _openFile(factory, path);
    }
  }

  static Future<Database> _openFile(DatabaseFactory factory, String path) => factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: schemaVersion,
      onCreate: (db, _) => _createTables(db),
      onUpgrade: (db, _, _) => _recreateTables(db),
      onDowngrade: (db, _, _) => _recreateTables(db),
    ),
  );

  static Future<void> _createTables(Database db) async {
    for (final MapEntry(key: name, value: columns) in _tables.entries) {
      await db.execute('CREATE TABLE $name ($columns)');
    }
    await db.execute(
      'CREATE INDEX catalog_coffees_keys ON catalog_coffees (roaster_key, name_key)',
    );
    await db.execute('CREATE INDEX catalog_coffees_roaster ON catalog_coffees (roaster_id)');
    await db.execute('CREATE INDEX catalog_barcodes_coffee ON catalog_barcodes (coffee_id)');
  }

  static Future<void> _recreateTables(Database db) async {
    final old = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata'",
    );
    for (final row in old) {
      await db.execute('DROP TABLE "${row['name']}"');
    }
    await _createTables(db);
  }

  /// Runs [action], rebuilding the copy if the file turns out to be damaged.
  Future<T> _run<T>(Future<T> Function(Database db) action) async {
    await _rebuilding;
    try {
      return await action(_db);
    } on DatabaseException catch (e) {
      final message = e.toString().toLowerCase();
      const damage = ['malformed', 'not a database', 'corrupt', 'no such table', 'no such column'];
      if (!damage.any(message.contains)) rethrow;
      await (_rebuilding ??= _rebuild().whenComplete(() {
        _rebuilding = null;
      }));
      return action(_db);
    }
  }

  Future<void> _rebuild() async {
    try {
      await _db.close();
    } catch (_) {
      // It is deleted anyway.
    }
    await _factory.deleteDatabase(path);
    _db = await _openFile(_factory, path);
    onReset?.call();
  }

  // ----------------------------------------------------------------- writing

  /// The server was asked and the copy is the published one.
  Future<void> setCheckedAt(DateTime at) =>
      _run((db) => _setMeta(db, 'checkedAt', at.millisecondsSinceEpoch));

  /// Swaps the whole copy for this one, in one transaction: cut short, the old
  /// copy stays. Merges are kept.
  Future<void> replaceAll({
    required int version,
    required List<CatalogCoffee> coffees,
    required List<CatalogRoaster> roasters,
    required DateTime checkedAt,
  }) => _run(
    (db) => db.transaction((txn) async {
      await txn.delete('catalog_coffees');
      await txn.delete('catalog_barcodes');
      await txn.delete('catalog_roasters');
      final names = <String, String>{};
      for (final r in roasters) {
        names[r.id] = r.name;
        await _putRoaster(txn, r);
      }
      for (final c in coffees) {
        await _putCoffee(txn, c, names[c.roasterId]);
      }
      await _setMeta(txn, 'version', version);
      await _setMeta(txn, 'checkedAt', checkedAt.millisecondsSinceEpoch);
    }),
  );

  /// Applies a chain of patches, all or none. Throws a [StateError] when it
  /// does not start at the version of the copy.
  Future<void> applyPatches(List<CatalogPatch> patches, {required DateTime checkedAt}) => _run(
    (db) => db.transaction((txn) async {
      final meta = await txn.query('catalog_meta', where: 'key = ?', whereArgs: const ['version']);
      var version = int.tryParse(meta.firstOrNull?['value'] as String? ?? '');
      // Roasters whose coffees need their search text again.
      final changed = <String>{};
      for (final patch in patches) {
        if (patch.from != version) throw StateError('patch does not fit');
        for (final r in patch.roasterUpserts) {
          if (await _roasterName(txn, r.id) != r.name) changed.add(r.id);
          await _putRoaster(txn, r);
        }
        for (final c in patch.upserts) {
          await _putCoffee(txn, c, await _roasterName(txn, c.roasterId));
        }
        for (final MapEntry(key: id, value: into) in patch.merges.entries) {
          await txn.insert('catalog_merges', {
            'id': id,
            'into_id': into,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          await _deleteCoffee(txn, id);
        }
        for (final id in patch.removals) {
          await _deleteCoffee(txn, id);
        }
        for (final id in patch.roasterRemovals) {
          await txn.delete('catalog_roasters', where: 'id = ?', whereArgs: [id]);
          changed.add(id);
        }
        version = patch.to;
      }
      for (final id in changed) {
        final name = await _roasterName(txn, id);
        final rows = await txn.query(
          'catalog_coffees',
          columns: ['data'],
          where: 'roaster_id = ?',
          whereArgs: [id],
        );
        for (final row in rows) {
          final coffee = _coffee(row['data']);
          if (coffee != null) await _putCoffee(txn, coffee, name);
        }
      }
      await _setMeta(txn, 'version', version!);
      await _setMeta(txn, 'checkedAt', checkedAt.millisecondsSinceEpoch);
    }),
  );

  static Future<void> _setMeta(DatabaseExecutor db, String key, int value) => db.insert(
    'catalog_meta',
    {'key': key, 'value': '$value'},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  /// Saves the ids of the popular coffees (from `version.json`). True when they
  /// are not what the copy had. Replacing the copy leaves them alone.
  Future<bool> setPopular(List<String> ids) => _run((db) async {
    final value = jsonEncode(ids);
    final rows = await db.query('catalog_meta', where: 'key = ?', whereArgs: const ['popular']);
    if (rows.firstOrNull?['value'] == value) return false;
    await db.insert('catalog_meta', {
      'key': 'popular',
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    return true;
  });

  static Future<void> _putRoaster(DatabaseExecutor db, CatalogRoaster r) => db.insert(
    'catalog_roasters',
    {'id': r.id, 'name': r.name, 'data': jsonEncode(r.json)},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  static Future<void> _putCoffee(DatabaseExecutor db, CatalogCoffee c, String? roaster) async {
    await db.insert('catalog_coffees', {
      'id': c.id,
      'roaster_id': c.roasterId,
      'name': c.name,
      'verified': c.verified ? 1 : 0,
      'name_key': coffeeNameKey(c.name, roaster ?? ''),
      'roaster_key': roasterNameKey(roaster ?? ''),
      'search_text': _searchText(c, roaster),
      'data': jsonEncode(c.json),
      ..._filterColumns(c),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await db.delete('catalog_barcodes', where: 'coffee_id = ?', whereArgs: [c.id]);
    for (final barcode in c.barcodes) {
      await db.insert('catalog_barcodes', {'barcode': barcode, 'coffee_id': c.id});
    }
  }

  static Map<String, Object?> _filterColumns(CatalogCoffee c) {
    String list(Iterable<String> values, [String mark = ',']) => '$mark${values.join(mark)}$mark';
    final varieties = <String, String>{};
    for (final o in c.origins) {
      for (final v in o.varieties) {
        final name = canonicalVariety(v.trim());
        if (name.isNotEmpty) varieties.putIfAbsent(name.toLowerCase(), () => name);
      }
    }
    final altitudes = [for (final o in c.origins) ?(o.altitudeMax ?? o.altitudeMin)];
    final lowest = [for (final o in c.origins) ?(o.altitudeMin ?? o.altitudeMax)];
    return {
      'countries': list({for (final o in c.origins) ?o.countryCode}),
      'processes': list({for (final o in c.origins) ?o.process?.name}),
      'varieties': list(varieties.keys),
      'variety_names': jsonEncode([...varieties.values]),
      'best_for': list(c.bestFor.map((b) => b.name)),
      'notes': list(c.roasterNotes.map((n) => n.toLowerCase()), '|'),
      'is_specialty': c.isSpecialty ? 1 : 0,
      'is_decaf': c.isDecaf ? 1 : 0,
      'composition': c.composition.name,
      'sca_score': c.scaScore,
      'altitude': altitudes.isEmpty ? null : altitudes.reduce(max),
      'altitude_min': lowest.isEmpty ? null : lowest.reduce(min),
    };
  }

  static Future<void> _deleteCoffee(DatabaseExecutor db, String id) async {
    await db.delete('catalog_coffees', where: 'id = ?', whereArgs: [id]);
    await db.delete('catalog_barcodes', where: 'coffee_id = ?', whereArgs: [id]);
  }

  /// Everything a coffee is found by. The name goes first: searching orders
  /// by it and knows from it whether the name starts with what was typed.
  static String _searchText(CatalogCoffee c, String? roaster) => normalizeText(
    [
      c.name,
      ?roaster,
      ?c.edition,
      for (final o in c.origins) ...[
        ?countryByCode(o.countryCode)?.name,
        ?o.region,
        ?o.producer,
        ...o.varieties,
        ?o.process?.label,
      ],
      ...c.roasterNotes,
    ].join(' '),
  );

  // ----------------------------------------------------------------- reading

  Future<CatalogMeta> meta() => _run((db) async {
    final rows = await db.query('catalog_meta');
    final values = {for (final r in rows) r['key']: r['value'] as String?};
    final checked = int.tryParse(values['checkedAt'] ?? '');
    return (
      version: int.tryParse(values['version'] ?? ''),
      checkedAt: checked == null ? null : DateTime.fromMillisecondsSinceEpoch(checked),
    );
  });

  Future<int> coffeeCount() => _run(
    (db) async => Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM catalog_coffees'))!,
  );

  /// The coffee with [id], or null. Merged ids are not followed: see
  /// [mergedInto].
  Future<CatalogEntry?> coffee(String id) async => (await coffees([id]))[id];

  /// The coffees with these [ids], by id; those not published are not there.
  Future<Map<String, CatalogEntry>> coffees(Iterable<String> ids) => _run((db) async {
    final all = ids.toSet().toList();
    final found = <String, CatalogEntry>{};
    // Old Android versions allow 999 parameters in a query.
    for (var i = 0; i < all.length; i += 500) {
      final chunk = all.sublist(i, i + 500 < all.length ? i + 500 : all.length);
      final rows = await db.rawQuery(
        'SELECT c.data, r.name AS roaster FROM catalog_coffees c '
        'LEFT JOIN catalog_roasters r ON r.id = c.roaster_id '
        'WHERE c.id IN (${_marks(chunk.length)})',
        chunk,
      );
      for (final row in rows) {
        final coffee = _coffee(row['data']);
        if (coffee != null) {
          found[coffee.id] = CatalogEntry(coffee, roasterName: row['roaster'] as String?);
        }
      }
    }
    return found;
  });

  /// The coffee with this barcode, written as UPC-A or as EAN-13. Null also
  /// for a code that does not identify coffees.
  Future<CatalogEntry?> coffeeByBarcode(String code) async =>
      (await coffeesByBarcode(code)).firstOrNull;

  /// Every coffee with this barcode (see [coffeeByBarcode]), by id.
  Future<List<CatalogEntry>> coffeesByBarcode(String code) async {
    final forms = gtinForms(code.trim());
    final rows = await _run(
      (db) => db.query(
        'catalog_barcodes',
        columns: ['coffee_id'],
        where: 'barcode IN (${_marks(forms.length)})',
        whereArgs: forms,
        orderBy: 'coffee_id',
      ),
    );
    return _inOrder({for (final r in rows) r['coffee_id'] as String}.toList());
  }

  /// The coffees with these keys (`roasterNameKey` and `coffeeNameKey` of
  /// `duplicate_keys.dart`).
  Future<List<CatalogEntry>> coffeesByKeys({
    required String roasterKey,
    required String nameKey,
  }) async {
    final rows = await _run(
      (db) => db.query(
        'catalog_coffees',
        columns: ['id'],
        where: 'roaster_key = ? AND name_key = ?',
        whereArgs: [roasterKey, nameKey],
        orderBy: 'id',
      ),
    );
    return _inOrder([for (final r in rows) r['id'] as String]);
  }

  /// Every coffee whose roaster has this key, by id.
  Future<List<CatalogEntry>> coffeesByRoasterKey(String roasterKey) async {
    final rows = await _run(
      (db) => db.query(
        'catalog_coffees',
        columns: ['id'],
        where: 'roaster_key = ?',
        whereArgs: [roasterKey],
        orderBy: 'id',
      ),
    );
    return _inOrder([for (final r in rows) r['id'] as String]);
  }

  /// The coffees that have every word of [text] and pass [filter], except
  /// those [excluding]. With neither text nor filters there are none. Names
  /// that start with the text go first, then by name; at most [limit] of each
  /// group.
  ///
  /// Of [filter], only what the catalog knows counts: not the text query, the
  /// roast level, the package forms or anything personal. The roaster counts
  /// by id (`roasterIds`).
  Future<CatalogSearchResult> search(
    String text, {
    CoffeeFilter filter = const CoffeeFilter(),
    Set<String> excluding = const {},
    int limit = 100,
  }) async {
    final query = normalizeText(text);
    final (conditions, args) = _filterConditions(filter);
    if (query.isEmpty && conditions.isEmpty) return const CatalogSearchResult();
    final words = query.isEmpty ? const <String>[] : query.split(' ');
    final where = [
      ...List.filled(words.length, 'instr(search_text, ?) > 0'),
      ...conditions,
    ].join(' AND ');
    final rows = await _run(
      (db) => db.rawQuery(
        'SELECT id, verified FROM catalog_coffees WHERE $where '
        'ORDER BY ${query.isEmpty ? '' : 'instr(search_text, ?) = 1 DESC, '}search_text, id',
        [...words, ...args, if (query.isNotEmpty) query],
      ),
    );
    final verified = <String>[];
    final unverified = <String>[];
    for (final row in rows) {
      final id = row['id'] as String;
      if (excluding.contains(id)) continue;
      (row['verified'] == 1 ? verified : unverified).add(id);
    }
    return CatalogSearchResult(
      verified: await _inOrder(verified.take(limit).toList()),
      unverified: await _inOrder(unverified.take(limit).toList()),
      verifiedCount: verified.length,
      unverifiedCount: unverified.length,
    );
  }

  /// The SQL conditions of [f], with their arguments: values of one filter are
  /// alternatives, different filters add up. Same rules as the library's
  /// (`filter_query.dart`), without `json_extract` (old Android versions).
  static (List<String>, List<Object?>) _filterConditions(CoffeeFilter f) {
    final conditions = <String>[];
    final args = <Object?>[];

    void anyOf(String column, Iterable<String> values, [String mark = ',']) {
      if (values.isEmpty) return;
      conditions.add('(${values.map((_) => 'instr($column, ?) > 0').join(' OR ')})');
      args.addAll(values.map((v) => '$mark$v$mark'));
    }

    void equals(String condition, Object? value) {
      if (value == null) return;
      conditions.add(condition);
      args.add(value);
    }

    anyOf('countries', f.countries);
    anyOf('processes', f.processes.map((p) => p.name));
    anyOf('varieties', f.varieties.map((v) => v.toLowerCase()));
    // An "omni" roast is suitable for every method.
    if (f.bestFor.isNotEmpty) {
      anyOf('best_for', {...f.bestFor.map((b) => b.name), BrewTarget.omni.name});
    }
    anyOf('notes', [
      for (final c in f.flavorCategories)
        for (final d in c.descriptors) d.toLowerCase(),
    ], '|');
    equals('is_specialty = ?', f.specialty == null ? null : (f.specialty! ? 1 : 0));
    equals('is_decaf = ?', f.decaf == null ? null : (f.decaf! ? 1 : 0));
    equals('composition = ?', f.composition?.name);
    equals('sca_score >= ?', f.minSca);
    equals('altitude >= ?', f.minAltitude);
    if (f.roasterIds.isNotEmpty) {
      conditions.add('roaster_id IN (${_marks(f.roasterIds.length)})');
      args.addAll(f.roasterIds);
    }
    equals('altitude_min <= ?', f.maxAltitude);
    return (conditions, args);
  }

  /// What the filters look at, for every coffee that has every word of [text]
  /// (all of them when it is empty).
  Future<CatalogFacets> facets(String text) async {
    final query = normalizeText(text);
    final words = query.isEmpty ? const <String>[] : query.split(' ');
    final rows = await _run(
      (db) => db.query(
        'catalog_coffees',
        columns: [
          'verified',
          'roaster_id',
          'countries',
          'processes',
          'varieties',
          'best_for',
          'notes',
          'is_specialty',
          'is_decaf',
          'composition',
          'sca_score',
          'altitude',
          'altitude_min',
        ],
        where: words.isEmpty ? null : List.filled(words.length, 'instr(search_text, ?) > 0').join(' AND '),
        whereArgs: words.isEmpty ? null : words,
      ),
    );
    return CatalogFacets([for (final row in rows) CatalogFacet.fromRow(row)]);
  }

  /// The [n] countries with the most coffees in the copy, then by name.
  Future<List<String>> topCountries(int n) async => [
    for (final (code, _) in (await countries()).take(n)) code,
  ];

  /// Every country with at least one coffee in the copy and how many it has,
  /// most first, then by name. Codes the app does not know are left out.
  Future<List<(String, int)>> countries() async {
    final rows = await _run((db) => db.query('catalog_coffees', columns: ['countries']));
    final counts = <String, int>{};
    for (final row in rows) {
      for (final code in (row['countries'] as String? ?? '').split(',')) {
        if (code.isNotEmpty && countryByCode(code) != null) counts[code] = (counts[code] ?? 0) + 1;
      }
    }
    return [for (final code in _top(counts, counts.length, countryName)) (code, counts[code]!)];
  }

  /// The newest verified coffee with a photo, not discontinued, that has one
  /// origin only and it is in [code]; null when there is none.
  Future<CatalogEntry?> coverOfCountry(String code) async {
    final rows = await _run(
      (db) => db.query(
        'catalog_coffees',
        columns: ['id'],
        where: 'verified = 1 AND countries = ?',
        whereArgs: [',$code,'],
        orderBy: 'id DESC',
      ),
    );
    for (final entry in await _inOrder([for (final r in rows) r['id'] as String])) {
      final c = entry.coffee;
      if (c.photo != null && !c.discontinued && c.origins.length == 1) return entry;
    }
    return null;
  }

  /// The [n] varieties with the most coffees in the copy, then by name.
  Future<List<String>> topVarieties(int n) async {
    final (counts, names) = await _varietyCounts();
    return [for (final key in _top(counts, n, (k) => k)) names[key]!];
  }

  /// Every variety of the copy, by name.
  Future<List<String>> varieties() async {
    final (_, names) = await _varietyCounts();
    return [for (final key in names.keys.toList()..sort()) names[key]!];
  }

  /// Coffees per variety and how each is written, both by its lower case.
  Future<(Map<String, int>, Map<String, String>)> _varietyCounts() async {
    final rows = await _run((db) => db.query('catalog_coffees', columns: ['variety_names']));
    final counts = <String, int>{};
    final names = <String, String>{};
    for (final row in rows) {
      final list = _json(row['variety_names']);
      if (list is! List) continue;
      for (final name in list.whereType<String>()) {
        final key = name.toLowerCase();
        counts[key] = (counts[key] ?? 0) + 1;
        names.putIfAbsent(key, () => name);
      }
    }
    return (counts, names);
  }

  static List<String> _top(Map<String, int> counts, int n, String Function(String) name) {
    final keys = counts.keys.toList()
      ..sort((a, b) {
        final more = counts[b]!.compareTo(counts[a]!);
        return more != 0 ? more : name(a).compareTo(name(b));
      });
    return keys.take(n).toList();
  }

  // ---------------------------------------------------------------- Discover

  /// The [n] newest verified coffees with a photo, not discontinued. Ids are
  /// UUID v7: the greater, the newer.
  Future<List<CatalogEntry>> newest(int n) => _browse(limit: n);

  /// Every verified coffee with a photo, not discontinued, newest first.
  Future<List<CatalogEntry>> browsable() => _browse();

  Future<List<CatalogEntry>> _browse({int? limit}) async {
    final rows = await _run(
      (db) => db.query('catalog_coffees', columns: ['id'], where: 'verified = 1', orderBy: 'id DESC'),
    );
    final ids = [for (final r in rows) r['id'] as String];
    final found = <CatalogEntry>[];
    for (var i = 0; i < ids.length && (limit == null || found.length < limit); i += 50) {
      final chunk = ids.sublist(i, i + 50 < ids.length ? i + 50 : ids.length);
      for (final entry in await _inOrder(chunk)) {
        if (entry.coffee.photo != null && !entry.coffee.discontinued) found.add(entry);
        if (limit != null && found.length >= limit) break;
      }
    }
    return found;
  }

  /// The most popular coffees, in the order the server gave them, leaving out
  /// those no longer in the copy, not verified, discontinued or without photo.
  Future<List<CatalogEntry>> popular() async {
    final rows = await _run(
      (db) => db.query('catalog_meta', where: 'key = ?', whereArgs: const ['popular']),
    );
    final ids = _json(rows.firstOrNull?['value']);
    if (ids is! List) return const [];
    final found = await _inOrder(ids.whereType<String>().toList());
    return [
      for (final e in found)
        if (e.coffee.verified && !e.coffee.discontinued && e.coffee.photo != null) e,
    ];
  }

  /// The roasters with at least one coffee in the copy: the ones with most
  /// coffees with a photo first, then with most coffees, then by name.
  Future<List<DiscoverRoaster>> discoverRoasters() async {
    final rows = await _run(
      (db) => db.rawQuery(
        'SELECT c.id, c.roaster_id, c.data, r.name AS roaster FROM catalog_coffees c '
        'JOIN catalog_roasters r ON r.id = c.roaster_id ORDER BY c.id DESC',
      ),
    );
    final byRoaster = <String, ({String name, List<CatalogEntry> coffees})>{};
    for (final row in rows) {
      final coffee = _coffee(row['data']);
      if (coffee == null) continue;
      final roaster = row['roaster'] as String;
      (byRoaster[row['roaster_id'] as String] ??= (name: roaster, coffees: <CatalogEntry>[]))
          .coffees
          .add(CatalogEntry(coffee, roasterName: roaster));
    }
    int withPhoto(List<CatalogEntry> list) => list.where((e) => e.coffee.photo != null).length;
    final roasters = [
      for (final MapEntry(key: id, value: r) in byRoaster.entries)
        (
          roaster: DiscoverRoaster(
            id: id,
            name: r.name,
            covers: [
              ...r.coffees.where((e) => e.coffee.photo != null && !e.coffee.discontinued),
              ...r.coffees.where((e) => e.coffee.photo == null),
            ].take(4).toList(),
          ),
          photos: withPhoto(r.coffees),
          total: r.coffees.length,
        ),
    ];
    roasters.sort((a, b) {
      final photos = b.photos.compareTo(a.photos);
      if (photos != 0) return photos;
      final total = b.total.compareTo(a.total);
      return total != 0 ? total : a.roaster.name.toLowerCase().compareTo(b.roaster.name.toLowerCase());
    });
    return [for (final r in roasters) r.roaster];
  }

  Future<List<CatalogEntry>> _inOrder(List<String> ids) async {
    final found = await coffees(ids);
    return [for (final id in ids) ?found[id]];
  }

  /// The id that [id] ends up in after following every merge, or null when it
  /// was never merged. A loop of merges stops before it starts again.
  Future<String?> mergedInto(String id) => _run((db) async {
    final seen = {id};
    var at = id;
    while (true) {
      final rows = await db.query('catalog_merges', where: 'id = ?', whereArgs: [at]);
      final next = rows.firstOrNull?['into_id'] as String?;
      if (next == null || !seen.add(next)) break;
      at = next;
    }
    return at == id ? null : at;
  });

  /// Every roaster of the catalog, by name.
  Future<List<CatalogRoaster>> roasters() => _run(
    (db) async => [
      for (final row in await db.query('catalog_roasters', orderBy: 'name, id'))
        ?CatalogRoaster.fromJson(_json(row['data'])),
    ],
  );

  Future<String?> roasterName(String roasterId) => _run((db) => _roasterName(db, roasterId));

  static Future<String?> _roasterName(DatabaseExecutor db, String id) async {
    final rows = await db.query(
      'catalog_roasters',
      columns: ['name'],
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.firstOrNull?['name'] as String?;
  }

  static String _marks(int count) => List.filled(count, '?').join(',');

  static Object? _json(Object? data) {
    try {
      return data is String ? jsonDecode(data) : null;
    } on FormatException {
      return null;
    }
  }

  static CatalogCoffee? _coffee(Object? data) => CatalogCoffee.fromJson(_json(data));
}
