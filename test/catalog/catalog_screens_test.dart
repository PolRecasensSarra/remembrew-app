// What the screens do for the Coffee DB without looking different.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/domain/catalog_coffee.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/features/detail/purchase_sheet.dart';
import 'package:remembrew/features/edit/coffee_edit_screen.dart';
import 'package:remembrew/features/wishlist/wishlist_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'fake_content.dart';

final entry = CatalogEntry(CatalogCoffee.fromJson(coffeeJson('a'))!, roasterName: 'Nomad');

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Lets a message slide in before its action is tapped.
Future<void> tapUndo(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
  await tester.tap(find.text('Undo'));
  await settle(tester);
}

Future<CoffeeRepository> pumpScreen(
  WidgetTester tester,
  Widget home, {
  Future<void> Function(CoffeeRepository repo)? seed,
}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final repo = (await tester.runAsync(() async {
    sqfliteFfiInit();
    final repo = CoffeeRepository(
      await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
    );
    await seed?.call(repo);
    return repo;
  }))!;
  addTearDown(() => tester.runAsync(repo.close));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
      child: MaterialApp(home: home),
    ),
  );
  await settle(tester);
  return repo;
}

void main() {
  testWidgets('a bag of a Coffee DB coffee adds it when saved, and not before', (tester) async {
    bool? saved;
    final repo = await pumpScreen(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => saved = await showPurchaseSheet(context, catalogEntry: entry),
            child: const Text('Buy'),
          ),
        ),
      ),
      seed: (r) => r.addCatalogToWishlist(entry),
    );
    await tester.tap(find.text('Buy'));
    await settle(tester);
    expect(find.text('Kiamabara'), findsOneWidget);
    expect(await tester.runAsync(() => repo.db.query('coffees')), isEmpty);

    await tester.tap(find.text('Save bag'));
    await settle(tester);
    expect(saved, isTrue);
    final id = (await tester.runAsync(() => repo.libraryCoffeeFor('a')))!;
    expect((await tester.runAsync(() => repo.getDetail(id)))!.purchases, hasLength(1));
    expect(find.text('Removed from Wishlist'), findsOneWidget);
    await tapUndo(tester);
    expect(await tester.runAsync(() => repo.isWishlisted(id)), isTrue);
  });

  testWidgets('a Coffee DB coffee on the Wishlist can be swiped away, with undo', (tester) async {
    final repo = await pumpScreen(
      tester,
      const WishlistScreen(),
      seed: (r) => r.addCatalogToWishlist(entry, addedAt: DateTime(2026, 3)),
    );
    // It has no sheet yet: tapping it does nothing.
    await tester.tap(find.text('Kiamabara'));
    await settle(tester);
    expect(tester.takeException(), isNull);

    await tester.drag(find.text('Kiamabara'), const Offset(-500, 0));
    await settle(tester);
    expect(find.text('Kiamabara'), findsNothing);
    expect(await tester.runAsync(() => repo.isCatalogWishlisted('a')), isFalse);
    await tapUndo(tester);
    expect(find.text('Kiamabara'), findsOneWidget);
    expect(await tester.runAsync(() => repo.catalogWishlistAddedAt('a')), DateTime(2026, 3));
  });

  testWidgets('the edit form tells which coffee is open', (tester) async {
    late int id;
    await pumpScreen(
      tester,
      const Scaffold(),
      seed: (r) async => id = await r.saveCoffee(Coffee(name: 'Open')),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final editing = ProviderScope.containerOf(navigator.context).read(editingCoffeesProvider);
    var closed = 0;
    editing.addListener(() => closed++);
    navigator.push(MaterialPageRoute<void>(builder: (_) => CoffeeEditScreen(coffeeId: id)));
    await settle(tester);
    expect(editing.contains(id), isTrue);
    navigator.pop();
    await settle(tester);
    expect(editing.contains(id), isFalse);
    expect(closed, 1);
  });
}
