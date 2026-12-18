import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers.dart';
import 'fake_content.dart';

void main() {
  late FakeContent server;
  late CatalogDatabase db;
  late CatalogSync sync;
  late DateTime now;
  late String path;

  setUp(() async {
    sqfliteFfiInit();
    server = FakeContent();
    path = tempDbPath('sync');
    db = await CatalogDatabase.open(databaseFactoryFfi, path);
    addTearDown(db.close);
    now = DateTime(2026, 12, 12, 10);
    sync = CatalogSync(database: db, content: server.client, now: () => now);
  });

  Future<List<String>> ids() async => (await db.coffees(['a', 'b', 'c'])).keys.toList()..sort();

  /// Version 1 with `a` and `b`, already downloaded.
  Future<void> first() async {
    server.publish(1, [coffeeJson('a'), coffeeJson('b')]);
    await sync.sync();
    server.requests.clear();
  }

  test('the first download brings the whole catalog', () async {
    server.publish(1, [
      coffeeJson('a'),
      coffeeJson('b'),
      {'id': 'bad'},
    ]);
    final phases = <CatalogSyncPhase>[];
    sync.addListener(() => phases.add(sync.state.phase));
    expect(sync.state.phase, CatalogSyncPhase.noCopy);
    await sync.sync();
    expect(phases.first, CatalogSyncPhase.downloading);
    expect(sync.state.phase, CatalogSyncPhase.upToDate);
    expect(sync.state.hasCopy, isTrue);
    expect(sync.state.checkedAt, now);
    expect(sync.state.revision, 1);
    expect(await ids(), ['a', 'b']);
    expect((await db.coffee('a'))!.roasterName, 'Nomad');
    expect(server.paths, [
      '/data/version.json',
      '/data/coffees-1.json.gz',
      '/data/roasters-1.json.gz',
    ]);
  });

  test('the same version only notes the check', () async {
    await first();
    now = now.add(const Duration(days: 1));
    await sync.sync();
    expect(server.paths, ['/data/version.json']);
    expect(sync.state.checkedAt, now);
    expect(sync.state.revision, 1);
  });

  test('a chain of patches is applied', () async {
    await first();
    server.addPatch(1, 2, patchJson(1, 2, upserts: [coffeeJson('c')]));
    server.addPatch(2, 3, patchJson(2, 3, removals: ['a']));
    server.publish(3, [coffeeJson('b'), coffeeJson('c')]);
    await sync.sync();
    expect(server.paths, [
      '/data/version.json',
      '/data/patches/1-2.json.gz',
      '/data/patches/2-3.json.gz',
    ]);
    expect(await ids(), ['b', 'c']);
    expect((await db.meta()).version, 3);
    expect(sync.state.revision, 2);
  });

  group('the whole catalog is downloaded when', () {
    Future<void> expectFull(int version) async {
      await sync.sync();
      expect(server.paths, contains('/data/coffees-$version.json.gz'));
      expect(await ids(), ['c']);
      expect((await db.meta()).version, version);
      expect(sync.state.phase, CatalogSyncPhase.upToDate);
    }

    test('a patch is missing from the chain', () async {
      await first();
      server.addPatch(2, 3, patchJson(2, 3));
      server.publish(3, [coffeeJson('c')]);
      await expectFull(3);
    });

    test('a patch file is gone', () async {
      await first();
      server.addPatch(1, 2, patchJson(1, 2));
      server.publish(2, [coffeeJson('c')]);
      server.removeFile('patches/1-2.json.gz');
      await expectFull(2);
    });

    test('a patch says another from', () async {
      await first();
      server.addPatch(1, 2, patchJson(0, 2, removals: ['a']));
      server.publish(2, [coffeeJson('c')]);
      await expectFull(2);
    });

    test('a patch cannot be read', () async {
      await first();
      server.addPatch(1, 2, {'from': 1, 'to': 2});
      server.publish(2, [coffeeJson('c')]);
      await expectFull(2);
    });

    test('the local version is ahead of the published one', () async {
      server.publish(7, [coffeeJson('a')]);
      await sync.sync();
      server.publish(2, [coffeeJson('c')]);
      await expectFull(2);
    });
  });

  group('the copy stays when', () {
    Future<void> expectKept(CatalogSyncFailure failure) async {
      await sync.sync();
      expect(sync.state.phase, CatalogSyncPhase.failed);
      expect(sync.state.failure, failure);
      expect(sync.state.hasCopy, isTrue);
      expect(await ids(), ['a', 'b']);
      expect((await db.meta()).version, 1);
      expect(sync.state.revision, 1);
    }

    test('the sha256 is wrong', () async {
      await first();
      server.publish(2, [coffeeJson('c')], sha: '0' * 64);
      await expectKept(CatalogSyncFailure.other);
    });

    test('the size is wrong', () async {
      await first();
      server.publish(2, [coffeeJson('c')], extraBytes: 1);
      await expectKept(CatalogSyncFailure.other);
    });

    test('the new catalog has no valid coffee', () async {
      await first();
      server.publish(2, [
        {'id': 'bad'},
      ]);
      await expectKept(CatalogSyncFailure.other);
    });

    test('the download is cut', () async {
      await first();
      server.publish(2, [coffeeJson('c')]);
      server.answer = (r) async =>
          r.url.path.contains('roasters') ? throw const SocketException('cut') : null;
      await expectKept(CatalogSyncFailure.offline);
    });

    test('a patch cannot be downloaded without a network', () async {
      await first();
      server.addPatch(1, 2, patchJson(1, 2));
      server.publish(2, [coffeeJson('c')]);
      server.answer = (r) async =>
          r.url.path.contains('patches') ? throw const SocketException('cut') : null;
      await expectKept(CatalogSyncFailure.offline);
      expect(server.paths, isNot(contains('/data/coffees-2.json.gz')));
    });

    test('the server limits requests (429, error 1027)', () async {
      await first();
      server.answer = (_) async => http.Response('error code: 1027', 429);
      await expectKept(CatalogSyncFailure.offline);
    });

    test('App Check fails', () async {
      await first();
      server.tokens.appCheckError = Exception('attestation failed');
      await expectKept(CatalogSyncFailure.other);
    });

    test('version.json is not usable', () async {
      await first();
      server.answer = (_) async => http.Response('{"version":"x"}', 200);
      await expectKept(CatalogSyncFailure.other);
    });
  });

  test('a first download that is cut leaves no copy and can be repeated', () async {
    server.publish(1, [coffeeJson('a')]);
    server.answer = (_) async => throw const SocketException('down');
    await sync.sync();
    expect(sync.state.phase, CatalogSyncPhase.failed);
    expect(sync.state.failure, CatalogSyncFailure.offline);
    expect(sync.state.hasCopy, isFalse);
    expect(await db.coffeeCount(), 0);
    server.answer = null;
    await sync.sync();
    expect(sync.state.failure, isNull);
    expect(await ids(), ['a']);
  });

  test('a good check is not repeated for six hours', () async {
    await first();
    now = now.add(const Duration(hours: 5, minutes: 59));
    await sync.syncIfStale();
    expect(server.requests, isEmpty);
    now = now.add(const Duration(minutes: 1));
    await sync.syncIfStale();
    expect(server.paths, ['/data/version.json']);
  });

  test('a new start reads the last check from the copy', () async {
    await first();
    final again = CatalogSync(database: db, content: server.client, now: () => now);
    await again.load();
    expect(again.state.hasCopy, isTrue);
    expect(again.state.checkedAt, now);
    await again.syncIfStale();
    expect(server.requests, isEmpty);
  });

  test('a clock set back does not stop the checks', () async {
    await first();
    now = now.subtract(const Duration(days: 30));
    await sync.syncIfStale();
    expect(server.paths, ['/data/version.json']);
  });

  test('after a failure it waits fifteen minutes, unless asked', () async {
    server.answer = (_) async => throw const SocketException('down');
    await sync.syncIfStale();
    now = now.add(const Duration(minutes: 14));
    await sync.syncIfStale();
    expect(server.requests, hasLength(1));
    await sync.sync();
    expect(server.requests, hasLength(2));
    now = now.add(const Duration(minutes: 15));
    await sync.syncIfStale();
    expect(server.requests, hasLength(3));
  });

  test('losing the network is known without asking for anything', () async {
    await first();
    await sync.networkChanged(online: false);
    expect(sync.state.failure, CatalogSyncFailure.offline);
    expect(server.requests, isEmpty);
    // Opening the search does not try right after.
    now = now.add(const Duration(hours: 7));
    await sync.networkChanged(online: false);
    await sync.syncIfStale();
    expect(server.requests, isEmpty);

    await sync.networkChanged(online: true);
    expect(server.paths, ['/data/version.json']);
    expect(sync.state.failure, isNull);
  });

  test('a network with nothing failed asks for nothing', () async {
    await first();
    await sync.networkChanged(online: true);
    expect(server.requests, isEmpty);
  });

  test('the network back while a check is failing checks again', () async {
    await first();
    final gate = Completer<void>();
    server.answer = (_) async {
      await gate.future;
      throw const SocketException('down');
    };
    final running = sync.sync();
    final back = sync.networkChanged(online: true);
    server.answer = (_) async {
      await gate.future;
      return null;
    };
    gate.complete();
    await Future.wait([running, back]);
    expect(sync.state.failure, isNull);
  });

  test('only one check runs at a time', () async {
    server.publish(1, [coffeeJson('a')]);
    final gate = Completer<void>();
    server.answer = (_) async {
      await gate.future;
      return null;
    };
    final one = sync.sync();
    final two = sync.sync();
    expect(identical(one, two), isTrue);
    gate.complete();
    await Future.wait([one, two]);
    expect(server.requests, hasLength(3));
  });

  test('a damaged copy is emptied and downloaded again', () async {
    await first();
    final other = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await other.execute('DROP TABLE catalog_coffees');
    await other.close();
    final downloaded = Completer<void>();
    sync.addListener(() {
      if (sync.state.hasCopy && !sync.state.syncing && !downloaded.isCompleted) {
        downloaded.complete();
      }
    });
    expect(await db.coffeeCount(), 0);
    await downloaded.future;
    expect(await ids(), ['a', 'b']);
    expect(server.paths, contains('/data/coffees-1.json.gz'));
  });

  group('providers', () {
    test('without a backend there is no catalog', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(catalogDatabaseProvider), isNull);
      expect(container.read(contentClientProvider), isNull);
      expect(container.read(catalogStateProvider).phase, CatalogSyncPhase.noCopy);
    });

    test('the state follows the sync', () async {
      final container = ProviderContainer(overrides: [catalogSyncProvider.overrideWithValue(sync)]);
      addTearDown(container.dispose);
      expect(container.read(catalogDatabaseProvider), db);
      expect(container.read(contentClientProvider), server.client);
      final seen = <CatalogSyncPhase>[];
      container.listen(
        catalogStateProvider,
        (_, next) => seen.add(next.phase),
        fireImmediately: true,
      );
      server.publish(1, [coffeeJson('a')]);
      await sync.sync();
      await container.pump();
      expect(seen.first, CatalogSyncPhase.noCopy);
      expect(container.read(catalogStateProvider).phase, CatalogSyncPhase.upToDate);
      expect(container.read(catalogStateProvider).revision, 1);
    });
  });

  group('Popular', () {
    test('is kept, also when the version does not change', () async {
      server.publish(1, [coffeeJson('a')], popular: ['a']);
      await sync.sync();
      expect(await db.setPopular(['a']), isFalse);
      final revision = sync.state.revision;
      // Same version, another Popular: the screens read it again.
      server.publish(1, [coffeeJson('a')], popular: ['a', 'b']);
      now = now.add(const Duration(days: 1));
      await sync.sync();
      expect(sync.state.revision, revision + 1);
      expect(await db.setPopular(['a', 'b']), isFalse);
      // Nothing changed: nothing to read again.
      await sync.sync();
      expect(sync.state.revision, revision + 1);
    });

    test('without the field it is empty and the file is still good', () async {
      server.publish(1, [coffeeJson('a')], popular: ['a']);
      await sync.sync();
      server.publish(1, [coffeeJson('a')]);
      await sync.sync();
      expect(sync.state.phase, CatalogSyncPhase.upToDate);
      expect(await db.setPopular(const []), isFalse);
    });
  });
}
