import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/coffee_api.dart';

import 'fake_tokens.dart';

CoffeeApi api(Future<http.Response> Function(http.Request) handler) => CoffeeApi(
  ApiClient(
    Uri.parse('https://api.test'),
    MockClient(handler),
    FakeTokens(),
    sleeper: (_) async {},
  ),
);

void main() {
  test('one multipart request with the coffee and the photo', () async {
    late http.Request sent;
    final result = await api((r) async {
      sent = r;
      return http.Response(jsonEncode({'id': 'x', 'status': 'pending'}), 201);
    }).submit({'name': 'Café'}, front: [1, 2, 3]);
    expect(result.created, isTrue);
    expect(result.status, 'pending');
    expect(sent.method, 'POST');
    expect(sent.url.path, '/v1/coffees');
    expect(sent.headers['Authorization'], 'Bearer id-0');
    expect(sent.headers['content-type'], startsWith('multipart/form-data'));
    expect(sent.followRedirects, isFalse);
    final body = utf8.decode(sent.bodyBytes, allowMalformed: true);
    expect(body, contains('name="coffee"'));
    expect(body, contains('{"name":"Café"}'));
    expect(body, contains('name="front"'));
  });

  test('a retry says where the coffee is now', () async {
    final result = await api((r) async => http.Response(
      jsonEncode({'id': 'x', 'status': 'merged', 'mergedInto': 'y'}),
      200,
    )).submit({});
    expect((result.created, result.mergedInto), (false, 'y'));
  });

  test('an answer of another shape is not believed', () async {
    for (final body in [
      {'status': 'odd'},
      {'status': 'merged'},
      <String, Object?>{},
    ]) {
      await expectLater(
        api((r) async => http.Response(jsonEncode(body), 200)).submit({}),
        throwsA(isA<BadResponse>()),
      );
    }
  });

  test('a server error is retried with a new request', () async {
    var calls = 0;
    final result = await api((r) async => ++calls < 3
        ? http.Response('', 500)
        : http.Response(jsonEncode({'status': 'pending'}), 201)).submit({}, front: [1]);
    expect((calls, result.created), (3, true));
  });

  test('nothing is sent once cancelled', () async {
    var calls = 0;
    await expectLater(
      api((r) async {
        calls++;
        return http.Response('', 500);
      }).submit({}, cancelled: () => calls > 0),
      throwsA(isA<ApiUnavailable>()),
    );
    expect(calls, 1);
  });
}
