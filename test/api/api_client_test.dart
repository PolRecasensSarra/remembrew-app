import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/api_client.dart';

import 'fake_tokens.dart';

http.Response json(int status, Object body) => http.Response(jsonEncode(body), status);

http.Response error(int status, String code, [Map<String, Object?> extra = const {}]) =>
    json(status, {
      'error': {'code': code, 'message': 'x', ...extra}
    });

void main() {
  late FakeTokens tokens;
  late List<http.Request> requests;
  late List<Duration> waits;

  setUp(() {
    tokens = FakeTokens();
    requests = [];
    waits = [];
  });

  /// A client whose server answers with [answers] in turn (the last repeats).
  ApiClient client(List<FutureOr<http.Response> Function()> answers,
          {Duration timeout = const Duration(seconds: 15)}) =>
      ApiClient(
        Uri.parse('https://api.example'),
        MockClient((request) async {
          requests.add(request);
          final i = min(requests.length, answers.length) - 1;
          return answers[i]();
        }),
        tokens,
        timeout: timeout,
        sleeper: (d) async => waits.add(d),
        random: Random(1),
      );

  test('every request carries both tokens', () async {
    final res = await client([() => json(200, {'a': 1})]).send('GET', '/v1/me');
    expect(res.status, 200);
    expect(res.body, {'a': 1});
    final r = requests.single;
    expect(r.url.toString(), 'https://api.example/v1/me');
    expect(r.headers['X-Firebase-AppCheck'], 'app-check');
    expect(r.headers['Authorization'], 'Bearer id-0');
    expect(r.headers.containsKey('Content-Type'), isFalse);
    expect(r.followRedirects, isFalse);
  });

  test('a body is sent as JSON', () async {
    await client([() => json(200, {})]).send('PATCH', '/v1/me', body: {'n': 'café'});
    expect(requests.single.headers['Content-Type'], startsWith('application/json'));
    expect(jsonDecode(utf8.decode(requests.single.bodyBytes)), {'n': 'café'});
  });

  test('an empty success has no body', () async {
    final res = await client([() => http.Response('', 204)]).send('DELETE', '/v1/me');
    expect(res.body, isNull);
  });

  test('a success that is not a JSON object is rejected', () {
    for (final body in ['<html>', '[1]']) {
      expect(client([() => http.Response(body, 200)]).send('GET', '/v1/me'),
          throwsA(isA<BadResponse>()));
    }
  });

  final codes = <(int, String, TypeMatcher<ApiException>)>[
    (409, 'duplicate', isA<ApiDuplicate>()),
    (429, 'rateLimited', isA<ApiRateLimited>()),
    (503, 'lockdown', isA<ApiLockdown>()),
    (403, 'forbidden', isA<ApiForbidden>()),
    (400, 'invalid', isA<ApiInvalid>()),
    (404, 'notFound', isA<ApiNotFound>()),
    (409, 'conflict', isA<ApiConflict>()),
    (413, 'tooLarge', isA<ApiTooLarge>()),
  ];
  for (final (status, code, matcher) in codes) {
    test('$code is thrown at once, without retries', () async {
      await expectLater(client([() => error(status, code)]).send('GET', '/v1/me'),
          throwsA(matcher));
      expect(requests, hasLength(1));
      expect(waits, isEmpty);
    });
  }

  test('duplicate and forbidden keep their extra fields', () async {
    await expectLater(
        client([
          () => error(409, 'duplicate', {
                'existing': {'id': '1'}
              })
        ]).send('POST', '/v1/coffees'),
        throwsA(isA<ApiDuplicate>().having((e) => e.existing, 'existing', {'id': '1'})));
    await expectLater(
        client([() => error(403, 'forbidden', {'reauthenticate': true})])
            .send('DELETE', '/v1/me'),
        throwsA(isA<ApiForbidden>().having((e) => e.reauthenticate, 'reauth', isTrue)));
    expect(const ApiOffline().toString(), 'ApiOffline');
  });

  test('a server error is retried with growing waits, then thrown', () async {
    await expectLater(client([() => error(500, 'internal')]).send('GET', '/v1/me'),
        throwsA(isA<ApiInternal>()));
    expect(requests, hasLength(4));
    expect(waits, hasLength(3));
    for (var i = 0; i < 3; i++) {
      final base = ApiClient.retryDelays[i];
      expect(waits[i], greaterThanOrEqualTo(base));
      expect(waits[i], lessThan(base + const Duration(milliseconds: 500)));
    }
  });

  test('a retry that works returns the answer', () async {
    final res = await client([
      () => http.Response('Bad gateway', 502),
      () => throw const SocketException('down'),
      () => throw http.ClientException('cut'),
      () => json(200, {'ok': true}),
    ]).send('GET', '/v1/me');
    expect(res.body, {'ok': true});
    expect(requests, hasLength(4));
  });

  test('no network and timeouts end as offline', () async {
    await expectLater(
        client([() => throw const SocketException('down')]).send('GET', '/v1/me'),
        throwsA(isA<ApiOffline>()));
    expect(requests, hasLength(4));
    requests.clear();
    await expectLater(
        client([() => Completer<http.Response>().future],
            timeout: const Duration(milliseconds: 1)).send('GET', '/v1/me'),
        throwsA(isA<ApiOffline>()));
    expect(requests, hasLength(4));
  });

  test('an unexpected failure is not swallowed', () {
    expect(client([() => throw StateError('bug')]).send('GET', '/v1/me'),
        throwsStateError);
  });

  test('401 renews the ID token once and repeats', () async {
    final res = await client([
      () => error(401, 'unauthorized'),
      () => json(200, {}),
    ]).send('GET', '/v1/me');
    expect(res.status, 200);
    expect(requests.map((r) => r.headers['Authorization']), ['Bearer id-0', 'Bearer id-1']);
  });

  test('a second 401 means the session expired', () async {
    for (final answer in [error(401, 'unauthorized'), http.Response('', 401)]) {
      requests.clear();
      await expectLater(client([() => answer]).send('GET', '/v1/me'),
          throwsA(isA<SessionExpired>()));
      expect(requests, hasLength(2));
    }
  });

  test("Cloudflare's limits look like having no network", () async {
    for (final answer in [
      http.Response('slow down', 429),
      http.Response('error code: 1027', 503),
    ]) {
      requests.clear();
      await expectLater(client([() => answer]).send('GET', '/v1/me'),
          throwsA(isA<ApiOffline>()));
      expect(requests, hasLength(1));
    }
  });

  test('an unknown error answer is a bad response', () {
    expect(client([() => http.Response('nope', 418)]).send('GET', '/v1/me'),
        throwsA(isA<BadResponse>()));
  });

  test('without an App Check token nothing is sent', () async {
    tokens.appCheckError = Exception('attestation failed');
    await expectLater(client([() => json(200, {})]).send('GET', '/v1/me'),
        throwsA(isA<ApiUnavailable>()));
    expect(requests, isEmpty);
  });

  test('a typed failure from the token source is kept', () {
    tokens.idTokenError = const ApiOffline();
    expect(client([() => json(200, {})]).send('GET', '/v1/me'),
        throwsA(isA<ApiOffline>()));
  });
}
