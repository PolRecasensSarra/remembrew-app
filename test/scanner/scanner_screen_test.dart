import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/barcode_api.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/features/common/catalog_tile.dart';
import 'package:remembrew/features/library/coffee_card.dart';
import 'package:remembrew/features/lookup/lookup_screen.dart';
import 'package:remembrew/features/scanner/bag_camera.dart';
import 'package:remembrew/features/scanner/scanner_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../api/fake_tokens.dart';
import '../catalog/fake_content.dart';
import '../helpers.dart';

/// A camera without a phone: it counts, lets a barcode be "seen" and gives a
/// photo.
class _FakeCamera implements BagCamera {
  _FakeCamera(this.photo);
  final File photo;
  var starts = 0;
  var stops = 0;
  var freezes = 0;
  var resumes = 0;
  var photos = 0;
  bool? torch;

  /// Opening it fails, as without permission.
  bool fails = false;
  void Function(String code)? _onBarcode;

  void see(String code) => _onBarcode?.call(code);

  @override
  Future<void> start(void Function(String code) onBarcode) async {
    starts++;
    if (fails) throw StateError('no camera');
    _onBarcode = onBarcode;
  }

  @override
  Future<void> stop() async {
    stops++;
    _onBarcode = null;
  }

  @override
  Future<void> freeze() async => freezes++;

  @override
  Future<void> resume() async => resumes++;

  @override
  Future<String> takePhoto() async {
    final copy = File('${photo.path}.${photos++}.png');
    return (await photo.copy(copy.path)).path;
  }

  @override
  Future<void> setTorch(bool on) async => torch = on;

  @override
  Widget preview() => const ColoredBox(color: Colors.black);
}

/// Reads [text] from any photo, or fails.
class _FakeReader implements LabelReader {
  String text = '';

  /// What the second read adds.
  String more = '';
  bool fails = false;
  bool readTwice = false;
  final reads = <String>[];

  @override
  Stream<String> read(String path) async* {
    reads.add(path);
    if (fails) throw StateError('cannot read');
    yield text;
    readTwice = true;
    yield '$text\n$more';
  }
}

const _ean = '8412345678905';

// A 1x1 picture: the photo of every test.
const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

