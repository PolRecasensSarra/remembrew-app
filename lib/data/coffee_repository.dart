import 'dart:async';
import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../domain/catalog_coffee.dart';
import '../domain/coffee_filter.dart';
import '../domain/coffee_search.dart';
import '../domain/enums.dart';
import '../domain/equipment.dart';
import '../domain/library_facets.dart';
import '../domain/models.dart';
import '../domain/package_barcode.dart';
import '../domain/stats.dart';
import '../domain/tasting_words.dart';
import '../domain/uuid_v7.dart';
import 'db/filter_query.dart';
import 'db/schema.dart';
import 'legacy_migration.dart';

/// Aggregated numbers for You and its Stats screen.
class LibraryStats {
  LibraryStats({
    this.uncountedByCurrency = const {},
    required this.coffeeCount,
    required this.specialtyCount,
    required this.purchaseCount,
    required this.totalSpent,
    required this.totalKg,
    required this.averageRating,
    required this.byCountry,
    required this.byProcess,
    required this.byRoast,
    required this.topRated,
  });

  final int coffeeCount;
  final int specialtyCount;
  final int purchaseCount;
  final double totalSpent;
  final double totalKg;
  final double? averageRating;
  final Map<String, int> byCountry;
  final Map<ProcessMethod, int> byProcess;
  final Map<RoastLevel, int> byRoast;
  final List<Coffee> topRated;

  /// Purchases with a price in another currency than the one asked for, by
  /// currency code: "Spent" leaves them out.
  final Map<String, int> uncountedByCurrency;
}

/// All persistence for the personal coffee library.
class CoffeeRepository {
  CoffeeRepository(this.db);

  final Database db;
  final _changes = StreamController<int>.broadcast();
  int _revision = 0;

  /// Emits an increasing revision number after every write.
  Stream<int> get changes => _changes.stream;

  void _notify() => _changes.add(++_revision);

  Future<void> close() async {
    await _changes.close();
    await db.close();
  }

  /// Notes that the account's settings changed, for the cloud sync.
  Future<void> noteSettingsChange() async {
    await db.transaction((txn) async {
      await txn.delete('sync_outbox', where: "kind = 'settings'");
      await txn.insert('sync_outbox', {'kind': 'settings', 'uuid': 'account'});
    });
    _notify();
  }

  // ---------------------------------------------------------------- queries

  static const _listColumns = '''
        (SELECT MAX(p.date) FROM purchases p WHERE p.coffee_id = c.id) AS last_purchase,
        (SELECT COUNT(*) FROM purchases p WHERE p.coffee_id = c.id) AS purchase_count,
        (SELECT e.name || ' · ' || r.drink FROM recipes r
           JOIN equipment e ON e.id = r.equipment_id
           WHERE r.coffee_id = c.id AND r.is_favorite = 1
           ORDER BY r.updated_at DESC LIMIT 1) AS favorite_recipe,
        (SELECT e.type FROM recipes r
           JOIN equipment e ON e.id = r.equipment_id
           WHERE r.coffee_id = c.id AND r.is_favorite = 1
           ORDER BY r.updated_at DESC LIMIT 1) AS favorite_recipe_type''';

  /// Coffees matching [filter]. In [ShelfView.library], one item per coffee
  /// with the state of its current bag (see [currentBag]). In
  /// [ShelfView.atHome], one item per coffee and state (open / unopened) of
  /// the bags still at home; coffees with no bag at home are left out.
  /// The Wishlist has its own query: [wishlist].
  Future<List<CoffeeListItem>> search(CoffeeFilter filter) async {
    final items = await switch (filter.shelf) {
      ShelfView.atHome => _atHome(filter),
      ShelfView.library => _library(filter),
    };
    final search = CoffeeSearch(filter.query);
    return [
      for (final item in items)
        if (search.matches(item.coffee) &&
            (filter.flavorCategories.isEmpty ||
                filter.flavorCategories.any(flavoursOf(item.coffee).contains)))
          item,
    ];
  }

  /// The whole library as the filter menu needs it (see [LibraryFacets]).
  Future<LibraryFacets> libraryFacets() async {
    final items = await search(const CoffeeFilter());
    final bags = <int, List<({CoffeeForm form, bool atHome})>>{};
    final coffees = {for (final i in items) i.coffee.id!: i.coffee};
    for (final r in await db.rawQuery(
        'SELECT p.coffee_id, p.form, ${atHomeBag('p')} AS at_home FROM purchases p')) {
      final id = r['coffee_id'] as int;
      final coffee = coffees[id];
      if (coffee == null) continue;
      bags.putIfAbsent(id, () => []).add((
        form: CoffeeForm.values.asNameMap()[r['form']] ?? coffee.form,
        atHome: r['at_home'] == 1,
      ));
    }
    final equipment = <int, Set<int>>{};
    for (final r in await db.query('recipes', columns: ['coffee_id', 'equipment_id'])) {
      equipment.putIfAbsent(r['coffee_id'] as int, () => {}).add(r['equipment_id'] as int);
    }
    return LibraryFacets([
      for (final MapEntry(key: id, value: coffee) in coffees.entries)
        LibraryFacet(coffee, bags: bags[id] ?? const [], equipmentIds: equipment[id] ?? const {}),
    ]);
  }

  // --------------------------------------------------------------- wishlist

