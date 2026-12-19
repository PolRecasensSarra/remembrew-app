import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/api_client.dart';

import 'fake_tokens.dart';

void main() {
  late List<http.Request> requests;
  late FakeTokens tokens;

  setUp(() {
    requests = [];
    tokens = FakeTokens();
  });

  ApiClient client(http.Response Function(http.Request) answer) => ApiClient(
    Uri.parse('https://api.example'),
    MockClient((request) async {
      requests.add(request);
      return answer(request);
    }),
    tokens,
    sleeper: (_) async {},
  );

  test('getBytes returns the bytes and the headers as they came', () async {
    final photo = Uint8List.fromList([0, 255, 128, 7, 0xC3, 0x28]);
    final res = await client(
      (_) => http.Response.bytes(
        photo,
        200,
        headers: {'X-Photo-Id': 'abc', 'Content-Type': 'image/webp'},
      ),
    ).getBytes('/v1/library/photos/c1');
    expect(res.status, 200);
    expect(res.bytes, photo);
    expect(res.body, isNull);
    expect(res.headers['x-photo-id'], 'abc');
    final r = requests.single;
    expect(r.method, 'GET');
    expect(r.headers['X-Firebase-AppCheck'], 'app-check');
    expect(r.headers['Authorization'], 'Bearer id-0');
  });

  test('getBytes: a 404 is ApiNotFound, with its JSON error', () async {
    final call = client(
      (_) => http.Response(
        jsonEncode({
          'error': {'code': 'notFound', 'message': 'x'},
        }),
        404,
      ),
    ).getBytes('/v1/library/photos/c1');
    await expectLater(call, throwsA(isA<ApiNotFound>()));
  });

  test(
    'sendBytes sends the bytes with their content type, and reads JSON back',
    () async {
      final photo = Uint8List.fromList([1, 2, 3, 250]);
      final res =
          await client(
            (_) => http.Response(jsonEncode({'photoId': 'p'}), 200),
          ).sendBytes(
            'PUT',
            '/v1/library/photos/c1',
            photo,
            contentType: 'image/webp',
          );
      expect(res.body, {'photoId': 'p'});
      final r = requests.single;
      expect(r.method, 'PUT');
      expect(r.bodyBytes, photo);
      expect(r.headers['Content-Type'], 'image/webp');
      expect(r.headers['Authorization'], 'Bearer id-0');
    },
  );

  test('sendBytes: a 409 is ApiConflict', () async {
    final call =
        client(
          (_) => http.Response(
            jsonEncode({
              'error': {'code': 'conflict', 'message': 'x'},
            }),
            409,
          ),
        ).sendBytes(
          'PUT',
          '/v1/library/photos/c1',
          Uint8List(1),
          contentType: 'image/webp',
        );
    await expectLater(call, throwsA(isA<ApiConflict>()));
  });
}
