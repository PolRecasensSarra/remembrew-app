// Own photos in the cloud (card BumxdFXf): the database side.
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/backup_service.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/schema.dart';
import 'package:remembrew/data/sync/library_store.dart';
import 'package:remembrew/data/sync/library_sync_api.dart';
import 'package:remembrew/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

final _cloud = 'a' * 64;
final _other = 'b' * 64;

void main() {
  setUpAll(sqfliteFfiInit);

  late CoffeeRepository repo;
  setUp(() async => repo = await openTestRepo());

  Future<Map<String, Object?>> row(int id) async =>
      (await repo.db.query('coffees', where: 'id = ?', whereArgs: [id])).single;

  Future<Coffee> saved({String? photo}) async {
    final coffee = Coffee(name: 'C', photoPath: photo);
    await repo.saveCoffee(coffee);
    return coffee;
  }

  group('migration', () {
    test('a v12 database with photos gets what v13 added', () async {
      final path = tempDbPath('v12photos');
      final v12 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 12,
          onCreate: (db, _) async {
            await createCoreTables(db);
            await createEquipmentTables(db);
            await createWishlistTable(db);
            await createSyncTables(db);
            await db.insert('coffees', {
              'id': 1,
              'uuid': 'c1',
              'name': 'C1',
              'composition': 'singleOrigin',
              'photo_path': '/p/1.jpg',
              'created_at': 0,
              'updated_at': 0,
            });
          },
        ),
      );
      await v12.close();

      final opened = CoffeeRepository(
        await AppDatabase.open(databaseFactoryFfi, path),
      );
      addTearDown(opened.close);
      expect(await opened.db.getVersion(), AppDatabase.schemaVersion);
      final coffee = (await opened.db.query('coffees')).single;
      expect(coffee['photo_path'], '/p/1.jpg');
      expect(coffee['photo_id'], isNull);
      expect(coffee['photo_local_id'], isNull);
      expect(await opened.db.query('photo_deletes'), isEmpty);
    });

    test('a new database has the columns and the table', () async {
      final columns = (await repo.db.rawQuery(
        'PRAGMA table_info(coffees)',
      )).map((c) => c['name']).toSet();
      expect(columns, containsAll(['photo_id', 'photo_local_id']));
      expect(await repo.db.query('photo_deletes'), isEmpty);
    });
  });

  group('writeCoffee', () {
    test(
      'changing the photo of an uploaded one makes it pending again and cancels a delete',
      () async {
        final coffee = await saved(photo: '/p/old.jpg');
        await repo.db.update('coffees', {
          'photo_id': _cloud,
          'photo_local_id': _cloud,
        });
        await repo.db.insert('photo_deletes', {'uuid': coffee.uuid});
        coffee.photoPath = '/p/new.jpg';
        await repo.saveCoffee(coffee);
        final r = await row(coffee.id!);
        expect(r['photo_path'], '/p/new.jpg');
        expect(r['photo_local_id'], isNull);
        expect(await repo.db.query('photo_deletes'), isEmpty);
      },
    );

    test(
      'removing an uploaded photo clears its ids and notes the cloud delete',
      () async {
        final coffee = await saved(photo: '/p/old.jpg');
        await repo.db.update('coffees', {
          'photo_id': _cloud,
          'photo_local_id': _cloud,
        });
        coffee.photoPath = null;
        await repo.saveCoffee(coffee);
        final r = await row(coffee.id!);
        expect(
          [r['photo_path'], r['photo_id'], r['photo_local_id']],
          [null, null, null],
        );
        expect(
          (await repo.db.query('photo_deletes')).single['uuid'],
          coffee.uuid,
        );
      },
    );

    test('removing a photo that never went up notes nothing', () async {
      final coffee = await saved(photo: '/p/old.jpg');
      coffee.photoPath = null;
      await repo.saveCoffee(coffee);
      expect(await repo.db.query('photo_deletes'), isEmpty);
      expect((await row(coffee.id!))['photo_id'], isNull);
    });

    test('saving without touching the photo leaves its ids', () async {
      final coffee = await saved(photo: '/p/old.jpg');
      await repo.db.update('coffees', {
        'photo_id': _cloud,
        'photo_local_id': _cloud,
      });
      coffee.name = 'Renamed';
      await repo.saveCoffee(coffee);
      final r = await row(coffee.id!);
      expect([r['photo_id'], r['photo_local_id']], [_cloud, _cloud]);
    });
  });

  test(
    'readItem carries photo_id, and neither photo_path nor photo_local_id',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SyncSettings(
        await SharedPreferences.getInstance(),
        'x.',
      );
      final coffee = await saved(photo: '/p/1.jpg');
      await repo.db.update('coffees', {
        'photo_id': _cloud,
        'photo_local_id': _cloud,
      });
      final item = (await readItem(repo.db, 'coffee', coffee.uuid, settings))!;
      expect(item['photo_id'], _cloud);
      expect(item.containsKey('photo_path'), isFalse);
      expect(item.containsKey('photo_local_id'), isFalse);
    },
  );

  group('what comes from the cloud', () {
    Future<Applied> arrive(Coffee coffee, Map<String, Object?> data) async {
      final applied = Applied();
      await repo.db.transaction((txn) async {
        await setApplying(txn, true);
        await applyChanges(
          txn,
          [SyncItem('coffee', coffee.uuid, data)],
          {},
          applied,
        );
        await setApplying(txn, false);
      });
      return applied;
    }

    Map<String, Object?> data(Coffee coffee, {String? photoId}) => {
      'name': coffee.name,
      'composition': 'singleOrigin',
      'created_at': 0,
      'updated_at': 1,
      'photo_id': photoId,
    };

    test(
      'no photo_id for an uploaded photo: the file goes and the path is cleared',
      () async {
        final coffee = await saved(photo: '/p/1.jpg');
        await repo.db.update('coffees', {
          'photo_id': _cloud,
          'photo_local_id': _cloud,
        });
        final applied = await arrive(coffee, data(coffee));
        expect(applied.photos, ['/p/1.jpg']);
        final r = await row(coffee.id!);
        expect(
          [r['photo_path'], r['photo_local_id'], r['photo_id']],
          [null, null, null],
        );
      },
    );

    test(
      'no photo_id for a photo still to upload: nothing is touched',
      () async {
        final coffee = await saved(photo: '/p/1.jpg');
        final applied = await arrive(coffee, data(coffee));
        expect(applied.photos, isEmpty);
        expect((await row(coffee.id!))['photo_path'], '/p/1.jpg');
      },
    );

    test('a new photo_id is stored and the path stays', () async {
      final coffee = await saved(photo: '/p/1.jpg');
      await repo.db.update('coffees', {
        'photo_id': _cloud,
        'photo_local_id': _cloud,
      });
      final applied = await arrive(coffee, data(coffee, photoId: _other));
      expect(applied.photos, isEmpty);
      final r = await row(coffee.id!);
      expect(
        [r['photo_path'], r['photo_id'], r['photo_local_id']],
        ['/p/1.jpg', _other, _cloud],
      );
    });
  });

  test('a backup carries no cloud ids', () async {
    final coffee = await saved(photo: '/p/1.jpg');
    await repo.db.update('coffees', {
      'photo_id': _cloud,
      'photo_local_id': _cloud,
    });
    final json = await BackupService(repo).buildBackup(includePhotos: false);
    final text = json.toString();
    expect(text, contains(coffee.name));
    expect(text, isNot(contains('photo_id')));
    expect(text, isNot(contains('photo_local_id')));
    expect(text, isNot(contains('photo_path')));
  });
}