void main() {
  late _FakeCamera camera;
  late _FakeReader reader;
  late int apiCalls;
  Coffee? added;
  String? opened;
  late CoffeeRepository library;

  setUp(() {
    final photo = File(
      '${Directory.systemTemp.createTempSync('scanner').path}/photo.png',
    )..writeAsBytesSync(base64Decode(_png));
    camera = _FakeCamera(photo);
    reader = _FakeReader();
    apiCalls = 0;
    added = null;
    opened = null;
  });

  Future<void> settle(WidgetTester tester, {int rounds = 8}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The scanner over a home screen, with [coffees] in the copy of the catalog
  /// and an API that answers [answer] (or fails with [offline]).
  Future<GoRouter> pumpScanner(
    WidgetTester tester, {
    List<Object?> coffees = const [],
    Map<String, Object?> answer = const {'exists': false},
    bool offline = false,
    Coffee? owned,
    bool wished = false,
    double textScale = 1,
  }) async {
    final (repo, sync) = (await tester.runAsync(() async {
      sqfliteFfiInit();
      final repo = CoffeeRepository(
        await AppDatabase.open(
          databaseFactoryFfiNoIsolate,
          inMemoryDatabasePath,
        ),
      );
      final db = await CatalogDatabase.open(
        databaseFactoryFfiNoIsolate,
        tempDbPath('screen'),
      );
      final server = FakeContent()..publish(1, coffees);
      final sync = CatalogSync(database: db, content: server.client);
      if (coffees.isNotEmpty) await sync.sync();
      if (owned != null) {
        final id = await repo.saveCoffee(owned);
        if (wished) await repo.addToWishlist(id);
      }
      return (repo, sync);
    }))!;
    library = repo;
    addTearDown(() async {
      await repo.close();
      await sync.database.close();
    });
    final api = BarcodeApi(
      ApiClient(
        Uri.parse('https://api.example'),
        MockClient((_) async {
          apiCalls++;
          if (offline) return http.Response('', 429);
          return http.Response(jsonEncode(answer), 200);
        }),
        FakeTokens(),
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('home')),
        GoRoute(path: '/scan', builder: (_, _) => const ScannerScreen()),
        GoRoute(
          path: '/catalog/:id',
          builder: (_, state) => Scaffold(
            body: Text(
              [
                'sheet',
                state.pathParameters['id'],
                ?state.uri.queryParameters['barcode'],
              ].join(' '),
            ),
          ),
        ),
        GoRoute(
          path: '/coffee/:id',
          builder: (_, state) {
            opened = state.uri.toString();
            return const Scaffold(body: Text('library'));
          },
        ),
        GoRoute(
          path: '/lookup',
          builder: (_, state) =>
              LookupScreen(barcode: state.uri.queryParameters['barcode']),
        ),
        GoRoute(
          path: '/add',
          builder: (_, state) {
            added = state.extra as Coffee?;
            return const Scaffold(body: Text('form'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          catalogSyncProvider.overrideWithValue(sync),
          barcodeApiProvider.overrideWithValue(api),
          bagCameraProvider.overrideWith((_) => camera),
          labelReaderProvider.overrideWithValue(reader),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    router.push('/scan');
    await settle(tester);
    return router;
  }

  Future<void> type(WidgetTester tester, String code) async {
    await tester.tap(find.byTooltip('Type barcode'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), code);
    await tester.tap(find.text('Look up'));
    await settle(tester);
  }

  Future<void> photo(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Take photo'));
    await settle(tester, rounds: 25);
  }

  /// Two coffees of the same roaster that the label says, and one that it
  /// does not.
  final several = [
    coffeeJson('a'),
    coffeeJson('b'),
    coffeeJson('c', name: 'Gachatha'),
  ];

  testWidgets('a coffee of the DB opens its sheet; coming back scans again', (
    tester,
  ) async {
    final router = await pumpScanner(
      tester,
      coffees: [
        coffeeJson('a', barcodes: [_ean]),
      ],
    );
    await type(tester, _ean);
    expect(find.text('sheet a'), findsOneWidget);
    final starts = camera.starts;

    // As "Add to library" does, then back.
    router.pushReplacement('/coffee/1');
    await settle(tester);
    router.pop();
    await settle(tester);
    expect(find.text('Barcode or label'), findsOneWidget);
    expect(camera.starts, starts + 1);
  });

  testWidgets('a barcode seen by the camera is looked up', (tester) async {
    await pumpScanner(
      tester,
      coffees: [
        coffeeJson('a', barcodes: [_ean]),
      ],
    );
    camera.see(_ean);
    await settle(tester);
    expect(find.text('sheet a'), findsOneWidget);
  });

  testWidgets(
    'not in the DB: a notice on the camera, no dialog, and the code is not looked up again',
    (tester) async {
      await pumpScanner(tester);
      expect(find.text('Barcode or label'), findsOneWidget);
      expect(find.byTooltip('Type barcode'), findsOneWidget);
      camera.see(_ean);
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Barcode not found'), findsOneWidget);
      expect(find.text('Take a photo of the label'), findsOneWidget);
      expect(find.byTooltip('Search by name'), findsOneWidget);
      expect(find.byTooltip('Type barcode'), findsNothing);
      expect(apiCalls, 1);

      // The camera keeps seeing it: nothing happens.
      camera.see(_ean);
      await settle(tester);
      expect(apiCalls, 1);
      expect(find.text('Barcode not found'), findsOneWidget);

      await tester.tap(find.byTooltip('Search by name'));
      await settle(tester);
      // A coffee nobody has yet is typed, with its barcode.
      await tester.tap(find.text('Not found? Enter it manually'));
      await settle(tester);
      expect(find.text('form'), findsOneWidget);
      expect(added!.barcodes, [_ean]);
    },
  );

  testWidgets('a typed code is looked up even if it is the one not found', (
    tester,
  ) async {
    camera.fails = true;
    await pumpScanner(tester);
    Future<void> typeIt() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Type barcode'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), _ean);
      await tester.tap(find.text('Look up'));
      await settle(tester);
    }

    await typeIt();
    expect(apiCalls, 1);
    await typeIt();
    expect(apiCalls, 2);
  });

  testWidgets('without a connection: the same notice', (tester) async {
    await pumpScanner(tester, offline: true);
    await type(tester, _ean);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Barcode not found'), findsOneWidget);
    expect(find.byTooltip('Search by name'), findsOneWidget);
  });

  testWidgets('not in the DB: the coffee found by name keeps the barcode', (
    tester,
  ) async {
    await pumpScanner(tester, coffees: [coffeeJson('a')]);
    await type(tester, _ean);
    await tester.tap(find.byTooltip('Search by name'));
    await settle(tester);
    await tester.enterText(
      find.byType(TextField),
      coffeeJson('a')['name']! as String,
    );
    await tester.pump(LookupScreen.typingPause);
    await settle(tester);
    await tester.tap(find.byType(CatalogCoffeeTile));
    await settle(tester);
    expect(find.text('sheet a $_ean'), findsOneWidget);
  });

  testWidgets('not in the DB: a coffee of the library keeps it once chosen', (
    tester,
  ) async {
    await pumpScanner(
      tester,
      owned: Coffee(name: 'Perú', roaster: 'Incapto'),
    );
    Future<List<String>> barcodes() async =>
        (await tester.runAsync(() => library.getCoffee(1)))!.barcodes;
    await type(tester, _ean);
    await tester.tap(find.byTooltip('Search by name'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'peru');
    await tester.pump(LookupScreen.typingPause);
    await settle(tester);
    await tester.tap(find.byType(CoffeeCard));
    await settle(tester);
    // Only looking does not change it.
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(await barcodes(), isEmpty);
    await tester.tap(find.byType(CoffeeCard));
    await settle(tester);
    await tester.tap(find.text('Log purchase'));
    await settle(tester);
    expect(opened, '/coffee/1?purchase=1');
    expect(await barcodes(), [_ean]);
  });

  testWidgets('just added: the form keeps the link', (tester) async {
    await pumpScanner(
      tester,
      answer: {'exists': true, 'coffeeId': 'b', 'status': 'approved'},
    );
    await type(tester, _ean);
    expect(find.text('Just added'), findsOneWidget);
    await tester.tap(find.text('Enter manually'));
    await settle(tester);
    expect(added!.catalogId, 'b');
  });

  testWidgets('just added: scanning again goes back to the camera', (
    tester,
  ) async {
    await pumpScanner(
      tester,
      answer: {'exists': true, 'coffeeId': 'b', 'status': 'approved'},
    );
    await type(tester, _ean);
    final starts = camera.starts;
    await tester.tap(find.text('Scan again'));
    await settle(tester);
    expect(find.text('Barcode or label'), findsOneWidget);
    expect(camera.resumes + camera.starts, greaterThan(starts));
  });

  for (final wished in [false, true]) {
    final state = wished ? 'On your Wishlist' : 'In your library';
    final buy = wished ? 'I bought it' : 'Log purchase';

    testWidgets('$state: the card opens it or logs a bag', (tester) async {
      for (final (button, query) in [('Open', ''), (buy, '?purchase=1')]) {
        await pumpScanner(
          tester,
          owned: Coffee(
            name: 'Perú',
            roaster: 'Incapto',
            packages: [CoffeePackage(barcode: _ean)],
          ),
          wished: wished,
        );
        await type(tester, _ean);
        expect(find.text(state), findsOneWidget);
        expect(find.text('Perú'), findsOneWidget);
        expect(find.text('Incapto'), findsOneWidget);
        await tester.tap(find.text(button));
        await settle(tester);
        expect(opened, '/coffee/1$query');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('$state: closing the card scans again', (tester) async {
      await pumpScanner(
        tester,
        owned: Coffee(
          name: 'Perú',
          packages: [CoffeePackage(barcode: _ean)],
        ),
        wished: wished,
      );
      await type(tester, _ean);
      expect(find.text('Unknown roaster'), findsNothing);
      final before = camera.starts + camera.resumes;
      await tester.tap(
        find.descendant(
          of: find.byType(Dialog),
          matching: find.byTooltip('Close'),
        ),
      );
      await settle(tester);
      expect(find.text(state), findsNothing);
      expect(find.text('Barcode or label'), findsOneWidget);
      expect(camera.starts + camera.resumes, before + 1);
    });
  }

  group('the photo of the label', () {
    testWidgets('one coffee: asks, and opens its sheet when touched', (
      tester,
    ) async {
      await pumpScanner(tester, coffees: several);
      reader.text = 'NOMAD\nGachatha';
      await photo(tester);
      expect(find.text('Is this it?'), findsOneWidget);
      expect(
        find.textContaining('Gachatha', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Search by name'), findsOneWidget);
      // Nothing is opened without a touch.
      expect(find.text('sheet c'), findsNothing);
      await tester.tap(find.textContaining('Gachatha', findRichText: true));
      await settle(tester);
      expect(find.text('sheet c'), findsOneWidget);
    });

    testWidgets('after a barcode that was not found, the sheet carries it', (
      tester,
    ) async {
      await pumpScanner(tester, coffees: several);
      camera.see(_ean);
      await settle(tester);
      reader.text = 'NOMAD\nGachatha';
      await photo(tester);
      await tester.tap(find.textContaining('Gachatha', findRichText: true));
      await settle(tester);
      expect(find.text('sheet c $_ean'), findsOneWidget);
    });

    testWidgets('several coffees: which one is it?', (tester) async {
      await pumpScanner(tester, coffees: several);
      reader.text = 'NOMAD\nKiamabara';
      await photo(tester);
      expect(find.text('Which one is it?'), findsOneWidget);
      expect(
        find.textContaining('Kiamabara', findRichText: true),
        findsNWidgets(2),
      );
      expect(find.textContaining('Gachatha', findRichText: true), findsNothing);
    });

    testWidgets(
      'a coffee of the library: the card, and the barcode is saved only when chosen',
      (tester) async {
        await pumpScanner(
          tester,
          coffees: several,
          owned: Coffee(name: 'Gachatha', roaster: 'Nomad', catalogId: 'c'),
        );
        Future<List<String>> barcodes() async =>
            (await tester.runAsync(() => library.getCoffee(1)))!.barcodes;
        camera.see(_ean);
        await settle(tester);
        reader.text = 'NOMAD\nGachatha';
        await photo(tester);
        expect(find.text('In your library'), findsOneWidget);
        await tester.tap(find.textContaining('Gachatha', findRichText: true));
        await settle(tester);
        expect(find.text('Open'), findsOneWidget);
        // Closing the card: the sheet is back, nothing is saved.
        await tester.tap(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.byTooltip('Close'),
          ),
        );
        await settle(tester);
        expect(find.text('Is this it?'), findsOneWidget);
        expect(await barcodes(), isEmpty);

        await tester.tap(find.textContaining('Gachatha', findRichText: true));
        await settle(tester);
        await tester.tap(find.text('Open'));
        await settle(tester);
        expect(opened, '/coffee/1');
        expect(await barcodes(), [_ean]);
      },
    );

    testWidgets(
      'nothing found: search by name, with the barcode if there was one',
      (tester) async {
        await pumpScanner(tester, coffees: several);
        camera.see(_ean);
        await settle(tester);
        reader.text = 'something else';
        await photo(tester);
        expect(find.byType(LookupScreen), findsOneWidget);
        expect(find.text('Is this it?'), findsNothing);
        await tester.tap(find.text('Not found? Enter it manually'));
        await settle(tester);
        expect(added!.barcodes, [_ean]);
      },
    );

    testWidgets('found at once: the photo is not read again', (tester) async {
      await pumpScanner(tester, coffees: several);
      reader.text = 'NOMAD\nGachatha';
      await photo(tester);
      expect(find.text('Is this it?'), findsOneWidget);
      expect(reader.readTwice, isFalse);
    });

    testWidgets('not found at once: the second read adds what was missing', (
      tester,
    ) async {
      await pumpScanner(tester, coffees: several);
      reader.text = 'NOMAD';
      reader.more = 'Gachatha';
      await photo(tester);
      expect(reader.readTwice, isTrue);
      expect(find.text('Is this it?'), findsOneWidget);
      expect(
        find.textContaining('Gachatha', findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets('a reader that fails: search by name, without a message', (
      tester,
    ) async {
      await pumpScanner(tester, coffees: several);
      reader.fails = true;
      await photo(tester);
      expect(find.byType(LookupScreen), findsOneWidget);
      await tester.tap(find.text('Not found? Enter it manually'));
      await settle(tester);
      expect(added!.barcodes, isEmpty);
    });

    testWidgets('search by name from the sheet', (tester) async {
      await pumpScanner(tester, coffees: several);
      reader.text = 'NOMAD\nGachatha';
      await photo(tester);
      await tester.tap(find.text('Search by name'));
      await settle(tester);
      expect(find.byType(LookupScreen), findsOneWidget);
    });

    testWidgets(
      'coming back from the sheet of a coffee: the choices are still there',
      (tester) async {
        final router = await pumpScanner(tester, coffees: several);
        reader.text = 'NOMAD\nKiamabara';
        await photo(tester);
        await tester.tap(
          find.textContaining('Kiamabara', findRichText: true).first,
        );
        await settle(tester);
        expect(find.text('Which one is it?'), findsNothing);
        router.pop();
        await settle(tester);
        expect(find.text('Which one is it?'), findsOneWidget);
        expect(
          find.textContaining('Kiamabara', findRichText: true),
          findsNWidgets(2),
        );
      },
    );

    testWidgets(
      'closing the sheet: the camera starts again, without the photo',
      (tester) async {
        await pumpScanner(tester, coffees: several);
        reader.text = 'NOMAD\nGachatha';
        await photo(tester);
        final starts = camera.starts;
        await tester.tapAt(const Offset(20, 20));
        await settle(tester);
        expect(find.text('Is this it?'), findsNothing);
        expect(find.text('Barcode or label'), findsOneWidget);
        expect(camera.starts, starts + 1);
        expect(find.byType(Image), findsNothing);
        // The photo taken for reading is deleted.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        expect(File(reader.reads.single).existsSync(), isFalse);
      },
    );

    testWidgets('the cross while searching cancels it', (tester) async {
      await pumpScanner(tester, coffees: several);
      reader.text = 'NOMAD\nGachatha';
      // Taken and being read: tap the cross at once.
      await tester.tap(find.byTooltip('Take photo'));
      await tester.pump();
      await tester.tap(find.byTooltip('Close'));
      await settle(tester, rounds: 25);
      expect(find.text('Is this it?'), findsNothing);
      expect(find.text('Barcode or label'), findsOneWidget);
    });

    testWidgets('the torch', (tester) async {
      await pumpScanner(tester);
      await tester.tap(find.byTooltip('Torch'));
      expect(camera.torch, isTrue);
      await tester.tap(find.byTooltip('Torch'));
      expect(camera.torch, isFalse);
    });

    testWidgets('large text on a small screen: the sheet does not overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpScanner(
        tester,
        textScale: 2,
        coffees: [coffeeJson('a'), coffeeJson('b'), coffeeJson('c')],
      );
      reader.text = 'NOMAD\nKiamabara';
      await photo(tester);
      expect(find.text('Which one is it?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the camera does not open', () {
    testWidgets('says so, and the code can be typed', (tester) async {
      camera.fails = true;
      await pumpScanner(
        tester,
        coffees: [
          coffeeJson('a', barcodes: [_ean]),
        ],
      );
      expect(find.text('Camera unavailable'), findsOneWidget);
      expect(
        find.text('Allow camera access or type the barcode instead.'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Type barcode'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), _ean);
      await tester.tap(find.text('Look up'));
      await settle(tester);
      expect(find.text('sheet a'), findsOneWidget);
    });
  });
}
