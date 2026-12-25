import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/remembrew_icons.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/report_api.dart';
import 'package:remembrew/data/catalog/catalog_photos.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/common/catalog_photo.dart';
import 'package:remembrew/features/common/widgets.dart';
import 'package:remembrew/features/detail/purchase_sheet.dart';
import 'package:remembrew/l10n/l10n.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'api/fake_tokens.dart';
import 'catalog/catalog_photos_test.dart' show webp;
import 'catalog/fake_content.dart';

Map<String, Object?> _withPhoto(String id, {bool verified = true}) => coffeeJson(
  id,
  name: 'Kiamabara',
  verified: verified,
  extra: {
    'photo': {'front': '/img/$id-1/front.webp', 'thumb': '/img/$id-1/thumb.webp'},
  },
);

late FakeContent _content;
late CoffeeRepository _repo;

/// The whole app with a catalog of [coffees] already on the phone.
Future<void> _pumpApp(
  WidgetTester tester, {
  required String location,
  List<Map<String, Object?>> coffees = const [],
  bool backend = true,
  ReportApi? reports,
  Future<void> Function(CoffeeRepository)? seed,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final root = Directory.systemTemp.createTempSync('remembrew_sheet_');
  addTearDown(() => root.deleteSync(recursive: true));
  _content = FakeContent()..answer = (_) async => http.Response.bytes(webp, 200);
  late CatalogDatabase catalog;
  await tester.runAsync(() async {
    _repo = CoffeeRepository(
      await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
    );
    for (final c in await _repo.search(const CoffeeFilter())) {
      await _repo.deleteCoffee(c.coffee.id!);
    }
    await seed?.call(_repo);
    catalog = await CatalogDatabase.open(
      databaseFactoryFfiNoIsolate,
      p.join(root.path, CatalogDatabase.fileName),
    );
    await catalog.replaceAll(
      version: 1,
      coffees: [for (final c in coffees) CatalogCoffee.fromJson(c)!],
      roasters: [CatalogRoaster.fromJson(roasterJson('r1', 'Nomad'))!],
      checkedAt: DateTime.now(),
    );
  });
  addTearDown(
    () => tester.runAsync(() async {
      await _repo.close();
      await catalog.close();
    }),
  );

  final sync = CatalogSync(database: catalog, content: _content.client);
  appRouter.go(location);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(_repo),
        sharedPrefsProvider.overrideWithValue(prefs),
        if (reports != null) reportApiProvider.overrideWithValue(reports),
        if (backend) ...[
          catalogSyncProvider.overrideWithValue(sync),
          catalogPhotosProvider.overrideWithValue(
            CatalogPhotos(content: _content.client, directory: Directory(p.join(root.path, 'ph'))),
          ),
        ],
      ],
      child: const RemembrewApp(),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Waits for the catalog photo, which is written to the disk before it shows:
/// how many turns that takes depends on the machine. Gives up after about 10 s.
Future<void> _settlePhoto(WidgetTester tester) async {
  for (var i = 0; i < 300 && find.byType(Image).evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('a verified coffee: the check by its name and its photo', (tester) async {
    await _pumpApp(tester, location: '/catalog/a', coffees: [_withPhoto('a')]);
    expect(find.textContaining('Kiamabara'), findsOneWidget);
    expect(find.text('NOMAD'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Verified')), findsOneWidget);
    expect(find.text('Unverified'), findsNothing);
    expect(find.text('ORIGIN & PROCESS'), findsOneWidget);
    expect(find.text('INFORMATION'), findsOneWidget);
    expect(_content.paths, ['/img/a-1/front.webp']);
    await _settlePhoto(tester);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('an unverified coffee says it waits for review, without photo', (tester) async {
    await _pumpApp(tester, location: '/catalog/a', coffees: [_withPhoto('a', verified: false)]);
    expect(find.text('Unverified'), findsOneWidget);
    expect(find.text('Waiting for review'), findsOneWidget);
    expect(find.byType(VerifiedIcon), findsNothing);
    expect(_content.requests, isEmpty);
  });

  testWidgets('a discontinued coffee says so in a chip', (tester) async {
    await _pumpApp(
      tester,
      location: '/catalog/a',
      coffees: [
        coffeeJson('a', name: 'Kiamabara', extra: {'discontinued': true}),
      ],
    );
    expect(find.text('Discontinued'), findsOneWidget);
  });

  testWidgets('Add to library adds it at once and opens its sheet', (tester) async {
    await _pumpApp(tester, location: '/catalog/a', coffees: [_withPhoto('a')]);
    await tester.tap(find.text('Add to library'));
    await _settle(tester);
    expect(find.text('Added to your library'), findsOneWidget);
    expect(find.text('THIS BAG'), findsOneWidget);
    expect(find.byType(VerifiedIcon), findsOneWidget);
    final id = await tester.runAsync(() => _repo.libraryCoffeeFor('a'));
    expect(id, isNotNull);

    // Swiped away, the coffee stays, without a bag.
    await tester.fling(find.text('Added to your library'), const Offset(0, 400), 2000);
    await _settle(tester);
    expect(find.text('Added to your library'), findsNothing);
    expect(find.byType(PurchaseForm), findsNothing);
    final detail = await tester.runAsync(() => _repo.getDetail(id!));
    expect(detail!.purchases, isEmpty);
  });

  testWidgets('added after a scan, the code stays; Log a bag opens New bag', (tester) async {
    await _pumpApp(
      tester,
      location: '/catalog/a?barcode=8412345678905',
      coffees: [_withPhoto('a')],
    );
    await tester.tap(find.text('Add to library'));
    await _settle(tester);
    await tester.tap(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('Log a bag')),
    );
    await _settle(tester);
    expect(find.text('New bag'), findsOneWidget);
    // With the photo of the catalog.
    expect(
      find.descendant(of: find.byType(PurchaseForm), matching: find.byType(CoffeeThumb)),
      findsOneWidget,
    );
    await tester.tap(find.text('Save bag'));
    await _settle(tester);
    final id = await tester.runAsync(() => _repo.libraryCoffeeFor('a'));
    final detail = (await tester.runAsync(() => _repo.getDetail(id!)))!;
    expect(detail.purchases, hasLength(1));
    expect([for (final p in detail.coffee.packages) p.barcode], contains('8412345678905'));
  });

  testWidgets('a coffee already in the library opens its library sheet', (tester) async {
    await _pumpApp(
      tester,
      location: '/catalog/a',
      coffees: [_withPhoto('a')],
      seed: (r) => r.saveCoffee(Coffee(name: 'My Kiamabara', catalogId: 'a')),
    );
    expect(find.text('THIS BAG'), findsOneWidget);
    expect(find.text('Add to library'), findsNothing);
    expect(find.text('Added to your library'), findsNothing);
  });

  testWidgets('the bookmark puts it on the Wishlist, takes it off and undoes', (tester) async {
    await _pumpApp(tester, location: '/catalog/a', coffees: [_withPhoto('a')]);
    Future<bool?> wished() => tester.runAsync(() => _repo.isCatalogWishlisted('a'));
    Future<void> slideIn() async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }

    await tester.tap(find.byTooltip('Add to Wishlist'));
    await _settle(tester);
    expect(find.text('Added to Wishlist'), findsOneWidget);
    expect(await wished(), isTrue);

    await tester.tap(find.byTooltip('Remove from Wishlist'));
    await _settle(tester);
    await slideIn();
    expect(await wished(), isFalse);
    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect(await wished(), isTrue);
    expect(find.byTooltip('Remove from Wishlist'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove from Wishlist'));
    await _settle(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add to Wishlist'));
    await _settle(tester);
    await slideIn();
    await tester.tap(find.text('View'));
    await _settle(tester);
    expect(find.text('1 coffee'), findsOneWidget);
    expect(find.text('Kiamabara'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('a coffee the copy does not have is not found', (tester) async {
    await _pumpApp(tester, location: '/catalog/gone', coffees: [_withPhoto('a')]);
    expect(find.text('Coffee not found'), findsOneWidget);
    // Nor can what was deleted from the Coffee DB be reported.
    expect(find.text('Report a problem'), findsNothing);
  });

  testWidgets('the sheet ends with a link that reports this coffee', (tester) async {
    final sent = <String>[];
    final reports = ReportApi(
      ApiClient(
        Uri.parse('https://api.example'),
        MockClient((request) async {
          sent.add(request.body);
          return http.Response('{"id":"r1"}', 201);
        }),
        FakeTokens(),
      ),
    );
    await _pumpApp(tester, location: '/catalog/a', coffees: [_withPhoto('a')], reports: reports);
    expect(
      tester.getTopLeft(find.text('Report a problem')).dy,
      greaterThan(tester.getTopLeft(find.text('INFORMATION')).dy),
    );
    await tester.tap(find.text('Report a problem'));
    await _settle(tester);
    await tester.tap(find.text('Spam'));
    await tester.pump();
    await tester.tap(find.text('Send'));
    await _settle(tester);
    expect(sent, ['{"coffeeId":"a","reason":"spam"}']);
    expect(find.text("Thanks. We'll take a look."), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('without a backend there is no catalog, nor its photos', (tester) async {
    final coffee = CatalogEntry(CatalogCoffee.fromJson(_withPhoto('a'))!).toCoffee();
    late int id;
    await _pumpApp(
      tester,
      location: '/catalog/a',
      coffees: [_withPhoto('a')],
      backend: false,
      seed: (r) async => id = await r.saveCoffee(coffee),
    );
    expect(find.text('Coffee not found'), findsOneWidget);
    appRouter.go('/coffee/$id');
    await _settle(tester);
    expect(find.byType(CatalogPhotoImage), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    expect(_content.requests, isEmpty);
  });

  testWidgets('the library sheet of a linked verified coffee has the check and the photo', (
    tester,
  ) async {
    final coffee = CatalogEntry(CatalogCoffee.fromJson(_withPhoto('a'))!).toCoffee();
    late int linked;
    late int personal;
    await _pumpApp(
      tester,
      location: '/',
      seed: (r) async {
        linked = await r.saveCoffee(coffee);
        personal = await r.saveCoffee(Coffee(name: 'Mine'));
      },
    );
    appRouter.go('/coffee/$linked');
    await _settle(tester);
    expect(find.byType(VerifiedIcon), findsOneWidget);
    await _settlePhoto(tester);
    expect(find.byType(Image), findsOneWidget);
    expect(_content.paths, contains('/img/a-1/front.webp'));

    appRouter.go('/coffee/$personal');
    await _settle(tester);
    expect(find.byType(VerifiedIcon), findsNothing);
    expect(find.byType(CatalogPhotoImage), findsNothing);
  });

  group('from the Wishlist', () {
    final wished = CatalogEntry(
      CatalogCoffee.fromJson(_withPhoto('a'))!,
      roasterName: 'Nomad',
    );
    Future<void> seed(CoffeeRepository r) => r.addCatalogToWishlist(wished);
    Future<int?> inLibrary(WidgetTester tester) async =>
        await tester.runAsync<int?>(() => _repo.libraryCoffeeFor('a'));

    Future<void> open(WidgetTester tester, List<Map<String, Object?>> coffees) async {
      await _pumpApp(tester, location: '/wishlist', coffees: coffees, seed: seed);
      await tester.tap(find.text('Kiamabara'));
      await _settle(tester);
    }

    Future<void> saveBag(WidgetTester tester) async {
      await tester.tap(find.text('I bought it'));
      await _settle(tester);
      await tester.tap(find.text('Save bag'));
      await _settle(tester);
    }

    testWidgets('its sheet has I bought it, which adds it only with a saved bag', (tester) async {
      await open(tester, [_withPhoto('a')]);
      expect(find.text('I bought it'), findsOneWidget);
      expect(find.text('Add to library'), findsNothing);
      expect(find.byType(VerifiedIcon), findsOneWidget);
      expect(find.text(l10n.goneFromCatalog), findsNothing);

      await tester.tap(find.text('I bought it'));
      await _settle(tester);
      await tester.tap(find.byTooltip('Cancel'));
      await _settle(tester);
      expect(await inLibrary(tester), isNull);
      expect(find.text('I bought it'), findsOneWidget);

      await saveBag(tester);
      expect(find.text('THIS BAG'), findsOneWidget);
      final id = (await inLibrary(tester))!;
      expect((await tester.runAsync(() => _repo.getDetail(id)))!.purchases, hasLength(1));
      expect(await tester.runAsync(() => _repo.isWishlisted(id)), isFalse);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('a deleted coffee stays, said so on its card and its sheet', (tester) async {
      await _pumpApp(tester, location: '/wishlist', coffees: [_withPhoto('b')], seed: seed);
      expect(find.text(l10n.goneFromCatalog), findsOneWidget);
      await tester.tap(find.text('Kiamabara'));
      await _settle(tester);
      expect(find.text(l10n.goneFromCatalog), findsOneWidget);
      expect(find.text('NOMAD'), findsOneWidget);
      expect(find.byType(VerifiedIcon), findsNothing);
      expect(find.text('Unverified'), findsNothing);

      // Taking the bookmark off keeps the sheet, to put it back.
      await tester.tap(find.byTooltip('Remove from Wishlist'));
      await _settle(tester);
      expect(find.text('NOMAD'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add to Wishlist'));
      await _settle(tester);
      expect(await tester.runAsync(() => _repo.isCatalogWishlisted('a')), isTrue);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      // Bought, it is a coffee of the user's own.
      await saveBag(tester);
      expect(find.text('THIS BAG'), findsOneWidget);
      expect(find.byType(VerifiedIcon), findsNothing);
      final coffees = (await tester.runAsync(() => _repo.search(const CoffeeFilter())))!;
      expect(coffees.single.coffee.name, 'Kiamabara');
      expect(coffees.single.coffee.catalogId, isNull);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('an empty copy does not say that it was deleted', (tester) async {
      await open(tester, const []);
      expect(find.text('I bought it'), findsOneWidget);
      expect(find.text(l10n.goneFromCatalog), findsNothing);
    });

    testWidgets('a coffee nobody kept is not found', (tester) async {
      await _pumpApp(tester, location: '/wishlist/catalog/nothing', coffees: [_withPhoto('a')]);
      expect(find.text('Coffee not found'), findsOneWidget);
    });
  });

  testWidgets('a thumbnail shows the photo of the Coffee DB only without an own one', (
    tester,
  ) async {
    final published = CatalogEntry(CatalogCoffee.fromJson(_withPhoto('a'))!).toCoffee();
    final own = published.copy();
    final file = File(p.join(Directory.systemTemp.path, 'remembrew_own.webp'))
      ..writeAsBytesSync(webp);
    addTearDown(file.deleteSync);
    await _pumpApp(tester, location: '/');

    Future<void> show(Coffee c) async {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            catalogPhotosProvider.overrideWithValue(
              CatalogPhotos(
                content: _content.client,
                directory: Directory(p.join(Directory.systemTemp.path, 'remembrew_no_photos')),
              ),
            ),
          ],
          child: MaterialApp(
            home: Center(child: CoffeeThumb(coffee: c)),
          ),
        ),
      );
      await _settle(tester);
    }

    _content.requests.clear();
    await show(own..photoPath = file.path);
    expect(find.byType(CatalogPhotoImage), findsNothing);
    expect(_content.requests, isEmpty);

    // A failure leaves the drawing, and it is not asked for again.
    _content.answer = (_) async => http.Response('', 404);
    await show(published..catalogSnapshot = published.catalogSnapshot);
    expect(find.byIcon(RemembrewIcons.wholeBean), findsOneWidget);
    await tester.pump();
    expect(_content.paths, ['/img/a-1/thumb.webp']);
  });
}
