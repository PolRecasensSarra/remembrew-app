// The repository methods about the Coffee DB.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/backup_service.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';

import '../helpers.dart';
import 'fake_content.dart';

CatalogEntry entry(String id, {String name = 'Kiamabara', String roaster = 'Nomad'}) =>
    CatalogEntry(CatalogCoffee.fromJson(coffeeJson(id, name: name))!, roasterName: roaster);

void main() {
  late CoffeeRepository repo;

  setUp(() async => repo = await openTestRepo(separate: true));

  Future<List<Map<String, Object?>>> rows() => repo.db.query('wishlist', orderBy: 'added_at');

  group('addFromCatalog', () {
    test('keeps the barcode scanned', () async {
      final id = await repo.addFromCatalog(entry('b'), barcode: '8412345678905');
      expect((await repo.getCoffee(id))!.barcodes, contains('8412345678905'));
      expect(await repo.findByBarcode('8412345678905'), hasLength(1));
    });

    test('creates a linked coffee once; then returns the latest', () async {
      final id = await repo.addFromCatalog(entry('a'));
      final c = (await repo.getCoffee(id))!;
      expect(
        (c.catalogId, c.catalogStatus, c.name, c.roaster),
        ('a', CatalogStatus.verified, 'Kiamabara', 'Nomad'),
      );
      expect(c.catalogSnapshot, entry('a').snapshot);
      expect(c.catalogUpdatedAt, DateTime.fromMillisecondsSinceEpoch(1000));
      expect(await repo.addFromCatalog(entry('a')), id);
      final later = await repo.saveCoffee(
        Coffee(name: 'Twin', catalogId: 'a', createdAt: DateTime(2100)),
      );
      expect(await repo.addFromCatalog(entry('a')), later);
      expect(await repo.libraryCoffeeFor('nope'), isNull);
    });

    test('its Wishlist entry becomes the coffee', () async {
      await repo.addCatalogToWishlist(entry('a'), addedAt: DateTime(2026, 2));
      final id = await repo.addFromCatalog(entry('a'));
      final row = (await rows()).single;
      expect((row['coffee_id'], row['catalog_id'], row['catalog_snapshot']), (id, null, null));
      expect(await repo.wishlistAddedAt(id), DateTime(2026, 2));
    });
  });

  group('buyFromCatalog', () {
    test('adds the coffee with its bag and takes it off the Wishlist', () async {
      await repo.addCatalogToWishlist(entry('a'));
      final bag = Purchase(coffeeId: 0, price: 12);
      final id = await repo.buyFromCatalog(entry('a'), bag);
      expect(bag.coffeeId, id);
      expect(bag.id, isNotNull);
      expect((await repo.getDetail(id))!.purchases.single.price, 12);
      expect(await rows(), isEmpty);
      expect(await repo.isCatalogWishlisted('a'), isFalse);
    });

    test('nothing is created when the bag cannot be saved', () async {
      await repo.db.execute('DROP TABLE purchases');
      await expectLater(repo.buyFromCatalog(entry('a'), Purchase(coffeeId: 0)), throwsA(anything));
      expect(await repo.db.query('coffees'), isEmpty);
    });
  });

  group('wishlist by catalog id', () {
    test('adds once, tells when and removes', () async {
      await repo.addCatalogToWishlist(entry('a'), addedAt: DateTime(2026, 3));
      await repo.addCatalogToWishlist(entry('a'));
      expect(await rows(), hasLength(1));
      expect(await repo.catalogWishlistAddedAt('a'), DateTime(2026, 3));
      await repo.removeCatalogFromWishlist('a');
      expect(await rows(), isEmpty);
    });

    test('a coffee in the library goes on the list as itself', () async {
      final id = await repo.addFromCatalog(entry('a'));
      await repo.addCatalogToWishlist(entry('a'));
      expect((await rows()).single['coffee_id'], id);
      expect(await repo.isWishlisted(id), isTrue);
      expect(await repo.isCatalogWishlisted('a'), isTrue);
      await repo.removeCatalogFromWishlist('a');
      expect(await repo.isWishlisted(id), isFalse);
    });

    test('both kinds are listed together, in the three orders', () async {
      final mine = await repo.saveCoffee(Coffee(name: 'banana', roaster: 'zeta'));
      final none = await repo.saveCoffee(Coffee(name: 'Cherry'));
      await repo.addToWishlist(mine, addedAt: DateTime(2026, 1));
      await repo.addToWishlist(none, addedAt: DateTime(2026, 4));
      await repo.addCatalogToWishlist(
        entry('a', name: 'Apple', roaster: 'Zeta'),
        addedAt: DateTime(2026, 2),
      );
      await repo.addCatalogToWishlist(
        entry('b', name: 'date', roaster: 'alpha'),
        addedAt: DateTime(2026, 3),
      );
      // Without a copy of the entry there is nothing to show.
      await repo.db.insert('wishlist', {'catalog_id': 'x', 'added_at': 0});

      Future<List<String>> names(WishlistSort sort) async => [
        for (final i in await repo.wishlist(sort: sort)) i.coffee.name,
      ];
      expect(await names(WishlistSort.added), ['Cherry', 'date', 'Apple', 'banana']);
      expect(await names(WishlistSort.name), ['Apple', 'banana', 'Cherry', 'date']);
      expect(await names(WishlistSort.roaster), ['date', 'Apple', 'banana', 'Cherry']);
      final item = (await repo.wishlist()).firstWhere((i) => i.coffee.catalogId == 'a');
      expect((item.coffee.id, item.wishlistBadge), (null, null));
    });
  });

  group('deleting a linked coffee on the Wishlist', () {
    test('keeps the entry, with its copy', () async {
      final id = await repo.addFromCatalog(entry('a'));
      await repo.addToWishlist(id, addedAt: DateTime(2026, 4));
      await repo.deleteCoffee(id);
      final row = (await rows()).single;
      expect((row['coffee_id'], row['catalog_id']), (null, 'a'));
      expect((await repo.wishlist()).single.coffee.name, 'Kiamabara');
      expect(await repo.catalogWishlistAddedAt('a'), DateTime(2026, 4));
    });

    test('passes it to another coffee of the same entry', () async {
      final id = await repo.addFromCatalog(entry('a'));
      final twin = await repo.saveCoffee(Coffee(name: 'Twin', catalogId: 'a'));
      await repo.addToWishlist(id, addedAt: DateTime(2026, 4));
      await repo.deleteCoffee(id);
      expect((await rows()).single['coffee_id'], twin);
    });

    test('keeps the oldest date when the other one is on the list too', () async {
      final id = await repo.addFromCatalog(entry('a'));
      final twin = await repo.saveCoffee(Coffee(name: 'Twin', catalogId: 'a'));
      await repo.addToWishlist(id, addedAt: DateTime(2026, 1));
      await repo.addToWishlist(twin, addedAt: DateTime(2026, 4));
      await repo.deleteCoffee(id);
      expect(await rows(), hasLength(1));
      expect(await repo.wishlistAddedAt(twin), DateTime(2026, 1));
    });

    test('not on the Wishlist, nothing is added', () async {
      await repo.deleteCoffee(await repo.addFromCatalog(entry('a')));
      expect(await rows(), isEmpty);
    });
  });

  test('a backup carries the copy of a catalog entry', () async {
    await repo.addCatalogToWishlist(entry('a'));
    final bytes = utf8.encode(jsonEncode(await BackupService(repo).buildBackup()));
    final other = await openTestRepo(separate: true);
    await BackupService(other).restore(bytes, replace: true);
    expect((await other.wishlist()).single.coffee.name, 'Kiamabara');
  });
}
