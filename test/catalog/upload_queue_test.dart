import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/coffee_api.dart';
import 'package:remembrew/data/catalog/library_reconciler.dart';
import 'package:remembrew/data/catalog/photo_encoder.dart';
import 'package:remembrew/data/catalog/upload_queue.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/uuid_v7.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../api/fake_tokens.dart';
import '../helpers.dart';
import 'fake_content.dart';

class FakeEncoder implements PhotoEncoder {
  final paths = <String>[];

  @override
  Future<Uint8List?> encode(String path) async {
    paths.add(path);
    return Uint8List.fromList([7]);
  }
}

/// Answers each submission with what [answer] says (201 by default).
class Server {
  final requests = <({Map<String, Object?> coffee, bool photo, String token})>[];
  Future<http.Response> Function(int call)? answer;

  /// The changes proposed, and what answers them (201 by default).
  final changes = <({String id, Map<String, Object?> changes})>[];
  Future<http.Response> Function()? changeAnswer;

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.pathSegments;
    if (path.last == 'suggestions') {
      final body = jsonDecode(request.body) as Map<String, Object?>;
      changes.add((id: path[path.length - 2], changes: body['changes'] as Map<String, Object?>));
      return await changeAnswer?.call() ?? http.Response('{"id":"s"}', 201);
    }
    final body = utf8.decode(request.bodyBytes, allowMalformed: true);
    final json = RegExp(r'\{"id".*\}').firstMatch(body)![0]!;
    requests.add((
      coffee: jsonDecode(json) as Map<String, Object?>,
      photo: body.contains('name="front"'),
      token: request.headers['Authorization']!,
    ));
    return await answer?.call(requests.length) ?? ok('pending', 201);
  }

  static http.Response ok(String status, int code, {String? mergedInto}) =>
      http.Response(jsonEncode({'status': status, 'mergedInto': mergedInto}), code);

  static http.Response error(int code, String name, {Object? existing}) => http.Response(
    jsonEncode({
      'error': {'code': name, 'existing': ?existing},
    }),
    code,
  );
}

late CoffeeRepository repo;
late CatalogDatabase catalog;
late SharedPreferences prefs;
late EditingCoffees editing;
late Server server;
late FakeEncoder encoder;
late UploadQueue queue;
late List<Duration> waits;
var now = DateTime(2026, 12, 16);
var verified = true;

UploadQueue newQueue({String version = '1', CoffeeRepository? library, String uid = 'u1'}) =>
    UploadQueue(
      repository: library ?? repo,
      catalog: catalog,
      api: CoffeeApi(
        ApiClient(
          Uri.parse('https://api.test'),
          MockClient(server.handle),
          FakeTokens(),
          sleeper: (_) async {},
        ),
      ),
      encoder: encoder,
      prefs: prefs,
      settingsPrefix: '$uid.',
      editing: editing,
      appVersion: version,
      emailVerified: () => verified,
      now: () => now,
      sleeper: (d) async {
        waits.add(d);
        now = now.add(d);
      },
    );

Future<int> waiting({
  String name = 'Kiamabara',
  String roaster = 'Nomad',
  String? photo,
  CoffeeRepository? library,
}) => (library ?? repo).saveCoffee(
  Coffee(
    name: name,
    roaster: roaster,
    photoPath: photo,
    catalogId: newUuidV7(),
    catalogStatus: CatalogStatus.waitingUpload,
    createdAt: now = now.add(const Duration(seconds: 1)),
    origins: [Origin(countryCode: 'KE')],
  ),
);

Future<Coffee> coffee(int id) async => (await repo.getCoffee(id))!;

Future<void> send([UploadTrigger trigger = UploadTrigger.saved]) => queue.request(trigger);

Future<void> publish(List<Map<String, Object?>> coffees) => catalog.replaceAll(
  version: 1,
  coffees: [for (final c in coffees) CatalogCoffee.fromJson(c)!],
  roasters: [CatalogRoaster.fromJson(roasterJson(roasterId, 'Nomad Coffee'))!],
  checkedAt: now,
);

final roasterId = newUuidV7();