  /// What is on the wishlist, in [sort] order (the last added first by
  /// default): library coffees and coffees of the Coffee DB that are not in the
  /// library (no `id`, only a `catalogId`). The Wishlist has no filters: it is
  /// a short shopping list.
  Future<List<CoffeeListItem>> wishlist({WishlistSort sort = WishlistSort.added}) async {
    // The state only feeds the card's tag: a bag at home now ("At home"),
    // else one bought before ("Bought before").
    final rows = await db.rawQuery('''
      SELECT c.*, $_listColumns, w.added_at AS wish_added, w.id AS wish_id,
        CASE WHEN EXISTS (SELECT 1 FROM purchases p
                          WHERE p.coffee_id = c.id AND ${atHomeBag('p')}) THEN 'unopened'
             WHEN EXISTS (SELECT 1 FROM purchases p WHERE p.coffee_id = c.id)
               THEN 'finished'
             ELSE 'none' END AS bag_state
      FROM wishlist w JOIN coffees c ON c.id = w.coffee_id
    ''');
    final entries = [
      for (final (i, item) in (await _items(rows)).indexed)
        (item: item, added: rows[i]['wish_added'] as int, id: rows[i]['wish_id'] as int),
    ];
    // The catalog is in another file: its entries are read from their copy.
    for (final r in await db.query('wishlist', where: 'coffee_id IS NULL')) {
      final entry = CatalogEntry.fromSnapshot(r['catalog_snapshot'] as String?);
      if (entry == null) continue;
      entries.add((
        item: CoffeeListItem(entry.toCoffee(), null, 0),
        added: r['added_at'] as int,
        id: r['id'] as int,
      ));
    }
    int byId(CoffeeListItem a, CoffeeListItem b) =>
        (a.coffee.id ?? 0).compareTo(b.coffee.id ?? 0);
    int byName(CoffeeListItem a, CoffeeListItem b) =>
        _noCase(a.coffee.name).compareTo(_noCase(b.coffee.name));
    int byRoaster(CoffeeListItem a, CoffeeListItem b) {
      final x = a.coffee.roaster ?? '', y = b.coffee.roaster ?? '';
      if (x.isEmpty != y.isEmpty) return x.isEmpty ? 1 : -1;
      final order = _noCase(x).compareTo(_noCase(y));
      return order != 0 ? order : byName(a, b);
    }

    entries.sort((a, b) {
      final order = switch (sort) {
        WishlistSort.added => b.added.compareTo(a.added),
        WishlistSort.roaster => byRoaster(a.item, b.item),
        WishlistSort.name => byName(a.item, b.item),
      };
      if (order != 0) return order;
      if (sort == WishlistSort.added) return b.id.compareTo(a.id);
      final ids = byId(a.item, b.item);
      return ids != 0 ? ids : a.id.compareTo(b.id);
    });
    return [for (final e in entries) e.item];
  }

  /// SQLite's NOCASE: only the letters A to Z have no case.
  static String _noCase(String text) =>
      text.replaceAllMapped(RegExp('[A-Z]'), (m) => m[0]!.toLowerCase());

  Future<List<CoffeeListItem>> _library(CoffeeFilter filter) async {
    final clause = buildFilterClause(filter);
    // Same choice as currentBag(): the last opened bag at home, else the first
    // bought still sealed, else the last bought.
    final rank = 'CASE WHEN NOT ${atHomeBag('p')} THEN 2 '
        'WHEN p.opened_date IS NOT NULL THEN 0 ELSE 1 END';
    final rows = await db.rawQuery('''
      SELECT c.*, $_listColumns,
        b.roast_date AS bag_roast, b.opened_date AS bag_opened, b.form AS bag_form,
        CASE WHEN NOT ${atHomeBag('b')} THEN b.finished_date END AS bag_finished,
        CASE WHEN b.id IS NULL THEN 'none'
             WHEN NOT ${atHomeBag('b')} THEN 'finished'
             WHEN b.opened_date IS NOT NULL THEN 'open'
             ELSE 'unopened' END AS bag_state
      FROM coffees c
      LEFT JOIN purchases b ON b.id = (
        SELECT p.id FROM purchases p WHERE p.coffee_id = c.id
        ORDER BY $rank,
          CASE $rank WHEN 0 THEN -p.opened_date WHEN 1 THEN p.date ELSE -p.date END,
          CASE $rank WHEN 1 THEN p.id ELSE -p.id END
        LIMIT 1)
      WHERE ${clause.where}
      ORDER BY ${orderByFor(filter.sort, reversed: filter.sortReversed)}
    ''', clause.args);
    return _items(rows);
  }

  Future<List<CoffeeListItem>> _atHome(CoffeeFilter filter) async {
    final clause = buildFilterClause(filter);
    // Only the bags bought in the forms asked for, also for the count.
    final bag = [
      atHomeBag('p'),
      if (filter.forms.isNotEmpty) bagInForms('p', filter.forms),
    ].join(' AND ');
    // One row per coffee and state. SQLite takes the bare roast_date and
    // form from the row that gives the MAX / MIN: the last opened bag, the first bought
    // sealed one.
    final rows = await db.rawQuery('''
      SELECT c.*, $_listColumns,
        h.roast AS bag_roast, h.opened AS bag_opened, h.form AS bag_form, NULL AS bag_finished,
        h.state AS bag_state, h.bag_count
      FROM coffees c
      JOIN (
        SELECT p.coffee_id, 'open' AS state, COUNT(*) AS bag_count,
          MAX(p.opened_date) AS opened, p.roast_date AS roast, p.form AS form,
          NULL AS first_bought
        FROM purchases p
        WHERE $bag AND p.opened_date IS NOT NULL
        GROUP BY p.coffee_id
        UNION ALL
        SELECT p.coffee_id, 'unopened', COUNT(*), NULL, p.roast_date, p.form, MIN(p.date)
        FROM purchases p
        WHERE $bag AND p.opened_date IS NULL
        GROUP BY p.coffee_id
      ) h ON h.coffee_id = c.id
      WHERE ${clause.where}
      ORDER BY ${orderByFor(filter.sort, reversed: filter.sortReversed)}
    ''', clause.args);
    return _items(rows);
  }

