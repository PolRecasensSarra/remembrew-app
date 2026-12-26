import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:brewari/core/theme.dart';
import 'package:brewari/data/auth/auth_service.dart';
import 'package:brewari/features/auth/auth_widgets.dart';
import 'package:brewari/features/auth/google_logo.dart';
import 'package:brewari/features/auth/reset_password_screen.dart';
import 'package:brewari/features/auth/welcome_screen.dart';

import 'fake_auth_service.dart';

/// Waits for [gate] before answering, to look at the screen while busy.
class _SlowAuth extends FakeAuthService {
  final gate = Completer<void>();

  @override
  Future<void> signIn(String email, String password) async {
    await gate.future;
    await super.signIn(email, password);
  }

  @override
  Future<void> signInWithGoogle() async {
    await gate.future;
    await super.signInWithGoogle();
  }
}

Future<void> _show(
  WidgetTester tester,
  AuthService auth, {
  String? notice,
  ThemeMode mode = ThemeMode.light,
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: mode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: WelcomeScreen(auth: auth, notice: notice),
    ),
  );
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(ValueKey(key)), text);
  await tester.pump();
}

void main() {
  testWidgets('the eye shows and hides the password', (tester) async {
    await _show(tester, FakeAuthService());
    bool obscured() => tester
        .widget<TextField>(find.byKey(const ValueKey('Password')))
        .obscureText;
    expect(obscured(), isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(obscured(), isFalse);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(obscured(), isTrue);
  });

  testWidgets('the name of the app, with what the screen is for under it', (
    tester,
  ) async {
    await _show(tester, FakeAuthService());
    final name = find.text('Brewari', findRichText: true);
    final line = find.byWidgetPredicate(
      (w) => w is Text && w.style?.height == 1.5 && w.style?.fontSize == 16,
    );
    expect(name, findsOneWidget);
    expect(tester.widget<Text>(line).data, 'Sign in');
    expect(tester.getTopLeft(line).dy, greaterThan(tester.getBottomLeft(name).dy));
    await tester.tap(find.textContaining('Create an account'));
    await tester.pump();
    expect(tester.widget<Text>(line).data, 'Create your account');
  });

  testWidgets('empty and badly typed fields show errors under the field', (
    tester,
  ) async {
    final auth = FakeAuthService();
    await _show(tester, auth);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.text('Type your email.'), findsOneWidget);
    expect(find.text('Type your password.'), findsOneWidget);

    await _type(tester, 'Email', 'not-an-email');
    await _type(tester, 'Password', 'x');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.text(AuthProblem.invalidEmail.message), findsOneWidget);
    expect(auth.calls, isEmpty);
  });

  testWidgets('a short password on sign up says so; the rule turns on at 10', (
    tester,
  ) async {
    await _show(tester, FakeAuthService());
    await tester.tap(find.textContaining('Create an account'));
    await tester.pump();
    expect(find.text('At least $minPasswordLength characters'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNothing);
    await _type(tester, 'Password', '1234567890');
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(
      find.text("We'll email you a link to confirm your address."),
      findsOneWidget,
    );
  });

  testWidgets('a failed sign in shows the error in a box', (tester) async {
    final auth = FakeAuthService()..addUser('ana@example.com', 'long password');
    await _show(tester, auth);
    await _type(tester, 'Email', 'ana@example.com');
    await _type(tester, 'Password', 'wrong password');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.byType(AuthBanner), findsOneWidget);
    expect(find.text(AuthProblem.wrongCredentials.message), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
  });

  testWidgets('the notice from the last session shows in a box', (
    tester,
  ) async {
    await _show(tester, FakeAuthService(), notice: 'Account deleted.');
    expect(find.byType(AuthBanner), findsOneWidget);
    expect(find.text('Account deleted.'), findsOneWidget);
  });

  testWidgets('forgot password opens its own screen with the email filled in', (
    tester,
  ) async {
    await _show(tester, FakeAuthService());
    await _type(tester, 'Email', 'ana@example.com');
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.byType(ResetPasswordScreen), findsOneWidget);
    expect(find.text('Reset your password'), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('ResetEmail')),
    );
    expect(field.controller!.text, 'ana@example.com');
  });

  testWidgets(
    'the reset answer is the same with or without an account, and can '
    'be sent again',
    (tester) async {
      final auth = FakeAuthService()
        ..addUser('ana@example.com', 'long password');
      await _show(tester, auth);
      for (final email in ['ana@example.com', 'nobody@example.com']) {
        await _type(tester, 'Email', email);
        await tester.tap(find.text('Forgot password?'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Send reset link'));
        await tester.pump();
        expect(
          find.text(ResetPasswordScreen.sentMessage(email)),
          findsOneWidget,
        );
        auth.calls.clear();
        await tester.tap(find.text("Didn't get it? Send again"));
        await tester.pump();
        expect(auth.calls, ['sendPasswordReset']);
        expect(
          find.text(ResetPasswordScreen.sentMessage(email)),
          findsOneWidget,
        );
        await tester.tap(find.text('Back to sign in'));
        await tester.pumpAndSettle();
        expect(find.byType(WelcomeScreen), findsOneWidget);
      }
    },
  );

  testWidgets('while busy everything is off and the pressed button spins', (
    tester,
  ) async {
    final auth = _SlowAuth()..addUser('ana@example.com', 'long password');
    await _show(tester, auth);
    await _type(tester, 'Email', 'ana@example.com');
    await _type(tester, 'Password', 'long password');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(
      tester.widget<TextField>(find.byKey(const ValueKey('Email'))).enabled,
      isFalse,
    );
    expect(find.byType(GoogleLogo), findsOneWidget);
    auth.gate.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('Google shows the spinner on its own button', (tester) async {
    final auth = _SlowAuth();
    await _show(tester, auth);
    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(OutlinedButton),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(find.byType(GoogleLogo), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    auth.gate.complete();
    await tester.pumpAndSettle();
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('no overflow: ${mode.name}, text x$scale, all screens', (
        tester,
      ) async {
        await _show(
          tester,
          FakeAuthService(),
          notice: 'Account deleted.',
          mode: mode,
          scale: scale,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.textContaining('Create an account'));
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.tap(find.textContaining('Sign in').last);
        await tester.pump();
        await tester.tap(find.text('Forgot password?'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Send reset link'));
        await tester.pump();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
