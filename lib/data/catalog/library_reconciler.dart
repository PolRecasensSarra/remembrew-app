import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../domain/catalog_coffee.dart';
import '../../domain/catalog_merge.dart';
import '../../domain/duplicate_keys.dart';
import '../../domain/enums.dart';
import '../../domain/gtin.dart';
import '../../domain/models.dart';
import '../coffee_repository.dart';
import '../db/catalog_database.dart';
import 'catalog_sync.dart';

/// The library coffees open in the edit form: they are left alone meanwhile.
/// Tells its listeners when one is closed.
class EditingCoffees extends ChangeNotifier {
  final _ids = <int>[];

  bool contains(int id) => _ids.contains(id);

  void add(int id) => _ids.add(id);

  void remove(int id) {
    if (_ids.remove(id)) notifyListeners();
  }
}

/// Brings one account's library up to date with the catalog copy.
///
/// The catalog is shared and the libraries are not (another account's may be
/// closed when a correction arrives), so nothing is merged "when a patch is
/// applied": every linked coffee is compared with the copy as it is now.
class LibraryReconciler {
  LibraryReconciler({
    required this.repository,
    required this.catalog,
    required this.prefs,
    required this.linkedKey,
    required this.editing,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// The account setting saying that the coffees it already had were linked.
  static const linkedSetting = 'catalogLinked';

  /// How long a coffee just sent to the Coffee DB may take to arrive.
  static const uploadGrace = Duration(days: 7);

  final CoffeeRepository repository;
  final CatalogDatabase catalog;
  final SharedPreferences prefs;

  /// [linkedSetting] with the account's prefix.
  final String linkedKey;
  final EditingCoffees editing;
  final DateTime Function() _now;

  Future<void>? _running;
  bool _again = false;
  bool _disposed = false;
  final _stop = <void Function()>[];

  /// Runs now, after every change of the library or of the catalog, and when a
  /// coffee is closed in the edit form, until [dispose].
  void follow(CatalogSync sync) {
    var seen = (sync.state.revision, sync.state.hasCopy);
    void onSync() {
      final state = (sync.state.revision, sync.state.hasCopy);
      if (state == seen) return;
      seen = state;
      unawaited(run());
    }

    void onClosed() => unawaited(run());

    final changes = repository.changes.listen((_) => unawaited(run()));
    sync.addListener(onSync);
    editing.addListener(onClosed);
    _stop.addAll([
      () => unawaited(changes.cancel()),
      () => sync.removeListener(onSync),
      () => editing.removeListener(onClosed),
    ]);
    unawaited(run());
  }

  void dispose() {
    _disposed = true;
    for (final stop in _stop) {
      stop();
    }
    _stop.clear();
  }

  /// Completes when the library is up to date with the catalog. Never throws:
  /// what fails is tried again the next time.
  Future<void> run() {
    _again = true;
    return _running ??= _loop();
  }

  Future<void> _loop() async {
    while (_again && !_disposed) {
      _again = false;
      try {
        await _once();
      } catch (e) {
        debugPrint('Catalog not merged: $e');
      }
    }
    _running = null;
  }

  Future<void> _once() async {
    // An empty copy says nothing: it is not that everything was deleted.
    if (await catalog.coffeeCount() == 0) return;
    final link = prefs.getBool(linkedKey) != true;
    final candidates = link ? await _linkCandidates() : <int, String>{};
    final asked = {
      for (final r in await repository.db.rawQuery(
        'SELECT catalog_id FROM coffees WHERE catalog_id IS NOT NULL '
        'UNION SELECT catalog_id FROM wishlist WHERE catalog_id IS NOT NULL',
      ))
        r['catalog_id'] as String,
      ...candidates.values,
    };
    final entries = await catalog.coffees(asked);
    for (final id in asked) {
      if (entries.containsKey(id)) continue;
      final into = await catalog.mergedInto(id);
      final entry = into == null ? null : await catalog.coffee(into);
      if (entry != null) entries[id] = entry;
    }
    // A damaged copy is emptied while being read.
    if (await catalog.coffeeCount() == 0 || _disposed) return;

    var skipped = false;
    await repository.update((txn) async {
      var changed = false;
      final coffees = await repository.coffeesWhere(
        txn,
        'catalog_id IS NOT NULL OR id IN (${candidates.keys.join(',')})',
      );
      for (final coffee in coffees) {
        if (coffee.catalogStatus == CatalogStatus.waitingUpload) continue;
        var id = coffee.catalogId;
        if (id == null && coffee.catalogStatus == CatalogStatus.personal) {
          id = candidates[coffee.id];
        }
        // Linked after the catalog was read: the next run does it.
        if (id == null || !asked.contains(id)) continue;
        if (editing.contains(coffee.id!)) {
          skipped |= coffee.catalogId == null;
          continue;
        }
        final next = _reconciled(coffee, entries[id]);
        if (next == null || _same(coffee, next)) continue;
        next.updatedAt = _now();
        await repository.writeCoffee(txn, next);
        changed = true;
      }
      // Both, always.
      final wished = await _reconcileWishlist(txn, asked, entries);
      return changed || wished;
    });
    if (link && !skipped) await prefs.setBool(linkedKey, true);
  }

  /// [coffee] as it should be now, or null to leave it. Without [entry] it is
  /// not in the catalog.
  Coffee? _reconciled(Coffee coffee, CatalogEntry? entry) {
    if (entry != null) return mergeFromCatalog(coffee, entry);
    // Never seen in the catalog: sent a moment ago and not published yet. It
    // counts from the last write, which sending it is: a coffee can wait long
    // for a connection.
    if (coffee.catalogUpdatedAt == null && _now().difference(coffee.updatedAt) < uploadGrace) {
      return null;
    }
    // Deleted there: the coffee stays, on its own.
    return coffee.copy()
      ..catalogId = null
      ..catalogSnapshot = null
      ..catalogUpdatedAt = null
      ..catalogStatus = CatalogStatus.personal;
  }

  /// The Wishlist entries that are not library coffees: they follow corrections
  /// and merges, and those deleted from the catalog stay as they were.
  Future<bool> _reconcileWishlist(
    Transaction txn,
    Set<String> asked,
    Map<String, CatalogEntry> entries,
  ) async {
    var changed = false;
    for (final row in await txn.query('wishlist', where: 'coffee_id IS NULL', orderBy: 'id')) {
      final id = row['catalog_id'] as String;
      final entry = asked.contains(id) ? entries[id] : null;
      if (entry == null) continue;
      final coffeeId = await repository.libraryCoffeeFor(entry.id, from: txn);
      if (coffeeId == null && entry.id == id && entry.snapshot == row['catalog_snapshot']) continue;
      await repository.moveWishlistRow(
        txn,
        row,
        coffeeId: coffeeId,
        catalogId: coffeeId == null ? entry.id : null,
        snapshot: coffeeId == null ? entry.snapshot : null,
      );
      changed = true;
    }
    return changed;
  }

  /// The catalog entry of each coffee the user already had, by coffee id: the
  /// only one with one of its barcodes or with its roaster and name.
  Future<Map<int, String>> _linkCandidates() async {
    final coffees = await repository.coffeesWhere(
      repository.db,
      'catalog_id IS NULL AND catalog_status = ?',
      [CatalogStatus.personal.name],
    );
    final found = <int, String>{};
    for (final coffee in coffees) {
      final ids = <String>{};
      for (final code in coffee.barcodes) {
        if (!isCatalogBarcode(code.trim())) continue;
        ids.addAll([for (final e in await catalog.coffeesByBarcode(code)) e.id]);
      }
      final roaster = coffee.roaster ?? '';
      final roasterKey = roasterNameKey(roaster);
      final nameKey = coffeeNameKey(coffee.name, roaster);
      if (roasterKey.isNotEmpty && nameKey.isNotEmpty) {
        final same = await catalog.coffeesByKeys(roasterKey: roasterKey, nameKey: nameKey);
        ids.addAll([for (final e in same) e.id]);
      }
      if (ids.length == 1) found[coffee.id!] = ids.single;
    }
    return found;
  }

  /// Whether writing [b] over [a] would change nothing.
  static bool _same(Coffee a, Coffee b) {
    String stored(Coffee c) => jsonEncode([
      c.toRow()..remove('updated_at'),
      [for (final o in c.origins) o.toRow(0, 0)],
      [for (final p in c.packages) p.toRow(0, 0)],
    ]);
    return stored(a) == stored(b);
  }
}
