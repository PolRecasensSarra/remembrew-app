import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/session.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/report_api.dart';
import 'package:remembrew/domain/account.dart';
import 'package:remembrew/features/detail/report_problem.dart';

import 'api/fake_tokens.dart';

class _Session extends Fake implements SessionController {
  var gone = 0;

  @override
  Future<void> sessionGone() async => gone++;
}

void main() {
  late List<http.Request> requests;
  late Future<http.Response> Function() answer;
  late _Session session;

  setUp(() {
    requests = [];
    session = _Session();
    answer = () async => http.Response('{"id":"r1"}', 201);
  });

  http.Response failure(int status, String code) => http.Response(
    jsonEncode({
      'error': {'code': code},
    }),
    status,
  );

  Future<void> open(WidgetTester tester, {bool verified = true}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProvider.overrideWithValue(
            SignedInAccount(
              uid: 'u1',
              email: 'a@b.test',
              emailVerified: verified,
            ),
          ),
          sessionProvider.overrideWithValue(session),
          reportApiProvider.overrideWithValue(
            ReportApi(
              ApiClient(
                Uri.parse('https://api.example'),
                MockClient((request) {
                  requests.add(request);
                  return answer();
                }),
                FakeTokens(),
                sleeper: (_) async {},
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: ReportProblemLink(coffeeId: 'c1')),
        ),
      ),
    );
    await tester.tap(find.text('Report a problem'));
    await tester.pumpAndSettle();
  }

  bool canSend(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byType(FilledButton)).enabled;

  Future<void> send(WidgetTester tester) async {
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
  }

  testWidgets('a reason is required; sending closes and thanks', (
    tester,
  ) async {
    await open(tester);
    for (final label in [
      'Wrong details',
      'Duplicate',
      'Spam',
      'Offensive',
      'Copyright',
      'Other',
    ]) {
      expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
    }
    expect(find.text('0/500'), findsOneWidget);
    expect(canSend(tester), isFalse);

    await tester.tap(find.text('Duplicate'));
    await tester.enterText(find.byType(TextField), 'Listed twice');
    await tester.pump();
    await send(tester);

    expect(jsonDecode(requests.single.body), {
      'coffeeId': 'c1',
      'reason': 'duplicate',
      'text': 'Listed twice',
    });
    expect(find.byType(TextField), findsNothing);
    expect(find.text("Thanks. We'll take a look."), findsOneWidget);
  });

  testWidgets('cannot send twice while waiting', (tester) async {
    final response = Completer<http.Response>();
    answer = () => response.future;
    await open(tester);
    await tester.tap(find.text('Spam'));
    await tester.pump();
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(canSend(tester), isFalse);
    response.complete(http.Response('{"id":"r1"}', 201));
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
  });

  testWidgets('each error is explained and keeps what was typed', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Other'));
    await tester.enterText(find.byType(TextField), 'My words');
    await tester.pump();

    for (final (status, code, message) in [
      (409, 'duplicate', 'You already reported this coffee.'),
      (404, 'notFound', 'This coffee is no longer in the Coffee DB.'),
      // Verified, so the 403 is something else (a banned account).
      (403, 'forbidden', "Couldn't send it. Try again later."),
      (500, 'internal', "Couldn't send it. Try again later."),
    ]) {
      answer = () async => failure(status, code);
      await send(tester);
      expect(find.text(message), findsOneWidget, reason: code);
      expect(find.text('My words'), findsOneWidget);
      expect(canSend(tester), isTrue);
    }
  });

  testWidgets('an unverified email is told to verify', (tester) async {
    answer = () async => failure(403, 'forbidden');
    await open(tester, verified: false);
    await tester.tap(find.text('Spam'));
    await tester.pump();
    await send(tester);
    expect(
      find.text('Verify your email first (Settings › Account).'),
      findsOneWidget,
    );
  });

  testWidgets('an expired session signs out', (tester) async {
    answer = () async => failure(401, 'unauthorized');
    await open(tester);
    await tester.tap(find.text('Spam'));
    await tester.pump();
    await tester.tap(find.text('Send'));
    await tester.pump();
    await tester.pump();
    expect(session.gone, 1);
  });

  testWidgets('the text stops at the limit of the API', (tester) async {
    await open(tester);
    // Each emoji is one character but two UTF-16 units.
    await tester.enterText(find.byType(TextField), '☕${'😀' * 300}');
    await tester.pump();
    final text = tester
        .widget<TextField>(find.byType(TextField))
        .controller!
        .text;
    expect(text, '☕${'😀' * 249}');
  });
}
