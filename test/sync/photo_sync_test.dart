// Own photos in the cloud (card BumxdFXf): PhotoSync and its place in LibrarySync.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/catalog/photo_encoder.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/photo_storage.dart';
import 'package:remembrew/data/sync/library_photo_api.dart';
import 'package:remembrew/data/sync/library_store.dart';
import 'package:remembrew/data/sync/library_sync.dart';
import 'package:remembrew/data/sync/photo_sync.dart';
import 'package:remembrew/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';
import 'fake_library_server.dart';

/// The photo routes of the API, in memory.
class FakePhotos implements LibraryPhotoApi {
  /// uuid → (photo id, bytes).
  final stored = <String, (String, Uint8List)>{};
  final calls = <String>[];

  /// Thrown by the next calls of that kind, while set.
  Object? uploadError;
  Object? downloadError;
  Object? deleteError;

  /// Coffees that "exist in the cloud": an upload of another one is a 404.
  bool Function(String uuid)? known;

  /// Runs while a download is in flight.
  Future<void> Function()? meanwhile;

  @override
  ApiClient get client => throw UnimplementedError();

  @override
  Future<String> upload(String coffee, Uint8List webp) async {
    calls.add('upload $coffee');
    if (uploadError != null) throw uploadError!;
    if (known != null && !known!(coffee)) throw const ApiNotFound();
    final id = (webp.fold<int>(7, (a, b) => a * 31 + b) % 1000000)
        .toString()
        .padLeft(64, '0');
    stored[coffee] = (id, webp);
    return id;
  }

  @override
  Future<(String, Uint8List)?> download(String coffee) async {
    calls.add('download $coffee');
    if (downloadError != null) throw downloadError!;
    await meanwhile?.call();
    return stored[coffee];
  }

  @override
  Future<void> delete(String coffee) async {
    calls.add('delete $coffee');
    if (deleteError != null) throw deleteError!;
    stored.remove(coffee);
  }
}

class FakeEncoder implements PhotoEncoder {
  final skipped = <String>{};

  @override
  Future<Uint8List?> encode(String path) async => skipped.contains(path)
      ? null
      : Uint8List.fromList(File(path).readAsBytesSync());
}

final _id1 = '1'.padLeft(64, '0');
final _id2 = '2'.padLeft(64, '0');

