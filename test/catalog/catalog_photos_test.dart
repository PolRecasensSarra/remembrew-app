import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:remembrew/data/catalog/catalog_photos.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/models.dart';

import '../helpers.dart';
import 'fake_content.dart';

/// A 1×1 WebP.
final webp = base64Decode('UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA');

String front(String folder) => '/img/$folder/front.webp';
String thumb(String folder) => '/img/$folder/thumb.webp';

void main() {
  late FakeContent content;
  late Directory directory;
  var now = DateTime(2026, 12, 12);

  CatalogPhotos photos({int limit = 1000000}) =>
      CatalogPhotos(content: content.client, directory: directory, limit: limit, now: () => now);

  setUp(() {
    now = DateTime(2026, 12, 12);
    final root = Directory.systemTemp.createTempSync('remembrew_photos_');
    addTearDown(() => root.deleteSync(recursive: true));
    directory = Directory(p.join(root.path, CatalogPhotos.folderName));
    content = FakeContent()..answer = (_) async => http.Response.bytes(webp, 200);
  });

  List<String> saved() => directory.listSync().map((f) => p.basename(f.path)).toList()..sort();

  test('a photo is downloaded once and kept under its folder and size', () async {
    final store = photos();
    expect(store.cached(thumb('a-1')), isNull);
    final both = await Future.wait([store.fetch(thumb('a-1')), store.fetch(thumb('a-1'))]);
    expect(both.first!.readAsBytesSync(), webp);
    expect(saved(), ['a-1-thumb.webp']);
    expect(await store.fetch(thumb('a-1')), isNotNull);
    expect(content.paths, [thumb('a-1')]);
    expect(content.requests.single.headers, contains('X-Firebase-AppCheck'));
    expect(content.requests.single.headers, isNot(contains('Authorization')));
  });

  test('no more than four downloads run at once', () async {
    final answers = <Completer<http.Response?>>[];
    content.answer = (_) {
      answers.add(Completer());
      return answers.last.future;
    };
    final store = photos();
    final all = [for (var i = 0; i < 6; i++) store.fetch(thumb('c-$i'))];
    await waitUntil(() => answers.length == 4);
    // Time for a fifth one to start, if the limit let it.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(answers, hasLength(4));
    for (var i = 0; i < 6; i++) {
      // The next one starts once an earlier photo is on disk, however long
      // that takes on a busy machine.
      await waitUntil(() => answers.length > i);
      answers[i].complete(http.Response.bytes(webp, 200));
    }
    expect((await Future.wait(all)).nonNulls, hasLength(6));
  });

  test('what is not a photo is not kept', () async {
    final store = photos();
    content.answer = (_) async => http.Response('<html>', 200);
    expect(await store.fetch(thumb('a-1')), isNull);
    content.answer = (_) async => http.Response('', 404);
    expect(await store.fetch(thumb('a-1')), isNull);
    content.requests.clear();
    expect(await store.fetch('/img/../secret'), isNull);
    expect(store.cached('/img/../secret'), isNull);
    expect(content.requests, isEmpty);
    expect(directory.existsSync(), isFalse);
  });

  test('above the limit the least used go, but not those of the library', () async {
    final store = photos(limit: webp.length * 3);
    Future<void> get(String path) async {
      final file = await store.fetch(path);
      file!.setLastModifiedSync(now);
      now = now.add(const Duration(days: 1));
    }

    await get(thumb('mine'));
    await get(thumb('old'));
    await get(thumb('used'));
    // Using it again makes it newer than the ones downloaded after it.
    expect(store.cached(thumb('old')), isNotNull);
    now = now.add(const Duration(days: 1));
    store.keep = () async => {thumb('mine')};
    await get(thumb('new'));
    expect(saved(), ['mine-thumb.webp', 'new-thumb.webp', 'old-thumb.webp']);
  });

  test('the photos of the library are those of coffees without their own', () async {
    final repo = await openTestRepo();
    String snapshot(String id) => CatalogEntry(
      CatalogCoffee.fromJson(
        coffeeJson(
          id,
          extra: {
            'photo': {'front': front(id), 'thumb': thumb(id)},
          },
        ),
      )!,
    ).snapshot;
    await repo.saveCoffee(Coffee(name: 'A', catalogId: 'a', catalogSnapshot: snapshot('a')));
    await repo.saveCoffee(
      Coffee(name: 'B', catalogId: 'b', catalogSnapshot: snapshot('b'), photoPath: '/mine.jpg'),
    );
    await repo.saveCoffee(Coffee(name: 'C'));
    expect(await libraryCatalogPhotos(repo.db), {front('a'), thumb('a')});
  });
}
