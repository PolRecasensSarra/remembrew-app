import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/core/session.dart';
import 'package:remembrew/data/api/account_api.dart';
import 'package:remembrew/data/api/api_client.dart';
import 'package:remembrew/data/api/coffee_api.dart';
import 'package:remembrew/data/auth/auth_service.dart';
import 'package:remembrew/data/catalog/catalog_sync.dart';
import 'package:remembrew/data/catalog/photo_encoder.dart';
import 'package:remembrew/data/db/catalog_database.dart';
import 'package:remembrew/data/library_files.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/auth/google_logo.dart';
import 'package:remembrew/features/auth/reset_password_screen.dart';
import 'package:remembrew/features/auth/session_gate.dart';
import 'package:remembrew/features/auth/welcome_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../api/fake_tokens.dart';
import '../catalog/fake_content.dart';
import '../sync/fake_background_sync.dart';
import '../sync/fake_library_server.dart';
import 'fake_auth_service.dart';

const _password = 'long password';

/// The app with accounts, on a temporary folder and a fake API.
class _App {
  _App(this.tester, this.root, this.prefs);

  final WidgetTester tester;
  final Directory root;
  final SharedPreferences prefs;
  final auth = FakeAuthService();
  final content = FakeContent();
  CatalogSync? catalog;
  final background = FakeBackgroundSync();

  /// Times the home screen widgets were emptied.
  var cleared = 0;
  var now = DateTime(2026, 12, 12);
  final requests = <http.Request>[];

  /// What the API does with the next requests.
  http.Response? Function(http.Request)? answer;
  var notify = true;

  late final files = LibraryFiles(
    factory: databaseFactoryFfiNoIsolate,
    databasesDir: root.path,
    documentsDir: root.path,
    prefs: prefs,
  );

  late final session = SessionController(
    auth: auth,
    accountApi: AccountApi(ApiClient(
      Uri.parse('https://api.example'),
      MockClient((request) async {
        requests.add(request);
        final custom = answer?.call(request);
        if (custom != null) return custom;
        if (request.method == 'PATCH') {
          notify = (jsonDecode(request.body) as Map)['notifyByEmail'] as bool;
        }
        if (request.method == 'DELETE') return http.Response('{"deleted":true}', 200);
        return http.Response(
            jsonEncode({
              'notifyByEmail': notify,
              'acceptedTermsVersion': null,
              'pendingCount': 0,
              'approvedCount': 0,
              'submittedToday': 0,
              'banned': false,
              'isAdmin': false,
              'limits': {'pending': 20, 'perDay': 10},
            }),
            200);
      }),
      FakeTokens(),
      sleeper: (_) async {},
    )),
    files: files,
    prefs: prefs,
    clearWidgets: () async => cleared++,
  );

  /// Lets file and database work finish between frames.
  Future<void> settle() async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await settle();
  }

  Future<void> type(String label, String text) async {
    final byKey = find.byKey(ValueKey(label));
    await tester.enterText(
        byKey.evaluate().isNotEmpty ? byKey : find.widgetWithText(TextField, label), text);
  }

  Future<void> signIn(String email, [String password = _password]) async {
    await type('Email', email);
    await type('Password', password);
    await tap(find.widgetWithText(FilledButton, 'Sign in'));
  }

  Future<void> addCoffee(String name) async {
    final state = session.state as SignedIn;
    await tester.runAsync(() async {
      final id = await state.library.saveCoffee(Coffee(name: name));
      // With a bag, so the first screen (At home) shows it.
      await state.library.savePurchase(Purchase(coffeeId: id));
    });
    await settle();
  }

  Future<void> openAccount() async {
    await tap(find.text('You'));
    await tap(find.text((session.state as SignedIn).account.email));
  }
}