void main() {
  late Directory docs;
  late CoffeeRepository repo;
  late FakePhotos cloud;
  late FakeEncoder encoder;
  late PhotoSync sync;

  setUp(() async {
    docs = Directory.systemTemp.createTempSync('remembrew_photosync_');
    PhotoStorage.documentsDirectory = () async => docs;
    addTearDown(() => docs.deleteSync(recursive: true));
    repo = await openTestRepo();
    cloud = FakePhotos();
    encoder = FakeEncoder();
    sync = PhotoSync(repository: repo, api: cloud, encoder: encoder);
  });

  Future<bool> keep() async => true;

  /// A photo file on this phone.
  String file(String name, [List<int> bytes = const [1, 2, 3]]) {
    final f = File('${docs.path}/$name')..writeAsBytesSync(bytes);
    return f.path;
  }

  /// A coffee with a photo still to upload, already uploaded as a coffee.
  Future<Coffee> pending(
    String name, {
    List<int> bytes = const [1, 2, 3],
  }) async {
    final coffee = Coffee(name: name, photoPath: file('$name.webp', bytes));
    await repo.saveCoffee(coffee);
    await repo.db.delete('sync_outbox');
    return coffee;
  }

  Future<Map<String, Object?>> row(Coffee c) async => (await repo.db.query(
    'coffees',
    where: 'uuid = ?',
    whereArgs: [c.uuid],
  )).single;

  group('uploads', () {
    test(
      'send the pending photo and leave photo_id = photo_local_id',
      () async {
        final coffee = await pending('A');
        expect(await sync.hasPending(), isTrue);
        expect(await sync.run(keep), PhotoRound.done);
        final r = await row(coffee);
        expect(r['photo_id'], cloud.stored[coffee.uuid]!.$1);
        expect(r['photo_local_id'], r['photo_id']);
        expect(r['photo_path'], coffee.photoPath);
        // The coffee is noted: its photo_id goes up with it.
        expect(
          (await repo.db.query('sync_outbox')).single['uuid'],
          coffee.uuid,
        );
        expect(await sync.hasPending(), isFalse);
      },
    );

    test('a coffee that is still to be uploaded waits', () async {
      final coffee = Coffee(name: 'A', photoPath: file('a.webp'));
      await repo.saveCoffee(coffee);
      expect(await repo.db.query('sync_outbox'), isNotEmpty);
      await sync.run(keep);
      expect(cloud.calls, isEmpty);
    });

    test('a 404 (the coffee is not in the cloud yet) stays pending', () async {
      final coffee = await pending('A');
      cloud.uploadError = const ApiNotFound();
      expect(await sync.run(keep), PhotoRound.done);
      expect((await row(coffee))['photo_local_id'], isNull);
      expect(await sync.hasPending(), isTrue);
      cloud.uploadError = null;
      await sync.run(keep);
      expect((await row(coffee))['photo_local_id'], isNotNull);
    });

    test(
      'a 409 (too many photos) is skipped until the app is reopened',
      () async {
        final coffee = await pending('A');
        cloud.uploadError = const ApiConflict();
        await sync.run(keep);
        expect(await sync.hasPending(), isFalse);
        cloud.uploadError = null;
        await sync.run(keep);
        expect(cloud.calls, ['upload ${coffee.uuid}']);
        // A new PhotoSync (the app opened again) tries once more.
        await PhotoSync(
          repository: repo,
          api: cloud,
          encoder: encoder,
        ).run(keep);
        expect(cloud.calls, hasLength(2));
      },
    );

    test('a photo that cannot be encoded is skipped', () async {
      final coffee = await pending('A');
      encoder.skipped.add(coffee.photoPath!);
      await sync.run(keep);
      expect(cloud.calls, isEmpty);
      expect(await sync.hasPending(), isFalse);
    });

    test('a lost file clears the path', () async {
      final coffee = await pending('A');
      File(coffee.photoPath!).deleteSync();
      await sync.run(keep);
      expect((await row(coffee))['photo_path'], isNull);
      expect(cloud.calls, isEmpty);
    });
  });

  group('deletes', () {
    test('delete the photo in the cloud and forget the note', () async {
      cloud.stored['u1'] = (_id1, Uint8List(1));
      await repo.db.insert('photo_deletes', {'uuid': 'u1'});
      await sync.run(keep);
      expect(cloud.calls, ['delete u1']);
      expect(await repo.db.query('photo_deletes'), isEmpty);
      expect(await sync.hasPending(), isFalse);
    });

    test('hasPending sees a delete', () async {
      await repo.db.insert('photo_deletes', {'uuid': 'u1'});
      expect(await sync.hasPending(), isTrue);
    });

    test(
      'a new photo waiting to go up replaces it: no call to the API',
      () async {
        final coffee = await pending('A');
        await repo.db.insert('photo_deletes', {'uuid': coffee.uuid});
        await sync.run(keep);
        expect(cloud.calls.where((c) => c.startsWith('delete')), isEmpty);
        expect(await repo.db.query('photo_deletes'), isEmpty);
      },
    );
  });

  group('downloads', () {
    Future<Coffee> remote({String? path}) async {
      final coffee = Coffee(name: 'R', photoPath: path);
      await repo.saveCoffee(coffee);
      await repo.db.update(
        'coffees',
        {'photo_id': _id1},
        where: 'id = ?',
        whereArgs: [coffee.id],
      );
      await repo.db.delete('sync_outbox');
      cloud.stored[coffee.uuid] = (_id1, Uint8List.fromList([9, 8, 7]));
      return coffee;
    }

    test('bring the photo this phone lacks', () async {
      final coffee = await remote();
      expect(await sync.run(keep), PhotoRound.done);
      final r = await row(coffee);
      expect(File(r['photo_path'] as String).readAsBytesSync(), [9, 8, 7]);
      expect(r['photo_path'].toString(), endsWith('.webp'));
      expect(r['photo_local_id'], _id1);
      // Nothing to upload because of it.
      expect(await repo.db.query('sync_outbox'), isEmpty);
      await sync.run(keep);
      expect(cloud.calls, ['download ${coffee.uuid}']);
    });

    test('come even when the cloud takes no more uploads today', () async {
      final waiting = await pending('A');
      final coffee = await remote();
      cloud.uploadError = const ApiRateLimited();
      expect(await sync.run(keep), PhotoRound.failed);
      expect((await row(coffee))['photo_local_id'], _id1);
      expect((await row(waiting))['photo_local_id'], isNull);
      expect(await sync.hasPending(), isTrue);
    });

    test('replace the old photo, which is deleted', () async {
      final old = file('old.webp');
      final coffee = await remote(path: old);
      await repo.db.update('coffees', {'photo_local_id': _id2});
      await sync.run(keep);
      final r = await row(coffee);
      expect(r['photo_path'], isNot(old));
      expect(File(old).existsSync(), isFalse);
      expect(r['photo_local_id'], _id1);
    });

    test('a 404 stops the asking until the id changes', () async {
      final coffee = await remote();
      cloud.stored.clear();
      await sync.run(keep);
      final r = await row(coffee);
      expect(r['photo_local_id'], _id1);
      expect(r['photo_path'], isNull);
      await sync.run(keep);
      expect(cloud.calls, ['download ${coffee.uuid}']);
    });

    test('a photo put meanwhile is not overwritten', () async {
      final coffee = await remote();
      final mine = file('mine.webp');
      cloud.meanwhile = () async {
        await repo.db.update(
          'coffees',
          {'photo_path': mine, 'photo_local_id': null},
          where: 'uuid = ?',
          whereArgs: [coffee.uuid],
        );
      };
      await sync.run(keep);
      final r = await row(coffee);
      expect(r['photo_path'], mine);
      expect(r['photo_local_id'], isNull);
      // The downloaded copy was removed.
      expect(Directory('${docs.path}/photos').listSync(), isEmpty);
    });
  });

  group('errors and limits', () {
    test(
      'a network error ends the round as failed, without throwing',
      () async {
        await pending('A');
        cloud.uploadError = const ApiOffline();
        expect(await sync.run(keep), PhotoRound.failed);
      },
    );

    test('a failed delete stays noted and the round fails', () async {
      await repo.db.insert('photo_deletes', {'uuid': 'u1'});
      cloud.deleteError = const ApiOffline();
      expect(await sync.run(keep), PhotoRound.failed);
      expect(await repo.db.query('photo_deletes'), hasLength(1));
    });

    test('an expired session is thrown', () async {
      await pending('A');
      cloud.uploadError = const SessionExpired();
      await expectLater(sync.run(keep), throwsA(isA<SessionExpired>()));
    });

    test('perPass photos at a time, and true while more is left', () async {
      for (var i = 0; i < PhotoSync.perPass + 2; i++) {
        await pending('C$i');
      }
      expect(await sync.run(keep), PhotoRound.more);
      expect(
        cloud.calls.where((c) => c.startsWith('upload')),
        hasLength(PhotoSync.perPass),
      );
      expect(await sync.run(keep), PhotoRound.done);
      expect(cloud.stored, hasLength(PhotoSync.perPass + 2));
    });

    test('it stops, and says more is left, when the lock is lost', () async {
      await pending('A');
      await pending('B');
      expect(await sync.run(() async => false), PhotoRound.more);
      expect(cloud.calls.where((c) => c.startsWith('upload')), hasLength(1));
    });
  });

  group('inside LibrarySync', () {
    late FakeLibraryServer server;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      server = FakeLibraryServer();
    });

    LibrarySync engine(CoffeeRepository r, PhotoSync? photos) {
      final s = LibrarySync(
        repository: r,
        api: server.api(),
        settings: SyncSettings(prefs, 'p.'),
        onSessionExpired: () async {},
        photos: photos,
        timer: (d, f) => _NoTimer(),
      );
      addTearDown(s.dispose);
      return s;
    }

    test(
      'a photo goes up after its coffee, which then goes up with its photo_id',
      () async {
        final phone = await openTestRepo(separate: true);
        cloud.known = (uuid) => server.items.containsKey(('coffee', uuid));
        final photos = PhotoSync(
          repository: phone,
          api: cloud,
          encoder: encoder,
        );
        final coffee = Coffee(name: 'Mine', photoPath: file('mine.webp'));
        await phone.saveCoffee(coffee);

        await engine(phone, photos).request(SyncTrigger.opened);
        final uploaded = cloud.stored[coffee.uuid]!.$1;
        expect(
          server.items[('coffee', coffee.uuid)]!.data!['photo_id'],
          uploaded,
        );
        expect(await phone.db.query('sync_outbox'), isEmpty);
        expect(await photos.hasPending(), isFalse);
      },
    );

    test('a second phone gets the coffee and then its photo', () async {
      final a = await openTestRepo(separate: true);
      final b = await openTestRepo(separate: true);
      cloud.known = (uuid) => server.items.containsKey(('coffee', uuid));
      final coffee = Coffee(
        name: 'Mine',
        photoPath: file('mine.webp', [4, 5, 6]),
      );
      await a.saveCoffee(coffee);
      await engine(
        a,
        PhotoSync(repository: a, api: cloud, encoder: encoder),
      ).request(SyncTrigger.opened);

      await engine(
        b,
        PhotoSync(repository: b, api: cloud, encoder: encoder),
      ).request(SyncTrigger.opened);
      final got = (await b.db.query('coffees')).single;
      expect(File(got['photo_path'] as String).readAsBytesSync(), [4, 5, 6]);
      expect(await b.db.query('sync_outbox'), isEmpty);
    });

    test('hasUnsent is true with a photo still to go up', () async {
      final phone = await openTestRepo(separate: true);
      final photos = PhotoSync(repository: phone, api: cloud, encoder: encoder);
      await phone.saveCoffee(
        Coffee(name: 'Mine', photoPath: file('mine.webp')),
      );
      await phone.db.delete('sync_outbox');
      expect(await engine(phone, photos).hasUnsent(), isTrue);
      expect(await engine(phone, null).hasUnsent(), isFalse);
    });

    test('a photo that fails never fails the sync of the library', () async {
      final phone = await openTestRepo(separate: true);
      cloud.uploadError = const ApiOffline();
      final photos = PhotoSync(repository: phone, api: cloud, encoder: encoder);
      await phone.saveCoffee(
        Coffee(name: 'Mine', photoPath: file('mine.webp')),
      );
      final sync = engine(phone, photos);
      expect(await sync.restore(), isTrue);
      expect(server.items, isNotEmpty);
    });

    group('a photo that keeps failing', () {
      late CoffeeRepository phone;
      late DateTime now;
      late List<_Timer> timers;
      late LibrarySync sync;

      int uploads() => cloud.calls.where((c) => c.startsWith('upload')).length;

      setUp(() async {
        phone = await openTestRepo(separate: true);
        now = DateTime(2026, 12, 19);
        timers = [];
        cloud.known = (uuid) => server.items.containsKey(('coffee', uuid));
        cloud.uploadError = const ApiInternal();
        await phone.saveCoffee(
          Coffee(name: 'Mine', photoPath: file('mine.webp')),
        );
        sync = LibrarySync(
          repository: phone,
          api: server.api(),
          settings: SyncSettings(prefs, 'p.'),
          onSessionExpired: () async {},
          photos: PhotoSync(repository: phone, api: cloud, encoder: encoder),
          now: () => now,
          timer: (d, f) => _Timer(d, f)..also(timers.add),
        );
        addTearDown(sync.dispose);
      });

      Iterable<_Timer> retries() =>
          timers.where((t) => t.active && t.duration >= LibrarySync.firstPause);

      test('is tried again after 1 minute, then 2, and not before', () async {
        await sync.request(SyncTrigger.opened);
        expect(uploads(), 1);
        expect(retries().single.duration, LibrarySync.firstPause);

        // Another pass during the pause leaves the photos alone.
        await sync.request(SyncTrigger.paused);
        expect(uploads(), 1);

        now = now.add(const Duration(minutes: 1, seconds: 1));
        await retries().single.fire();
        expect(uploads(), 2);
        expect(retries().map((t) => t.duration), [const Duration(minutes: 2)]);
      });

      test(
        'a change of the user goes up during the pause without calling the photos',
        () async {
          await sync.request(SyncTrigger.opened);
          expect(uploads(), 1);
          await phone.saveCoffee(Coffee(name: 'Another'));
          await sync.request(SyncTrigger.paused);
          expect(uploads(), 1);
          expect(
            server.items.keys.where((k) => k.$1 == 'coffee'),
            hasLength(2),
          );
          expect(await phone.db.query('sync_outbox'), isEmpty);
        },
      );

      test('opening the app again clears the pause', () async {
        await sync.request(SyncTrigger.opened);
        expect(uploads(), 1);
        await sync.request(SyncTrigger.opened);
        expect(uploads(), 2);
        expect(retries().single.duration, LibrarySync.firstPause);
      });

      test('after a good round the pause starts from zero again', () async {
        await sync.request(SyncTrigger.opened);
        now = now.add(const Duration(minutes: 2));
        await sync.request(SyncTrigger.opened);
        expect(retries().single.duration, LibrarySync.firstPause);
        cloud.uploadError = null;
        now = now.add(const Duration(minutes: 2));
        await sync.request(SyncTrigger.opened);
        expect(retries(), isEmpty);
        cloud.uploadError = const ApiInternal();
        await phone.saveCoffee(
          Coffee(name: 'More', photoPath: file('more.webp')),
        );
        await sync.request(SyncTrigger.paused);
        expect(retries().single.duration, LibrarySync.firstPause);
      });
    });
  });
}

extension on _Timer {
  void also(void Function(_Timer) f) => f(this);
}

class _Timer implements Timer {
  _Timer(this.duration, this.callback);

  final Duration duration;
  final void Function() callback;
  bool cancelled = false;
  bool fired = false;

  bool get active => !cancelled && !fired;

  Future<void> fire() async {
    fired = true;
    // The pass itself, not a fixed wait: a busy machine can take longer.
    await (callback as Future<void> Function())();
  }

  @override
  void cancel() => cancelled = true;

  @override
  bool get isActive => active;

  @override
  int get tick => 0;
}

class _NoTimer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => false;

  @override
  int get tick => 0;
}
