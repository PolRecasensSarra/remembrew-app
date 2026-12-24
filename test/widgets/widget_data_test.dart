import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/catalog/catalog_photos.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/widgets/widget_data.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../catalog/catalog_photos_test.dart' show front, thumb, webp;
import '../catalog/fake_content.dart';
import '../helpers.dart';

String _snapshot(String id) => CatalogEntry(
  CatalogCoffee.fromJson(
    coffeeJson(
      id,
      extra: {
        'photo': {'front': front(id), 'thumb': thumb(id)},
      },
    ),
  )!,
).snapshot;

CoffeeListItem _item(String name, {DateTime? roast, DateTime? opened}) => CoffeeListItem(
  Coffee(name: name),
  null,
  1,
  roastDate: roast,
  openedDate: opened,
  state: opened == null ? BagState.unopened : BagState.open,
);

void main() {
  group('widgetData', () {
    Map<String, Object?> only(Coffee coffee, {DateTime? roast, DateTime? opened}) =>
        (widgetData(
                  openBags: [
                    (
                      coffee: coffee,
                      bag: Purchase(coffeeId: 12, roastDate: roast, openedDate: opened),
                    ),
                  ],
                  atHome: const [],
                  origins: const {},
                  photoOf: (_) => null,
                )['openBags']!
                as List)
            .single as Map<String, Object?>;

    test('a bag with a roast date', () {
      final data = widgetData(
        openBags: [
          (
            coffee: Coffee(
              id: 12,
              name: 'El Triunfo',
              roaster: 'Hola Coffee',
              roastLevel: RoastLevel.medium,
            ),
            bag: Purchase(
              coffeeId: 12,
              roastDate: DateTime(2026, 12, 10),
              openedDate: DateTime(2026, 12, 20),
            ),
          ),
        ],
        atHome: const [],
        origins: {'BR': 6, 'CO': 4},
        photoOf: (_) => (path: '/data/front.webp', own: false),
      );
      expect(
        jsonEncode(data),
        '{"v":1,"openBags":[{"coffeeId":12,"name":"El Triunfo","roaster":"Hola Coffee",'
        '"photo":"/data/front.webp","ownPhoto":false,"roastColor":"#86552F","ground":false,'
        '"roast":"2026-12-10","ready":"2026-12-17","useSoon":"2027-01-12","best":"2027-01-19"}],'
        '"atHome":[],"origins":{"BR":6,"CO":4}}',
      );
    });

    test('a bag with no date, roaster, roast or photo', () {
      expect(only(Coffee(id: 12, name: 'Eldorado', roaster: ' ')), {
        'coffeeId': 12,
        'name': 'Eldorado',
        'roaster': null,
        'photo': null,
        'ownPhoto': false,
        'roastColor': null,
        'ground': false,
        'roast': null,
        'ready': null,
        'useSoon': null,
        'best': null,
      });
    });

    test('ground coffee is ready on the day it is roasted', () {
      final bag = only(
        Coffee(name: 'G', packages: [CoffeePackage(form: CoffeeForm.ground)]),
        roast: DateTime(2026, 12, 10),
      );
      expect(bag['ground'], isTrue);
      expect(bag['ready'], '2026-12-10');
    });

    test('At home says which bags are open', () {
      final data = widgetData(
        openBags: const [],
        atHome: [_item('Sealed'), _item('Open', opened: DateTime(2026, 12, 1))],
        origins: const {},
        photoOf: (_) => null,
      );
      expect(
        [for (final b in data['atHome']! as List) ((b as Map)['name'], b['open'])],
        [('Open', true), ('Sealed', false)],
      );
    });
  });

  group('atHomeOrder', () {
    List<String> names(List<CoffeeListItem> items) => [
      for (final i in atHomeOrder(items)) i.coffee.name,
    ];

    test('open first, the last opened on top; then the oldest roast', () {
      final day = DateTime(2026, 12);
      expect(
        names([
          _item('no date B'),
          _item('no date A'),
          _item('new roast', roast: DateTime(2026, 11, 20)),
          _item('old roast', roast: DateTime(2026, 11, 2)),
          _item('opened before', opened: DateTime(2026, 11, 30)),
          _item('opened last b', opened: day),
          _item('Opened last A', opened: day),
        ]),
        [
          'Opened last A',
          'opened last b',
          'opened before',
          'old roast',
          'new roast',
          'no date A',
          'no date B',
        ],
      );
    });

    test('30 at most', () {
      expect(names([for (var i = 0; i < 40; i++) _item('$i')]), hasLength(maxAtHome));
    });
  });

  group('with a library', () {
    late CoffeeRepository repo;
    late Directory root;
    late FakeContent content;
    late CatalogPhotos photos;
    final written = <String?>[];
    late WidgetWriter writer;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      repo = await openTestRepo();
      root = Directory.systemTemp.createTempSync('remembrew_widgets_');
      addTearDown(() => root.deleteSync(recursive: true));
      content = FakeContent()..answer = (_) async => http.Response.bytes(webp, 200);
      photos = CatalogPhotos(
        content: content.client,
        directory: Directory(p.join(root.path, CatalogPhotos.folderName)),
      );
      written.clear();
      writer = WidgetWriter((json) async => written.add(json));
    });

    Future<Coffee> open(Coffee coffee, {DateTime? opened}) async {
      await repo.saveCoffee(coffee);
      await repo.savePurchase(
        Purchase(coffeeId: coffee.id!, openedDate: opened ?? DateTime(2026, 12, 1)),
      );
      return coffee;
    }

    List<Object?> shown(String key, [String? json]) => [
      for (final b in (jsonDecode(json ?? written.last!) as Map)['openBags'] as List)
        (b as Map)[key],
    ];

    test('two open bags of a coffee are two, the last opened first', () async {
      final a = await open(Coffee(name: 'A'), opened: DateTime(2026, 12, 1));
      await open(Coffee(name: 'B'), opened: DateTime(2026, 12, 2));
      await repo.savePurchase(Purchase(coffeeId: a.id!, openedDate: DateTime(2026, 12, 3)));
      await writer.update(repo, null);
      expect(shown('name'), ['A', 'B', 'A']);
    });

    test('the origins are those of Origins on You', () async {
      Future<void> coffee(List<String> countries) =>
          repo.saveCoffee(Coffee(name: 'C', origins: [for (final c in countries) Origin(countryCode: c)]));
      await coffee(['BR']);
      await coffee(['BR', 'CO']);
      await coffee(['BR', 'BR']);
      await coffee([]);
      await writer.update(repo, null);
      final container = ProviderContainer(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
        ],
      );
      addTearDown(container.dispose);
      final you = await container.read(youStatsProvider.future);
      final origins = (jsonDecode(written.last!) as Map)['origins'];
      expect(origins, {'BR': 3, 'CO': 1});
      expect(origins, {for (final (code, n) in you.stats.countries) code: n});
    });

    test('the own photo goes before the one of the catalog', () async {
      final own = File(p.join(root.path, 'mine.jpg'))..writeAsBytesSync(webp);
      final c = Coffee(name: 'A', photoPath: own.path, catalogSnapshot: _snapshot('a'));
      File cached(String path) => File(path);
      expect(widgetPhoto(c, cached), (path: own.path, own: true));
      own.deleteSync();
      expect(widgetPhoto(c, cached), (path: front('a'), own: false));
      expect(widgetPhoto(c, (path) => path == thumb('a') ? File(path) : null), (
        path: thumb('a'),
        own: false,
      ));
      expect(widgetPhoto(Coffee(name: 'A', photoPath: own.path), cached), isNull);
    });

    test('it is written first without the missing photo, and again with it', () async {
      await open(Coffee(name: 'A', catalogId: 'a', catalogSnapshot: _snapshot('a')));
      await writer.update(repo, photos);
      expect(written, hasLength(2));
      expect(shown('photo', written.first), [null]);
      expect(shown('photo').single, endsWith('a-front.webp'));
      // Nothing new: nothing written.
      await writer.update(repo, photos);
      expect(written, hasLength(2));
    });

    test('without the front photo, the small one', () async {
      content.answer = (r) async => r.url.path.endsWith('front.webp')
          ? http.Response('', 404)
          : http.Response.bytes(webp, 200);
      await open(Coffee(name: 'A', catalogId: 'a', catalogSnapshot: _snapshot('a')));
      await writer.update(repo, photos);
      expect(shown('photo').single, endsWith('a-thumb.webp'));
    });

    test('what is asked for meanwhile runs once more, with the last library', () async {
      final gate = Completer<void>();
      var writes = 0;
      writer = WidgetWriter((json) async {
        written.add(json);
        if (writes++ == 0) await gate.future;
      });
      await open(Coffee(name: 'A'));
      final first = writer.update(repo, null);
      await waitUntil(() => writes == 1);
      await open(Coffee(name: 'B'), opened: DateTime(2026, 12, 5));
      final others = [writer.update(repo, null), writer.update(repo, null)];
      gate.complete();
      await Future.wait([first, ...others]);
      expect(written, hasLength(2));
      expect(shown('name'), ['B', 'A']);
    });

    test('clearing stops an update on its way', () async {
      final answer = Completer<http.Response?>();
      content.answer = (_) => answer.future;
      await open(Coffee(name: 'A', catalogId: 'a', catalogSnapshot: _snapshot('a')));
      final update = writer.update(repo, photos);
      await waitUntil(() => content.requests.isNotEmpty);
      await writer.clear();
      answer.complete(http.Response.bytes(webp, 200));
      await update;
      expect(written, hasLength(2));
      expect(written.last, isNull);
      // The next session starts again.
      await writer.update(repo, null);
      expect(shown('name'), ['A']);
    });

    test('the language chosen in the app goes with the data', () async {
      String? language = 'ca';
      writer = WidgetWriter((json) async => written.add(json), language: () async => language);
      await open(Coffee(name: 'A'));
      await writer.update(repo, null);
      expect((jsonDecode(written.last!) as Map)['language'], 'ca');
      language = null;
      await writer.update(repo, null);
      expect((jsonDecode(written.last!) as Map).containsKey('language'), isFalse);
    });

    test('a failed write is tried again with the same data', () async {
      var fail = true;
      writer = WidgetWriter((json) async {
        if (fail) throw StateError('no widgets');
        written.add(json);
      });
      await open(Coffee(name: 'A'));
      await expectLater(writer.update(repo, null), throwsStateError);
      fail = false;
      await writer.update(repo, null);
      expect(shown('name'), ['A']);
    });
  });
}
