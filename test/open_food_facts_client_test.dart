import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/remote/lookup_result.dart';
import 'package:remembrew/data/remote/open_food_facts_client.dart';
import 'package:remembrew/domain/enums.dart';

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(body)), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

OpenFoodFactsClient _client(Future<http.Response> Function(http.Request) handler) =>
    OpenFoodFactsClient(client: MockClient(handler));

void main() {
  test('Open Food Facts product maps to a prefilled coffee', () {
    final r = OpenFoodFactsClient.parseProduct({
      'product_name': 'Café en grano Colombia Supremo',
      'brands': 'Marcilla, JDE',
      'image_front_url': 'https://images.openfoodfacts.org/x.jpg',
      'product_quantity': '500',
      'categories_tags': ['en:beverages', 'en:coffees', 'en:coffee-beans'],
      'labels_tags': ['en:100-arabica'],
      'origins': 'Colombia',
    }, barcode: '8410091000000');

    expect(r.coffee.name, 'Café en grano Colombia Supremo');
    expect(r.coffee.roaster, 'Marcilla');
    expect(r.coffee.barcodes, ['8410091000000']);
    expect(r.coffee.form, CoffeeForm.wholeBean);
    expect(r.coffee.species, Species.arabica);
    expect(r.coffee.origins.single.countryCode, 'CO');
    expect(r.weightG, 500);
    expect(r.imageUrl, isNotNull);
  });

  test('Open Food Facts detects ground decaf', () {
    final r = OpenFoodFactsClient.parseProduct({
      'product_name': 'Descafeinado molido',
      'categories_tags': ['en:ground-coffees', 'en:decaffeinated-coffees'],
    });
    expect(r.coffee.form, CoffeeForm.ground);
    expect(r.coffee.isDecaf, isTrue);
  });

  test('Open Food Facts search hit (list fields, lang prefixes) is parsed', () {
    final r = OpenFoodFactsClient.parseProduct({
      'code': '8000070035188',
      'product_name': 'Qualità Oro',
      'brands': ['xx:Lavazza'],
      'categories': ['en:beverages', 'en:coffees', 'en:ground-coffees'],
      'labels': ['en:100-arabica'],
      'origins': ['en:brazil', 'en:colombia'],
      'product_quantity': 250.0,
    }, barcode: '8000070035188');
    expect(r.coffee.roaster, 'Lavazza');
    expect(r.coffee.name, 'Qualità Oro');
    expect(r.coffee.form, CoffeeForm.ground);
    expect(r.coffee.species, Species.arabica);
    expect(r.coffee.origins.map((o) => o.countryCode), ['BR', 'CO']);
    expect(r.coffee.composition, Composition.blend);
    expect(r.weightG, 250);
  });

  group('parseProduct edge cases', () {
    test('falls back to generic name and the main image', () {
      final r = OpenFoodFactsClient.parseProduct({
        'product_name': '  ',
        'generic_name': 'Café tostado',
        'image_url': 'https://x/img.jpg',
      });
      expect(r.coffee.name, 'Café tostado');
      expect(r.imageUrl, 'https://x/img.jpg');
      expect(r.source, LookupSource.openFoodFacts);
    });

    test('an almost empty product still parses', () {
      final r = OpenFoodFactsClient.parseProduct({});
      expect(r.coffee.name, '');
      expect(r.coffee.roaster, isNull);
      expect(r.coffee.barcodes, isEmpty);
      expect(r.coffee.form, CoffeeForm.wholeBean);
      expect(r.coffee.isDecaf, isFalse);
      expect(r.coffee.species, isNull);
      expect(r.coffee.origins, isEmpty);
      expect(r.coffee.composition, Composition.singleOrigin);
      expect(r.weightG, isNull);
      expect(r.imageUrl, isNull);
    });

    test('weights: numbers are rounded, odd text is ignored', () {
      expect(OpenFoodFactsClient.parseProduct({'product_quantity': 249.6}).weightG, 250);
      expect(OpenFoodFactsClient.parseProduct({'product_quantity': '1000'}).weightG, 1000);
      expect(OpenFoodFactsClient.parseProduct({'product_quantity': '250 g'}).weightG, isNull);
    });

    test('decaf from labels; Spanish and French ground categories', () {
      expect(OpenFoodFactsClient.parseProduct({'labels_tags': ['en:decaf']}).coffee.isDecaf,
          isTrue);
      expect(
          OpenFoodFactsClient.parseProduct({'categories_tags': ['es:cafe-molido']}).coffee.form,
          CoffeeForm.ground);
      expect(
          OpenFoodFactsClient.parseProduct({'categories_tags': ['fr:cafes-moulus']}).coffee.form,
          CoffeeForm.ground);
    });

    test('origin tags with dashes are recognised', () {
      final r = OpenFoodFactsClient.parseProduct({'origins_tags': ['en:costa-rica']});
      expect(r.coffee.origins.single.countryCode, 'CR');
    });

    test('blank brands are skipped', () {
      expect(OpenFoodFactsClient.parseProduct({'brands': ' , Illy'}).coffee.roaster, 'Illy');
    });
  });

  group('byBarcode', () {
    test('asks the product API and parses the answer', () async {
      late Uri asked;
      final c = _client((req) async {
        asked = req.url;
        expect(req.headers['User-Agent'], startsWith('Remembrew/'));
        return _json({
          'status': 1,
          'product': {'product_name': 'Qualità Rossa', 'brands': 'Lavazza'},
        });
      });
      final r = (await c.byBarcode(' 8000070012345 '))!;
      expect(asked.host, 'world.openfoodfacts.org');
      expect(asked.path, '/api/v2/product/8000070012345.json');
      expect(asked.queryParameters['fields'], contains('product_name'));
      expect(r.coffee.name, 'Qualità Rossa');
      expect(r.coffee.roaster, 'Lavazza');
      expect(r.coffee.barcodes, ['8000070012345']);
    });

    test('unknown barcodes give null', () async {
      expect(await _client((_) async => http.Response('', 404)).byBarcode('1'), isNull);
      expect(await _client((_) async => _json({'status': 0})).byBarcode('1'), isNull);
      expect(await _client((_) async => _json({'status': 1, 'product': 'x'})).byBarcode('1'),
          isNull);
    });

    test('server errors, bad answers and no network throw a readable error', () async {
      await expectLater(_client((_) async => http.Response('', 500)).byBarcode('1'),
          throwsA(isA<LookupException>().having((e) => e.message, 'message', contains('500'))));
      await expectLater(_client((_) async => http.Response('<html>', 200)).byBarcode('1'),
          throwsA(isA<LookupException>()));
      await expectLater(
          _client((_) async => throw http.ClientException('offline')).byBarcode('1'),
          throwsA(isA<LookupException>()
              .having((e) => e.toString(), 'message', contains('connection'))));
    });
  });

  group('searchByName', () {
    test('uses Search-a-licious in the coffees category and skips nameless hits', () async {
      late Uri asked;
      final c = _client((req) async {
        asked = req.url;
        return _json({
          'hits': [
            {'code': '1', 'product_name': 'Oro', 'brands': ['Lavazza']},
            {'code': '2', 'product_name': ''},
          ],
        });
      });
      final r = await c.searchByName('lavazza "oro"');
      expect(asked.host, 'search.openfoodfacts.org');
      expect(asked.queryParameters['q'], 'lavazza  oro categories:"en:coffees"');
      expect(r.single.coffee.name, 'Oro');
      expect(r.single.coffee.barcodes, ['1']);
    });

    test('falls back to the legacy search when busy', () async {
      final hosts = <String>[];
      final c = _client((req) async {
        hosts.add(req.url.host);
        if (req.url.host == 'search.openfoodfacts.org') return http.Response('', 503);
        return _json({
          'products': [
            {'code': '3', 'product_name': 'Legacy hit'},
          ],
        });
      });
      final r = await c.searchByName('x');
      expect(hosts, ['search.openfoodfacts.org', 'world.openfoodfacts.org']);
      expect(r.single.coffee.name, 'Legacy hit');
    });

    test('an empty answer is an empty list', () async {
      expect(await _client((_) async => _json({})).searchByName('x'), isEmpty);
    });

    test('when both searches fail the error says to wait', () async {
      await expectLater(_client((_) async => http.Response('', 429)).searchByName('x'),
          throwsA(isA<LookupException>().having((e) => e.message, 'message', contains('busy'))));
    });
  });
}
