import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/barcode_api.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/features/scanner/scanner_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../api/fake_tokens.dart';
import '../catalog/fake_content.dart';
import '../helpers.dart';

/// A camera that sees nothing.
class _FakeCamera extends MobileScannerPlatform {
  var starts = 0;

  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Widget buildCameraView() => const ColoredBox(color: Colors.black);

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    starts++;
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(1080, 1920),
    );
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> dispose() async {}
}

const _ean = '8412345678905';

void main() {
  late _FakeCamera camera;
  Coffee? added;
  String? opened;

  setUp(() {
    MobileScannerPlatform.instance = camera = _FakeCamera();
    added = null;
    opened = null;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// The scanner over a home screen, with [coffees] in the copy of the catalog
  /// and an API that answers [answer].
  Future<GoRouter> pumpScanner(
    WidgetTester tester, {
    List<Object?> coffees = const [],
    Map<String, Object?> answer = const {'exists': false},
    Coffee? owned,
    bool wished = false,
  }) async {
    final (repo, sync) = (await tester.runAsync(() async {
      sqfliteFfiInit();
      final repo = CoffeeRepository(
        await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
      );
      final db = await CatalogDatabase.open(databaseFactoryFfiNoIsolate, tempDbPath('screen'));
      final server = FakeContent()..publish(1, coffees);
      final sync = CatalogSync(database: db, content: server.client);
      if (coffees.isNotEmpty) await sync.sync();
      if (owned != null) {
        final id = await repo.saveCoffee(owned);
        if (wished) await repo.addToWishlist(id);
      }
      return (repo, sync);
    }))!;
    addTearDown(() async {
      await repo.close();
      await sync.database.close();
    });
    final api = BarcodeApi(
      ApiClient(
        Uri.parse('https://api.example'),
        MockClient((_) async => http.Response(jsonEncode(answer), 200)),
        FakeTokens(),
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('home')),
        GoRoute(path: '/scan', builder: (_, _) => const ScannerScreen()),
        GoRoute(
          path: '/catalog/:id',
          builder: (_, state) => Scaffold(body: Text('sheet ${state.pathParameters['id']}')),
        ),
        GoRoute(
          path: '/coffee/:id',
          builder: (_, state) {
            opened = state.uri.toString();
            return const Scaffold(body: Text('library'));
          },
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
        ],
        child: MaterialApp.router(routerConfig: router),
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

  testWidgets('a coffee of the DB opens its sheet; coming back scans again', (tester) async {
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
    expect(find.text('Point the camera at the barcode on the bag'), findsOneWidget);
    expect(camera.starts, starts + 1);
  });

  testWidgets('not in the DB: scan again, or enter it with the barcode', (tester) async {
    await pumpScanner(tester);
    await type(tester, _ean);
    expect(find.text('Not in the Coffee DB yet'), findsOneWidget);
    expect(
      find.text(
        'No coffee has the barcode $_ean. Enter it manually and the barcode will be saved with it.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Scan again'));
    await settle(tester);
    expect(find.text('Point the camera at the barcode on the bag'), findsOneWidget);

    await type(tester, _ean);
    await tester.tap(find.text('Enter manually'));
    await settle(tester);
    expect(find.text('form'), findsOneWidget);
    expect(added!.barcodes, [_ean]);
  });

  testWidgets('just added: the form keeps the link', (tester) async {
    await pumpScanner(tester, answer: {'exists': true, 'coffeeId': 'b', 'status': 'approved'});
    await type(tester, _ean);
    expect(find.text('Just added'), findsOneWidget);
    await tester.tap(find.text('Enter manually'));
    await settle(tester);
    expect(added!.catalogId, 'b');
  });

  for (final wished in [false, true]) {
    final state = wished ? 'On your Wishlist' : 'In your library';
    final buy = wished ? 'I bought it' : 'Log purchase';

    testWidgets('$state: the card opens it or logs a bag', (tester) async {
      for (final (button, query) in [('Open', ''), (buy, '?purchase=1')]) {
        await pumpScanner(
          tester,
          owned: Coffee(name: 'Perú', roaster: 'Incapto', packages: [CoffeePackage(barcode: _ean)]),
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
        owned: Coffee(name: 'Perú', packages: [CoffeePackage(barcode: _ean)]),
        wished: wished,
      );
      await type(tester, _ean);
      expect(find.text('Unknown roaster'), findsNothing);
      final starts = camera.starts;
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
      expect(find.text(state), findsNothing);
      expect(find.text('Point the camera at the barcode on the bag'), findsOneWidget);
      expect(camera.starts, starts + 1);
    });
  }
}