  /// Every open bag at home, the last opened first: two of the same coffee are
  /// two. At most 8, for the home screen widget.
  Future<List<({Coffee coffee, Purchase bag})>> openBags() async {
    final rows = await db.rawQuery('''
      SELECT p.* FROM purchases p
      WHERE ${atHomeBag('p')} AND p.opened_date IS NOT NULL
      ORDER BY p.opened_date DESC, p.id DESC LIMIT 8''');
    final coffees = <int, Coffee?>{};
    final bags = <({Coffee coffee, Purchase bag})>[];
    for (final bag in rows.map(Purchase.fromRow)) {
      final coffee = coffees[bag.coffeeId] ??= await getCoffee(bag.coffeeId);
      if (coffee != null) bags.add((coffee: coffee, bag: bag));
    }
    return bags;
  }

  Future<List<CoffeeListItem>> _items(List<Map<String, Object?>> rows) async {
    final ids = rows.map((r) => r['id'] as int).toSet();
    final origins = await _originsFor(ids);
    final packages = await _packagesFor(ids);
    return [
      for (final r in rows)
        CoffeeListItem(
          Coffee.fromRow(r, origins: origins[r['id']] ?? [], packages: packages[r['id']]),
          _date(r['last_purchase']),
          r['purchase_count'] as int? ?? 0,
          favoriteRecipe: r['favorite_recipe'] as String?,
          favoriteRecipeType: switch (r['favorite_recipe_type']) {
            final String t => EquipmentType.values.asNameMap()[t],
            _ => null,
          },
          roastDate: _date(r['bag_roast']),
          openedDate: _date(r['bag_opened']),
          finishedDate: _date(r['bag_finished']),
          bagForm: CoffeeForm.values.asNameMap()[r['bag_form']],
          state: BagState.values.byName(r['bag_state'] as String? ?? 'none'),
          bagCount: (r['bag_count'] as num?)?.toInt() ?? 0,
        ),
    ];
  }

  static DateTime? _date(Object? v) =>
      v == null ? null : DateTime.fromMillisecondsSinceEpoch((v as num).toInt());

