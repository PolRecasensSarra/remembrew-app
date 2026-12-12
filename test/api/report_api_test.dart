import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/report_api.dart';
import 'package:remembrew/domain/report_reason.dart';

import 'fake_tokens.dart';

void main() {
  late List<http.Request> requests;

  setUp(() => requests = []);

  ReportApi api(http.Response Function() answer) => ReportApi(
    ApiClient(
      Uri.parse('https://api.example'),
      MockClient((request) async {
        requests.add(request);
        return answer();
      }),
      FakeTokens(),
      sleeper: (_) async {},
    ),
  );

  http.Response created() => http.Response(jsonEncode({'id': 'r1'}), 201);

  test('the reasons are those of the catalog', () {
    final catalog = jsonDecode(File('schema/catalog.json').readAsStringSync());
    expect([
      for (final r in ReportReason.values) r.name,
    ], unorderedEquals(catalog['states']['reportReason'] as List<Object?>));
  });

  test('send posts the report with the trimmed text', () async {
    await api(created).send(
      coffeeId: 'c1',
      reason: ReportReason.wrongData,
      text: '  Wrong weight \n',
    );
    expect(requests.single.method, 'POST');
    expect(requests.single.url.path, '/v1/reports');
    expect(jsonDecode(requests.single.body), {
      'coffeeId': 'c1',
      'reason': 'wrongData',
      'text': 'Wrong weight',
    });
  });

  test('a missing or blank text is not sent', () async {
    for (final text in [null, '', '  \n ']) {
      await api(
        created,
      ).send(coffeeId: 'c1', reason: ReportReason.spam, text: text);
      expect(jsonDecode(requests.last.body), {
        'coffeeId': 'c1',
        'reason': 'spam',
      });
    }
  });

  test('errors of the API keep their type', () async {
    for (final (status, code, matcher) in [
      (409, 'duplicate', isA<ApiDuplicate>()),
      (403, 'forbidden', isA<ApiForbidden>()),
      (404, 'notFound', isA<ApiNotFound>()),
      (400, 'invalid', isA<ApiInvalid>()),
    ]) {
      final answer = http.Response(
        jsonEncode({
          'error': {'code': code},
        }),
        status,
      );
      await expectLater(
        api(() => answer).send(coffeeId: 'c1', reason: ReportReason.other),
        throwsA(matcher),
        reason: code,
      );
    }
  });
}