void main() {
  setUp(() async {
    now = DateTime(2026, 12, 16);
    verified = true;
    waits = [];
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    repo = await openTestRepo(separate: true);
    catalog = await CatalogDatabase.open(databaseFactoryFfi, tempDbPath('catalog'));
    addTearDown(catalog.close);
    editing = EditingCoffees();
    server = Server();
    encoder = FakeEncoder();
    queue = newQueue();
    addTearDown(() => queue.dispose());
  });

  test('without waiting coffees nothing is called', () async {
    await repo.saveCoffee(Coffee(name: 'Old'));
    await send(UploadTrigger.opened);
    expect(server.requests, isEmpty);
  });

  test('what the queue writes is noted for the cloud', () async {
    final id = await waiting();
    await repo.db.delete('sync_outbox');
    await send();
    expect((await repo.db.query('sync_outbox')).single['uuid'], (await coffee(id)).uuid);
  });

  test('a new coffee is sent with its photo and waits for review', () async {
    final id = await waiting(photo: 'photo.jpg');
    await send();
    final sent = server.requests.single;
    final c = await coffee(id);
    expect(sent.coffee['id'], c.catalogId);
    expect(sent.coffee['roaster'], {'name': 'Nomad'});
    expect(sent.photo, isTrue);
    expect(encoder.paths, ['photo.jpg']);
    expect(c.catalogStatus, CatalogStatus.unverified);
    expect(c.catalogUpdatedAt, isNull);
    expect(CatalogEntry.fromSnapshot(c.catalogSnapshot)!.coffee.name, 'Kiamabara');
    await send();
    expect(server.requests, hasLength(1));
  });

  test('the typed roaster goes as the catalog one when it is the same', () async {
    await publish([coffeeJson('other', roaster: roasterId)]);
    await waiting(roaster: 'NOMAD coffee');
    await send();
    expect(server.requests.single.coffee['roaster'], {'id': roasterId});
  });

  test('two coffees go oldest first, 30 seconds apart', () async {
    await waiting(name: 'First');
    await waiting(name: 'Second');
    await send();
    expect([for (final r in server.requests) r.coffee['name']], ['First', 'Second']);
    expect(waits, [UploadQueue.spacing]);
  });

  test('no network: it stays, and goes when the network is back', () async {
    final id = await waiting();
    server.answer = (_) async => throw http.ClientException('offline');
    await send();
    expect((await coffee(id)).catalogStatus, CatalogStatus.waitingUpload);
    final calls = server.requests.length;
    server.answer = null;
    // Coming back to the app is not enough within the pause.
    await send(UploadTrigger.resumed);
    expect(server.requests, hasLength(calls));
    await send(UploadTrigger.network);
    expect((await coffee(id)).catalogStatus, CatalogStatus.unverified);
  });

  test('a limit or a lockdown pauses the queue for 15 minutes', () async {
    for (final error in [Server.error(429, 'rateLimited'), Server.error(503, 'lockdown')]) {
      final id = await waiting();
      await waiting(name: 'Next');
      server.requests.clear();
      server.answer = (_) async => error;
      await send();
      expect(server.requests, hasLength(1));
      server.answer = null;
      now = now.add(UploadQueue.pause);
      await send(UploadTrigger.resumed);
      expect((await coffee(id)).catalogStatus, CatalogStatus.unverified);
    }
  });

  test('an unverified email calls nothing until it is verified', () async {
    final id = await waiting();
    verified = false;
    await send(UploadTrigger.opened);
    expect(server.requests, isEmpty);
    verified = true;
    await send(UploadTrigger.resumed);
    expect((await coffee(id)).catalogStatus, CatalogStatus.unverified);
  });

  test('403 is tried once with a new token, then waits for the next opening', () async {
    final id = await waiting();
    server.answer = (_) async => Server.error(403, 'forbidden');
    await send();
    expect([for (final r in server.requests) r.token], ['Bearer id-0', 'Bearer id-1']);
    await send(UploadTrigger.saved);
    await send(UploadTrigger.network);
    expect(server.requests, hasLength(2));
    server.answer = null;
    await send(UploadTrigger.resumed);
    expect((await coffee(id)).catalogStatus, CatalogStatus.unverified);
  });

  test('a refused coffee waits for another version; the next one still goes', () async {
    final bad = await waiting(name: 'Bad');
    final good = await waiting(name: 'Good');
    server.answer = (call) async =>
        call == 1 ? Server.error(400, 'invalid') : Server.ok('pending', 201);
    await send();
    await send(UploadTrigger.resumed);
    expect(server.requests, hasLength(2));
    expect((await coffee(bad)).catalogStatus, CatalogStatus.waitingUpload);
    expect((await coffee(good)).catalogStatus, CatalogStatus.unverified);

    queue.dispose();
    queue = newQueue(version: '2');
    await send(UploadTrigger.opened);
    expect((await coffee(bad)).catalogStatus, CatalogStatus.unverified);
    expect(prefs.getString('u1.uploadInvalid'), '{}');
  });

  test('too large: the next version sends it without the photo', () async {
    final id = await waiting(photo: 'photo.jpg');
    server.answer = (_) async => Server.error(413, 'tooLarge');
    await send();
    await send();
    expect(server.requests, hasLength(1));
    server.answer = null;
    queue.dispose();
    queue = newQueue(version: '2');
    await send(UploadTrigger.opened);
    expect(server.requests.last.photo, isFalse);
    expect((await coffee(id)).catalogStatus, CatalogStatus.unverified);
  });

  test('a retry follows what became of the coffee', () async {
    for (final (status, expected) in [
      ('pending', CatalogStatus.unverified),
      ('approved', CatalogStatus.verified),
      ('merged', CatalogStatus.unverified),
      ('rejected', CatalogStatus.personal),
      ('deleted', CatalogStatus.personal),
    ]) {
      final id = await waiting();
      final before = (await coffee(id)).catalogId;
      server.answer = (_) async => Server.ok(status, 200, mergedInto: 'other');
      await send();
      final c = await coffee(id);
      expect(c.catalogStatus, expected, reason: status);
      expect(
        c.catalogId,
        switch (status) {
          'merged' => 'other',
          'pending' || 'approved' => before,
          _ => null,
        },
        reason: status,
      );
      now = now.add(UploadQueue.spacing);
    }
  });

  test('a retry keeps what the first attempt said', () async {
    final id = await waiting();
    server.answer = (_) async => throw http.ClientException('lost');
    await send();
    await repo.saveCoffee((await coffee(id))..name = 'Edited');
    server.answer = (_) async => Server.ok('pending', 200);
    await send(UploadTrigger.network);
    final c = await coffee(id);
    expect(CatalogEntry.fromSnapshot(c.catalogSnapshot)!.coffee.name, 'Kiamabara');
    expect(c.name, 'Edited');
  });

  test('someone else added it first: linked to theirs, filling what is empty', () async {
    await publish([
      coffeeJson('theirs', roaster: roasterId, extra: {'edition': 'Lot 2'}),
    ]);
    final id = await waiting();
    server.answer = (_) async =>
        Server.error(409, 'duplicate', existing: {'id': 'theirs', 'status': 'approved'});
    await send();
    final c = await coffee(id);
    expect((c.catalogId, c.catalogStatus), ('theirs', CatalogStatus.verified));
    expect((c.name, c.edition), ('Kiamabara', 'Lot 2'));
  });

  test('a duplicate that is not in the copy yet is linked anyway', () async {
    final id = await waiting();
    server.answer = (_) async =>
        Server.error(409, 'duplicate', existing: {'id': 'theirs', 'status': 'pending'});
    await send();
    final c = await coffee(id);
    expect((c.catalogId, c.catalogStatus), ('theirs', CatalogStatus.unverified));
    expect(c.catalogSnapshot, isNull);
  });

  test('an id taken by someone else is replaced once', () async {
    final id = await waiting();
    final before = (await coffee(id)).catalogId;
    server.answer = (_) async => Server.error(409, 'duplicate');
    await send();
    final renamed = (await coffee(id)).catalogId;
    expect(renamed, isNot(before));
    now = now.add(UploadQueue.spacing);
    await send();
    await send();
    expect(server.requests, hasLength(2));
  });

  test('a coffee being edited waits until it is closed', () async {
    final id = await waiting();
    editing.add(id);
    await send();
    expect(server.requests, isEmpty);
    await repo.saveCoffee((await coffee(id))..name = 'Edited');
    editing.remove(id);
    await pumpEventQueue();
    await queue.request(UploadTrigger.edited);
    expect(server.requests.single.coffee['name'], 'Edited');
  });

  test('a coffee deleted while waiting or while being sent is left alone', () async {
    final first = await waiting(name: 'First');
    await repo.deleteCoffee(first);
    final second = await waiting(name: 'Second');
    server.answer = (_) async {
      await repo.deleteCoffee(second);
      return Server.ok('pending', 201);
    };
    await send();
    expect(server.requests.single.coffee['name'], 'Second');
    expect(await repo.getCoffee(second), isNull);
  });

  test('the dismissed coffees go with it and are then forgotten', () async {
    final id = await waiting();
    final other = newUuidV7();
    await prefs.setString(
      'u1.uploadDismissed',
      jsonEncode({
        (await coffee(id)).uuid: [other],
      }),
    );
    await send();
    expect(server.requests.single.coffee['dismissedDuplicates'], [other]);
    expect(prefs.getString('u1.uploadDismissed'), '{}');
  });

  test('a closed queue sends nothing more', () async {
    await waiting(name: 'First');
    await waiting(name: 'Second');
    server.answer = (_) async {
      queue.dispose();
      return Server.ok('pending', 201);
    };
    await send();
    await send(UploadTrigger.network);
    expect(server.requests, hasLength(1));
  });

  test('only the open library is sent', () async {
    final other = await openTestRepo(separate: true);
    await waiting(name: 'Other account', library: other);
    await waiting(name: 'Mine');
    await send();
    expect([for (final r in server.requests) r.coffee['name']], ['Mine']);
  });

  group('changes to a coffee of the catalog', () {
    /// A coffee linked to the catalog and as it was read.
    Future<int> linked({CatalogStatus status = CatalogStatus.verified}) async {
      final id = newUuidV7();
      await publish([
        coffeeJson(id, roaster: roasterId, extra: {'description': 'Sweet'}),
      ]);
      final entry = (await catalog.coffee(id))!;
      final c = entry.toCoffee()..catalogStatus = status;
      return repo.saveCoffee(c);
    }

    Future<void> edit(int id, void Function(Coffee c) change) async {
      final c = await coffee(id);
      change(c);
      await repo.saveCoffee(c);
    }

    test('an untouched coffee sends nothing', () async {
      await linked();
      await send();
      expect(server.changes, isEmpty);
    });

    test('only what was touched goes, once', () async {
      final id = await linked();
      await edit(id, (c) => c
        ..description = 'Bright'
        ..isFavorite = true
        ..roaster = 'Other');
      await send();
      await send(UploadTrigger.resumed);
      final sent = server.changes.single;
      expect(sent.id, (await coffee(id)).catalogId);
      expect(sent.changes, {'description': 'Bright'});
    });

    test('a new edit replaces the change and going back takes it away', () async {
      final id = await linked();
      await edit(id, (c) => c.description = 'Bright');
      await send();
      now = now.add(UploadQueue.spacing);
      await edit(id, (c) => c.edition = 'Lot 2');
      await send();
      expect(server.changes.last.changes, {'description': 'Bright', 'edition': 'Lot 2'});
      now = now.add(UploadQueue.spacing);
      await edit(id, (c) => c
        ..description = 'Sweet'
        ..edition = null);
      await send();
      expect(server.changes.last.changes, isEmpty);
      await send();
      expect(server.changes, hasLength(3));
    });

    test('what the admin applied is not proposed again', () async {
      final id = await linked();
      await edit(id, (c) => c
        ..description = 'Bright'
        ..edition = 'Lot 2');
      await send();
      // The catalog takes the description only.
      await edit(id, (c) {
        final snapshot = jsonDecode(c.catalogSnapshot!) as Map<String, Object?>;
        c.catalogSnapshot = jsonEncode(snapshot..['description'] = 'Bright');
      });
      await send();
      expect(server.changes, hasLength(1));
    });

    test('going back on your own unreviewed coffee says the value', () async {
      final id = await linked(status: CatalogStatus.unverified);
      await edit(id, (c) => c.description = 'Bright');
      await send();
      now = now.add(UploadQueue.spacing);
      await edit(id, (c) => c.description = 'Sweet');
      await send();
      expect(server.changes.last.changes, {'description': 'Sweet'});
      await send();
      expect(server.changes, hasLength(2));
    });

    test('a failure is tried again after the pause', () async {
      final id = await linked();
      await edit(id, (c) => c.description = 'Bright');
      server.changeAnswer = () async => Server.error(429, 'rateLimited');
      await send();
      server.changeAnswer = null;
      now = now.add(UploadQueue.pause);
      await send(UploadTrigger.resumed);
      expect(server.changes, hasLength(2));
    });

    test('refused changes wait for another version', () async {
      final id = await linked();
      await edit(id, (c) => c.description = 'Bright');
      server.changeAnswer = () async => Server.error(400, 'invalid');
      await send();
      await send(UploadTrigger.resumed);
      expect(server.changes, hasLength(1));
      server.changeAnswer = null;
      queue.dispose();
      queue = newQueue(version: '2');
      await send(UploadTrigger.opened);
      expect(server.changes, hasLength(2));
    });

    test('a personal coffee and one being edited send nothing', () async {
      final personal = await linked(status: CatalogStatus.personal);
      await edit(personal, (c) => c.description = 'Bright');
      final open = await linked();
      await edit(open, (c) => c.description = 'Bright');
      editing.add(open);
      await send();
      expect(server.changes, isEmpty);
    });
  });
}
