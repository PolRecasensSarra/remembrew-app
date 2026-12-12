import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/barcode_api.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/scanner/barcode_lookup.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../api/fake_tokens.dart';
import '../catalog/fake_content.dart';
import '../helpers.dart';

void main() {
  const ean = '8412345678905';
  const other = '4006381333931';
  const upc = '036000291452';

  late FakeContent server;
  late CatalogSync sync;
  late List<http.Request> calls;
  late Map<String, Coffee> byBarcode;
  late Map<String, Coffee> byCatalogId;
  late Future<http.Response> Function() apiAnswer;

  setUp(() async {
    sqfliteFfiInit();
    server = FakeContent();
    final db = await CatalogDatabase.open(databaseFactoryFfi, tempDbPath('scan'));
    addTearDown(db.close);
    sync = CatalogSync(database: db, content: server.client);
    calls = [];
    byBarcode = {};
    byCatalogId = {};
    apiAnswer = () async => http.Response('{"exists":false}', 200);
  });

  BarcodeLookup lookup({bool backend = true}) => BarcodeLookup(
    libraryByBarcode: (code) async => [?byBarcode[code]],
    libraryByCatalogId: (id) async => byCatalogId[id],
    catalog: backend ? sync : null,
    api: backend
        ? BarcodeApi(
            ApiClient(
              Uri.parse('https://api.example'),
              MockClient((request) {
                calls.add(request);
                return apiAnswer();
              }),
              FakeTokens(),
              sleeper: (_) async {},
            ),
          )
        : null,
  );

  void apiHas(String id, {String status = 'approved'}) =>
      apiAnswer = () async =>
          http.Response(jsonEncode({'exists': true, 'coffeeId': id, 'status': status}), 200);

  /// Version 1 of the catalog on the phone.
  Future<void> downloaded(List<Object?> coffees) async {
    server.publish(1, coffees);
    await sync.sync();
    server.requests.clear();
  }

  test('a library coffee with the barcode wins', () async {
    await downloaded([
      coffeeJson('a', barcodes: [ean]),
    ]);
    final mine = byBarcode[ean] = Coffee(name: 'Mine');
    final result = await lookup().lookUp(' $ean ');
    expect((result as BarcodeInLibrary).coffee, mine);
    expect(result.code, ean);
    expect(calls, isEmpty);
  });

  test('the library is searched as UPC-A and as EAN-13', () async {
    byBarcode[upc] = Coffee(name: 'Mine');
    expect(await lookup().lookUp('0$upc'), isA<BarcodeInLibrary>());
  });

  test('a coffee of the copy opens without any call', () async {
    await downloaded([
      coffeeJson('a', barcodes: [ean]),
    ]);
    final result = await lookup().lookUp(ean);
    expect((result as BarcodeInCatalog).entry.id, 'a');
    expect(calls, isEmpty);
    expect(server.requests, isEmpty);
  });

  test('a coffee of the copy already linked counts as owned', () async {
    await downloaded([
      coffeeJson('a', barcodes: [ean]),
    ]);
    final mine = byCatalogId['a'] = Coffee(name: 'Mine', catalogId: 'a');
    final result = await lookup().lookUp(ean);
    expect((result as BarcodeInLibrary).coffee, mine);
  });

  test('a code that cannot identify coffees is not asked for', () async {
    for (final code in ['2000000000008', '12345', 'ABC-1', '8412345678900']) {
      expect(await lookup().lookUp(code), isA<BarcodeNotInCatalog>(), reason: code);
    }
    expect(calls, isEmpty);
  });

  test('not in the Coffee DB', () async {
    final result = await lookup().lookUp(ean);
    expect(result, isA<BarcodeNotInCatalog>());
    expect(result.manualCoffee.barcodes, [ean]);
    expect(result.manualCoffee.catalogId, isNull);
    expect(calls.single.url.path, '/v1/barcodes/$ean');
    expect(server.requests, isEmpty);
  });

  test('a new coffee is downloaded and opened', () async {
    await downloaded([coffeeJson('a')]);
    server.publish(2, [
      coffeeJson('a'),
      coffeeJson('b', barcodes: [ean]),
    ]);
    apiHas('b');
    final result = await lookup().lookUp(ean);
    expect((result as BarcodeInCatalog).entry.id, 'b');
  });

  test('the coffee the API names is found by its id', () async {
    await downloaded([coffeeJson('a')]);
    apiHas('a');
    final result = await lookup().lookUp(other);
    expect((result as BarcodeInCatalog).entry.id, 'a');
    byCatalogId['a'] = Coffee(name: 'Mine');
    expect(await lookup().lookUp(other), isA<BarcodeInLibrary>());
  });

  test('an owned coffee is known by its id before it is in the copy', () async {
    server.answer = (_) async => http.Response('', 500);
    byCatalogId['b'] = Coffee(name: 'Mine');
    apiHas('b');
    expect(await lookup().lookUp(ean), isA<BarcodeInLibrary>());
  });

  test('not published yet: the manual coffee is linked', () async {
    await downloaded([coffeeJson('a')]);
    apiHas('b');
    var result = await lookup().lookUp(ean) as BarcodeJustAdded;
    expect(server.paths, ['/data/version.json']);
    expect(result.manualCoffee.catalogId, 'b');
    expect(result.manualCoffee.catalogStatus, CatalogStatus.verified);
    expect(result.manualCoffee.catalogSnapshot, isNull);
    expect(result.manualCoffee.barcodes, [ean]);

    apiHas('b', status: 'pending');
    result = await lookup().lookUp(ean) as BarcodeJustAdded;
    expect(result.manualCoffee.catalogStatus, CatalogStatus.unverified);
  });

  test('no connection', () async {
    apiAnswer = () async => throw const SocketException('down');
    expect(await lookup().lookUp(ean), isA<BarcodeOffline>());
  });

  test('another failure', () async {
    apiAnswer = () async => http.Response('oops', 200);
    expect(await lookup().lookUp(ean), isA<BarcodeCheckFailed>());
  });

  test('without a backend only the library is searched', () async {
    expect(await lookup(backend: false).lookUp(ean), isA<BarcodeNotInCatalog>());
    byBarcode[ean] = Coffee(name: 'Mine');
    expect(await lookup(backend: false).lookUp(ean), isA<BarcodeInLibrary>());
  });
}
