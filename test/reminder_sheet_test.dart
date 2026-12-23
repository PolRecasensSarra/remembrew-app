import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/detail/purchase_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'library_harness.dart';

const _title = 'Remind you when it’s at its best?';
const _blocked = 'Notifications are blocked. Allow them in Android settings.';

late CoffeeRepository _repo;
late int _id;
late int _asked;

/// The app with one coffee, without bags.
Future<void> _start(
  WidgetTester tester, {
  bool supported = true,
  bool allowed = true,
  bool wishlist = false,
  Map<String, Object> prefs = const {},
  Size size = const Size(360, 1400),
  double textScale = 1,
}) async {
  _asked = 0;
  _repo = await pumpLibrary(
    tester,
    size: size,
    textScale: textScale,
    prefs: prefs,
    overrides: [
      reminderPermissionProvider.overrideWithValue((
        supported: supported,
        request: () async {
          _asked++;
          return allowed;
        },
      )),
    ],
    seed: (r) async {
      _id = await r.saveCoffee(Coffee(name: 'C'));
      if (wishlist) await r.addToWishlist(_id);
    },
  );
}

DateTime _daysAgo(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - days);
}

/// Saves a new bag, or one already kept that was roasted [roasted] days ago.
Future<void> _saveBag(
  WidgetTester tester, {
  int? roasted,
  bool finished = false,
  bool roastDate = true,
}) async {
  Purchase? bag;
  if (roasted != null) {
    bag = Purchase(
      coffeeId: _id,
      roastDate: _daysAgo(roasted),
      finishedDate: finished ? _daysAgo(0) : null,
    );
    await tester.runAsync(() => _repo.savePurchase(bag!));
  }
  unawaited(
    showPurchaseSheet(tester.element(find.byType(NavigationBar)), coffeeId: _id, existing: bag),
  );
  await settle(tester, 12);
  if (bag == null && roastDate) {
    await tester.tap(find.widgetWithText(ChoiceChip, '3 days ago').last);
    await tester.pump();
  }
  await _save(tester);
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.textContaining(RegExp('^Save (bag|changes)')));
  await settle(tester, 20);
  expect(find.byType(PurchaseForm), findsNothing);
}

AppSettings _settings(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(NavigationBar)),
).read(settingsProvider);

Future<bool> _noted() async =>
    (await SharedPreferences.getInstance()).getBool('reminderAsked') ?? false;

