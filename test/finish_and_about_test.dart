import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/problem_email.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/common/widgets.dart';
import 'package:remembrew/features/detail/coffee_detail_screen.dart';
import 'package:remembrew/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

/// The stars asked for when a bag ends, and About in Settings.
void main() {
  late CoffeeRepository repo;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> pump(WidgetTester tester, Widget home,
      {Future<bool> Function(Uri)? openLink}) async {
    await tester.binding.setSurfaceSize(const Size(500, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
        appName: 'Remembrew', packageName: 'p', version: '1.6.0', buildNumber: '7',
        buildSignature: '');
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        sharedPrefsProvider.overrideWithValue(prefs),
        if (openLink != null) openLinkProvider.overrideWithValue(openLink),
      ],
      child: MaterialApp(home: home),
    ));
    await settle(tester);
  }

  Future<void> openRepo(WidgetTester tester) async {
    sqfliteFfiInit();
    await tester.runAsync(() async => repo = CoffeeRepository(
        await AppDatabase.open(databaseFactoryFfiNoIsolate, tempDbPath('finish'))));
    addTearDown(() => tester.runAsync(repo.close));
  }

  group('finishing a bag', () {
    final sheet = find.byType(BottomSheet);

    Future<int> finish(WidgetTester tester, {double? rating}) async {
      await openRepo(tester);
      final id = (await tester.runAsync(() async {
        final id = await repo.saveCoffee(Coffee(name: 'Kilimbi', rating: rating));
        await repo.savePurchase(Purchase(coffeeId: id, openedDate: DateTime.now()));
        return id;
      }))!;
      await pump(tester, CoffeeDetailScreen(coffeeId: id));
      await tester.tap(find.text('Mark as finished'));
      await settle(tester);
      return id;
    }

    Future<CoffeeDetail> detail(WidgetTester tester, int id) async =>
        (await tester.runAsync(() => repo.getDetail(id)))!;

    testWidgets('asks for the stars; a tap saves them and closes', (tester) async {
      final id = await finish(tester);
      expect(sheet, findsOneWidget);
      // Already finished: the stars are only an extra.
      expect((await detail(tester, id)).purchases.single.isFinished, isTrue);

      final stars = find.descendant(of: sheet, matching: find.byType(RatingInput));
      final fourth = find.descendant(of: stars, matching: find.byType(GestureDetector)).at(3);
      await tester.tapAt(tester.getCenter(fourth) + const Offset(10, 0));
      await settle(tester);
      expect(sheet, findsNothing);
      expect((await detail(tester, id)).coffee.rating, 4);
      expect(find.text('Bag finished. It stays in your library'), findsOneWidget);
    });

    testWidgets('can be skipped, and still undone', (tester) async {
      final id = await finish(tester);
      await tester.tapAt(const Offset(250, 20));
      await settle(tester);
      expect(sheet, findsNothing);
      expect((await detail(tester, id)).coffee.rating, isNull);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect((await detail(tester, id)).purchases.single.isFinished, isFalse);
    });

    testWidgets('asks nothing when the coffee has its stars', (tester) async {
      await finish(tester, rating: 3.5);
      expect(sheet, findsNothing);
      expect(find.text('Bag finished. It stays in your library'), findsOneWidget);
    });
  });

  group('About', () {
    void phone(WidgetTester tester, String name) {
      const channel = MethodChannel('remembrew/device');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => name);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }

    testWidgets('shows the version and writes the email with it', (tester) async {
      phone(tester, 'Google Pixel 8 · Android 15');
      await openRepo(tester);
      final asked = <Uri>[];
      await pump(tester, const SettingsScreen(), openLink: (link) async {
        asked.add(link);
        return true;
      });
      expect(find.text('1.6.0'), findsOneWidget);

      await tester.tap(find.text('Report a problem'));
      await settle(tester);
      expect(asked.single.scheme, 'mailto');
      expect(asked.single.path, supportEmail);
      expect(asked.single.toString(), isNot(contains('+')));
      expect(asked.single.queryParameters['subject'], 'Problem with Remembrew');
      expect(asked.single.queryParameters['body'],
          endsWith('Remembrew 1.6.0 (7)\r\nGoogle Pixel 8 · Android 15'));
    });

    testWidgets('gives the address when there is no email app', (tester) async {
      await openRepo(tester);
      await pump(tester, const SettingsScreen(), openLink: (_) async => false);
      await tester.tap(find.text('Report a problem'));
      await settle(tester);
      expect(find.textContaining(supportEmail), findsOneWidget);
    });
  });
}