Future<_App> _start(
  WidgetTester tester, {
  bool withCatalog = false,
  Stream<bool>? network,
  bool uploads = false,
  FakeLibraryServer? cloud,
  Stream<String>? widgetRoutes,
  Stream<String>? notificationRoutes,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final root = Directory.systemTemp.createTempSync('remembrew_session_');
  final app = _App(tester, root, prefs);
  addTearDown(() async {
    await tester.runAsync(() async {
      final state = app.session.state;
      if (state is SignedIn) await state.library.close();
      app.session.dispose();
      await app.catalog?.database.close();
      try {
        root.deleteSync(recursive: true);
      } on FileSystemException {
        // Windows may still hold a file for a moment.
      }
    });
  });
  if (withCatalog) {
    app.content.publish(1, [coffeeJson('a')]);
    await tester.runAsync(() async {
      final database = await CatalogDatabase.open(
          databaseFactoryFfiNoIsolate, '${root.path}/${CatalogDatabase.fileName}');
      app.catalog =
          CatalogSync(database: database, content: app.content.client, now: () => app.now);
    });
  }
  app.session.start();
  await tester.pumpWidget(SessionGate(
    session: app.session,
    catalog: app.catalog,
    network: network,
    coffees: uploads ? CoffeeApi(app.session.accountApi.client) : null,
    photoEncoder: uploads ? _NoPhotos() : null,
    librarySync: cloud?.api(),
    backgroundSync: app.background,
    appVersion: '1',
    widgetRoutes: widgetRoutes,
    notificationRoutes: notificationRoutes,
  ));
  await app.settle();
  return app;
}

class _NoPhotos implements PhotoEncoder {
  @override
  Future<Uint8List?> encode(String path) async => null;
}

void main() {
  testWidgets('a new coffee is sent, also one saved without network', (tester) async {
    final network = StreamController<bool>();
    addTearDown(network.close);
    final app = await _start(tester, network: network.stream, uploads: true);
    var online = true;
    app.answer = (request) {
      if (request.url.path != '/v1/coffees') return null;
      if (!online) throw http.ClientException('offline');
      return http.Response('{"status":"pending"}', 201);
    };
    Iterable<http.Request> sent() => app.requests.where((r) => r.url.path == '/v1/coffees');

    app.auth.addUser('pol@example.com', _password).verified = true;
    await app.signIn('pol@example.com');
    // Nothing waiting: nothing asked.
    expect(sent(), isEmpty);

    online = false;
    appRouter.go('/add');
    await app.settle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Kiamabara');
    await tester.enterText(find.byType(TextFormField).at(1), 'Nomad');
    await app.tap(find.widgetWithText(FilledButton, 'Save'));
    await app.settle();
    final library = (app.session.state as SignedIn).library;
    Future<Coffee> coffee() async =>
        (await tester.runAsync(() => library.search(const CoffeeFilter())))!.single.coffee;
    var saved = await coffee();
    expect(saved.catalogStatus, CatalogStatus.waitingUpload);
    expect(saved.catalogId, isNot(saved.uuid));
    expect(sent(), isNotEmpty);

    online = true;
    network
      ..add(false)
      ..add(true);
    await app.settle();
    saved = await coffee();
    expect(saved.catalogStatus, CatalogStatus.unverified);
    // The add screen offers a message that dismisses itself.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a tap on a widget opens its coffee once signed in', (tester) async {
    final routes = StreamController<String>();
    addTearDown(routes.close);
    final app = await _start(tester, widgetRoutes: routes.stream);
    String at() => appRouter.state.matchedLocation;
    app.auth.addUser('pol@example.com', _password);

    // Signed out: it was about somebody's library, so it is dropped.
    routes.add('/coffee/1');
    await app.settle();
    await app.signIn('pol@example.com');
    expect(at(), '/');

    await app.addCoffee('Kiamabara');
    routes.add('/coffee/1');
    await app.settle();
    expect(at(), '/coffee/1');
    // Tapped again: it is already there.
    routes.add('/coffee/1');
    await app.settle();
    await app.tap(find.byType(BackButton));
    expect(at(), '/');

    routes.add('/you/stats');
    await app.settle();
    expect(at(), '/you/stats');

    // Arrives while the library is still opening, as when the tap starts the app.
    final before = app.cleared;
    await tester.runAsync(app.session.signOut);
    await app.settle();
    expect(app.cleared, greaterThan(before));
    await app.type('Email', 'pol@example.com');
    await app.type('Password', _password);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    for (var i = 0; i < 200 && app.session.state is! SessionLoading; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
    }
    expect(app.session.state, isA<SessionLoading>());
    routes.add('/coffee/1');
    await app.settle();
    expect(app.session.state, isA<SignedIn>());
    expect(at(), '/coffee/1');
    await app.tap(find.byType(BackButton));
    expect(at(), '/');
  });

  testWidgets('a tapped notification opens its screen, only with a session', (tester) async {
    final routes = StreamController<String>();
    addTearDown(routes.close);
    final app = await _start(tester, notificationRoutes: routes.stream);
    String at() => appRouter.state.matchedLocation;
    app.auth.addUser('pol@example.com', _password);
    routes.add('/you/stats');
    await app.settle();
    await app.signIn('pol@example.com');
    expect(at(), '/');

    routes.add('/you/stats');
    await app.settle();
    expect(at(), '/you/stats');

    // The year in coffee with nothing to show: it leaves at once.
    routes.add('/wrapped');
    await app.settle();
    await app.settle();
    expect(at(), '/you/stats');
    expect(tester.takeException(), isNull);
  });

  testWidgets('losing and getting back the network reaches the catalog', (tester) async {
    final network = StreamController<bool>();
    addTearDown(network.close);
    final app = await _start(tester, withCatalog: true, network: network.stream);
    Future<void> say(bool online) async {
      network.add(online);
      await app.settle();
    }

    // Heard while signed out: nothing is asked for, and it counts on sign in.
    await say(false);
    app.auth.addUser('pol@example.com', _password);
    await app.signIn('pol@example.com');
    expect(app.content.requests, isEmpty);
    expect(app.catalog!.state.failure, CatalogSyncFailure.offline);

    await say(true);
    expect(app.catalog!.state.failure, isNull);
    expect(app.catalog!.state.hasCopy, isTrue);

    app.content.requests.clear();
    await say(false);
    expect(app.catalog!.state.failure, CatalogSyncFailure.offline);
    expect(app.content.requests, isEmpty);
    await say(true);
    expect(app.content.paths, ['/data/version.json']);
    expect(app.catalog!.state.failure, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the catalog is checked on opening a library, coming back and searching',
      (tester) async {
    final app = await _start(tester, withCatalog: true);
    // Signed out there is no library, so nothing is asked for.
    expect(app.content.requests, isEmpty);

    app.auth.addUser('pol@example.com', _password);
    await app.signIn('pol@example.com');
    expect(app.catalog!.state.hasCopy, isTrue);
    expect(app.content.paths.where((p) => p.endsWith('version.json')), hasLength(1));
    // The library of the account was brought up to date with the copy.
    final uid = (app.session.state as SignedIn).account.uid;
    expect(app.prefs.getBool('$uid.catalogLinked'), isTrue);

    Future<void> resume() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await app.settle();
    }

    app.content.requests.clear();
    await resume();
    expect(app.content.requests, isEmpty);
    app.now = app.now.add(const Duration(hours: 7));
    await resume();
    expect(app.content.paths, ['/data/version.json']);

    app.content.requests.clear();
    app.now = app.now.add(const Duration(hours: 7));
    appRouter.push('/lookup');
    await app.settle();
    expect(app.content.paths, ['/data/version.json']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a session there is only Welcome, with no API calls',
      (tester) async {
    final app = await _start(tester);
    expect(find.byType(WelcomeScreen), findsOneWidget);
    // The app's own icon, not a generic cup.
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(GoogleLogo), findsOneWidget);
    expect(find.byIcon(Icons.coffee), findsNothing);
    expect(find.text('You'), findsNothing);
    expect(app.requests, isEmpty);
  });

  testWidgets('creating an account checks the password first', (tester) async {
    final app = await _start(tester);
    await app.tap(find.textContaining('Create an account'));
    expect(find.text('Repeat password'), findsNothing);

    await app.tap(find.widgetWithText(FilledButton, 'Create account'));
    expect(find.text('Type your email.'), findsOneWidget);
    expect(find.text('Type your password.'), findsOneWidget);

    await app.type('Email', 'ana@example.com');
    await app.type('Password', 'short');
    await app.tap(find.widgetWithText(FilledButton, 'Create account'));
    expect(find.text(AuthProblem.weakPassword.message), findsOneWidget);
    expect(app.auth.calls, isEmpty);

    await app.type('Password', _password);
    await app.tap(find.widgetWithText(FilledButton, 'Create account'));
    expect(find.text('Your coffee shelf is empty'), findsOneWidget);
    expect(app.requests, isEmpty);
  });

  testWidgets('a wrong password says so and stays on Welcome', (tester) async {
    final app = await _start(tester);
    app.auth.addUser('ana@example.com', _password);
    await app.signIn('ana@example.com', 'wrong password');
    expect(find.text(AuthProblem.wrongCredentials.message), findsOneWidget);
    expect(find.byType(WelcomeScreen), findsOneWidget);
  });

  testWidgets('forgot password always answers the same', (tester) async {
    final app = await _start(tester);
    app.auth.addUser('ana@example.com', _password);
    for (final email in ['ana@example.com', 'nobody@example.com']) {
      await app.type('Email', email);
      await app.tap(find.text('Forgot password?'));
      expect(find.text('Reset your password'), findsOneWidget);
      await app.tap(find.text('Send reset link'));
      expect(find.text(ResetPasswordScreen.sentMessage(email)), findsOneWidget);
      await app.tap(find.text('Back to sign in'));
      expect(find.byType(WelcomeScreen), findsOneWidget);
    }
  });

  testWidgets('each account sees only its own library; signing out keeps it',
      (tester) async {
    final app = await _start(tester);
    app.auth.addUser('ana@example.com', _password);
    app.auth.addUser('bob@example.com', _password);

    await app.signIn('ana@example.com');
    await app.addCoffee('Ana coffee');
    expect(find.text('Ana coffee'), findsOneWidget);

    await app.tap(find.text('You'));
    await app.tap(find.byTooltip('Settings'));
    await app.tap(find.widgetWithText(OutlinedButton, 'Sign out'));
    await app.tap(find.widgetWithText(FilledButton, 'Sign out'));
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text(AuthProblem.accountGone.message), findsNothing);

    await app.signIn('bob@example.com');
    expect(find.text('Your coffee shelf is empty'), findsOneWidget);
    expect(find.text('Ana coffee'), findsNothing);

    await tester.runAsync(app.session.signOut);
    await app.settle();
    await app.signIn('ana@example.com');
    expect(find.text('Ana coffee'), findsOneWidget);
  });

  testWidgets('Google on an email with a password links it instead of a new library',
      (tester) async {
    final app = await _start(tester);
    final ana = app.auth.addUser('ana@example.com', _password);
    app.auth.googleEmail = 'ana@example.com';

    await app.tap(find.text('Continue with Google'));
    expect(find.text(AuthProblem.linkNeeded.message), findsOneWidget);

    await app.signIn('ana@example.com');
    expect(ana.providers, {'password', 'google.com'});
    expect((app.session.state as SignedIn).account.uid, ana.uid);
    expect(app.auth.users, hasLength(1));
  });

  testWidgets('a cancelled Google sign-in says nothing', (tester) async {
    final app = await _start(tester);
    app.auth.fail = AuthProblem.cancelled;
    await app.tap(find.text('Continue with Google'));
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text(AuthProblem.unknown.message), findsNothing);

    await app.tap(find.text('Continue with Google'));
    expect(find.text('Your coffee shelf is empty'), findsOneWidget);
  });

  testWidgets('Account verifies the email and changes the email notices',
      (tester) async {
    final app = await _start(tester);
    final ana = app.auth.addUser('ana@example.com', _password);
    await app.signIn('ana@example.com');
    await app.openAccount();
    expect(app.requests.map((r) => r.method), ['GET']);
    expect(find.text('Email not verified'), findsOneWidget);

    await app.tap(find.text('Resend'));
    expect(app.auth.calls, contains('sendVerification'));
    await app.tap(find.text("I've verified it"));
    expect(find.textContaining('Not verified yet'), findsOneWidget);
    ana.verified = true;
    await app.tap(find.text("I've verified it"));
    expect(find.text('Email verified'), findsOneWidget);

    await app.tap(find.text('Email notices'));
    expect(app.notify, isFalse);
    expect(app.requests.map((r) => r.method), ['GET', 'PATCH']);

    app.answer = (_) => throw const SocketException('down');
    await app.tap(find.text('Email notices'));
    expect(find.text('Not available offline'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
  });

  testWidgets('Account without a connection still opens', (tester) async {
    final app = await _start(tester);
    app.auth.addUser('ana@example.com', _password);
    app.answer = (_) => throw const SocketException('down');
    await app.signIn('ana@example.com');
    await app.openAccount();
    expect(find.text('Not available offline'), findsOneWidget);
  });

  testWidgets('changing the password asks for the current one', (tester) async {
    final app = await _start(tester);
    final ana = app.auth.addUser('ana@example.com', _password);
    await app.signIn('ana@example.com');
    await app.openAccount();

    await app.tap(find.text('Change password'));
    await app.tap(find.text('Continue'));
    expect(find.text('Type your password.'), findsOneWidget);
    await app.type('Current password', _password);
    await app.type('New password', 'short');
    await app.tap(find.text('Continue'));
    expect(find.text(AuthProblem.weakPassword.message), findsOneWidget);
    await app.type('New password', 'another password');
    await app.tap(find.text('Continue'));
    expect(find.text("The new passwords don't match."), findsOneWidget);
    await app.type('Repeat new password', 'another password');
    await app.tap(find.text('Continue'));
    expect(ana.password, 'another password');
    expect(find.text('Password changed.'), findsOneWidget);
  });

  /// Signs in as Ana with one coffee and gets to the last delete step.
  Future<void> deleteAna(_App app) async {
    await app.openAccount();
    await app.tap(find.text('Delete account'));
    await app.tap(find.widgetWithText(FilledButton, 'Delete account'));
  }

  testWidgets('deleting the account removes only its library', (tester) async {
    final app = await _start(tester);
    final ana = app.auth.addUser('ana@example.com', _password);
    final bob = app.auth.addUser('bob@example.com', _password);
    await app.signIn('bob@example.com');
    await tester.runAsync(app.session.signOut);
    await app.settle();
    await app.signIn('ana@example.com');
    await app.addCoffee('Ana coffee');

    await deleteAna(app);
    await app.type('Password', 'wrong password');
    await app.tap(find.text('Continue'));
    expect(find.text(AuthProblem.wrongCredentials.message), findsOneWidget);
    expect(app.requests.where((r) => r.method == 'DELETE'), isEmpty);

    await app.tap(find.text('Delete account'));
    await app.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await app.type('Password', _password);
    await app.tap(find.text('Continue'));
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text('Account deleted.'), findsOneWidget);
    expect(File(app.files.databasePath(ana.uid)).existsSync(), isFalse);
    expect(File(app.files.databasePath(bob.uid)).existsSync(), isTrue);
  });

  testWidgets('if the API cannot delete it, nothing is removed', (tester) async {
    final app = await _start(tester);
    final ana = app.auth.addUser('ana@example.com', _password);
    await app.signIn('ana@example.com');
    await app.addCoffee('Ana coffee');
    app.answer = (r) => r.method == 'DELETE' ? throw const SocketException('down') : null;

    await deleteAna(app);
    await app.type('Password', _password);
    await app.tap(find.text('Continue'));
    expect(find.textContaining('Nothing was removed'), findsOneWidget);
    expect(app.session.state, isA<SignedIn>());
    expect(File(app.files.databasePath(ana.uid)).existsSync(), isTrue);
  });

  testWidgets('a Google account confirms with Google to be deleted', (tester) async {
    final app = await _start(tester);
    await app.tap(find.text('Continue with Google'));
    await deleteAna(app);
    expect(app.auth.calls, contains('reauthenticateWithGoogle'));
    expect(find.text('Account deleted.'), findsOneWidget);
  });

  testWidgets('an account removed elsewhere signs out once, keeping its files',
      (tester) async {
    final app = await _start(tester);
    final ana = app.auth.addUser('ana@example.com', _password);
    await app.signIn('ana@example.com');

    app.auth.gone = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await app.settle();
    expect(find.text(AuthProblem.accountGone.message), findsOneWidget);
    expect(File(app.files.databasePath(ana.uid)).existsSync(), isTrue);
  });

  testWidgets('a session the API rejects signs out too', (tester) async {
    final app = await _start(tester);
    app.auth.addUser('ana@example.com', _password);
    app.answer = (_) => http.Response('', 401);
    await app.signIn('ana@example.com');
    await app.openAccount();
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text(AuthProblem.accountGone.message), findsOneWidget);
  });

  group('cloud library', () {
    const spinner = CircularProgressIndicator;

    Future<void> lifecycle(_App app, AppLifecycleState state) async {
      app.tester.binding.handleAppLifecycleStateChanged(state);
      await app.settle();
    }

    Future<void> leave(_App app) async {
      await lifecycle(app, AppLifecycleState.inactive);
      await lifecycle(app, AppLifecycleState.hidden);
      await lifecycle(app, AppLifecycleState.paused);
    }

    Future<void> comeBack(_App app) async {
      await lifecycle(app, AppLifecycleState.hidden);
      await lifecycle(app, AppLifecycleState.inactive);
      await lifecycle(app, AppLifecycleState.resumed);
    }

    testWidgets('leaving with something unsent schedules the upload', (tester) async {
      final cloud = FakeLibraryServer();
      final app = await _start(tester, cloud: cloud);
      app.auth.addUser('ana@example.com', _password);
      await app.signIn('ana@example.com');
      final uid = (app.session.state as SignedIn).account.uid;
      // Opening an account drops what an earlier one left scheduled.
      expect(app.background.calls, ['cancel']);

      await leave(app);
      await comeBack(app);
      expect(app.background.calls, ['cancel', 'cancel']);

      cloud.fail = () => null;
      app.background.calls.clear();
      await app.addCoffee('Unsent');
      await leave(app);
      expect(app.background.calls, ['schedule $uid']);

      await comeBack(app);
      expect(app.background.calls.last, 'cancel');
      cloud.fail = null;
    });

    testWidgets('opening the recent apps is enough to schedule it', (tester) async {
      final cloud = FakeLibraryServer();
      final app = await _start(tester, cloud: cloud);
      app.auth.addUser('ana@example.com', _password);
      await app.signIn('ana@example.com');
      cloud.fail = () => null;
      app.background.calls.clear();
      await app.addCoffee('Unsent');
      // Swiped away from there, the app never hears of being paused.
      await lifecycle(app, AppLifecycleState.inactive);
      expect(app.background.calls, ['schedule ${(app.session.state as SignedIn).account.uid}']);
      await lifecycle(app, AppLifecycleState.resumed);
      cloud.fail = null;
    });

    testWidgets('signing out cancels the scheduled upload', (tester) async {
      final app = await _start(tester, cloud: FakeLibraryServer());
      app.auth.addUser('ana@example.com', _password);
      await app.signIn('ana@example.com');
      app.background.calls.clear();
      await tester.runAsync(app.session.signOut);
      await app.settle();
      expect(app.background.calls, ['cancel']);
    });

    testWidgets('a currency set by the background task shows on coming back', (tester) async {
      final app = await _start(tester, cloud: FakeLibraryServer());
      app.auth.addUser('ana@example.com', _password);
      await app.signIn('ana@example.com');
      final uid = (app.session.state as SignedIn).account.uid;
      final context = tester.element(find.byType(Scaffold).first);
      final container = ProviderScope.containerOf(context);
      expect(container.read(settingsProvider).currency, 'EUR');

      await leave(app);
      SharedPreferences.setMockInitialValues({
        for (final key in app.prefs.getKeys()) key: app.prefs.get(key)!,
        '$uid.currency': 'GBP',
      });
      await comeBack(app);
      expect(container.read(settingsProvider).currency, 'GBP');
    });

    /// A cloud with one coffee, whose answers wait until [release].
    (FakeLibraryServer, void Function()) held() {
      final cloud = FakeLibraryServer();
      cloud.items[('coffee', 'u1')] = (
        data: {
          'name': 'From the cloud', 'composition': 'blend', 'created_at': 0, 'updated_at': 0,
        },
        updatedAt: 1,
      );
      final answer = Completer<void>();
      cloud.meanwhile = () => answer.future;
      return (cloud, answer.complete);
    }

    testWidgets('a phone with nothing shows a spinner until the library is here',
        (tester) async {
      final (cloud, release) = held();
      final app = await _start(tester, cloud: cloud);
      app.auth.addUser('ana@example.com', _password);
      await app.signIn('ana@example.com');
      expect(find.byType(spinner), findsOneWidget);
      expect(find.byType(Text), findsNothing);

      release();
      await app.settle();
      expect(find.byType(spinner), findsNothing);
      final library = (app.session.state as SignedIn).library;
      final coffees = await tester.runAsync(() => library.search(const CoffeeFilter()));
      expect(coffees!.single.coffee.name, 'From the cloud');
    });

    testWidgets('an account just created goes straight in', (tester) async {
      final (cloud, release) = held();
      final app = await _start(tester, cloud: cloud);
      await tester.runAsync(() => app.auth.signUp('new@example.com', _password));
      await app.settle();
      expect(find.text('Your coffee shelf is empty'), findsOneWidget);
      release();
      await app.settle();
    });

    testWidgets('a library with things does not wait', (tester) async {
      final cloud = FakeLibraryServer()..fail = () => null;
      final app = await _start(tester, cloud: cloud);
      app.auth.addUser('ana@example.com', _password);
      await app.signIn('ana@example.com');
      await app.addCoffee('Mine');
      await tester.runAsync(app.session.signOut);
      await app.settle();

      final answer = Completer<void>();
      cloud
        ..fail = null
        ..meanwhile = () => answer.future;
      await app.signIn('ana@example.com');
      expect(find.text('Mine'), findsOneWidget);
      answer.complete();
      await app.settle();
    });

    testWidgets('without network there is no spinner', (tester) async {
      final network = StreamController<bool>();
      addTearDown(network.close);
      final cloud = FakeLibraryServer()..fail = () => null;
      final app = await _start(tester, cloud: cloud, network: network.stream);
      network.add(false);
      await app.settle();
      app.auth.addUser('ana@example.com', _password);
      await app.signIn('ana@example.com');
      expect(find.text('Your coffee shelf is empty'), findsOneWidget);
    });

    testWidgets('signing out asks again only when something was not sent', (tester) async {
      const unsent = "Some changes aren't saved to your account yet. They stay on this "
          'phone and are saved when you sign back in here.';
      final cloud = FakeLibraryServer();
      final app = await _start(tester, cloud: cloud);
      app.auth.addUser('ana@example.com', _password);

      Future<void> signOut() async {
        await app.tap(find.text('You'));
        await app.tap(find.byTooltip('Settings'));
        await app.tap(find.widgetWithText(OutlinedButton, 'Sign out'));
        await app.tap(find.widgetWithText(FilledButton, 'Sign out'));
      }

      await app.signIn('ana@example.com');
      await app.addCoffee('Sent');
      await signOut();
      expect(find.byType(WelcomeScreen), findsOneWidget);
      expect(cloud.items.keys.map((k) => k.$1), containsAll(['coffee', 'purchase']));

      await app.signIn('ana@example.com');
      cloud.fail = () => null;
      await app.addCoffee('Not sent');
      await signOut();
      expect(find.text(unsent), findsOneWidget);
      await app.tap(find.widgetWithText(TextButton, 'Cancel'));
      expect(app.session.state, isA<SignedIn>());

      await app.tap(find.widgetWithText(OutlinedButton, 'Sign out'));
      await app.tap(find.widgetWithText(FilledButton, 'Sign out'));
      await app.tap(find.widgetWithText(FilledButton, 'Sign out'));
      expect(find.byType(WelcomeScreen), findsOneWidget);
    });
  });

  testWidgets('a library that cannot be opened says so', (tester) async {
    final app = await _start(tester);
    final ana = app.auth.addUser('ana@example.com', _password);
    Directory(app.files.databasePath(ana.uid)).createSync();
    await app.signIn('ana@example.com');
    expect(find.textContaining("Couldn't open your library"), findsOneWidget);
    await app.tap(find.text('Sign out'));
    expect(find.byType(WelcomeScreen), findsOneWidget);
  });
}
