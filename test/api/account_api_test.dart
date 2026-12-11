import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/data/api/account_api.dart';
import 'package:remembrew/data/api/api_client.dart';

import 'fake_tokens.dart';

const profile = {
  'notifyByEmail': true,
  'acceptedTermsVersion': null,
  'pendingCount': 1,
  'approvedCount': 2,
  'submittedToday': 3,
  'banned': false,
  'isAdmin': false,
  'limits': {'pending': 20, 'perDay': 10},
  'somethingNew': 'ignored',
};

void main() {
  late List<http.Request> requests;
  late FakeTokens tokens;

  setUp(() {
    requests = [];
    tokens = FakeTokens();
  });

  AccountApi api(http.Response Function() answer) => AccountApi(ApiClient(
        Uri.parse('https://api.example'),
        MockClient((request) async {
          requests.add(request);
          return answer();
        }),
        tokens,
        sleeper: (_) async {},
      ));

  http.Response ok(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  test('getMe reads the profile', () async {
    final me = await api(() => ok(profile)).getMe();
    expect(me.notifyByEmail, isTrue);
    expect(me.acceptedTermsVersion, isNull);
    expect([me.pendingCount, me.approvedCount, me.submittedToday], [1, 2, 3]);
    expect([me.banned, me.isAdmin], [false, false]);
    expect([me.pendingLimit, me.perDayLimit], [20, 10]);
    expect(requests.single.method, 'GET');
  });

  test('a profile with a missing or wrong field is rejected', () {
    for (final body in [
      <String, Object?>{},
      {...profile, 'notifyByEmail': 'yes'},
      {...profile, 'limits': 5},
      {...profile}..remove('isAdmin'),
      {
        ...profile,
        'limits': {'pending': 20}
      },
    ]) {
      expect(api(() => ok(body)).getMe(), throwsA(isA<BadResponse>()), reason: '$body');
    }
    expect(api(() => http.Response('', 200)).getMe(), throwsA(isA<BadResponse>()));
  });

  test('setNotifyByEmail patches only that', () async {
    final me = await api(() => ok({...profile, 'notifyByEmail': false}))
        .setNotifyByEmail(false);
    expect(me.notifyByEmail, isFalse);
    expect(requests.single.method, 'PATCH');
    expect(jsonDecode(requests.single.body), {'notifyByEmail': false});
  });

  test('deleteMe repeats while the answer is 202', () async {
    var calls = 0;
    await api(() => ++calls < 3 ? ok({'retry': true}, 202) : ok({'deleted': true}))
        .deleteMe();
    expect(requests.map((r) => r.method), ['DELETE', 'DELETE', 'DELETE']);
    // One new token, with the time of the sign-in just made.
    expect(tokens.refreshes, 1);
  });

  test('deleteMe gives up after the limit', () async {
    await expectLater(api(() => ok({'retry': true}, 202)).deleteMe(),
        throwsA(isA<ApiInternal>()));
    expect(requests, hasLength(AccountApi.maxDeleteCalls));
  });
}
