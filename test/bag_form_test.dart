import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/db/schema.dart';
import 'package:remembrew/data/freshness_notifications.dart';
import 'package:remembrew/data/sync/library_items.dart';
import 'package:remembrew/data/widgets/widget_data.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/freshness.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/detail/coffee_detail_screen.dart';
import 'package:remembrew/features/detail/purchase_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

/// Whether a bag is whole bean or ground, and what follows from it.
void main() {
  final roast = DateTime(2026, 11, 1);

  group('freshness', () {
    final beans = Coffee(name: 'Beans', bestFor: {BrewTarget.espresso});
    final ground =
        Coffee(name: 'Ground', packages: [CoffeePackage(form: CoffeeForm.ground)]);

    Freshness of(Coffee c, CoffeeForm? form) =>
        Freshness.of(c, form: form, roastDate: roast, openedDate: roast, now: roast)!;

    test('follows the form of the bag, not that of the coffee', () {
      expect(of(beans, CoffeeForm.ground).readyOn, roast);
      expect(of(beans, CoffeeForm.ground).bestUntil, DateTime(2026, 11, 8));
      expect(of(ground, CoffeeForm.wholeBean).readyOn, DateTime(2026, 11, 8));
      expect(of(ground, CoffeeForm.wholeBean).bestUntil, DateTime(2026, 12, 1));
    });

    test('is that of the coffee when the bag does not say', () {
      expect(of(beans, null).bestUntil, DateTime(2026, 12, 1));
      expect(of(ground, null).bestUntil, DateTime(2026, 11, 8));
    });

    test('the reminders and the widgets use it too', () {
      final item = CoffeeListItem(beans..id = 4, roast, 1,
          roastDate: roast, bagForm: CoffeeForm.ground, state: BagState.unopened, bagCount: 1);
      final reminders = FreshnessNotifications.planReminders([item], roast);
      expect(reminders.single.when, DateTime(2026, 11, 24, 10));

      final data = widgetData(
        openBags: [
          (
            coffee: beans,
            bag: Purchase(
                coffeeId: 4, form: CoffeeForm.ground, roastDate: roast, openedDate: roast)
          ),
        ],
        atHome: [item],
        origins: const {},
        photoOf: (_) => null,
      );
      final open = (data['openBags']! as List).single as Map;
      final home = (data['atHome']! as List).single as Map;
      expect([open['ground'], open['best']], [true, '2026-11-08']);
      expect([home['ground'], home['best']], [true, '2026-12-01']);
    });
  });

  group('database', () {
    test('a v13 database keeps its bags, without a form', () async {
      final path = tempDbPath('v13');
      final v13 = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(
            version: 13,
            onCreate: (db, _) async {
              await createCoreTables(db);
              await db.execute('ALTER TABLE purchases DROP COLUMN form');
              await createEquipmentTables(db);
              await createWishlistTable(db);
              await createSyncTables(db);
              await migrateToV13(db);
              await db.insert('coffees', {
                'id': 1, 'uuid': 'c1', 'name': 'Kept', 'composition': 'singleOrigin',
                'created_at': 0, 'updated_at': 0,
              });
              await db.insert(
                  'purchases', {'coffee_id': 1, 'uuid': 'p1', 'date': 0, 'price': 9.5});
            },
          ));
      await v13.close();

      final repo = CoffeeRepository(await AppDatabase.open(databaseFactoryFfi, path));
      addTearDown(repo.close);
      final bag = (await repo.getDetail(1))!.purchases.single;
      expect(bag.price, 9.5);
      expect(bag.form, isNull);
      await repo.savePurchase(bag..form = CoffeeForm.ground);
      expect((await repo.getDetail(1))!.purchases.single.form, CoffeeForm.ground);
    });

    test('each row of the library has the form of its own bag', () async {
      final repo = await openTestRepo(separate: true);
      final id = await repo.saveCoffee(Coffee(name: 'Two bags'));
      await repo.savePurchase(Purchase(
          coffeeId: id, form: CoffeeForm.wholeBean, date: roast, openedDate: roast));
      await repo.savePurchase(Purchase(
          coffeeId: id,
          form: CoffeeForm.ground,
          date: roast,
          openedDate: roast.add(const Duration(days: 1))));
      await repo.savePurchase(
          Purchase(coffeeId: id, form: CoffeeForm.wholeBean, date: roast));

      final home = await repo.search(const CoffeeFilter(shelf: ShelfView.atHome));
      expect({for (final i in home) i.state: i.bagForm},
          {BagState.open: CoffeeForm.ground, BagState.unopened: CoffeeForm.wholeBean});
      final library = await repo.search(const CoffeeFilter());
      expect(library.single.bagForm, CoffeeForm.ground);
    });

    test('it travels to the cloud and back', () {
      final shape = itemShapes['purchase']!;
      expect(shape.knows('form'), isTrue);
      expect(shape.row({'date': 0, 'form': 'ground'})!['form'], 'ground');
      expect(shape.row({'date': 0})!['form'], isNull);
    });
  });

  group('screens', () {
    late CoffeeRepository repo;

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    /// Opens [page] for a whole bean coffee whose last bag is [last].
    Future<int> open(WidgetTester tester, Widget Function(int id) page, {Purchase? last}) async {
      await tester.binding.setSurfaceSize(const Size(500, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      sqfliteFfiInit();
      final id = (await tester.runAsync(() async {
        repo = CoffeeRepository(
            await AppDatabase.open(databaseFactoryFfiNoIsolate, tempDbPath('form')));
        final id = await repo.saveCoffee(Coffee(name: 'Kilimbi'));
        if (last != null) await repo.savePurchase(last..coffeeId = id);
        return id;
      }))!;
      addTearDown(() => tester.runAsync(repo.close));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp(
          home: Consumer(builder: (context, ref, _) {
            // The form is always opened from a page that has the coffee.
            final loaded = ref.watch(coffeeDetailProvider(id)).value;
            return loaded == null ? const SizedBox() : page(id);
          }),
        ),
      ));
      await settle(tester);
      return id;
    }

    CoffeeForm chosen(WidgetTester tester) => tester
        .widget<SegmentedButton<CoffeeForm>>(find.byType(SegmentedButton<CoffeeForm>))
        .selected
        .single;

    Future<List<Purchase>> bags(WidgetTester tester, int id) async =>
        (await tester.runAsync(() => repo.getDetail(id)))!.purchases;

    testWidgets('a new bag starts as the coffee and is saved as chosen', (tester) async {
      final id = await open(tester, (id) => PurchaseForm(coffeeId: id));
      expect(chosen(tester), CoffeeForm.wholeBean);
      await tester.tap(find.text('Ground'));
      await tester.pump();
      expect(chosen(tester), CoffeeForm.ground);
      await tester.tap(find.text('Save bag'));
      await settle(tester);
      expect((await bags(tester, id)).single.form, CoffeeForm.ground);
    });

    testWidgets('a new bag starts as the last one', (tester) async {
      final id = await open(tester, (id) => PurchaseForm(coffeeId: id),
          last: Purchase(coffeeId: 0, form: CoffeeForm.ground));
      expect(chosen(tester), CoffeeForm.ground);
      expect(find.text('Filled in from your last bag'), findsOneWidget);
      await tester.tap(find.text('Save bag'));
      await settle(tester);
      expect((await bags(tester, id)).map((p) => p.form),
          [CoffeeForm.ground, CoffeeForm.ground]);
    });

    testWidgets('the coffee says when its bag is ground', (tester) async {
      final today = DateTime.now();
      await open(tester, (id) => CoffeeDetailScreen(coffeeId: id),
          last: Purchase(
              coffeeId: 0, form: CoffeeForm.ground, roastDate: today, openedDate: today));
      expect(find.textContaining('Ground · opened '), findsOneWidget);
    });

    testWidgets('and nothing when it is whole bean', (tester) async {
      final today = DateTime.now();
      await open(tester, (id) => CoffeeDetailScreen(coffeeId: id),
          last: Purchase(
              coffeeId: 0, form: CoffeeForm.wholeBean, roastDate: today, openedDate: today));
      expect(find.textContaining('Ground'), findsNothing);
      expect(find.textContaining('Opened '), findsOneWidget);
    });
  });
}
