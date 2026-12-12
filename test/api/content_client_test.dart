import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/content_client.dart';

import 'fake_tokens.dart';

void main() {
  late FakeTokens tokens;
  late List<http.Request> requests;

  setUp(() {
    tokens = FakeTokens();
    requests = [];
  });

  ContentClient client(
    FutureOr<http.Response> Function() answer, {
    Duration timeout = const Duration(seconds: 15),
  }) => ContentClient(
    Uri.parse('https://content.example'),
    MockClient((request) async {
      requests.add(request);
      return answer();
    }),
    tokens,
    timeout: timeout,
  );

  test('only the App Check token is sent', () async {
    final json = await client(() => http.Response('{"version":1}', 200)).versionFile();
    expect(json, {'version': 1});
    final r = requests.single;
    expect(r.url.toString(), 'https://content.example/data/version.json');
    expect(r.headers['X-Firebase-AppCheck'], 'app-check');
    expect(r.headers.containsKey('Authorization'), isFalse);
    expect(r.followRedirects, isFalse);
  });

  test('only the files of the catalog are asked for', () async {
    final c = client(() => http.Response('x', 200));
    for (final file in ['coffees-3.json.gz', 'roasters-3.json.gz', 'patches/2-3.json.gz']) {
      expect(await c.dataFile(file), utf8.encode('x'));
    }
    expect(await c.image('/img/c1-ab/thumb.webp'), utf8.encode('x'));
    expect(requests.map((r) => r.url.path), [
      '/data/coffees-3.json.gz',
      '/data/roasters-3.json.gz',
      '/data/patches/2-3.json.gz',
      '/img/c1-ab/thumb.webp',
    ]);
    requests.clear();
    for (final file in [
      '../secret',
      'https://evil.example/coffees-1.json.gz',
      '//evil.example/coffees-1.json.gz',
      'coffees-1.json.gz?x=1',
      'patches/../1-2.json.gz',
    ]) {
      await expectLater(c.dataFile(file), throwsA(isA<BadResponse>()));
    }
    await expectLater(c.image('https://evil.example/a.webp'), throwsA(isA<BadResponse>()));
    expect(requests, isEmpty);
  });

  test('failures have the same types as the API, without retries', () async {
    final cases = <http.Response, TypeMatcher<ApiException>>{
      http.Response('', 401): isA<ApiUnavailable>(),
      http.Response('', 403): isA<ApiUnavailable>(),
      http.Response('', 404): isA<ApiNotFound>(),
      http.Response('slow down', 429): isA<ApiOffline>(),
      http.Response('error code: 1027', 503): isA<ApiOffline>(),
      http.Response('', 500): isA<ApiInternal>(),
      http.Response('', 302, headers: {'location': 'https://evil.example'}): isA<BadResponse>(),
    };
    for (final MapEntry(key: response, value: matcher) in cases.entries) {
      requests.clear();
      await expectLater(client(() => response).versionFile(), throwsA(matcher));
      expect(requests, hasLength(1), reason: '${response.statusCode}');
    }
  });

  test('no network and timeouts are offline', () async {
    for (final error in [const SocketException('down'), http.ClientException('cut')]) {
      await expectLater(client(() => throw error).versionFile(), throwsA(isA<ApiOffline>()));
    }
    await expectLater(
      client(
        () => Completer<http.Response>().future,
        timeout: const Duration(milliseconds: 1),
      ).versionFile(),
      throwsA(isA<ApiOffline>()),
    );
  });

  test('without App Check nothing is sent', () async {
    tokens.appCheckError = Exception('attestation failed');
    await expectLater(
      client(() => http.Response('{}', 200)).versionFile(),
      throwsA(isA<ApiUnavailable>()),
    );
    tokens.appCheckError = Exception('A network error has occurred');
    await expectLater(
      client(() => http.Response('{}', 200)).versionFile(),
      throwsA(isA<ApiOffline>()),
    );
    tokens.appCheckError = const ApiUnavailable();
    await expectLater(
      client(() => http.Response('{}', 200)).versionFile(),
      throwsA(isA<ApiUnavailable>()),
    );
    expect(requests, isEmpty);
  });

  test('too big answers and bodies that are not JSON objects are refused', () async {
    final big = 'x' * (ContentClient.versionLimit + 1);
    await expectLater(
      client(() => http.Response(big, 200)).versionFile(),
      throwsA(isA<ApiTooLarge>()),
    );
    for (final body in ['<html>', '[1]']) {
      await expectLater(
        client(() => http.Response(body, 200)).versionFile(),
        throwsA(isA<BadResponse>()),
      );
    }
  });

  test('unzipping is limited and checked', () {
    Uint8List gz(String text) => Uint8List.fromList(gzip.encode(utf8.encode(text)));
    expect(ContentClient.unzipJson(gz('{"a":1}')), {'a': 1});
    final bomb = gz('{"a":"${'0' * 100000}"}');
    expect(() => ContentClient.unzipJson(bomb, limit: 1000), throwsA(isA<ApiTooLarge>()));
    expect(
      () => ContentClient.unzipJson(Uint8List.fromList([1, 2, 3, 4])),
      throwsA(isA<BadResponse>()),
    );
    expect(() => ContentClient.unzipJson(gz('nope')), throwsA(isA<BadResponse>()));
  });
}
