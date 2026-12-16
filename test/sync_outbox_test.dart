import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/backup_service.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/models.dart';

import 'catalog/fake_content.dart';
import 'helpers.dart';

/// What is waiting to be uploaded, as "kind uuid" or "kind uuid deleted".
Future<Set<String>> noted(CoffeeRepository repo) async => {
  for (final r in await repo.db.query('sync_outbox'))
    '${r['kind']} ${r['uuid']}${r['deleted'] == 1 ? ' deleted' : ''}',
};

Future<void> uploaded(CoffeeRepository repo) => repo.db.delete('sync_outbox');

/// A coffee with a bag, a recipe and a Wishlist entry, and its equipment.
Future<
  ({
    Coffee coffee,
    Equipment equipment,
    Purchase bag,
    Recipe recipe,
    String wish,
  })
>
library(CoffeeRepository repo) async {
  final coffee = Coffee(
    name: 'Kiamabara',
    origins: [Origin(countryCode: 'KE')],
  );
  await repo.saveCoffee(coffee);
  final equipment = magnificaStartPreset();
  await repo.saveEquipment(equipment);
  final bag = Purchase(coffeeId: coffee.id!);
  await repo.savePurchase(bag);
  final recipe = Recipe(
    coffeeId: coffee.id!,
    equipmentId: equipment.id!,
    drink: 'Espresso',
    values: {},
  );
  await repo.saveRecipe(recipe);
  await repo.addToWishlist(coffee.id!);
  final wish = (await repo.db.query('wishlist')).single['uuid'] as String;
  return (
    coffee: coffee,
    equipment: equipment,
    bag: bag,
    recipe: recipe,
    wish: wish,
  );
}

void main() {
  late CoffeeRepository repo;
  setUp(() async => repo = await openTestRepo(separate: true));

  test('a new database has nothing to upload', () async {
    expect(await noted(repo), isEmpty);
  });

  test('each write notes its item, once', () async {
    final l = await library(repo);
    expect(await noted(repo), {
      'coffee ${l.coffee.uuid}',
      'equipment ${l.equipment.uuid}',
      'purchase ${l.bag.uuid}',
      'recipe ${l.recipe.uuid}',
      'wishlist ${l.wish}',
    });

    Future<void> only(String item, Future<void> Function() write) async {
      await uploaded(repo);
      await write();
      expect(await noted(repo), {item});
    }

    final coffee = 'coffee ${l.coffee.uuid}';
    await only(coffee, () => repo.saveCoffee(l.coffee));
    await only(coffee, () => repo.setFavorite(l.coffee.id!, true));
    await only(coffee, () async {
      await repo.db.update('coffee_origins', {'region': 'Nyeri'});
    });
    await only(coffee, () async {
      await repo.db.update('coffee_packages', {'weight_g': 250});
    });
    await only(coffee, () async {
      await repo.db.delete('coffee_origins');
    });
    await only(
      'purchase ${l.bag.uuid}',
      () => repo.savePurchase(l.bag..shop = 'Nomad'),
    );
    await only(
      'recipe ${l.recipe.uuid}',
      () => repo.saveRecipe(l.recipe..notes = 'Good'),
    );
    await only(
      'equipment ${l.equipment.uuid}',
      () => repo.saveEquipment(l.equipment),
    );
  });

  test('a change gets a higher seq than the one it replaces', () async {
    final coffee = Coffee(name: 'A');
    await repo.saveCoffee(coffee);
    Future<int> seq() async =>
        (await repo.db.query('sync_outbox')).single['seq'] as int;
    final first = await seq();
    await repo.setFavorite(coffee.id!, true);
    expect(await seq(), greaterThan(first));
  });

  test('a catalog entry on the Wishlist is noted, added and removed', () async {
    final entry = CatalogEntry(CatalogCoffee.fromJson(coffeeJson('a'))!);
    await repo.addCatalogToWishlist(entry);
    final uuid = (await repo.db.query('wishlist')).single['uuid'];
    expect(await noted(repo), {'wishlist $uuid'});
    await repo.removeCatalogFromWishlist('a');
    expect(await noted(repo), {'wishlist $uuid deleted'});
  });

  test(
    'deleting a coffee notes its bags, recipes and Wishlist entry too',
    () async {
      final l = await library(repo);
      await uploaded(repo);
      await repo.deleteCoffee(l.coffee.id!);
      expect(await noted(repo), {
        'coffee ${l.coffee.uuid} deleted',
        'purchase ${l.bag.uuid} deleted',
        'recipe ${l.recipe.uuid} deleted',
        'wishlist ${l.wish} deleted',
      });
    },
  );

  test('deleting equipment notes its recipes', () async {
    final l = await library(repo);
    await uploaded(repo);
    await repo.deleteEquipment(l.equipment.id!);
    expect(await noted(repo), {
      'equipment ${l.equipment.uuid} deleted',
      'recipe ${l.recipe.uuid} deleted',
    });
  });

  test('nothing is noted while the cloud is being applied', () async {
    final l = await library(repo);
    await uploaded(repo);
    await repo.db.update('sync_meta', {
      'value': '1',
    }, where: "key = 'applying'");
    await repo.saveCoffee(l.coffee);
    await repo.savePurchase(l.bag);
    await repo.saveRecipe(l.recipe);
    await repo.saveEquipment(l.equipment);
    await repo.deleteCoffee(l.coffee.id!);
    await repo.deleteEquipment(l.equipment.id!);
    expect(await noted(repo), isEmpty);
  });

  Future<Uint8List> backup() async =>
      utf8.encode(jsonEncode(await BackupService(repo).buildBackup()));

  test('a "Replace" import notes what goes and what comes back', () async {
    final l = await library(repo);
    final copy = await backup();
    final later = Coffee(name: 'Later');
    await repo.saveCoffee(later);
    await uploaded(repo);
    await BackupService(repo).restore(copy, replace: true);
    // The copy keeps its uuids: they are there again, not deleted.
    expect(await noted(repo), {
      'coffee ${l.coffee.uuid}',
      'equipment ${l.equipment.uuid}',
      'purchase ${l.bag.uuid}',
      'recipe ${l.recipe.uuid}',
      'wishlist ${l.wish}',
      'coffee ${later.uuid} deleted',
    });
  });

  test('a "Merge" import notes only what it adds', () async {
    final l = await library(repo);
    final copy = await backup();
    await repo.deleteCoffee(l.coffee.id!);
    await uploaded(repo);
    await BackupService(repo).restore(copy, replace: false);
    // The equipment is already there and is reused.
    expect(await noted(repo), {
      'coffee ${l.coffee.uuid}',
      'purchase ${l.bag.uuid}',
      'recipe ${l.recipe.uuid}',
      'wishlist ${l.wish}',
    });
  });
}
