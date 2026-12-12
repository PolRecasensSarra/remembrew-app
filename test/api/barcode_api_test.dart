import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/barcode_api.dart';
import 'package:remembrew/domain/enums.dart';

import 'fake_tokens.dart';

void main() {
  late List<http.Request> requests;
  late FakeTokens tokens;

  setUp(() {
    requests = [];
    tokens = FakeTokens();
  });

  BarcodeApi api(Object? body, {int status = 200}) => BarcodeApi(
    ApiClient(
      Uri.parse('https://api.example'),
      MockClient((request) async {
        requests.add(request);
        return http.Response(jsonEncode(body), status);
      }),
      tokens,
      sleeper: (_) async {},
    ),
  );

  test('asks for one barcode, signed in', () async {
    final match = await api({
      'exists': true,
      'coffeeId': 'c-1',
      'status': 'approved',
    }).find('8412345678905');
    expect(match!.coffeeId, 'c-1');
    expect(match.status, CatalogStatus.verified);
    final r = requests.single;
    expect(r.method, 'GET');
    expect(r.url.path, '/v1/barcodes/8412345678905');
    expect(r.headers['Authorization'], 'Bearer id-0');
    expect(r.headers['X-Firebase-AppCheck'], 'app-check');
  });

  test('a coffee waiting for review is unverified', () async {
    final body = {'exists': true, 'coffeeId': 'c-1', 'status': 'pending'};
    final match = await api(body).find('8412345678905');
    expect(match!.status, CatalogStatus.unverified);
  });

  test('a barcode nobody has', () async {
    final body = {'exists': false, 'coffeeId': null, 'status': null};
    expect(await api(body).find('8412345678905'), isNull);
  });

  test('an answer with another shape is refused', () async {
    for (final body in <Object?>[
      <String, Object?>{},
      {'exists': 'yes'},
      {'exists': true, 'status': 'approved'},
      {'exists': true, 'coffeeId': '../x', 'status': 'approved'},
      {'exists': true, 'coffeeId': 'c-1', 'status': 3},
    ]) {
      await expectLater(api(body).find('8412345678905'), throwsA(isA<BadResponse>()));
    }
  });

  test('App Check without a network is offline, else unavailable', () async {
    tokens.appCheckError = Exception('A network error has occurred');
    await expectLater(api({}).find('8412345678905'), throwsA(isA<ApiOffline>()));
    tokens.appCheckError = Exception('attestation failed');
    await expectLater(api({}).find('8412345678905'), throwsA(isA<ApiUnavailable>()));
    expect(requests, isEmpty);
  });
}