  Future<Map<int, List<Origin>>> _originsFor(Iterable<int> ids, [DatabaseExecutor? from]) async {
    final list = ids.toList();
    if (list.isEmpty) return {};
    final result = <int, List<Origin>>{};
    // SQLite has a limit on bound variables; chunk to be safe.
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, i + 500 > list.length ? list.length : i + 500);
      final rows = await (from ?? db).query(
        'coffee_origins',
        where: 'coffee_id IN (${List.filled(chunk.length, '?').join(',')})',
        whereArgs: chunk,
        orderBy: 'position',
      );
      for (final r in rows) {
        result.putIfAbsent(r['coffee_id'] as int, () => []).add(Origin.fromRow(r));
      }
    }
    return result;
  }

  /// The formats of the coffees [ids], in order, by coffee id.
  Future<Map<int, List<CoffeePackage>>> _packagesFor(Iterable<int> ids,
      [DatabaseExecutor? from]) async {
    final list = ids.toList();
    final result = <int, List<CoffeePackage>>{};
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, i + 500 > list.length ? list.length : i + 500);
      final rows = await (from ?? db).query(
        'coffee_packages',
        where: 'coffee_id IN (${List.filled(chunk.length, '?').join(',')})',
        whereArgs: chunk,
        orderBy: 'position, id',
      );
      for (final r in rows) {
        result.putIfAbsent(r['coffee_id'] as int, () => []).add(CoffeePackage.fromRow(r));
      }
    }
    return result;
  }

  /// The coffees matching [where], read with [from] (a transaction).
  Future<List<Coffee>> coffeesWhere(DatabaseExecutor from, String where,
          [List<Object?>? args]) async =>
      _coffees(await from.query('coffees', where: where, whereArgs: args, orderBy: 'id'), from);

  Future<List<Coffee>> _coffees(List<Map<String, Object?>> rows, [DatabaseExecutor? from]) async {
    final ids = rows.map((r) => r['id'] as int).toList();
    final origins = await _originsFor(ids, from);
    final packages = await _packagesFor(ids, from);
    return [
      for (final r in rows)
        Coffee.fromRow(r, origins: origins[r['id']] ?? [], packages: packages[r['id']]),
    ];
  }

  /// Everything the Stats screen needs, in one read.
  Future<StatsData> statsData() async => StatsData(
    coffees: await _coffees(await db.query('coffees')),
    purchases: (await db.query('purchases')).map(Purchase.fromRow).toList(),
  );

  Future<Coffee?> getCoffee(int id) async {
    final rows = await db.query('coffees', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return (await _coffees(rows)).single;
  }

  Future<CoffeeDetail?> getDetail(int id) async {
    final coffee = await getCoffee(id);
    if (coffee == null) return null;
    final purchases = await db.query('purchases',
        where: 'coffee_id = ?', whereArgs: [id], orderBy: 'date DESC, id DESC');
    final recipes = (await db.query('recipes',
            where: 'coffee_id = ?',
            whereArgs: [id],
            orderBy: 'is_favorite DESC, drink COLLATE NOCASE, id'))
        .map(Recipe.fromRow)
        .toList();
    final equipment = {for (final e in await listEquipment()) e.id!: e};
    return CoffeeDetail(
      coffee,
      purchases.map(Purchase.fromRow).toList(),
      recipes,
      equipment,
    );
  }

  /// Every coffee with a format that has this barcode.
  Future<List<Coffee>> findByBarcode(String barcode) async {
    final rows = await db.query('coffees',
        where: 'id IN (SELECT coffee_id FROM coffee_packages WHERE barcode = ?)',
        whereArgs: [barcode.trim()],
        orderBy: 'id');
    return _coffees(rows);
  }

  Future<List<String>> roasters() async {
    final rows = await db.rawQuery(
        "SELECT DISTINCT roaster FROM coffees WHERE roaster IS NOT NULL AND roaster != '' "
        'ORDER BY roaster COLLATE NOCASE');
    return rows.map((r) => r['roaster'] as String).toList();
  }

  Future<List<String>> usedCountryCodes() async {
    final rows = await db.rawQuery(
        'SELECT DISTINCT country_code FROM coffee_origins '
        'WHERE country_code IS NOT NULL ORDER BY country_code');
    return rows.map((r) => r['country_code'] as String).toList();
  }

  /// Every tasting note used (roaster notes, flavour and aroma tags), most
  /// frequent first, once each however they are written.
  Future<List<String>> tastingNotes() async {
    const cols = ['roaster_notes', 'flavor_tags', 'aroma_tags'];
    final rows = await db.query('coffees', columns: cols);
    final counts = <String, int>{};
    final display = <String, String>{};
    for (final r in rows) {
      for (final col in cols) {
        final raw = r[col];
        if (raw is! String || raw.isEmpty) continue;
        final Object? decoded;
        try {
          decoded = jsonDecode(raw);
        } on FormatException {
          continue;
        }
        if (decoded is! List) continue;
        for (final v in decoded) {
          final note = v.toString().trim();
          if (note.isEmpty) continue;
          final key = noteKey(note);
          counts[key] = (counts[key] ?? 0) + 1;
          display.putIfAbsent(key, () => note);
        }
      }
    }
    final keys = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return [for (final k in keys) display[k]!];
  }

  Future<List<String>> shops() async {
    final rows = await db.rawQuery(
        "SELECT DISTINCT shop FROM purchases WHERE shop IS NOT NULL AND shop != '' "
        'ORDER BY shop COLLATE NOCASE');
    return rows.map((r) => r['shop'] as String).toList();
  }

  // ----------------------------------------------------------------- writes

  /// Inserts or updates a coffee with its components and formats. Returns its id.
  Future<int> saveCoffee(Coffee coffee) async {
    coffee.updatedAt = DateTime.now();
    final id = await db.transaction((txn) => writeCoffee(txn, coffee));
    _notify();
    return id;
  }

  /// Writes [coffee] as it is, inside the transaction [txn].
  Future<int> writeCoffee(DatabaseExecutor txn, Coffee coffee) async {
    final int id;
    if (coffee.id == null) {
      id = await txn.insert('coffees', coffee.toRow());
      coffee.id = id;
    } else {
      id = coffee.id!;
      final before = (await txn.query('coffees',
              columns: ['uuid', 'photo_path', 'photo_id'], where: 'id = ?', whereArgs: [id]))
          .firstOrNull;
      await txn.update('coffees', coffee.toRow(), where: 'id = ?', whereArgs: [id]);
      if (before != null && before['photo_path'] != coffee.photoPath) {
        await _photoChanged(txn, id, before, coffee.photoPath);
      }
      await txn.delete('coffee_origins', where: 'coffee_id = ?', whereArgs: [id]);
      await txn.delete('coffee_packages', where: 'coffee_id = ?', whereArgs: [id]);
    }
    for (var i = 0; i < coffee.origins.length; i++) {
      await txn.insert('coffee_origins', coffee.origins[i].toRow(id, i));
    }
    for (var i = 0; i < coffee.packages.length; i++) {
      await txn.insert('coffee_packages', coffee.packages[i].toRow(id, i));
    }
    return id;
  }

  /// The coffee's photo changed on this phone (card BumxdFXf): a removed one
  /// that was in the cloud is noted to be deleted there; a new one is to be
  /// uploaded (`photo_local_id` NULL) and replaces whatever was to be deleted.
  Future<void> _photoChanged(
      DatabaseExecutor txn, int id, Map<String, Object?> before, String? now) async {
    if (now == null) {
      await txn.update('coffees', {'photo_id': null, 'photo_local_id': null},
          where: 'id = ?', whereArgs: [id]);
      final uuid = before['uuid'] as String?;
      if (before['photo_id'] != null && uuid != null) {
        await txn.rawInsert('INSERT OR IGNORE INTO photo_deletes (uuid) VALUES (?)', [uuid]);
      }
    } else {
      await txn.update('coffees', {'photo_local_id': null}, where: 'id = ?', whereArgs: [id]);
      final uuid = before['uuid'] as String?;
      if (uuid != null) {
        await txn.delete('photo_deletes', where: 'uuid = ?', whereArgs: [uuid]);
      }
    }
  }

  /// Runs [action] in one transaction and tells the listeners only when it
  /// says that something changed.
  Future<void> update(Future<bool> Function(Transaction txn) action) async {
    if (await db.transaction(action)) _notify();
  }

  Future<void> setFavorite(int id, bool value) async {
    await db.update('coffees', {'is_favorite': value ? 1 : 0},
        where: 'id = ?', whereArgs: [id]);
    _notify();
  }

  /// Deletes the coffee. One of the Coffee DB stays on the wishlist: as another
  /// library coffee of the same entry, else as the entry itself.
  Future<void> deleteCoffee(int id) async {
    await db.transaction((txn) async {
      final wished = await txn.query('wishlist', where: 'coffee_id = ?', whereArgs: [id]);
      if (wished.isNotEmpty) {
        final coffee = (await txn.query('coffees',
                columns: ['catalog_id', 'catalog_snapshot'], where: 'id = ?', whereArgs: [id]))
            .single;
        final catalogId = coffee['catalog_id'] as String?;
        if (catalogId != null) {
          final other = await libraryCoffeeFor(catalogId, from: txn, except: id);
          await moveWishlistRow(txn, wished.single,
              coffeeId: other,
              catalogId: other == null ? catalogId : null,
              snapshot: other == null ? coffee['catalog_snapshot'] as String? : null);
        }
      }
      await txn.delete('coffees', where: 'id = ?', whereArgs: [id]);
    });
    _notify();
  }

  /// Saves a bag. A new bag means the coffee was bought, so it leaves the
  /// wishlist in the same transaction (see [wishlistAddedAt] to offer undo).
  Future<int> savePurchase(Purchase p) async {
    final int id;
    if (p.id == null) {
      id = await db.transaction((txn) async {
        final id = await txn.insert('purchases', p.toRow());
        await txn.delete('wishlist', where: 'coffee_id = ?', whereArgs: [p.coffeeId]);
        return id;
      });
      p.id = id;
    } else {
      id = p.id!;
      await db.update('purchases', p.toRow(), where: 'id = ?', whereArgs: [id]);
    }
    _notify();
    return id;
  }

  Future<void> deletePurchase(int id) async {
    await db.delete('purchases', where: 'id = ?', whereArgs: [id]);
    _notify();
  }

  Future<bool> isWishlisted(int coffeeId) async =>
      await wishlistAddedAt(coffeeId) != null;

  /// When [coffeeId] was put on the wishlist, or null if it is not on it.
  Future<DateTime?> wishlistAddedAt(int coffeeId) async {
    final rows = await db.query('wishlist',
        columns: ['added_at'], where: 'coffee_id = ?', whereArgs: [coffeeId]);
    return rows.isEmpty ? null : _date(rows.first['added_at']);
  }

  /// Puts a library coffee on the wishlist. Does nothing if it is already
  /// there. [addedAt] restores the original date when undoing a removal.
  Future<void> addToWishlist(int coffeeId, {DateTime? addedAt}) async {
    await db.insert(
      'wishlist',
      {
        'uuid': newUuidV7(),
        'coffee_id': coffeeId,
        'added_at': (addedAt ?? DateTime.now()).millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    _notify();
  }

  Future<void> removeFromWishlist(int coffeeId) async {
    await db.delete('wishlist', where: 'coffee_id = ?', whereArgs: [coffeeId]);
    _notify();
  }

  // ---------------------------------------------------------------- catalog

  /// The library coffee linked to the catalog entry [catalogId], or null. Of
  /// several, always the last added.
  Future<int?> libraryCoffeeFor(String catalogId, {DatabaseExecutor? from, int? except}) async {
    final rows = await (from ?? db).query('coffees',
        columns: ['id'],
        where: except == null ? 'catalog_id = ?' : 'catalog_id = ? AND id != ?',
        whereArgs: [catalogId, ?except],
        orderBy: 'created_at DESC, id DESC',
        limit: 1);
    return rows.isEmpty ? null : rows.first['id'] as int;
  }

  /// The catalog entries the library has a coffee of.
  Future<Set<String>> libraryCatalogIds() async {
    final rows = await db.query('coffees',
        columns: ['catalog_id'], where: 'catalog_id IS NOT NULL');
    return {for (final row in rows) row['catalog_id'] as String};
  }

  /// The catalog entries the library has a coffee of, and whether an unopened
  /// bag of it is at home.
  Future<Map<String, bool>> libraryCatalogBags() async {
    final rows = await db.rawQuery('''
      SELECT c.catalog_id AS id, MAX(EXISTS(
        SELECT 1 FROM purchases p WHERE p.coffee_id = c.id
          AND p.opened_date IS NULL AND ${atHomeBag('p')})) AS unopened
      FROM coffees c WHERE c.catalog_id IS NOT NULL GROUP BY c.catalog_id
    ''');
    return {for (final r in rows) r['id'] as String: r['unopened'] == 1};
  }

  /// Adds the coffee of [entry] to the library, linked to it, and returns its
  /// id. One already linked is returned instead. Its Wishlist entry follows it.
  Future<int> addFromCatalog(CatalogEntry entry, {String? barcode}) async {
    final added = await db.transaction((txn) => _addFromCatalog(txn, entry, barcode: barcode));
    if (added.created) _notify();
    return added.id;
  }

  Future<({int id, bool created})> _addFromCatalog(Transaction txn, CatalogEntry entry,
      {String? barcode}) async {
    final there = await libraryCoffeeFor(entry.id, from: txn);
    if (there != null) return (id: there, created: false);
    final coffee = entry.toCoffee();
    if (barcode != null) {
      coffee.packages = withBarcodeOf(CoffeePackage(barcode: barcode), coffee.packages);
    }
    final id = await writeCoffee(txn, coffee);
    await txn.update(
        'wishlist', {'coffee_id': id, 'catalog_id': null, 'catalog_snapshot': null},
        where: 'catalog_id = ?', whereArgs: [entry.id]);
    return (id: id, created: true);
  }

  /// Remembers that the coffee [id] has the barcode [code].
  Future<void> addBarcode(int id, String code) async {
    final coffee = await getCoffee(id);
    if (coffee == null) return;
    coffee.packages = withBarcodeOf(CoffeePackage(barcode: code), coffee.packages);
    await saveCoffee(coffee);
  }

  /// [addFromCatalog] with its first bag: the coffee leaves the Wishlist. Fills
  /// in the ids of [purchase] and returns the coffee's.
  Future<int> buyFromCatalog(CatalogEntry entry, Purchase purchase) async {
    final coffeeId = await db.transaction((txn) async {
      final id = (await _addFromCatalog(txn, entry)).id;
      purchase.coffeeId = id;
      purchase.id = await txn.insert('purchases', purchase.toRow());
      await txn.delete('wishlist', where: _wishedEntry, whereArgs: [entry.id, entry.id]);
      return id;
    });
    _notify();
    return coffeeId;
  }

  /// The Wishlist rows of a catalog entry: its own, or those of the library
  /// coffees linked to it.
  static const _wishedEntry =
      'catalog_id = ? OR coffee_id IN (SELECT id FROM coffees WHERE catalog_id = ?)';

  /// Puts the coffee of [entry] on the wishlist: the library one when there is
  /// one. Does nothing if it is already there. [addedAt] restores the original
  /// date when undoing a removal.
  Future<void> addCatalogToWishlist(CatalogEntry entry, {DateTime? addedAt}) async {
    await db.transaction((txn) async {
      final coffeeId = await libraryCoffeeFor(entry.id, from: txn);
      await txn.insert(
        'wishlist',
        {
          'uuid': newUuidV7(),
          if (coffeeId != null)
            'coffee_id': coffeeId
          else ...{'catalog_id': entry.id, 'catalog_snapshot': entry.snapshot},
          'added_at': (addedAt ?? DateTime.now()).millisecondsSinceEpoch,
        },
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    });
    _notify();
  }

  /// What the Wishlist keeps of the entry [catalogId] while it is not in the
  /// library, or null.
  Future<CatalogEntry?> wishlistEntry(String catalogId) async {
    final rows = await db.query('wishlist',
        columns: ['catalog_snapshot'], where: 'catalog_id = ?', whereArgs: [catalogId]);
    return CatalogEntry.fromSnapshot(rows.firstOrNull?['catalog_snapshot'] as String?);
  }

  Future<bool> isCatalogWishlisted(String catalogId) async =>
      await catalogWishlistAddedAt(catalogId) != null;

  /// When the entry [catalogId] was put on the wishlist, or null.
  Future<DateTime?> catalogWishlistAddedAt(String catalogId) async {
    final rows = await db.query('wishlist',
        columns: ['added_at'],
        where: _wishedEntry,
        whereArgs: [catalogId, catalogId],
        orderBy: 'added_at',
        limit: 1);
    return rows.isEmpty ? null : _date(rows.first['added_at']);
  }

  Future<void> removeCatalogFromWishlist(String catalogId) async {
    await db.delete('wishlist', where: _wishedEntry, whereArgs: [catalogId, catalogId]);
    _notify();
  }

  /// Points the Wishlist row [row] to a library coffee or to a catalog entry.
  /// If another row is already there, only one stays, with the oldest date.
  Future<void> moveWishlistRow(DatabaseExecutor txn, Map<String, Object?> row,
      {int? coffeeId, String? catalogId, String? snapshot}) async {
    final there = await txn.query('wishlist',
        where: '${coffeeId != null ? 'coffee_id' : 'catalog_id'} = ? AND id != ?',
        whereArgs: [coffeeId ?? catalogId, row['id']]);
    if (there.isEmpty) {
      await txn.update('wishlist',
          {'coffee_id': coffeeId, 'catalog_id': catalogId, 'catalog_snapshot': snapshot},
          where: 'id = ?', whereArgs: [row['id']]);
      return;
    }
    if ((row['added_at'] as int) < (there.single['added_at'] as int)) {
      await txn.update('wishlist', {'added_at': row['added_at']},
          where: 'id = ?', whereArgs: [there.single['id']]);
    }
    await txn.delete('wishlist', where: 'id = ?', whereArgs: [row['id']]);
  }

  // -------------------------------------------------------------- equipment

  Future<List<Equipment>> listEquipment() async => (await db.query('equipment',
          orderBy: 'position, name COLLATE NOCASE'))
      .map(Equipment.fromRow)
      .toList();

  Future<Equipment?> getEquipment(int id) async {
    final rows = await db.query('equipment', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Equipment.fromRow(rows.first);
  }

  /// Saves the equipment. Values that recipes hold for settings that no
  /// longer exist (removed, or recreated with another type) are cleared.
  Future<int> saveEquipment(Equipment e) async {
    final int id;
    if (e.id == null) {
      id = await db.insert('equipment', e.toRow());
      e.id = id;
    } else {
      id = e.id!;
      await db.transaction((txn) async {
        await txn.update('equipment', e.toRow(), where: 'id = ?', whereArgs: [id]);
        final keys = {for (final p in e.params) p.key};
        final rows = await txn.query('recipes', where: 'equipment_id = ?', whereArgs: [id]);
        for (final row in rows) {
          final r = Recipe.fromRow(row);
          final before = r.values.length;
          r.values.removeWhere((k, _) => !keys.contains(k));
          if (r.values.length != before) {
            await txn.update('recipes', {'values_json': jsonEncode(r.values)},
                where: 'id = ?', whereArgs: [r.id]);
          }
        }
      });
    }
    _notify();
    return id;
  }

  /// How many recipes of [equipmentId] have a value for the setting [key].
  Future<int> recipesUsingParam(int equipmentId, String key) async {
    final rows = await db.query('recipes',
        columns: ['values_json'], where: 'equipment_id = ?', whereArgs: [equipmentId]);
    return rows.where((r) {
      final v = (jsonDecode(r['values_json'] as String? ?? '{}') as Map)[key];
      return v != null && '$v'.isNotEmpty;
    }).length;
  }

  /// Number of recipes that use a piece of equipment (shown before deleting).
  Future<int> recipeCountFor(int equipmentId) async {
    final r = await db.rawQuery(
        'SELECT COUNT(*) AS n FROM recipes WHERE equipment_id = ?', [equipmentId]);
    return (r.first['n'] as int?) ?? 0;
  }

  /// Deletes the equipment and every recipe made with it.
  Future<void> deleteEquipment(int id) async {
    await db.delete('equipment', where: 'id = ?', whereArgs: [id]);
    _notify();
  }

  // ---------------------------------------------------------------- recipes

  Future<int> saveRecipe(Recipe r) async {
    r.updatedAt = DateTime.now();
    final int id;
    if (r.id == null) {
      id = await db.insert('recipes', r.toRow());
      r.id = id;
    } else {
      id = r.id!;
      await db.update('recipes', r.toRow(), where: 'id = ?', whereArgs: [id]);
    }
    _notify();
    return id;
  }

  Future<Recipe?> getRecipe(int id) async {
    final rows = await db.query('recipes', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Recipe.fromRow(rows.first);
  }

  /// Every recipe of every coffee: favourites first, then by coffee name.
  Future<List<RecipeListItem>> listAllRecipes() async {
    final rows = await db.rawQuery('''
      SELECT r.*, c.name AS c_name, c.roaster AS c_roaster, c.photo_path AS c_photo,
             c.roast_level AS c_roast,
             (SELECT form FROM coffee_packages p WHERE p.coffee_id = c.id
              ORDER BY position, id LIMIT 1) AS c_form
      FROM recipes r JOIN coffees c ON c.id = r.coffee_id
      ORDER BY r.is_favorite DESC, c.name COLLATE NOCASE, r.drink COLLATE NOCASE, r.id
    ''');
    return [
      for (final r in rows)
        RecipeListItem(
          Recipe.fromRow(r),
          Coffee.fromRow({
            'id': r['coffee_id'],
            'name': r['c_name'],
            'roaster': r['c_roaster'],
            'photo_path': r['c_photo'],
            'roast_level': r['c_roast'],
          }, packages: [
            CoffeePackage(
                form: enumByName(CoffeeForm.values, r['c_form'] as String?,
                    CoffeeForm.wholeBean)),
          ]),
        ),
    ];
  }

  Future<void> deleteRecipe(int id) async {
    await db.delete('recipes', where: 'id = ?', whereArgs: [id]);
    _notify();
  }

  // ------------------------------------------------------------------ stats

  /// [currency]: "Spent" only adds purchases made in this currency
  /// (amounts in other currencies cannot be summed meaningfully).
  Future<LibraryStats> stats({String currency = 'EUR'}) async {
    int count(List<Map<String, Object?>> r) => (r.first.values.first as int?) ?? 0;
    final coffeeCount = count(await db.rawQuery('SELECT COUNT(*) FROM coffees'));
    final specialty = count(await db
        .rawQuery('SELECT COUNT(*) FROM coffees WHERE is_specialty = 1'));
    final purchaseRow = (await db.rawQuery(
            'SELECT COUNT(*) AS n, SUM(weight_g) AS grams, '
            'SUM(CASE WHEN currency = ? THEN price END) AS spent FROM purchases',
            [currency]))
        .first;
    final uncounted = <String, int>{
      for (final r in await db.rawQuery(
          'SELECT currency, COUNT(*) AS n FROM purchases '
          'WHERE price IS NOT NULL AND currency <> ? GROUP BY currency ORDER BY currency',
          [currency]))
        r['currency'] as String: r['n'] as int,
    };
    final avg = (await db.rawQuery(
            'SELECT AVG(rating) AS a FROM coffees WHERE rating IS NOT NULL'))
        .first['a'] as num?;

    final byCountry = <String, int>{
      for (final r in await db.rawQuery(
          'SELECT country_code, COUNT(DISTINCT coffee_id) AS n FROM coffee_origins '
          'WHERE country_code IS NOT NULL GROUP BY country_code ORDER BY n DESC'))
        r['country_code'] as String: r['n'] as int,
    };
    final byProcess = <ProcessMethod, int>{
      for (final r in await db.rawQuery(
          // A blend counts once for each process among its components.
          'SELECT process, COUNT(DISTINCT coffee_id) AS n FROM coffee_origins '
          'WHERE process IS NOT NULL GROUP BY process ORDER BY n DESC'))
        enumByName(ProcessMethod.values, r['process'] as String,
            ProcessMethod.other): r['n'] as int,
    };
    final byRoast = <RoastLevel, int>{
      for (final r in await db.rawQuery(
          'SELECT roast_level, COUNT(*) AS n FROM coffees WHERE roast_level IS NOT NULL '
          'GROUP BY roast_level'))
        enumByName(RoastLevel.values, r['roast_level'] as String,
            RoastLevel.medium): r['n'] as int,
    };
    final topRows = await db.query('coffees',
        where: 'rating IS NOT NULL', orderBy: 'rating DESC', limit: 5);

    return LibraryStats(
      coffeeCount: coffeeCount,
      specialtyCount: specialty,
      purchaseCount: purchaseRow['n'] as int? ?? 0,
      totalSpent: (purchaseRow['spent'] as num?)?.toDouble() ?? 0,
      totalKg: ((purchaseRow['grams'] as num?)?.toDouble() ?? 0) / 1000,
      averageRating: avg?.toDouble(),
      uncountedByCurrency: uncounted,
      byCountry: byCountry,
      byProcess: byProcess,
      byRoast: byRoast,
      topRated: await _coffees(topRows),
    );
  }

  // ----------------------------------------------------------------- backup

  /// Raw dump of every table, used by the backup service.
  Future<Map<String, List<Map<String, Object?>>>> dumpTables() async => {
        'coffees': await db.query('coffees'),
        'coffee_origins': await db.query('coffee_origins'),
        'coffee_packages': await db.query('coffee_packages'),
        'purchases': await db.query('purchases'),
        'equipment': await db.query('equipment'),
        'recipes': await db.query('recipes'),
        'wishlist': await db.query('wishlist'),
      };

  /// Restores a dump in the v10 shape (see `BackupService`, which converts
  /// older copies first). With [replace] every existing row (coffees and
  /// equipment) is deleted first; otherwise coffees are added as new rows
  /// (ids are remapped), coffees with the same name + roaster as an existing
  /// one are skipped and equipment with the same name and type is reused.
  /// A row keeps its `uuid` unless this library already has it: then it gets
  /// a new one, so importing the same copy twice never clashes.
  /// Old v1 dumps with `brew_settings` are converted to Magnifica recipes.
  /// Returns the number of coffees imported.
  ///
  /// [photoFor] is called only for coffees that are actually inserted, so
  /// photos of skipped duplicates are never written to disk.
  Future<int> restoreTables(
    Map<String, List<Map<String, Object?>>> data, {
    required bool replace,
    Future<String?> Function(Map<String, Object?> row)? photoFor,
  }) async {
    var imported = 0;
    await db.transaction((txn) async {
      final existing = <String>{};
      final existingEquipment = <String, int>{};
      if (replace) {
        await txn.delete('coffees'); // cascades to children
        await txn.delete('equipment');
        await txn.delete('wishlist'); // catalog-only entries
      } else {
        for (final r in await txn.query('coffees', columns: ['name', 'roaster'])) {
          existing.add(_dedupeKey(r));
        }
        for (final r in await txn.query('equipment', columns: ['id', 'name', 'type'])) {
          existingEquipment[_equipmentKey(r)] = r['id'] as int;
        }
      }

      // The uuids already in use, by table, to keep each row's own when it is free.
      final used = <String, Set<String>>{};
      for (final table in ['coffees', 'purchases', 'equipment', 'recipes', 'wishlist']) {
        used[table] = {
          for (final r in await txn.query(table, columns: ['uuid']))
            if (r['uuid'] is String) r['uuid'] as String,
        };
      }
      String uuidFor(String table, Object? wanted) {
        final seen = used[table]!;
        if (wanted is String && wanted.isNotEmpty && seen.add(wanted)) return wanted;
        String fresh;
        do {
          fresh = newUuidV7();
        } while (!seen.add(fresh));
        return fresh;
      }

      Map<String, Object?> only(Map<String, Object?> row, List<String> columns) => {
            for (final c in columns)
              if (c != 'id' && row.containsKey(c)) c: row[c],
          };

      final idMap = <int, int>{};
      for (final row in data['coffees'] ?? const <Map<String, Object?>>[]) {
        if (!replace && existing.contains(_dedupeKey(row))) continue;
        final copy = only(row, coffeeColumnsV10);
        copy['uuid'] = uuidFor('coffees', row['uuid']);
        if (!CatalogStatus.values.any((e) => e.name == copy['catalog_status'])) {
          copy['catalog_status'] = CatalogStatus.personal.name;
        }
        if (photoFor != null) copy['photo_path'] = await photoFor(row);
        idMap[(row['id'] as num).toInt()] = await txn.insert('coffees', copy);
        imported++;
      }
      for (final row in data['coffee_origins'] ?? const <Map<String, Object?>>[]) {
        final newId = idMap[(row['coffee_id'] as num).toInt()];
        if (newId == null) continue;
        await txn.insert('coffee_origins',
            {...only(row, originColumnsV10), 'coffee_id': newId});
      }
      final withPackages = <int>{};
      for (final row in data['coffee_packages'] ?? const <Map<String, Object?>>[]) {
        final newId = idMap[(row['coffee_id'] as num).toInt()];
        if (newId == null) continue;
        withPackages.add(newId);
        await txn.insert('coffee_packages', {
          ...only(row, ['position', 'form', 'weight_g', 'barcode']),
          'coffee_id': newId,
        });
      }
      // Every coffee has at least one format.
      for (final newId in idMap.values.toSet().difference(withPackages)) {
        await txn.insert('coffee_packages', CoffeePackage().toRow(newId, 0));
      }
      for (final row in data['purchases'] ?? const <Map<String, Object?>>[]) {
        final newId = idMap[(row['coffee_id'] as num).toInt()];
        if (newId == null) continue;
        await txn.insert('purchases', Map<String, Object?>.from(row)
          ..remove('id')
          ..['coffee_id'] = newId
          ..['uuid'] = uuidFor('purchases', row['uuid']));
      }

      // Backups made before v4 have no wishlist. Entries of the Coffee DB
      // (catalog_id only) are kept as they are.
      for (final row in data['wishlist'] ?? const <Map<String, Object?>>[]) {
        final oldCoffee = (row['coffee_id'] as num?)?.toInt();
        final coffeeId = oldCoffee == null ? null : idMap[oldCoffee];
        if (coffeeId == null && row['catalog_id'] == null) continue;
        await txn.insert(
          'wishlist',
          {
            'uuid': uuidFor('wishlist', row['uuid']),
            'coffee_id': coffeeId,
            'catalog_id': row['catalog_id'],
            'catalog_snapshot': row['catalog_snapshot'],
            'added_at': row['added_at'],
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }

      final eqMap = <int, int>{};
      for (final row in data['equipment'] ?? const <Map<String, Object?>>[]) {
        final reuse = existingEquipment[_equipmentKey(row)];
        eqMap[(row['id'] as num).toInt()] = reuse ??
            await txn.insert('equipment', {
              ...row,
              // Older backups hold every default value per drink: keep the volume.
              'defaults_json': Equipment.fromRow(row).toRow()['defaults_json'],
              'uuid': uuidFor('equipment', row['uuid']),
            }..remove('id'));
      }
      for (final row in data['recipes'] ?? const <Map<String, Object?>>[]) {
        final coffeeId = idMap[(row['coffee_id'] as num).toInt()];
        final equipmentId = eqMap[(row['equipment_id'] as num).toInt()];
        if (coffeeId == null || equipmentId == null) continue;
        await txn.insert('recipes', Map<String, Object?>.from(row)
          ..remove('id')
          ..['coffee_id'] = coffeeId
          ..['equipment_id'] = equipmentId
          ..['uuid'] = uuidFor('recipes', row['uuid']));
      }

      // Backups made before equipment existed (Magnifica-only settings).
      final legacy = [
        for (final row in data['brew_settings'] ?? const <Map<String, Object?>>[])
          if (idMap.containsKey((row['coffee_id'] as num).toInt())) row,
      ];
      if (legacy.isNotEmpty) {
        final preset = magnificaStartPreset();
        final equipmentId = existingEquipment[_equipmentKey(preset.toRow())] ??
            await txn.insert('equipment', preset.toRow());
        for (final row in legacy) {
          final recipe = legacyBrewToRecipeRow(row, equipmentId,
              coffeeId: idMap[(row['coffee_id'] as num).toInt()]);
          if (recipe != null) {
            recipe['uuid'] = uuidFor('recipes', null);
            await txn.insert('recipes', recipe);
          }
        }
      }
    });
    _notify();
    return imported;
  }

  /// Paths of every coffee photo (used to clean up after a "replace" import).
  Future<List<String>> photoPaths() async => [
        for (final r in await db.query('coffees',
            columns: ['photo_path'], where: 'photo_path IS NOT NULL'))
          r['photo_path'] as String,
      ];

  static String _equipmentKey(Map<String, Object?> r) =>
      '${(r['name'] as String? ?? '').trim().toLowerCase()}|${r['type']}';

  static String _dedupeKey(Map<String, Object?> r) =>
      '${(r['name'] as String? ?? '').trim().toLowerCase()}|'
      '${(r['roaster'] as String? ?? '').trim().toLowerCase()}';
}