void main() {
  testWidgets('it is asked after saving a bag, and noted as soon as it opens', (tester) async {
    await _start(tester);
    await _saveBag(tester);
    expect(find.text(_title), findsOneWidget);
    expect(_settings(tester).reminderAsked, isTrue);
    expect(await _noted(), isTrue);
    // It goes to the cloud with the account.
    final outbox = await tester.runAsync(() => _repo.db.query('sync_outbox'));
    expect(outbox!.map((r) => r['kind']), contains('settings'));
  });

  group('it is not asked, nor noted,', () {
    Future<void> nothing(WidgetTester tester) async {
      expect(find.text(_title), findsNothing);
      expect(await _noted(), isFalse);
    }

    testWidgets('where there are no reminders', (tester) async {
      await _start(tester, supported: false);
      await _saveBag(tester);
      await nothing(tester);
    });

    testWidgets('with the reminders on', (tester) async {
      await _start(tester, prefs: {'freshnessNotifications': true});
      await _saveBag(tester);
      await nothing(tester);
    });

    testWidgets('without a roast date', (tester) async {
      await _start(tester);
      await _saveBag(tester, roastDate: false);
      await nothing(tester);
    });

    testWidgets('for a finished bag', (tester) async {
      await _start(tester);
      await _saveBag(tester, roasted: 3, finished: true);
      await nothing(tester);
    });

    testWidgets('for a bag with no reminder left', (tester) async {
      await _start(tester);
      // Beans: at their best for 42 days, the last reminder a week before.
      await _saveBag(tester, roasted: 35);
      await nothing(tester);
      await _saveBag(tester, roasted: 34);
      expect(find.text(_title), findsOneWidget);
    });

    testWidgets('when the coffee left the Wishlist; the next bag asks', (tester) async {
      await _start(tester, wishlist: true);
      await _saveBag(tester);
      expect(find.text('Removed from Wishlist'), findsOneWidget);
      await nothing(tester);
      await _saveBag(tester);
      expect(find.text(_title), findsOneWidget);
    });

    testWidgets('when the form closes without saving', (tester) async {
      await _start(tester);
      unawaited(
        showPurchaseSheet(tester.element(find.byType(NavigationBar)), coffeeId: _id),
      );
      await settle(tester, 12);
      await tester.tap(find.byTooltip('Cancel'));
      await settle(tester, 12);
      expect(find.byType(PurchaseForm), findsNothing);
      await nothing(tester);
    });
  });

  for (final (how, close) in <(String, Future<void> Function(WidgetTester))>[
    ('Not now', (t) => t.tap(find.text('Not now'))),
    ('swiping it away', (t) => t.fling(find.text(_title), const Offset(0, 600), 2000)),
  ]) {
    testWidgets('after $how it never comes back', (tester) async {
      await _start(tester);
      await _saveBag(tester);
      await close(tester);
      await settle(tester, 12);
      expect(find.text(_title), findsNothing);
      expect(_settings(tester).freshnessNotifications, isFalse);
      expect(_asked, 0);

      await _saveBag(tester);
      expect(find.text(_title), findsNothing);

      // The app is opened again, with what it saved.
      final prefs = await SharedPreferences.getInstance();
      final saved = {for (final k in prefs.getKeys()) k: prefs.get(k)!};
      await tester.pumpWidget(const SizedBox());
      await _start(tester, prefs: saved);
      await _saveBag(tester);
      expect(find.text(_title), findsNothing);
    });
  }

  testWidgets('Remind me turns the reminders on', (tester) async {
    await _start(tester);
    await _saveBag(tester);
    await tester.tap(find.text('Remind me'));
    await settle(tester, 12);
    expect(find.text(_title), findsNothing);
    expect(_asked, 1);
    expect(_settings(tester).freshnessNotifications, isTrue);
    expect(find.text(_blocked), findsNothing);
  });

  testWidgets('without the permission they stay off, and it is not asked again', (tester) async {
    await _start(tester, allowed: false);
    await _saveBag(tester);
    await tester.tap(find.text('Remind me'));
    await settle(tester, 12);
    expect(find.text(_blocked), findsOneWidget);
    expect(_settings(tester).freshnessNotifications, isFalse);
    await _saveBag(tester);
    expect(find.text(_title), findsNothing);
  });

  for (final allowed in [true, false]) {
    testWidgets('the switch of Settings asks for the permission: $allowed', (tester) async {
      await _start(tester, allowed: allowed);
      unawaited(appRouter.push('/settings'));
      await settle(tester, 12);
      final tile = find.widgetWithText(SwitchListTile, 'Freshness reminders');
      await tester.tap(tile);
      await settle(tester);
      expect(_asked, 1);
      expect(tester.widget<SwitchListTile>(tile).value, allowed);
      expect(find.text(_blocked), allowed ? findsNothing : findsOneWidget);
      if (allowed) {
        await tester.tap(tile);
        await settle(tester);
        expect(_asked, 1);
        expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      }
      // What the page itself is waiting for.
      await tester.pump(const Duration(seconds: 10));
    });
  }

  testWidgets('a coffee just added: its bag first, then the reminder', (tester) async {
    await _start(tester);
    appRouter.go('/coffee/$_id?created=1');
    await settle(tester, 12);
    expect(find.text('Added to your library'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byType(BottomSheet), matching: find.text('Log a bag')),
    );
    await settle(tester, 15);
    await tester.tap(find.widgetWithText(ChoiceChip, '3 days ago').last);
    await tester.pump();
    await _save(tester);
    expect(find.text(_title), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await settle(tester, 12);
    expect(find.text(_title), findsNothing);
    expect(find.text('No bag logged yet.'), findsNothing);
  });

  testWidgets('both buttons fit on a narrow screen with large text', (tester) async {
    await _start(tester, size: const Size(320, 700), textScale: 2);
    await tester.runAsync(
      () => _repo.savePurchase(Purchase(coffeeId: _id, roastDate: _daysAgo(3))),
    );
    final bag = (await tester.runAsync(() => _repo.getDetail(_id)))!.purchases.single;
    unawaited(
      showPurchaseSheet(tester.element(find.byType(NavigationBar)), coffeeId: _id, existing: bag),
    );
    await settle(tester, 12);
    await _save(tester);
    // What does not belong to the question is not looked at here.
    tester.takeException();
    await tester.ensureVisible(find.text('Not now'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Not now')).bottom, lessThanOrEqualTo(700));
  });
}
