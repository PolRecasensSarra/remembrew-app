import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/data/catalog/catalog_photos.dart';
import 'package:remembrew/domain/account.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/main.dart';
import 'package:remembrew/features/discover/discover_cards.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const fx = '/tmp/fx';
class _Photos implements CatalogPhotos {
  @override
  File? cached(String path) => File('$fx/img/${path.split('/')[2]}.webp');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
final shapes = {for (final e in (jsonDecode(File('assets/discover/country_shapes.json').readAsStringSync()) as Map).entries)
  e.key as String: (width: (e.value['w'] as num).toDouble(), height: (e.value['h'] as num).toDouble(), path: e.value['d'] as String)};
class _Catalog implements CatalogDatabase {
  _Catalog(this.all);
  final List<CatalogEntry> all;
  @override
  Future<CatalogSearchResult> search(String text, {CoffeeFilter filter = const CoffeeFilter(), Set<String> excluding = const {}, int limit = 100}) async {
    final f = [for (final e in all) if (!excluding.contains(e.id) && '${e.coffee.name} ${e.roasterName}'.toLowerCase().contains(text.toLowerCase())) e];
    return CatalogSearchResult(verified: f, verifiedCount: f.length);
  }
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
void main() {
  setUpAll(() async {
    const d = '/tmp/fl/flutter/bin/cache/artifacts/material_fonts';
    Future<void> f(String fam, List<String> files) async {
      final l = FontLoader(fam);
      for (final x in files) { l.addFont(Future.value(ByteData.sublistView(File(x).readAsBytesSync()))); }
      await l.load();
    }
    await f('Roboto', ['$d/Roboto-Regular.ttf', '$d/Roboto-Medium.ttf', '$d/Roboto-Bold.ttf']);
    await f('MaterialIcons', ['$d/MaterialIcons-Regular.otf']);
    await f('RemembrewIcons', ['assets/fonts/RemembrewIcons.ttf']);
    await f('MonaSans', ['assets/fonts/MonaSans.ttf']);
    await f('Emoji', ['/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf']);
  });
  final json = jsonDecode(File('$fx/catalog.json').readAsStringSync()) as Map;
  final names = {for (final r in json['roasters'] as List) r['id']: r['name'] as String};
  final entries = {for (final c in json['coffees'] as List) if (File('$fx/img/${c['id']}.webp').existsSync()) c['name'] as String:
      CatalogEntry(CatalogCoffee.fromJson((c as Map).cast<String, Object?>())!, roasterName: names[c['roasterId']])};
  final byId = {for (final e in entries.values) e.id: e};
  final only = Platform.environment['ONLY']?.split(',');
  // rating, acidity, body, sweetness, bitterness, aftertaste, €/250g
  const mine = <String, (double?, List<int?>, double?)>{
    'Eldorado': (3.5, [null, null, null, null, null], null),
    'Chocomonkey': (4.5, [3, 3, 5, 1, 4], 14.5),
    'Montesol': (5.0, [2, 4, 4, 2, 4], 9.9),
    'Piedra Azul': (4.0, [3, 4, 4, 3, 3], 10.5),
    'Burundi Gatukuza': (4.5, [4, 2, 4, 1, 4], 12.9),
  };
  const shots = {
    'sheet': 'S:Burundi Gatukuza', 'catsheet': 'S:Gachatha', 'pick': 'P:Burundi Gatukuza', 'search': 'P:Burundi Gatukuza', 'docs': 'Burundi Gatukuza|Piedra Azul',
    'cmp': 'Burundi Gatukuza|Piedra Azul', 'cmplong': 'Burundi Gatukuza|Piedra Azul', 'cmpscroll': 'Burundi Gatukuza|Piedra Azul',
    'cat': 'Gachatha|Ngarantua Estate', 'poor': 'Sweet Dreams|Superautomática', 'mix': 'Chocomonkey|Bookkisa',
    'common': 'Burundi Gatukuza|El Triunfo', 'blendsheet': 'S:Sweet Dreams', 'nosheet': 'S:Superautomática',
    'names': 'Tanzania Karatu|Montesol', 'equal': 'Burundi Gatukuza|Chocomonkey', 'r1': 'Burundi Gatukuza|Sweet Dreams', 'r2': 'Burundi Gatukuza|Sweet Dreams', 'r3': 'Burundi Gatukuza|Sweet Dreams',
    'm2': 'Bookkisa|Gachatha', 'm3': 'Brasil|Chocomonkey', 'm0': 'Carmen Estate|El Triunfo', 'm1': 'Burundi Gatukuza|Piedra Azul', 'same': 'Bookkisa|Basha Bekele', 'big': 'Burundi Gatukuza|Piedra Azul', 'w320': 'Burundi Gatukuza|Piedra Azul',
  };
  for (final dark in [false, true]) {
    for (final MapEntry(key: shot, value: spec) in shots.entries) {
      if (only != null && !only.contains(shot)) continue;
      testWidgets('$shot $dark', (tester) async {
        final long = !['sheet', 'catsheet', 'blendsheet', 'nosheet', 'pick', 'search', 'docs', 'cmp', 'cmpscroll'].contains(shot);
        tester.view.devicePixelRatio = 2;
        tester.view.physicalSize = Size((shot == 'w320' || Platform.environment['SCALE'] != null ? 320 : 360) * 2, (shot == 'big' ? 2500 : long ? 2120 : 780) * 2);
        if (shot == 'docs') { tester.view.devicePixelRatio = 3; tester.view.physicalSize = const Size(1242, 2583); }
        tester.view.padding = const FakeViewPadding(top: 64, bottom: 32);
        tester.view.viewPadding = const FakeViewPadding(top: 64, bottom: 32);
        tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
        tester.platformDispatcher.localesTestValue = [Locale(Platform.environment['LANG_APP'] ?? 'ca')];
        if (shot == 'big') tester.platformDispatcher.textScaleFactorTestValue = 1.6;
        if (Platform.environment['SCALE'] case final s?) tester.platformDispatcher.textScaleFactorTestValue = double.parse(s);
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearAllTestValues);
        SharedPreferences.setMockInitialValues({'discover.recentlyViewed': [for (final n in ['Gachatha', 'El Triunfo']) entries[n]!.id]});
        final prefs = await SharedPreferences.getInstance();
        sqfliteFfiInit();
        final ids = <String, String>{for (final e in entries.values) e.coffee.name: e.id};
        final repo = (await tester.runAsync(() async {
          final r = CoffeeRepository(await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath));
          for (final c in await r.search(const CoffeeFilter())) { await r.deleteCoffee(c.coffee.id!); }
          final now = DateTime.now();
          for (final (i, MapEntry(key: n, value: (rate, p, price))) in mine.entries.indexed) {
            final c = entries[n]!.toCoffee()
              ..photoPath = '$fx/img/${entries[n]!.id}.webp' ..rating = rate
              ..acidity = p[0] ..body = p[1] ..sweetness = p[2] ..bitterness = p[3] ..aftertaste = p[4]
              ..createdAt = now.subtract(Duration(days: 60 - i));
            final id = await r.saveCoffee(c);
            ids[n] = '$id';
            await r.savePurchase(Purchase(coffeeId: id, date: now.subtract(Duration(days: 8 - i)), weightG: 250, price: price, currency: 'EUR',
              roastDate: now.subtract(const Duration(days: 14)), openedDate: now.subtract(const Duration(days: 3))));
          }
          for (final n in ['Ngarantua Estate', 'Bookkisa']) { await r.addCatalogToWishlist(entries[n]!); }
          return r;
        }))!;
        addTearDown(() => tester.runAsync(repo.close));
        appRouter.go('/');
        final box = ProviderContainer(overrides: [
          repositoryProvider.overrideWithValue(repo), sharedPrefsProvider.overrideWithValue(prefs),
          accountProvider.overrideWithValue(const SignedInAccount(uid: 'u', email: 'you@example.com', emailVerified: true)),
          catalogDatabaseProvider.overrideWithValue(_Catalog(entries.values.toList())),
          catalogPhotosProvider.overrideWithValue(_Photos()),
          countryShapesProvider.overrideWith((ref) async => shapes),
          coffeeDetailProvider.overrideWith((ref, id) async {
            final d = await repo.getDetail(id);
            if (shot.startsWith('r')) { d!.coffee.roastLevel = [RoastLevel.light, RoastLevel.medium, RoastLevel.dark][int.parse(shot[1]) - 1]; }
            return d;
          }),
          catalogCoffeeProvider.overrideWith((ref, id) async => shot == 'r1' || shot == 'r3' ? CatalogEntry(CatalogCoffee.fromJson({...(json['coffees'] as List).firstWhere((c) => c['id'] == id) as Map<String, Object?>, 'roastLevel': shot == 'r1' ? 'mediumLight' : 'dark'})!, roasterName: 'Ciano Coffee') : shot == 'names' && id == entries['Tanzania Karatu']!.id
              ? CatalogEntry(CatalogCoffee.fromJson({...(json['coffees'] as List).firstWhere((c) => c['id'] == id) as Map<String, Object?>, 'name': 'Finca La Esperanza Gesha Natural'})!, roasterName: 'D·Origen Coffee Roasters')
              : byId[id]),
        ]);
        box.read(filterProvider.notifier).update(const CoffeeFilter(shelf: ShelfView.library));
        await tester.pumpWidget(UncontrolledProviderScope(container: box, child: const RemembrewApp()));
        Future<void> settle([int n = 8]) async {
          for (var i = 0; i < n; i++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        await settle();
        if (spec.startsWith('S:')) {
          final id = ids[spec.substring(2)]!;
          appRouter.push(int.tryParse(id) == null ? '/catalog/$id' : '/coffee/$id');
        } else if (spec.startsWith('P:')) {
          appRouter.push('/compare-with?a=${ids[spec.substring(2)]}');
        } else {
          final [a, b] = spec.split('|');
          appRouter.push('/compare?a=${ids[a]}&b=${ids[b]}');
        }
        await settle(12);
        if (shot == 'search') { await tester.enterText(find.byType(TextField).last, 'or'); await tester.pump(const Duration(milliseconds: 300)); await settle(6); FocusManager.instance.primaryFocus?.unfocus(); }
        if (shot == 'cmpscroll') { await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -620)); await settle(6); }
        await tester.runAsync(() async { for (final x in find.byType(Image, skipOffstage: false).evaluate().toList()) { await precacheImage((x.widget as Image).image, x); } });
        await settle(4);
        debugDisableShadows = false;
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('/tmp/ux/$shot-${dark ? 'dark' : 'light'}.png'));
        debugDisableShadows = true;
        await tester.pumpWidget(const SizedBox());
        box.dispose();
        await tester.pump(const Duration(seconds: 6));
      });
    }
  }
}
