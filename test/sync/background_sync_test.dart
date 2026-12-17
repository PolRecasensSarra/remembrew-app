import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/sync/background_sync_task.dart';
import 'package:remembrew/data/sync/library_store.dart';
import 'package:remembrew/data/sync/library_sync.dart';
import 'package:remembrew/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../helpers.dart';
import 'fake_library_server.dart';

void main() {
  late FakeLibraryServer server;
  late SharedPreferences prefs;
  late String path;
  final now = DateTime(2026, 12, 16);

  setUp(() async {
    sqfliteFfiInit();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    server = FakeLibraryServer();
    path = tempDbPath('background');
  });

  Future<Database> connect() =>
      AppDatabase.open(databaseFactoryFfi, path, singleInstance: false);

  /// A library of its own connection, with [coffees] still to upload.
  Future<CoffeeRepository> library({int coffees = 0}) async {
    final repo = CoffeeRepository(await connect());
    addTearDown(() async {
      if (repo.db.isOpen) await repo.close();
    });
    for (var i = 0; i < coffees; i++) {
      await repo.saveCoffee(Coffee(name: 'Coffee $i'));
    }
    return repo;
  }

  LibrarySync engine(CoffeeRepository repo, {DateTime Function()? clock}) {
    final sync = LibrarySync(
      repository: repo,
      api: server.api(),
      settings: SyncSettings(prefs, 'u.'),
      onSessionExpired: () async {},
      now: clock ?? () => now,
    );
    addTearDown(sync.dispose);
    return sync;
  }

  group('the task', () {
    var opened = 0;

    Future<bool> run({String? signedIn = 'u', Duration limit = backgroundSyncLimit}) {
      opened = 0;
      return runBackgroundSync(
        {'uid': 'u', 'flavor': 'dev'},
        signedInUid: () async => signedIn,
        open: (uid) {
          opened++;
          return connect();
        },
        engine: (repo, uid) => engine(repo),
        limit: limit,
      );
    }

    Future<bool> unsent(CoffeeRepository repo) async =>
        (await repo.db.query('sync_outbox')).isNotEmpty;

    test('does nothing for nobody or for another account', () async {
      expect(await run(signedIn: null), isTrue);
      expect(await run(signedIn: 'other'), isTrue);
      expect(opened, 0);
      expect(server.requests, isEmpty);
    });

    test('with nothing to upload makes no request', () async {
      await library();
      expect(await run(), isTrue);
      expect(server.requests, isEmpty);
    });

    test('uploads what is left and leaves the app its connection', () async {
      final app = await library(coffees: 2);
      expect(await run(), isTrue);
      expect(server.items.keys.where((k) => k.$1 == 'coffee'), hasLength(2));
      expect(await unsent(app), isFalse);
      expect(await readMeta(app.db, 'lock'), isNull);
    });

    for (final (name, answer) in <(String, http.Response? Function())>[
      ('without network', () => null),
      ('on a server error', () => http.Response('', 500)),
    ]) {
      test('asks to be run again $name', () async {
        final app = await library(coffees: 1);
        server.fail = answer;
        expect(await run(), isFalse);
        expect(await unsent(app), isTrue);
        expect(await readMeta(app.db, 'lock'), isNull);
      });
    }

    test('stops when the session is gone', () async {
      final app = await library(coffees: 1);
      server.fail = () => http.Response('{"error":{"code":"unauthorized"}}', 401);
      expect(await run(), isTrue);
      expect(await unsent(app), isTrue);
      expect(await readMeta(app.db, 'lock'), isNull);
    });

    test('asks to be run again after an error of its own', () async {
      expect(
          await runBackgroundSync(
            {'uid': 'u'},
            signedInUid: () async => 'u',
            open: (_) async => throw StateError('no database'),
            engine: (repo, _) => engine(repo),
          ),
          isFalse);
    });
  });

  group('the lock', () {
    test('passes on two connections never overlap', () async {
      final first = await library(coffees: 1);
      final second = await library();
      final held = Completer<void>();
      var inside = 0, most = 0;
      server.meanwhile = () async {
        inside++;
        if (inside > most) most = inside;
        await held.future;
        inside--;
      };
      final a = engine(first).runOnce();
      // The first pass holds the lock once it is talking to the server.
      await waitUntil(() => inside == 1);
      expect(await engine(second).runOnce(), SyncOutcome.retryLater);
      held.complete();
      expect(await a, SyncOutcome.done);
      expect(await engine(second).runOnce(), SyncOutcome.done);
      expect(most, 1);
    });

    test('the app looks again soon while another holds it', () async {
      final repo = await library(coffees: 1);
      await writeMeta(repo.db, 'lock', 'other|${now.millisecondsSinceEpoch + 60000}');
      final waits = <Duration>[];
      final sync = LibrarySync(
        repository: repo,
        api: server.api(),
        settings: SyncSettings(prefs, 'u.'),
        onSessionExpired: () async {},
        now: () => now,
        timer: (duration, _) {
          waits.add(duration);
          return Timer(Duration.zero, () {});
        },
      );
      addTearDown(sync.dispose);
      await sync.request(SyncTrigger.opened);
      expect(server.requests, isEmpty);
      expect(waits, [LibrarySync.lockRetry]);
    });

    test('one that ran out is taken', () async {
      final repo = await library(coffees: 1);
      await writeMeta(repo.db, 'lock', 'other|${now.millisecondsSinceEpoch - 1}');
      expect(await engine(repo).runOnce(), SyncOutcome.done);
      expect(await readMeta(repo.db, 'lock'), isNull);
    });
  });
}
