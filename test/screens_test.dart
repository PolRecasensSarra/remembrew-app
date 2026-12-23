import 'dart:async';
import 'package:flutter/material.dart';
import 'package:remembrew/features/detail/coffee_detail_screen.dart';
import 'package:remembrew/features/detail/recipes_section.dart';
import 'package:remembrew/features/detail/tasting_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/remembrew_icons.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/equipment.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/stats.dart';
import 'package:remembrew/features/detail/coffee_sheet_sections.dart';
import 'package:remembrew/features/common/widgets.dart';
import 'package:remembrew/features/common/filter_menu.dart';
import 'package:remembrew/features/library/coffee_card.dart';
import 'package:remembrew/features/library/library_screen.dart';
import 'package:remembrew/features/edit/form_widgets.dart';
import 'package:remembrew/features/edit/origin_fields.dart';
import 'package:remembrew/features/recipes/recipe_screen.dart';
import 'package:remembrew/features/recipes/recipes_screen.dart';
import 'package:remembrew/features/wishlist/wishlist_screen.dart';
import 'package:remembrew/features/you/you_screen.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Pumps the whole app on a fresh in-memory library, at [location].
Future<CoffeeRepository> _pumpApp(WidgetTester tester,
    {String location = '/',
    Future<void> Function(CoffeeRepository)? seed,
    Future<bool> Function(Uri)? openLink}) async {
  await tester.binding.setSurfaceSize(const Size(500, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final repo = (await tester.runAsync(() async {
    final db = await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath);
    final r = CoffeeRepository(db);
    // In-memory databases are shared: start every test empty.
    for (final c in await r.search(const CoffeeFilter())) {
      await r.deleteCoffee(c.coffee.id!);
    }
    if (seed != null) await seed(r);
    return r;
  }))!;
  addTearDown(() => tester.runAsync(repo.close));

  appRouter.go(location);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      sharedPrefsProvider.overrideWithValue(prefs),
      // Not in December or January, when You has one more card.
      wrappedClockProvider.overrideWithValue(() => DateTime(2026, 11, 15)),
      if (openLink != null) openLinkProvider.overrideWithValue(openLink),
    ],
    child: const RemembrewApp(),
  ));
  await _settle(tester);
  return repo;
}

/// Lets database futures complete between frames.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _seedTwo(CoffeeRepository r) async {
  final id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri', roaster: 'Nomad'));
  await r.savePurchase(Purchase(coffeeId: id, price: 14, currency: 'EUR', weightG: 250));
  await r.saveCoffee(Coffee(name: 'Brazil Cerrado', roaster: 'Right Side'));
}

/// Enough for every tab to scroll: 25 coffees on the Wishlist, 25 recipes.
Future<void> _seedLong(CoffeeRepository r) async {
  final v60 = await r.saveEquipment(Equipment.fromTemplate(EquipmentType.pourOver, name: 'V60'));
  for (var i = 0; i < 25; i++) {
    final id = await r.saveCoffee(Coffee(name: 'Coffee $i', roaster: 'Roaster $i'));
    await r.addToWishlist(id);
    await r.saveRecipe(Recipe(coffeeId: id, equipmentId: v60, drink: 'Filter'));
  }
  final home = await r.saveCoffee(Coffee(name: 'At home coffee'));
  await r.savePurchase(Purchase(coffeeId: home, price: 14, currency: 'EUR'));
}

/// A library whose coffees can no longer be saved (a full disk, say).
class _FailingSaveRepository extends CoffeeRepository {
  _FailingSaveRepository(super.db);

  @override
  Future<int> saveCoffee(Coffee coffee) async => throw StateError('disk full');
}

void main() {
  group('library', () {
    testWidgets('a card shows no roast: neither the level nor what it is for',
        (tester) async {
      await _pumpApp(tester, seed: (r) async {
        await r.saveCoffee(Coffee(name: 'Chelchele', roastLevel: RoastLevel.light,
            bestFor: {BrewTarget.filter}, scaScore: 88));
      });
      await tester.tap(find.text('Library'));
      await _settle(tester);
      expect(find.text('Chelchele'), findsOneWidget);
      expect(find.byType(RoastBar), findsNothing);
      expect(find.textContaining('roast'), findsNothing);
    });

    testWidgets('search filters the library itself as you type', (tester) async {
      await _pumpApp(tester, seed: _seedTwo);
      // At home only has the coffee with a bag; the library has both.
      expect(find.text('Kenya Nyeri'), findsOneWidget);
      expect(find.text('Brazil Cerrado'), findsNothing);
      await tester.tap(find.text('Library'));
      await _settle(tester);
      expect(find.text('Brazil Cerrado'), findsOneWidget);
      expect(find.byType(TextField), findsNothing); // search is collapsed

      // Search is a mode: only the field and what it finds. Filters, the
      // shelf switch and the add button step aside.
      await tester.tap(find.byTooltip('Search'));
      await _settle(tester);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Add coffee'), findsNothing);
      expect(find.byTooltip('Filters'), findsNothing);
      expect(find.text('At home'), findsNothing);
      // While the field is empty, suggestions from the library show.
      expect(find.text('Roasters'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Nomad'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzz');
      await _settle(tester);
      expect(find.text('No coffees match'), findsOneWidget);
      expect(find.text('Add coffee'), findsNothing);

      // × only empties the field: the search stays open with its suggestions.
      await tester.tap(find.byTooltip('Clear search'));
      await _settle(tester);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Roasters'), findsOneWidget);

      // Typing filters the same list, with no extra step.
      await tester.enterText(find.byType(TextField), 'kenya');
      await _settle(tester);
      expect(find.text('Kenya Nyeri'), findsOneWidget);
      expect(find.text('Brazil Cerrado'), findsNothing);

      // Enter keeps the results and remembers the search.
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await _settle(tester);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Kenya Nyeri'), findsOneWidget);
      expect(find.text('Brazil Cerrado'), findsNothing);

      // Closing the field brings the library back as it was.
      await tester.tap(find.byTooltip('Close search'));
      await _settle(tester);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Brazil Cerrado'), findsOneWidget);
      expect(find.text('Add coffee'), findsOneWidget);
      expect(find.byTooltip('Filters'), findsOneWidget);

      // The remembered search is offered again as a recent one.
      await tester.tap(find.byTooltip('Search'));
      await _settle(tester);
      expect(find.text('Recent'), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, 'kenya'));
      await _settle(tester);
      expect(find.text('Kenya Nyeri'), findsOneWidget);
      expect(find.text('Brazil Cerrado'), findsNothing);
    });

    testWidgets('active filters fill the button and show as pills; no matches offers to clear them',
        (tester) async {
      await _pumpApp(tester, seed: _seedTwo);
      Color? button() =>
          tester.widget<Material>(find.byKey(const ValueKey('library-filters'))).color;
      expect(button(), Colors.transparent);
      expect(find.byType(ActivePill), findsNothing);

      // No favourites yet, so the list is empty and offers the way out.
      ProviderScope.containerOf(tester.element(find.byType(LibraryScreen)))
          .read(filterProvider.notifier)
          .update(const CoffeeFilter(shelf: ShelfView.atHome, favoritesOnly: true));
      await _settle(tester);
      expect(button(), isNot(Colors.transparent));
      expect(find.widgetWithText(ActivePill, 'Favourites'), findsOneWidget);
      expect(find.text('No coffees match'), findsOneWidget);

      await tester.tap(find.text('Clear filters'));
      await _settle(tester);
      expect(button(), Colors.transparent);
      expect(find.byType(ActivePill), findsNothing);
      expect(find.text('Kenya Nyeri'), findsOneWidget);
    });

    testWidgets('long suggestion groups reveal the rest on demand', (tester) async {
      await _pumpApp(tester, seed: (r) async {
        await r.saveCoffee(Coffee(name: 'Many notes', roasterNotes: [
          for (final n in ['Apple', 'Berry', 'Cacao', 'Date', 'Earl grey', 'Fig', 'Guava',
              'Honey', 'Iris', 'Jam', 'Kiwi', 'Lime'])
            n,
          'Nuts',
          'Plum',
        ]));
      });
      await tester.tap(find.byTooltip('Search'));
      await _settle(tester);
      expect(find.widgetWithText(ActionChip, 'Lime'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Nuts'), findsNothing);

      await tester.tap(find.widgetWithText(ActionChip, '+2 more'));
      await tester.pump();
      expect(find.widgetWithText(ActionChip, 'Nuts'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Plum'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Show less'), findsOneWidget);
    });

    testWidgets('a suggestion fills the search field', (tester) async {
      await _pumpApp(tester, seed: _seedTwo);
      await tester.tap(find.byTooltip('Search'));
      await _settle(tester);
      await tester.tap(find.widgetWithText(ActionChip, 'Right Side'));
      await _settle(tester);
      expect(find.widgetWithText(TextField, 'Right Side'), findsOneWidget);
      expect(find.text('Brazil Cerrado'), findsOneWidget);
      expect(find.text('Kenya Nyeri'), findsNothing);
    });

    testWidgets('At home splits open and unopened bags; the library says where each is',
        (tester) async {
      await _pumpApp(tester, seed: (r) async {
        final kenya = await r.saveCoffee(Coffee(name: 'Kenya Nyeri'));
        await r.savePurchase(Purchase(
            coffeeId: kenya, date: DateTime(2026, 11), openedDate: DateTime(2026, 11, 2)));
        final guji = await r.saveCoffee(Coffee(name: 'Guji'));
        await r.savePurchase(Purchase(coffeeId: guji, date: DateTime(2026, 11, 3)));
        await r.savePurchase(Purchase(coffeeId: guji, date: DateTime(2026, 11, 4)));
        final peru = await r.saveCoffee(Coffee(name: 'Peru'));
        await r.savePurchase(Purchase(
            coffeeId: peru, date: DateTime(2026, 10), openedDate: DateTime(2026, 10, 2),
            finishedDate: DateTime(2026, 10, 12)));
        await r.saveCoffee(Coffee(name: 'Brazil Cerrado'));
      });
      expect(find.text('3 bags'), findsOneWidget);
      expect(find.text('OPEN · 1'), findsOneWidget);
      expect(find.text('UNOPENED · 2'), findsOneWidget);
      expect(find.textContaining('×2'), findsOneWidget);
      expect(find.text('Kenya Nyeri'), findsOneWidget);
      for (final gone in ['Peru', 'Brazil Cerrado']) {
        expect(find.textContaining(gone), findsNothing, reason: gone);
      }
      // Open comes before Unopened.
      expect(tester.getTopLeft(find.text('OPEN · 1')).dy,
          lessThan(tester.getTopLeft(find.text('UNOPENED · 2')).dy));

      await tester.tap(find.text('Library'));
      await _settle(tester);
      expect(find.text('4 coffees'), findsOneWidget);
      expect(find.text('OPEN · 1'), findsNothing);
      for (final state in ['Open', 'Unopened', 'Finished Oct 12', 'No bag logged']) {
        expect(find.text(state), findsOneWidget, reason: state);
      }
    });

    testWidgets('with nothing at home, the empty state leads to the library', (tester) async {
      await _pumpApp(tester,
          seed: (r) async => r.saveCoffee(Coffee(name: 'Brazil Cerrado')));
      expect(find.text('Nothing at home'), findsOneWidget);
      await tester.tap(find.text('Open library'));
      await _settle(tester);
      expect(find.text('Brazil Cerrado'), findsOneWidget);
    });

    testWidgets('add button offers the ways to add a coffee', (tester) async {
      await _pumpApp(tester, seed: _seedTwo);
      await tester.tap(find.text('Add coffee'));
      await tester.pumpAndSettle();
      expect(find.text('Scan barcode or bag'), findsOneWidget);
      expect(find.text('Search by name'), findsOneWidget);
      expect(find.text('Enter manually'), findsOneWidget);
    });
  });

  group('edit', () {
    testWidgets('a save that fails keeps the form, ready to try again', (tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      sqfliteFfiInit();
      final repo = (await tester.runAsync(() async => _FailingSaveRepository(
          await AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath))))!;
      addTearDown(() => tester.runAsync(repo.close));
      appRouter.go('/add');
      await tester.pumpWidget(ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          sharedPrefsProvider.overrideWithValue(prefs),
        ],
        child: const RemembrewApp(),
      ));
      await _settle(tester);
      await tester.enterText(find.byType(TextFormField).first, 'Kenya Nyeri');
      await tester.enterText(find.byType(TextFormField).at(1), 'Nomad');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await _settle(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not save the coffee'), findsOneWidget);
      // Still on the form, and Save works again.
      expect(find.widgetWithText(TextFormField, 'Kenya Nyeri'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed,
          isNotNull);
    });

    testWidgets('the roaster is required, also when it is far off screen', (tester) async {
      final repo = await _pumpApp(tester, location: '/add');
      await tester.binding.setSurfaceSize(const Size(500, 600));
      await tester.enterText(find.byType(TextFormField).first, 'Ethiopia Guji');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('product-link')), 300,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      await tester.pumpAndSettle();
      expect(find.text('Roaster / brand *'), findsOneWidget);
      expect(find.text('Required'), findsOneWidget);
      expect(await tester.runAsync(() => repo.search(const CoffeeFilter())), isEmpty);
    });

    testWidgets('name is required, then a new coffee is saved and opened', (tester) async {
      final repo = await _pumpApp(tester, location: '/add');
      await tester.tap(find.text('Save'));
      await _settle(tester);
      // The name and the roaster.
      expect(find.text('Required'), findsNWidgets(2));

      await tester.enterText(find.byType(TextFormField).first, '  Ethiopia Guji ');
      await tester.enterText(find.byType(TextFormField).at(1), 'Nomad');
      await tester.tap(find.text('Save'));
      await _settle(tester);

      final saved = await tester.runAsync(() => repo.search(const CoffeeFilter()));
      expect(saved!.single.coffee.name, 'Ethiopia Guji');
      // Opens the detail screen of the new coffee.
      expect(find.text('Ethiopia Guji'), findsWidgets);
      expect(find.text('Required'), findsNothing);
    });

    testWidgets('a new coffee is saved without a bag, then offers to log one', (tester) async {
      final repo = await _pumpApp(tester, location: '/add');
      // The form describes the coffee only: no purchase fields.
      expect(find.text('Log this purchase'), findsNothing);

      await tester.enterText(find.byType(TextFormField).first, 'Colombia Huila');
      await tester.enterText(find.byType(TextFormField).at(1), 'Nomad');
      await tester.tap(find.text('Save'));
      await _settle(tester);

      final saved = await tester.runAsync(() => repo.search(const CoffeeFilter()));
      expect(saved!.single.coffee.name, 'Colombia Huila');
      expect(find.text('No bag logged yet.'), findsOneWidget);
      expect(find.text('Added to your library'), findsOneWidget);
      expect(find.text('Do you want to log a bag too?'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.text('Added to your library'), findsNothing);
      expect(find.text('No bag logged yet.'), findsOneWidget);
    });

    testWidgets('formats: edit one, add one, remove one, then save', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(
          roaster: 'Nomad',
          name: 'Kiambu',
          packages: [CoffeePackage(barcode: '8412345678901')],
        ));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      // Barcode and Form are replaced by the list of formats.
      expect(find.text('Formats'), findsOneWidget);
      expect(find.text('Whole bean'), findsOneWidget);
      expect(find.text('8412345678901'), findsOneWidget);

      // Edit the only format: no Remove, since a coffee keeps one.
      await tester.tap(find.byKey(const ValueKey('format-row-0')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('remove-format')), findsNothing);
      await tester.enterText(find.byKey(const ValueKey('format-weight')), '250');
      await tester.tap(find.byKey(const ValueKey('format-done')));
      await _settle(tester);
      expect(find.text('Whole bean · 250 g'), findsOneWidget);

      // Add a second one: ground, 1 kg, no barcode.
      await tester.ensureVisible(find.byKey(const ValueKey('add-format')));
      await tester.tap(find.byKey(const ValueKey('add-format')));
      await _settle(tester);
      await tester.tap(find.descendant(
          of: find.byType(SegmentedButton<CoffeeForm>), matching: find.text('Ground')).last);
      await tester.enterText(find.byKey(const ValueKey('format-weight')), '1000');
      await tester.tap(find.byKey(const ValueKey('format-done')));
      await _settle(tester);
      expect(find.text('Ground · 1 kg'), findsOneWidget);
      expect(find.text('No barcode'), findsOneWidget);

      // A weight out of range is refused.
      await tester.tap(find.byKey(const ValueKey('format-row-1')));
      await _settle(tester);
      await tester.enterText(find.byKey(const ValueKey('format-weight')), '0');
      await tester.tap(find.byKey(const ValueKey('format-done')));
      await _settle(tester);
      expect(find.text('1 to 100000 g'), findsOneWidget);
      // With two formats, one can be removed.
      await tester.tap(find.byKey(const ValueKey('remove-format')));
      await _settle(tester);
      expect(find.text('Ground · 1 kg'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('add-format')));
      await _settle(tester);
      await tester.enterText(find.byKey(const ValueKey('format-barcode')), ' 5000000000017 ');
      await tester.tap(find.byKey(const ValueKey('format-done')));
      await _settle(tester);

      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = await tester.runAsync(() => repo.getCoffee(id));
      expect(saved!.packages.map((p) => (p.form, p.weightG, p.barcode)), [
        (CoffeeForm.wholeBean, 250, '8412345678901'),
        (CoffeeForm.wholeBean, null, '5000000000017'),
      ]);
    });

    testWidgets('the sheet groups formats and website under Information', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Two bags', packages: [
          CoffeePackage(weightG: 250, barcode: '8412345678901'),
          CoffeePackage(form: CoffeeForm.ground, weightG: 1000),
        ], productUrl: 'https://www.hola.coffee/kenya'));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('details-product-page')), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('Information', skipOffstage: false), findsNothing);
      expect(find.text('INFORMATION', skipOffstage: false), findsOneWidget);
      expect(find.text('Formats'), findsOneWidget);
      // The test font is wide: the formats go below their label.
      final formats = find.byKey(const ValueKey('details-formats'));
      for (final text in ['Whole bean', '250\u00a0g', 'Ground', '1\u00a0kg']) {
        expect(find.descendant(of: formats, matching: find.text(text)), findsOneWidget,
            reason: text);
      }
      expect(find.text('hola.coffee'), findsOneWidget);
      expect(find.text('Source', skipOffstage: false), findsNothing);
      expect(find.textContaining('8412345678901', skipOffstage: false), findsNothing);
    });

    testWidgets('limited edition and discontinued: off by default, saved when on',
        (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Kiambu'));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      final limited = find.byKey(const ValueKey('limited-edition'));
      expect(tester.widget<SwitchListTile>(limited).value, isFalse);
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('discontinued'))).value,
          isFalse);
      // Last in Basics, after the formats.
      expect(tester.getTopLeft(find.byKey(const ValueKey('add-format'))).dy,
          lessThan(tester.getTopLeft(limited).dy));
      await tester.ensureVisible(limited);
      await tester.tap(limited);
      await _settle(tester);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = await tester.runAsync(() => repo.getCoffee(id));
      expect(saved!.limitedEdition, isTrue);
      expect(saved.discontinued, isFalse);
    });

    testWidgets('Limited edition and Discontinued are chips, not rows of Information',
        (tester) async {
      late int both;
      await _pumpApp(tester, seed: (r) async {
        both = await r.saveCoffee(
            Coffee(roaster: 'Nomad', name: 'Both', limitedEdition: true, discontinued: true));
      });
      appRouter.go('/coffee/$both');
      await _settle(tester);
      expect(find.text('Limited edition'), findsOneWidget);
      expect(find.text('Discontinued'), findsOneWidget);
      final card = find.byKey(const ValueKey('details-card'));
      await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
      expect(find.descendant(of: card, matching: find.textContaining('Limited')), findsNothing);
      expect(find.descendant(of: card, matching: find.textContaining('Discontinued')), findsNothing);
    });

    testWidgets('description: written in its own last section and saved', (tester) async {
      late int id;
      final repo = await _pumpApp(
        tester,
        seed: (r) async {
          id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Kiambu'));
        },
      );
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      final field = find.byKey(const ValueKey('description'), skipOffstage: false);
      await tester.scrollUntilVisible(field, 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('From the roaster', skipOffstage: false), findsOneWidget);
      await tester.enterText(field, '  Bright and juicy.  ');
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = await tester.runAsync(() => repo.getCoffee(id));
      expect(saved!.description, 'Bright and juicy.');
    });

    testWidgets('From the roaster: only with text, three lines and Show more', (tester) async {
      late int plain;
      late int long;
      await _pumpApp(
        tester,
        seed: (r) async {
          plain = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Plain'));
          long = await r.saveCoffee(
            Coffee(
              roaster: 'Nomad',
              name: 'Long',
              roastLevel: RoastLevel.medium,
              description: List.filled(40, 'Sweet blackcurrant and grapefruit.').join(' '),
            ),
          );
        },
      );
      appRouter.go('/coffee/$plain');
      await _settle(tester);
      expect(find.text('FROM THE ROASTER', skipOffstage: false), findsNothing);
      expect(find.text('From the roaster', skipOffstage: false), findsNothing);

      appRouter.go('/coffee/$long');
      await _settle(tester);
      final more = find.byKey(const ValueKey('roaster-description-more'));
      await tester.scrollUntilVisible(more, 200, scrollable: find.byType(Scrollable).first);
      expect(tester.widget<Text>(find.byKey(const ValueKey('roaster-description'))).maxLines, 3);
      await tester.tap(more);
      await _settle(tester);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('roaster-description'))).maxLines,
        isNull,
      );
      expect(find.text('Show less'), findsOneWidget);
    });

    testWidgets('product link: only https, also when the field is off screen', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Kiambu'));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      final form = find.byType(Scrollable).first;
      final field = find.byKey(const ValueKey('product-link'));
      await tester.scrollUntilVisible(field, 300, scrollable: form);
      await tester.enterText(field, 'nomadcoffee.es/kiambu');
      await tester.tap(find.text('Save'));
      await _settle(tester);
      expect(find.text('Use a full link that starts with https://'), findsOneWidget);

      // Far from the field the message says which one is wrong.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.drag(form, const Offset(0, 6000));
      await _settle(tester);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      expect((await tester.runAsync(() => repo.getCoffee(id)))!.productUrl, isNull);

      await tester.scrollUntilVisible(field, 300, scrollable: form);
      await tester.enterText(field, ' https://nomadcoffee.es/kiambu ');
      await tester.tap(find.text('Save'));
      await _settle(tester);
      expect((await tester.runAsync(() => repo.getCoffee(id)))!.productUrl,
          'https://nomadcoffee.es/kiambu');
    });

    testWidgets('the website row of Information opens the whole link', (tester) async {
      late int plain;
      late int linked;
      final opened = <Uri>[];
      var works = true;
      await _pumpApp(tester, openLink: (link) async {
        opened.add(link);
        return works;
      }, seed: (r) async {
        plain = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Plain'));
        linked = await r.saveCoffee(
            Coffee(roaster: 'Nomad', name: 'Linked', productUrl: 'https://www.nomadcoffee.es/kiambu?size=250'));
      });
      appRouter.go('/coffee/$plain');
      await _settle(tester);
      expect(find.byKey(const ValueKey('details-product-page'), skipOffstage: false), findsNothing);

      appRouter.go('/coffee/$linked');
      await _settle(tester);
      final tile = find.byKey(const ValueKey('details-product-page'));
      await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('nomadcoffee.es'), findsOneWidget);
      await tester.tap(tile);
      await _settle(tester);
      expect(opened.single.toString(), 'https://www.nomadcoffee.es/kiambu?size=250');
      expect(find.text('Could not open the page'), findsNothing);

      works = false;
      await tester.tap(tile);
      await _settle(tester);
      expect(find.text('Could not open the page'), findsOneWidget);
    });

    testWidgets('decaf method: only with Decaf on, optional, dropped when off', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Colombia'));
      });
      Future<Coffee> save() async {
        await tester.tap(find.text('Save'));
        await _settle(tester);
        return (await tester.runAsync(() => repo.getCoffee(id)))!;
      }

      final method = find.byKey(const ValueKey('decaf-method'), skipOffstage: false);
      final decaf = find.descendant(
          of: find.ancestor(of: find.text('Decaf'), matching: find.byType(Labeled)),
          matching: find.byType(Switch));
      Future<void> open() async {
        appRouter.push('/coffee/$id/edit');
        await _settle(tester);
        await tester.scrollUntilVisible(find.text('Decaf'), 200,
            scrollable: find.byType(Scrollable).first);
        await tester.ensureVisible(decaf);
        await _settle(tester);
      }

      await open();
      expect(method, findsNothing);
      await tester.tap(decaf);
      await _settle(tester);
      await tester.ensureVisible(find.text('Swiss Water'));
      await tester.tap(find.text('Swiss Water'));
      await _settle(tester);
      expect((await save()).decafMethod, DecafMethod.swissWater);

      await open();
      await tester.tap(decaf);
      await _settle(tester);
      expect(method, findsNothing);
      final saved = await save();
      expect(saved.isDecaf, isFalse);
      expect(saved.decafMethod, isNull);
    });

    testWidgets('the Decaf tag says the method when there is one', (tester) async {
      final ids = <String, int>{};
      await _pumpApp(tester, seed: (r) async {
        for (final (tag, method) in [
          ('Decaf', null),
          ('Decaf ', DecafMethod.other),
          ('Decaf · Swiss Water', DecafMethod.swissWater),
        ]) {
          ids[tag] = await r.saveCoffee(
              Coffee(roaster: 'Nomad', name: 'Colombia', isDecaf: true, decafMethod: method));
        }
      });
      for (final MapEntry(key: tag, value: id) in ids.entries) {
        appRouter.go('/coffee/$id');
        await _settle(tester);
        expect(find.text(tag.trim()), findsOneWidget, reason: tag);
      }
    });

    testWidgets('washing station: field only when the coffee has one', (tester) async {
      late int withStation, without;
      final repo = await _pumpApp(tester, seed: (r) async {
        withStation = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Kayanza', origins: [
          Origin(countryCode: 'BI', washingStation: 'Butegana'),
        ]));
        without = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Huila', origins: [
          Origin(countryCode: 'CO', producer: 'El Paraíso'),
        ]));
      });
      final field = find.byKey(const ValueKey('washing-station'), skipOffstage: false);
      Future<void> open(int id) async {
        appRouter.push('/coffee/$id/edit');
        await _settle(tester);
        await tester.scrollUntilVisible(find.text('Producer / farm'), 200,
            scrollable: find.byType(Scrollable).first);
        await _settle(tester);
      }

      await open(without);
      expect(field, findsNothing);
      await tester.tap(find.byIcon(Icons.close));
      await _settle(tester);

      await open(withStation);
      await tester.ensureVisible(field);
      await tester.enterText(field, '');
      await _settle(tester);
      expect(field, findsOneWidget, reason: 'stays while editing');
      await tester.enterText(field, ' Mutanga ');
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = (await tester.runAsync(() => repo.getCoffee(withStation)))!;
      expect(saved.origins.single.washingStation, 'Mutanga');
    });

    testWidgets('the sheet shows the washing station only when there is one', (tester) async {
      late int single, none, blend;
      await _pumpApp(tester, seed: (r) async {
        single = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Kayanza', origins: [
          Origin(countryCode: 'BI', washingStation: 'Butegana'),
        ]));
        none = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Huila', origins: [Origin(countryCode: 'CO')]));
        blend = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Mix', composition: Composition.blend, origins: [
          Origin(countryCode: 'BI', washingStation: 'Mutanga'),
          Origin(countryCode: 'CO'),
        ]));
      });
      final card = find.byKey(const ValueKey('spec-Washing station'), skipOffstage: false);
      Future<void> open(int id) async {
        appRouter.go('/coffee/$id');
        await _settle(tester);
      }

      await open(single);
      expect(find.descendant(of: card, matching: find.text('Butegana', skipOffstage: false)),
          findsOneWidget);
      await open(none);
      expect(find.byKey(const ValueKey('spec-Origin'), skipOffstage: false), findsOneWidget);
      expect(card, findsNothing);
      await open(blend);
      expect(card, findsNothing);
      expect(find.text('Mutanga', skipOffstage: false), findsOneWidget);
    });

    testWidgets('varieties: chips, and text not yet a chip is saved too', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Huila', origins: [
          Origin(countryCode: 'CO', varieties: ['Caturra', 'Castillo']),
        ]));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      final input = find.byKey(const ValueKey('variety-input'), skipOffstage: false);
      await tester.scrollUntilVisible(find.text('Variety'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(input);
      await _settle(tester);
      await tester.tap(find.byTooltip('Remove Caturra'));
      await tester.enterText(input, 'Tabi');
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
      expect(saved.origins.single.varieties, ['Castillo', 'Tabi']);
    });

    Finder fieldWith(String text) =>
        find.byWidgetPredicate((w) => w is TextField && w.controller?.text == text);
    Finder componentRow(String text) => find.descendant(
        of: find.byType(OriginComponentRow), matching: find.textContaining(text));

    testWidgets('a single origin shows its farm fields directly', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Solo', origins: [
          Origin(countryCode: 'CO', region: 'Huila', producer: 'El Paraíso'),
        ]));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      expect(fieldWith('Huila'), findsOneWidget);
      expect(fieldWith('El Paraíso'), findsOneWidget);
      // The process belongs to the origin, under Composition.
      expect(find.text('Process'), findsOneWidget);
      expect(find.text('Share of the blend'), findsNothing);
      expect(find.text('Add component'), findsNothing);
      // Shared info comes first, the origin after it.
      expect(tester.getTopLeft(find.text('In the cup')).dy,
          lessThan(tester.getTopLeft(find.text('Composition')).dy));
      // Same order as the coffee sheet: origin, then the roast, which
      // starts with what it is for.
      await tester.scrollUntilVisible(find.text('Roast level'), 200,
          scrollable: find.byType(Scrollable).first);
      double top(String text) =>
          tester.getTopLeft(find.text(text, skipOffstage: false)).dy;
      expect(top('Composition'), lessThan(top('Use & roast')));
      expect(top('Use & roast'), lessThan(top('Recommended for')));
      expect(top('Recommended for'), lessThan(top('Roast level')));
    });

    testWidgets('a blend lists its components; each opens to edit its own details',
        (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Duo', composition: Composition.blend, origins: [
          Origin(countryCode: 'BR', region: 'Cerrado', producer: 'Veloso',
              process: ProcessMethod.natural, percent: 60),
          Origin(countryCode: 'CO', region: 'Huila', producer: 'El Paraíso', percent: 40),
        ]));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);

      // One compact row per component, nothing editable until opened.
      expect(componentRow('Cerrado'), findsOneWidget);
      expect(find.text('Natural · Veloso'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
      expect(fieldWith('El Paraíso'), findsNothing);
      expect(find.text('Add component'), findsOneWidget);

      await tester.ensureVisible(componentRow('Huila'));
      await tester.pumpAndSettle();
      await tester.tap(componentRow('Huila'));
      await _settle(tester);
      expect(find.text('Blend component'), findsOneWidget);
      await tester.enterText(fieldWith('El Paraíso'), 'La Esperanza');
      await tester.tap(find.descendant(
          of: find.byType(BottomSheet), matching: find.text('Washed')));
      await _settle(tester);
      await tester.tap(find.text('Done'));
      await _settle(tester);
      expect(find.text('Washed · La Esperanza'), findsOneWidget);

      await tester.tap(find.text('Save'));
      await _settle(tester);

      final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
      expect(saved.origins.map((o) => o.producer), ['Veloso', 'La Esperanza']);
      expect(saved.origins.map((o) => o.process),
          [ProcessMethod.natural, ProcessMethod.washed]);
      expect(saved.origins.map((o) => o.percent), [60, 40]);
    });

    testWidgets('removing a component from its sheet takes it off the blend', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Trio', composition: Composition.blend, origins: [
          Origin(countryCode: 'BR'),
          Origin(countryCode: 'CO'),
        ]));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      await tester.ensureVisible(componentRow('Colombia'));
      await tester.pumpAndSettle();
      await tester.tap(componentRow('Colombia'));
      await _settle(tester);
      await tester.tap(find.text('Remove component'));
      await _settle(tester);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
      expect(saved.origins.map((o) => o.countryCode), ['BR']);
      expect(saved.composition, Composition.blend);
    });

    testWidgets('the Roast section saves what it is for and the level', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Chelchele'));
      });
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
      for (final tile in [find.text('Filter'), find.text('Light')]) {
        await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await _settle(tester);
      }
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = (await tester.runAsync(() => repo.getCoffee(id)))!;
      expect(saved.bestFor, {BrewTarget.filter});
      expect(saved.roastLevel, RoastLevel.light);
    });

    Future<void> openEdit(WidgetTester tester, int id) async {
      appRouter.push('/coffee/$id/edit');
      await _settle(tester);
    }

    Future<void> tapVisible(WidgetTester tester, Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await _settle(tester);
    }

    Future<void> chooseCountry(WidgetTester tester, String name) async {
      await tester.enterText(find.widgetWithText(TextField, 'Search country'), name);
      await _settle(tester);
      await tester.tap(find
          .descendant(of: find.byType(ListTile), matching: find.text(name))
          .last);
      await _settle(tester);
    }

    Future<Coffee> reload(WidgetTester tester, CoffeeRepository repo, int id) async =>
        (await tester.runAsync(() => repo.getCoffee(id)))!;

    testWidgets('farm and process typed before choosing a country go to that origin',
        (tester) async {
      final repo = await _pumpApp(tester, location: '/add');
      await tester.enterText(find.byType(TextFormField).first, 'Huila lot');
      await tester.enterText(find.byType(TextFormField).at(1), 'Nomad');
      await tester.enterText(find.widgetWithText(TextField, 'Finca El Paraíso'), 'La Palma');
      await tapVisible(tester, find.text('Natural'));
      await tapVisible(tester, find.text('Choose a country'));
      await chooseCountry(tester, 'Colombia');
      // Still the same values, now under the country.
      expect(fieldWith('La Palma'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await _settle(tester);

      final saved = (await tester.runAsync(() => repo.search(const CoffeeFilter())))!
          .single
          .coffee;
      expect(saved.origins.single.countryCode, 'CO');
      expect(saved.origins.single.producer, 'La Palma');
      expect(saved.origins.single.process, ProcessMethod.natural);
    });

    testWidgets('removing the only origin keeps its details on a component without a country',
        (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Solo', origins: [
          Origin(countryCode: 'CO', producer: 'El Paraíso', process: ProcessMethod.washed),
        ]));
      });
      await openEdit(tester, id);
      await tapVisible(tester, find.text('Remove'));
      expect(find.text('Choose a country'), findsOneWidget);
      expect(fieldWith('El Paraíso'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await _settle(tester);

      final saved = await reload(tester, repo, id);
      final o = saved.origins.single;
      expect(o.countryCode, isNull);
      expect(o.producer, 'El Paraíso');
      expect(o.process, ProcessMethod.washed);

      // Opened again, the details are still on the form.
      await openEdit(tester, id);
      expect(find.text('Choose a country'), findsOneWidget);
      expect(fieldWith('El Paraíso'), findsOneWidget);
    });

    testWidgets('changing only the process asks before leaving', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Solo', origins: [Origin(countryCode: 'CO')]));
      });
      await openEdit(tester, id);
      await tapVisible(tester, find.text('Honey'));
      await tester.tap(find.byTooltip('Cancel'));
      await _settle(tester);
      expect(find.text('Discard changes?'), findsOneWidget);
    });

    testWidgets('adding a component asks for its country and opens its details',
        (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(
            roaster: 'Nomad',
            name: 'Duo', composition: Composition.blend, origins: [Origin(countryCode: 'BR')]));
      });
      await openEdit(tester, id);
      await tapVisible(tester, find.text('Add component'));
      await chooseCountry(tester, 'Ethiopia');
      expect(find.text('Blend component'), findsOneWidget);
      await tester.enterText(
          find.descendant(
              of: find.byType(BottomSheet),
              matching: find.widgetWithText(TextField, 'Finca El Paraíso')),
          'Hambela');
      await tester.tap(find.text('Done'));
      await _settle(tester);
      expect(componentRow('Ethiopia'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await _settle(tester);

      final saved = await reload(tester, repo, id);
      expect(saved.origins.map((o) => o.countryCode), ['BR', 'ET']);
      expect(saved.origins.last.producer, 'Hambela');
    });

    testWidgets('single origin can only be chosen with one component or none', (tester) async {
      late int duo, one;
      await _pumpApp(tester, seed: (r) async {
        duo = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Duo', composition: Composition.blend, origins: [
          Origin(countryCode: 'BR'),
          Origin(countryCode: 'CO'),
        ]));
        one = await r.saveCoffee(Coffee(
            roaster: 'Nomad',
            name: 'One', composition: Composition.blend, origins: [Origin(countryCode: 'BR')]));
      });
      bool singleEnabled() => tester
          .widget<SegmentedButton<Composition>>(find.byType(SegmentedButton<Composition>))
          .segments
          .firstWhere((s) => s.value == Composition.singleOrigin)
          .enabled;

      await openEdit(tester, duo);
      expect(singleEnabled(), isFalse);
      appRouter.pop();
      await _settle(tester);
      await openEdit(tester, one);
      expect(singleEnabled(), isTrue);
    });

    testWidgets('shares that do not add up to 100 are flagged', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Duo', composition: Composition.blend, origins: [
          Origin(countryCode: 'BR', percent: 60),
          Origin(countryCode: 'CO', percent: 30),
        ]));
      });
      await openEdit(tester, id);
      expect(find.text('Shares add up to 90% (not 100%).'), findsOneWidget);

      await tapVisible(tester, componentRow('Colombia'));
      await tester.enterText(fieldWith('30'), '40');
      await tester.tap(find.text('Done'));
      await _settle(tester);
      expect(find.textContaining('Shares add up to'), findsNothing);
    });

    testWidgets('a one-component blend keeps its share; single origin drops it',
        (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(roaster: 'Nomad', name: 'Part', composition: Composition.blend, origins: [
          Origin(countryCode: 'BR', percent: 60),
        ]));
      });
      await openEdit(tester, id);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      expect((await reload(tester, repo, id)).origins.single.percent, 60);

      await openEdit(tester, id);
      await tapVisible(tester, find.text('Single origin'));
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = await reload(tester, repo, id);
      expect(saved.composition, Composition.singleOrigin);
      expect(saved.origins.single.percent, isNull);
    });

    testWidgets('the notes sheet keeps Done in its header, above the keyboard', (tester) async {
      await _pumpApp(tester, location: '/add');
      await tester.ensureVisible(find.text('Add notes'));
      await _settle(tester);
      await tester.tap(find.text('Add notes'));
      await _settle(tester);

      final sheet = find.byType(BottomSheet);
      final field = find.descendant(of: sheet, matching: find.byType(TextField));
      final done = find.descendant(of: sheet, matching: find.text('Done'));
      expect(done, findsOneWidget);
      expect(tester.getBottomLeft(done).dy, lessThan(tester.getTopLeft(field).dy));

      // Enter adds the note and leaves the field focused for the next one.
      await tester.enterText(field, 'Bergamot');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect(find.descendant(of: sheet, matching: find.text('Done (1)')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Bergamot')), findsWidgets);

      await tester.tap(find.descendant(of: sheet, matching: find.text('Done (1)')));
      await _settle(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Bergamot'), findsOneWidget);
    });
  });

  group('detail', () {
    testWidgets('shows a coffee and handles a missing one', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async => id = await r.saveCoffee(Coffee(name: 'Solo')));
      appRouter.go('/coffee/$id');
      await _settle(tester);
      expect(find.text('Solo'), findsWidgets);
      expect(find.text('No bag logged yet.'), findsOneWidget);

      appRouter.go('/coffee/999999');
      await _settle(tester);
      expect(find.text('Coffee not found'), findsOneWidget);
    });

    testWidgets('buttons over the photo have a backing so they show on any photo',
        (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async => id = await r.saveCoffee(Coffee(name: 'Burundi')));
      appRouter.go('/');
      await _settle(tester);
      appRouter.push('/coffee/$id');
      await _settle(tester);

      final scheme = Theme.of(tester.element(find.text('Burundi').first)).colorScheme;
      final backing = scheme.surface.withValues(alpha: 0.8);
      Color? fill(Finder button) => tester
          .widget<Material>(find.descendant(of: button, matching: find.byType(Material)).first)
          .color;

      expect(fill(find.widgetWithIcon(IconButton, Icons.edit_outlined)), backing);
      expect(fill(find.widgetWithIcon(IconButton, Icons.favorite_border)), backing);
      expect(fill(find.byType(BackButton)), backing);
    });

    testWidgets('a blend shows each component with its own process', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Duo', composition: Composition.blend, origins: [
          Origin(countryCode: 'BR', region: 'Cerrado', producer: 'Veloso',
              process: ProcessMethod.natural, percent: 60),
          Origin(countryCode: 'CO', region: 'Huila', process: ProcessMethod.washed, percent: 40),
        ]));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      expect(find.textContaining('Cerrado'), findsOneWidget);
      // Once in the chips at the top and once on its component.
      expect(find.text('Natural'), findsNWidgets(2));
      expect(find.text('Washed'), findsNWidgets(2));
      expect(find.text('Veloso'), findsOneWidget);
      expect(find.text('60%'), findsOneWidget);
      // No single spec card mixing the components.
      expect(find.text('PROCESS'), findsNothing);
    });

    testWidgets('a single origin shows its process in the spec grid', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Solo', origins: [
          Origin(countryCode: 'ET', region: 'Guji', process: ProcessMethod.honey),
        ]));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      expect(find.text('PROCESS'), findsOneWidget);
      expect(find.text('Honey'), findsNWidgets(2));
      expect(find.text('Guji'), findsOneWidget);
    });

    testWidgets('spec cards keep their own height and pack into two columns', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Chiapas', arabicaPercent: 100, origins: [
          Origin(
            countryCode: 'MX',
            region: 'Chiapas (Sierra Madre)',
            altitudeMin: 1400,
            process: ProcessMethod.washed,
            varieties: ['Bourbon', 'Typica', 'Caturra'],
            producer: 'Comunidades La Soledad y Aguas Calientes (EthicHub)',
          ),
        ]));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      Rect box(String label) => tester.getRect(find.byKey(ValueKey('spec-$label')));
      // Each card is as tall as its own text: no stretching to a neighbour.
      expect(box('Origin').height, lessThan(box('Region').height));
      expect(box('Variety').height, lessThan(box('Producer').height));
      // Two columns of equal width, 12 px apart, starting on the same line.
      expect(box('Origin').top, box('Region').top);
      expect(box('Origin').width, box('Region').width);
      expect(box('Region').left - box('Origin').right, 12);
      // Every card sits 12 px under the one above it in its column, with
      // the next card going to whichever column is shorter.
      final left = [for (final l in ['Origin', 'Altitude', 'Variety']) box(l)];
      final right = [for (final l in ['Region', 'Process', 'Producer']) box(l)];
      for (final column in [left, right]) {
        for (var i = 1; i < column.length; i++) {
          expect(column[i].left, column[0].left);
          expect(column[i].top - column[i - 1].bottom, 12);
        }
      }
      // The Arabica share is a chip at the top now, not an origin card.
      expect(find.byKey(const ValueKey('spec-Arabica')), findsNothing);
      expect(find.text('100% Arabica'), findsOneWidget);
    });

    testWidgets('chips keep only what tells one coffee from another', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(
          name: 'Chelchele',
          isSpecialty: true,
          scaScore: 88.25,
          species: Species.arabica,
          arabicaPercent: 100,
          isDecaf: true,
          wouldBuyAgain: true,
          origins: [Origin(countryCode: 'ET')],
        ));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      for (final chip in ['100% Arabica', 'Decaf', 'Would buy again']) {
        expect(find.text(chip), findsOneWidget, reason: chip);
      }
      // The score says the grade; the form is told on its formats row.
      expect(find.text('SCA 88.25'), findsOneWidget);
      expect(find.widgetWithText(CoffeeTag, 'Specialty'), findsNothing);
      expect(find.text('Single origin'), findsNothing);
      expect(find.text('Specialty · Single origin'), findsNothing);
      expect(find.text('Whole bean'), findsOneWidget);
      expect(find.text('Formats'), findsOneWidget);
      expect(find.text('Blend'), findsNothing);
    });

    testWidgets('a blend with robusta shows its arabica share and a Blend chip',
        (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(
          name: 'Crema Bar',
          species: Species.arabicaRobusta,
          arabicaPercent: 70,
          composition: Composition.blend,
          origins: [
            Origin(countryCode: 'BR', percent: 70),
            Origin(countryCode: 'VN', percent: 30),
          ],
        ));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      expect(find.text('70% Arabica'), findsOneWidget);
      expect(find.text('Blend'), findsOneWidget);
      expect(find.textContaining('Commercial'), findsNothing);
    });

    /// The texts of the chips at the top of the sheet, in order.
    Future<List<String>> chipsOf(WidgetTester tester, Coffee coffee) async {
      late int id;
      await _pumpApp(tester, seed: (r) async => id = await r.saveCoffee(coffee));
      appRouter.go('/coffee/$id');
      await _settle(tester);
      return [for (final t in tester.widgetList<CoffeeTag>(find.byType(CoffeeTag))) t.text];
    }

    testWidgets('a specialty coffee without a score: Specialty, then the process',
        (tester) async {
      expect(
          await chipsOf(
              tester,
              Coffee(name: 'Triunfo', isSpecialty: true, origins: [
                Origin(countryCode: 'BR', process: ProcessMethod.natural),
              ])),
          ['Specialty', 'Natural']);
    });

    testWidgets('a coffee with nothing to tell has no chips', (tester) async {
      expect(await chipsOf(tester, Coffee(name: 'Plain', species: Species.other)), isEmpty);
      expect(find.textContaining('Commercial'), findsNothing);
    });

    testWidgets('a blend has a chip per process, none for "other"', (tester) async {
      expect(
          await chipsOf(
              tester,
              Coffee(name: 'Mix', composition: Composition.blend, origins: [
                Origin(countryCode: 'BR', process: ProcessMethod.natural),
                Origin(countryCode: 'CO', process: ProcessMethod.washed),
                Origin(countryCode: 'PE', process: ProcessMethod.other),
              ])),
          ['Natural', 'Washed', 'Blend']);
    });

    testWidgets('Ground only when every format is ground', (tester) async {
      expect(
          await chipsOf(tester,
              Coffee(name: 'Fine', packages: [CoffeePackage(form: CoffeeForm.ground)])),
          ['Ground']);
    });

    testWidgets('no Ground chip when it is also sold whole', (tester) async {
      expect(
          await chipsOf(
              tester,
              Coffee(name: 'Both', packages: [
                CoffeePackage(),
                CoffeePackage(form: CoffeeForm.ground),
              ])),
          isEmpty);
    });

    testWidgets('origin, then what it is for, then the roast level', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(
          name: 'Crema',
          roastLevel: RoastLevel.mediumDark,
          bestFor: {BrewTarget.espresso, BrewTarget.milk, BrewTarget.moka},
          origins: [Origin(countryCode: 'BR', process: ProcessMethod.natural)],
        ));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      double top(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(top('ORIGIN & PROCESS'), lessThan(top('RECOMMENDED FOR')));
      expect(top('RECOMMENDED FOR'), lessThan(top('ROAST')));
      expect(top('ROAST'), lessThan(top('MY TASTING')));
      // Every use shows as a tile, espresso included: nothing is folded
      // into a roast headline.
      for (final use in ['Espresso', 'Milk drinks', 'Moka pot']) {
        expect(find.text(use), findsOneWidget, reason: use);
      }
      expect(find.text('Espresso roast'), findsNothing);
      expect(find.byType(RoastBar), findsOneWidget);
    });

    testWidgets('no roast data hides both sections', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async => id = await r.saveCoffee(Coffee(name: 'Solo')));
      appRouter.go('/coffee/$id');
      await _settle(tester);
      expect(find.text('ROAST'), findsNothing);
      expect(find.text('RECOMMENDED FOR'), findsNothing);
      expect(find.byType(RoastBar), findsNothing);
    });

    testWidgets('each section shows on its own', (tester) async {
      late int a, b;
      await _pumpApp(tester, seed: (r) async {
        a = await r.saveCoffee(Coffee(name: 'Level only', roastLevel: RoastLevel.dark));
        b = await r.saveCoffee(Coffee(name: 'Use only', bestFor: {BrewTarget.filter}));
      });
      appRouter.go('/coffee/$a');
      await _settle(tester);
      expect(find.text('ROAST'), findsOneWidget);
      expect(find.text('RECOMMENDED FOR'), findsNothing);

      appRouter.go('/coffee/$b');
      await _settle(tester);
      expect(find.text('ROAST'), findsNothing);
      expect(find.text('RECOMMENDED FOR'), findsOneWidget);
      expect(find.text('Filter'), findsOneWidget);
    });

    group('my tasting', () {
      Finder editButton() => find.text('Edit');

      Future<int> open(WidgetTester tester, Coffee coffee) async {
        late int id;
        await _pumpApp(tester, seed: (r) async => id = await r.saveCoffee(coffee));
        appRouter.go('/coffee/$id');
        await _settle(tester);
        return id;
      }

      testWidgets('not tasted: stars to rate and Add tasting notes', (tester) async {
        await open(tester, Coffee(name: 'Solo'));
        expect(find.text('How did you find it?'), findsOneWidget);
        expect(find.text('Add tasting notes'), findsOneWidget);
        expect(editButton(), findsNothing);
      });

      testWidgets('stars alone keep Add tasting notes and stay editable', (tester) async {
        final id = await open(tester, Coffee(name: 'Solo', rating: 4));
        expect(find.text('Add tasting notes'), findsOneWidget);
        expect(editButton(), findsNothing);
        final input = tester.widget<RatingInput>(find.byType(RatingInput));
        expect(input.value, 4);
        // Changing the stars saves at once, and the button stays.
        input.onChanged(3);
        await _settle(tester);
        final repo = ProviderScope.containerOf(tester.element(find.byType(RatingInput)))
            .read(repositoryProvider);
        expect((await tester.runAsync(() => repo.getCoffee(id)))!.rating, 3);
        expect(find.text('Add tasting notes'), findsOneWidget);
      });

      testWidgets('would-buy-again alone no longer leaves an empty card', (tester) async {
        await open(tester, Coffee(name: 'Solo', wouldBuyAgain: true));
        expect(find.text('Would buy again'), findsOneWidget); // the chip
        expect(find.text('How did you find it?'), findsOneWidget);
        expect(find.text('Add tasting notes'), findsOneWidget);
        expect(editButton(), findsNothing);
      });

      testWidgets('with notes, the card shows them and Edit replaces the button',
          (tester) async {
        await open(tester, Coffee(name: 'Solo', rating: 4.5, acidity: 4,
            personalNotes: 'Very fruity'));
        expect(find.text('Very fruity'), findsOneWidget);
        expect(find.text('4.5'), findsOneWidget);
        expect(find.text('Add tasting notes'), findsNothing);
        expect(editButton(), findsOneWidget);
      });
    });

    testWidgets('a new bag starts from the last one and saves with quick picks', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri', roaster: 'Nomad'));
        await r.savePurchase(Purchase(
            coffeeId: id, price: 14, currency: 'EUR', weightG: 250, shop: 'Nomad Shop',
            date: DateTime(2025)));
      });
      appRouter.go('/coffee/$id?purchase=1');
      await _settle(tester);

      expect(find.text('New bag'), findsOneWidget);
      expect(find.text('Filled in from your last bag'), findsOneWidget);
      expect(find.text('€56.00 / kg'), findsOneWidget);
      // Opened, finished and notes are folded away for a new bag.
      expect(find.text('Opened on'), findsNothing);

      await tester.tap(find.widgetWithText(ChoiceChip, '500 g'));
      await tester.tap(find.widgetWithText(ChoiceChip, '3 days ago'));
      await _settle(tester);
      expect(find.text('€28.00 / kg'), findsOneWidget);
      expect(find.textContaining('Best until'), findsOneWidget);

      await tester.tap(find.text('Save bag'));
      await _settle(tester);
      final bags = (await tester.runAsync(() => repo.getDetail(id)))!.purchases;
      expect(bags, hasLength(2));
      final bag = bags.first;
      expect(bag.weightG, 500);
      expect(bag.price, 14);
      expect(bag.shop, 'Nomad Shop');
      expect(DateTime.now().difference(bag.roastDate!).inDays, 3);
    });

    testWidgets('a bag can only be finished once it has been opened', (tester) async {
      late int id;
      await _pumpApp(tester,
          seed: (r) async => id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri')));
      appRouter.go('/coffee/$id?purchase=1');
      await _settle(tester);

      await tester.tap(find.text('More details'));
      await _settle(tester);
      expect(find.text('Opened on'), findsOneWidget);
      expect(find.text('Finished on'), findsNothing);
      final opened = find.ancestor(of: find.text('Opened on'), matching: find.byType(Column)).first;
      // Bought today: it can't have been opened yesterday.
      expect(find.descendant(of: opened, matching: find.widgetWithText(ChoiceChip, 'Yesterday')),
          findsNothing);
      await tester.tap(find.descendant(of: opened, matching: find.widgetWithText(ChoiceChip, 'Today')));
      await _settle(tester);
      expect(find.text('Finished on'), findsOneWidget);

      // Back to "not opened" also clears and hides "finished".
      await tester.tap(find.descendant(of: opened, matching: find.widgetWithText(ChoiceChip, 'Not yet')).first);
      await _settle(tester);
      expect(find.text('Finished on'), findsNothing);
    });

    testWidgets('This bag: open it first, then mark it as finished', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri'));
        await r.savePurchase(Purchase(coffeeId: id, date: DateTime(2026, 11, 1)));
        await r.savePurchase(Purchase(coffeeId: id, date: DateTime(2026, 11, 2)));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);

      Future<void> tapButton(String label) async {
        await tester.scrollUntilVisible(find.text(label), 200,
            scrollable: find.byType(Scrollable).first);
        await tester.tap(find.text(label));
        await _settle(tester);
      }

      expect(find.text('1 more unopened'), findsOneWidget);
      expect(find.text('Unopened'), findsOneWidget);
      // No roast date: the stage bar is there, grey, with the way to add it.
      expect(find.byKey(const ValueKey('stage-bar')), findsOneWidget);
      expect(find.text('Add roast date'), findsOneWidget);
      expect(find.text('Mark as finished'), findsNothing);
      await tapButton('Open this bag');
      expect(find.text('Bag opened'), findsOneWidget);
      expect(find.text('Open this bag'), findsNothing);
      expect(find.textContaining('Opened '), findsOneWidget);

      await tapButton('Mark as finished');
      // The other bag is next: still sealed, so it offers to open it.
      expect(find.text('Open this bag'), findsOneWidget);
      expect(find.text('1 more unopened'), findsNothing);
    });

    testWidgets('the pencil on This bag edits the bag shown', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri'));
        await r.savePurchase(Purchase(coffeeId: id, date: DateTime(2026, 11, 1)));
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);

      final pencil = find.byTooltip('Edit bag');
      await tester.scrollUntilVisible(pencil, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(pencil);
      await _settle(tester);
      expect(find.text('Edit bag'), findsOneWidget); // the sheet's title
    });

    testWidgets('no pencil on This bag before any bag is logged', (tester) async {
      late int id;
      await _pumpApp(tester,
          seed: (r) async => id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri')));
      appRouter.go('/coffee/$id');
      await _settle(tester);
      expect(find.byTooltip('Edit bag'), findsNothing);
    });
  });

  group('wishlist', () {
    // The message slides in (after any previous one slides out) before Undo
    // can be tapped.
    Future<void> tapUndo(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.tap(find.text('Undo'));
      await _settle(tester);
    }

    Future<void> dismissMessages(WidgetTester tester) async {
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    testWidgets('the Wishlist is a tab of its own; empty, it leads to the library',
        (tester) async {
      await _pumpApp(tester, seed: _seedTwo);
      // Coffees keeps two shelves.
      expect(find.byType(SegmentedButton<ShelfView>), findsOneWidget);
      expect(find.text('At home'), findsOneWidget);
      expect(find.text('Library'), findsOneWidget);

      await tester.tap(find.text('Wishlist'));
      await _settle(tester);
      expect(find.byType(SegmentedButton<ShelfView>), findsNothing);
      expect(find.text('Nothing on your Wishlist yet'), findsOneWidget);
      // Nothing is created on the Wishlist, so there is no "Add coffee".
      expect(find.text('Add coffee'), findsNothing);

      await tester.tap(find.text('Open library'));
      await _settle(tester);
      expect(find.byType(CoffeeCard), findsNWidgets(2));
      expect(find.text('Add coffee'), findsOneWidget);
    });

    testWidgets('a library card shows the rating as one star and its number',
        (tester) async {
      await _pumpApp(tester, seed: (r) async {
        await r.saveCoffee(Coffee(name: 'Kenya Nyeri', rating: 4.5, scaScore: 86.25));
        await r.saveCoffee(Coffee(name: 'Brasil'));
      });
      await tester.tap(find.text('Library'));
      await _settle(tester);
      expect(find.byType(CoffeeCard), findsNWidgets(2));
      // A coffee without a rating shows nothing.
      expect(find.byType(RatingNumber), findsOneWidget);
      expect(find.text('4.5'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('4.5 of 5 stars')), findsOneWidget);
      expect(find.byType(RatingStars), findsNothing);
      // It still fits beside a long SCA score on a small phone.
      await tester.binding.setSurfaceSize(const Size(360, 700));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('the two shelves fit on a small phone', (tester) async {
      await _pumpApp(tester, seed: _seedTwo);
      await tester.binding.setSurfaceSize(const Size(360, 700));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Library'), findsOneWidget);
    });

    testWidgets('the bookmark on a coffee puts it on the Wishlist, and takes it off',
        (tester) async {
      late int id;
      await _pumpApp(tester,
          seed: (r) async => id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri')));
      appRouter.go('/coffee/$id');
      await _settle(tester);

      await tester.tap(find.byTooltip('Add to Wishlist'));
      await _settle(tester);
      expect(find.text('Added to Wishlist'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
      expect(find.byTooltip('Remove from Wishlist'), findsOneWidget);

      await tester.tap(find.byTooltip('Remove from Wishlist'));
      await _settle(tester);
      expect(find.byTooltip('Add to Wishlist'), findsOneWidget);
      await tapUndo(tester);
      expect(find.byTooltip('Remove from Wishlist'), findsOneWidget);
      await dismissMessages(tester);
    });

    testWidgets('View on "Added to Wishlist" opens the Wishlist tab', (tester) async {
      late int id;
      await _pumpApp(tester,
          seed: (r) async => id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri')));
      appRouter.push('/coffee/$id');
      await _settle(tester);
      await tester.tap(find.byTooltip('Add to Wishlist'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.tap(find.text('View'));
      await _settle(tester);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Wishlist'), findsOneWidget);
      expect(find.text('Kenya Nyeri').hitTestable(), findsOneWidget);
      await dismissMessages(tester);
    });

    testWidgets('a wishlisted coffee opens a read-only sheet', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(
          name: 'Kenya Nyeri',
          roaster: 'Nomad',
          rating: 4.5,
          packages: [CoffeePackage(barcode: '8412345678905')],
          roasterNotes: ['Blackcurrant'],
          origins: [Origin(countryCode: 'KE', region: 'Nyeri')],
        ));
        await r.addToWishlist(id);
      });
      await tester.tap(find.text('Wishlist'));
      await _settle(tester);
      expect(find.text('Kenya Nyeri'), findsOneWidget);
      expect(find.text('1 coffee'), findsOneWidget);
      // The card shows the bag, not my rating.
      expect(find.byType(RatingNumber), findsNothing);
      await tester.tap(find.text('Kenya Nyeri'));
      await _settle(tester);

      // Only what is on the bag.
      expect(find.text('NOMAD'), findsWidgets);
      expect(find.text('Blackcurrant'), findsWidgets);
      expect(find.text('I bought it'), findsOneWidget);
      // Nothing to edit, and none of the personal parts.
      for (final tooltip in ['Edit', 'Add to favourites', 'Edit bag', 'Add to Wishlist']) {
        expect(find.byTooltip(tooltip), findsNothing, reason: tooltip);
      }
      for (final text in ['This bag', 'My tasting', 'How I brew it', 'Purchases',
          'No bag logged yet.', 'Log a bag']) {
        expect(find.text(text), findsNothing, reason: text);
      }
      final scroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Formats'), 200, scrollable: scroll);
      expect(find.text('Formats'), findsOneWidget);
      expect(find.textContaining('8412345678905', skipOffstage: false), findsNothing);
      expect(find.text('Open in my library'), findsNothing);
    });

    testWidgets('I bought it logs the bag and opens the library sheet', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri'));
        await r.addToWishlist(id);
      });
      await tester.tap(find.text('Wishlist'));
      await _settle(tester);
      await tester.tap(find.text('Kenya Nyeri'));
      await _settle(tester);

      await tester.tap(find.text('I bought it'));
      await _settle(tester);
      await tester.tap(find.text('Save bag'));
      await _settle(tester);

      // The library sheet, with the bag, and the coffee off the list.
      expect(find.byTooltip('Edit'), findsOneWidget);
      expect(find.byTooltip('Add to Wishlist'), findsOneWidget);
      expect(find.text('Removed from Wishlist'), findsOneWidget);
      await dismissMessages(tester);
    });

    testWidgets('closing the bag form without saving stays on the Wishlist sheet',
        (tester) async {
      await _pumpApp(tester, seed: (r) async {
        await r.addToWishlist(await r.saveCoffee(Coffee(name: 'Kenya Nyeri')));
      });
      await tester.tap(find.text('Wishlist'));
      await _settle(tester);
      await tester.tap(find.text('Kenya Nyeri'));
      await _settle(tester);
      await tester.tap(find.text('I bought it'));
      await _settle(tester);
      await tester.tap(find.byTooltip('Cancel'));
      await _settle(tester);
      expect(find.text('I bought it'), findsOneWidget);
      expect(find.byTooltip('Remove from Wishlist'), findsOneWidget);
    });

    testWidgets('cards tag coffees at home or bought before, and sort', (tester) async {
      await _pumpApp(tester, seed: (r) async {
        final home = await r.saveCoffee(Coffee(name: 'Alpha', roaster: 'Zeta'));
        await r.savePurchase(Purchase(coffeeId: home));
        final before = await r.saveCoffee(Coffee(name: 'Beta', roaster: 'Yota'));
        await r.savePurchase(Purchase(
            coffeeId: before, date: DateTime(2026, 6), finishedDate: DateTime(2026, 7)));
        final never = await r.saveCoffee(Coffee(name: 'Gamma', roaster: 'Xeno'));
        await r.addToWishlist(home, addedAt: DateTime(2026, 1, 1));
        await r.addToWishlist(before, addedAt: DateTime(2026, 1, 2));
        await r.addToWishlist(never, addedAt: DateTime(2026, 1, 3));
      });
      await tester.tap(find.text('Wishlist'));
      await _settle(tester);
      expect(find.text('At home'), findsWidgets); // the segment and the tag
      expect(find.text('Bought before'), findsOneWidget);
      expect(find.byKey(const ValueKey('wishlist-badge')), findsNWidgets(2));

      double y(String name) => tester.getTopLeft(find.text(name)).dy;
      // Date added, newest first.
      expect(y('Gamma') < y('Beta') && y('Beta') < y('Alpha'), isTrue);

      await tester.tap(find.byTooltip('Sort Wishlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.byWidgetPredicate(
          (w) => w is CheckedPopupMenuItem && w.value == WishlistSort.name));
      await _settle(tester);
      expect(y('Alpha') < y('Beta') && y('Beta') < y('Gamma'), isTrue);

      await tester.tap(find.byTooltip('Sort Wishlist'));
      await tester.pumpAndSettle();
      await tester.tap(find.byWidgetPredicate(
          (w) => w is CheckedPopupMenuItem && w.value == WishlistSort.roaster));
      await _settle(tester);
      expect(y('Gamma') < y('Beta') && y('Beta') < y('Alpha'), isTrue);
    });

    testWidgets('swiping a card takes it off the Wishlist, with undo', (tester) async {
      await _pumpApp(tester, seed: (r) async {
        await r.addToWishlist(await r.saveCoffee(Coffee(name: 'Kenya Nyeri')));
      });
      await tester.tap(find.text('Wishlist'));
      await _settle(tester);
      await tester.drag(find.byType(Dismissible), const Offset(-500, 0));
      // The card slides out and its space closes before it is removed.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await _settle(tester);
      expect(find.text('Kenya Nyeri'), findsNothing);
      expect(find.text('Removed from Wishlist'), findsOneWidget);
      await _settle(tester);
      expect(find.text('Nothing on your Wishlist yet'), findsOneWidget);

      await tapUndo(tester);
      expect(find.text('Kenya Nyeri'), findsOneWidget);
      await dismissMessages(tester);
    });

    testWidgets('removing from the read-only sheet goes back, with undo', (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri'));
        await r.addToWishlist(id, addedAt: DateTime(2026, 1, 1));
      });
      await tester.tap(find.text('Wishlist'));
      await _settle(tester);
      await tester.tap(find.text('Kenya Nyeri'));
      await _settle(tester);

      await tester.tap(find.byTooltip('Remove from Wishlist'));
      await _settle(tester);
      expect(find.text('Nothing on your Wishlist yet'), findsOneWidget);
      expect(find.text('Removed from Wishlist'), findsOneWidget);

      await tapUndo(tester);
      expect(find.text('Kenya Nyeri'), findsOneWidget);
      await dismissMessages(tester);
    });

    testWidgets('logging a new bag takes the coffee off the Wishlist, with undo',
        (tester) async {
      late int id;
      await _pumpApp(tester, seed: (r) async {
        id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri'));
        await r.addToWishlist(id);
      });
      appRouter.go('/coffee/$id');
      await _settle(tester);
      await tester.tap(find.text('Log a bag'));
      await _settle(tester);
      await tester.tap(find.text('Save bag'));
      await _settle(tester);

      expect(find.byTooltip('Add to Wishlist'), findsOneWidget);
      expect(find.text('Removed from Wishlist'), findsOneWidget);
      await tapUndo(tester);
      expect(find.byTooltip('Remove from Wishlist'), findsOneWidget);
      await dismissMessages(tester);
    });

    testWidgets('a bag of a coffee not on the Wishlist shows no message', (tester) async {
      late int id;
      await _pumpApp(tester,
          seed: (r) async => id = await r.saveCoffee(Coffee(name: 'Kenya Nyeri')));
      appRouter.go('/coffee/$id');
      await _settle(tester);
      await tester.tap(find.text('Log a bag'));
      await _settle(tester);
      await tester.tap(find.text('Save bag'));
      await _settle(tester);
      expect(find.text('Removed from Wishlist'), findsNothing);
    });
  });

  group('bottom bar', () {
    testWidgets('five tabs in order: Coffees, Discover, Wishlist, Recipes, You', (tester) async {
      await _pumpApp(tester);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect([for (final d in bar.destinations) (d as NavigationDestination).label],
          ['Coffees', 'Discover', 'Wishlist', 'Recipes', 'You']);
      // No count on the Wishlist tab.
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.byType(Badge)),
          findsNothing);
      for (final (tab, shows) in [
        ('Discover', 'Coffees, roasters, origins'),
        ('Wishlist', 'Nothing on your Wishlist yet'),
        ('Recipes', 'No recipes yet'),
        ('You', 'On this phone'),
        ('Coffees', 'Your coffee shelf is empty'),
      ]) {
        await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
        await _settle(tester);
        expect(find.text(shows), findsOneWidget, reason: tab);
      }
    });

    testWidgets('back from another tab goes to Coffees', (tester) async {
      await _pumpApp(tester);
      await tester.tap(find.text('Recipes'));
      await _settle(tester);
      expect(find.text('No recipes yet'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.text('Your coffee shelf is empty'), findsOneWidget);
    });

    testWidgets('back on Coffees closes the search first', (tester) async {
      await _pumpApp(tester);
      await tester.tap(find.byTooltip('Search'));
      await _settle(tester);
      expect(find.byTooltip('Close search'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.byTooltip('Close search'), findsNothing);
      expect(find.text('Your coffee shelf is empty'), findsOneWidget);
    });

    testWidgets('tapping the tab on screen scrolls its list back to the top', (tester) async {
      await _pumpApp(tester, seed: (r) async {
        for (var i = 0; i < 25; i++) {
          await r.saveCoffee(Coffee(name: 'Coffee $i'));
        }
      });
      await tester.tap(find.text('Library'));
      await _settle(tester);
      double offset() =>
          tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      await tester.pumpAndSettle();
      expect(offset(), greaterThan(0));

      await tester.tap(find.descendant(
          of: find.byType(NavigationBar), matching: find.text('Coffees')));
      await tester.pumpAndSettle();
      expect(offset(), 0);
    });

    // Every tab but Coffees, which has its own test above.
    for (final (tab, screen) in [
      ('Wishlist', WishlistScreen),
      ('Recipes', RecipesScreen),
      ('You', YouScreen),
    ]) {
      testWidgets('tapping $tab again scrolls it to the top; other tabs leave it alone',
          (tester) async {
        await _pumpApp(tester, seed: _seedLong);
        // Short enough for You to scroll too.
        await tester.binding.setSurfaceSize(const Size(400, 420));
        Finder bar(String t) =>
            find.descendant(of: find.byType(NavigationBar), matching: find.text(t));
        await tester.tap(bar(tab));
        await _settle(tester);
        double offset() => tester
            .state<ScrollableState>(
                find.descendant(of: find.byType(screen), matching: find.byType(Scrollable)).first)
            .position
            .pixels;
        await tester.drag(find.byType(screen), const Offset(0, -300));
        await tester.pumpAndSettle();
        final scrolled = offset();
        expect(scrolled, greaterThan(0));

        // Tapping Coffees twice does not move this tab's list.
        await tester.tap(bar('Coffees'));
        await _settle(tester);
        await tester.tap(bar('Coffees'));
        await tester.pumpAndSettle();
        await tester.tap(bar(tab));
        await _settle(tester);
        expect(offset(), scrolled);

        await tester.tap(bar(tab));
        await tester.pumpAndSettle();
        expect(offset(), 0);
      });
    }

    testWidgets('each tab keeps its place while you visit the others', (tester) async {
      await _pumpApp(tester);
      await tester.tap(find.byTooltip('Search'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'kenya');
      await _settle(tester);
      await tester.tap(find.text('You'));
      await _settle(tester);
      await tester.tap(find.text('Coffees'));
      await _settle(tester);
      expect(find.widgetWithText(TextField, 'kenya'), findsOneWidget);
    });

    testWidgets('back on Coffees leaves the app', (tester) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await _pumpApp(tester);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(calls, contains('SystemNavigator.pop'));
    });

    testWidgets('back from another tab does not leave the app', (tester) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        calls.add(call.method);
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await _pumpApp(tester);
      for (final tab in ['Wishlist', 'Recipes', 'You']) {
        await tester.tap(find.text(tab));
        await _settle(tester);
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.text('Your coffee shelf is empty'), findsOneWidget, reason: tab);
      }
      expect(calls, isNot(contains('SystemNavigator.pop')));
    });

    testWidgets('back from a screen over a tab returns to that tab, not Coffees',
        (tester) async {
      await _pumpApp(tester, location: '/you');
      await tester.tap(find.byTooltip('Settings'));
      await _settle(tester);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      await tester.pumpAndSettle();
      expect(find.text('On this phone'), findsOneWidget);
      expect(find.byType(NavigationBar).hitTestable(), findsOneWidget);
    });
  });

  group('you', () {
    testWidgets('an empty library shows the account and no stats yet', (tester) async {
      await _pumpApp(tester, location: '/you');
      expect(find.text('On this phone'), findsOneWidget);
      expect(find.text('Your library is only saved on this phone.'), findsOneWidget);
      expect(find.text('No stats yet'), findsOneWidget);
      expect(find.text('See all stats'), findsNothing);
    });

    testWidgets('with data: the numbers of all time and a way to every stat', (tester) async {
      final now = DateTime.now();
      await _pumpApp(tester, location: '/you', seed: (r) async {
        final kenya = await r.saveCoffee(Coffee(
            name: 'Kenya Nyeri', roaster: 'Nomad', rating: 4.5,
            origins: [Origin(countryCode: 'KE')]));
        final brazil = await r.saveCoffee(Coffee(
            name: 'Brazil Cerrado', roaster: 'Right Side', rating: 4,
            origins: [Origin(countryCode: 'BR')]));
        await r.savePurchase(Purchase(coffeeId: kenya, date: now, price: 14, weightG: 250));
        await r.savePurchase(Purchase(coffeeId: kenya, date: now, price: 14, weightG: 250));
        // Older than the 12 months Stats opens on: it counts here all the same.
        await r.savePurchase(Purchase(
            coffeeId: brazil, date: DateTime(now.year - 3), price: 12, weightG: 1000));
      });
      final you = find.byType(YouScreen);
      Finder shown(String t) => find.descendant(of: you, matching: find.text(t));
      expect(shown('coffees'), findsOneWidget);
      expect(shown('3 bags · 1.5 kg'), findsOneWidget);
      expect(shown('2'), findsNWidgets(3)); // coffees, roasters, origins
      expect(shown('Roasters'), findsOneWidget);
      expect(shown('Origins'), findsOneWidget);
      expect(shown('4.3'), findsOneWidget);
      expect(shown('Avg. rating'), findsOneWidget);
      expect(find.descendant(of: you, matching: find.byType(CoffeeThumb)), findsNWidgets(2));
      // What was spent is only on Stats.
      expect(find.textContaining('€'), findsNothing);
      expect(shown('Specialty'), findsNothing);

      await tester.tap(find.text('See all stats'));
      await _settle(tester);
      expect(find.widgetWithText(AppBar, 'Stats'), findsOneWidget);
      // Stats lives inside the You tab: the bar stays.
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('one coffee without a bag: in the singular, without the line of bags',
        (tester) async {
      await _pumpApp(tester, location: '/you', seed: (r) async {
        await r.saveCoffee(Coffee(name: 'Kenya Nyeri', origins: [Origin(countryCode: 'KE')]));
      });
      expect(find.text('coffee'), findsOneWidget);
      expect(find.textContaining('bag'), findsNothing);
      expect(find.text('Roasters'), findsOneWidget); // 0
      expect(find.text('Origin'), findsOneWidget); // 1
      expect(find.text('–'), findsOneWidget);
      expect(find.descendant(of: find.byType(YouScreen), matching: find.byType(CoffeeThumb)),
          findsOneWidget);
    });

    testWidgets('nothing overflows on a narrow phone with the text at 200%', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpApp(tester, location: '/you', seed: _seedLong);
      await tester.binding.setSurfaceSize(const Size(320, 1400));
      await _settle(tester);
      expect(find.text('26'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the cards and the photos are where the design has them', (tester) async {
      await _pumpApp(tester, location: '/you', seed: _seedLong);
      await tester.binding.setSurfaceSize(const Size(412, 915));
      await _settle(tester);
      Finder inYou(Type t) => find.descendant(of: find.byType(YouScreen), matching: find.byType(t));
      Rect card(int i) => tester.getRect(inYou(Card).at(i));
      // Account, coffees, three numbers, See all stats: 12 between them.
      for (final (a, b) in [(0, 1), (1, 2), (4, 5)]) {
        expect(card(b).top - card(a).bottom, 12, reason: '$a and $b');
      }
      expect(card(1).left, 16);
      expect(card(1).right, 396);
      expect(card(3).left - card(2).right, closeTo(12, 0.01));
      expect(card(4).right, closeTo(396, 0.01));
      expect({for (final i in [2, 3, 4]) card(i).height}, hasLength(1));
      final photos = [for (final e in inYou(CoffeeThumb).evaluate()) tester.getRect(find.byWidget(e.widget))]
        ..sort((a, b) => a.left.compareTo(b.left));
      expect([for (final p in photos) p.left], [230, 270, 310]);
      expect(photos.last.right, 380); // 16 from the edge of the card
      expect(photos.first.size, const Size(70, 84));
      expect(photos.first.center.dy, card(1).center.dy);
    });

    testWidgets('the gear opens Settings over the bottom bar', (tester) async {
      await _pumpApp(tester, location: '/you');
      await tester.tap(find.byTooltip('Settings'));
      await _settle(tester);
      expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
      expect(find.byType(NavigationBar).hitTestable(), findsNothing);
    });
  });

  group('stats', () {
    final today = DateTime.now();
    final monthLetter = [
      'J',
      'F',
      'M',
      'A',
      'M',
      'J',
      'J',
      'A',
      'S',
      'O',
      'N',
      'D',
    ];

    /// Coffees with bags, ratings, origins and a roast, all inside 12 months.
    Future<void> seedRich(CoffeeRepository r) async {
      for (var i = 0; i < 3; i++) {
        final id = await r.saveCoffee(
          Coffee(
            name: 'Coffee $i',
            roaster: 'Roaster ${i % 2}',
            rating: i == 2 ? null : 5 - i * 0.5,
            roastLevel: RoastLevel.light,
            acidity: 4,
            body: 3,
            origins: [Origin(countryCode: 'ET', process: ProcessMethod.washed)],
          ),
        );
        await r.savePurchase(
          Purchase(
            coffeeId: id,
            date: today.subtract(Duration(days: 20 + i * 5)),
            price: 10,
            currency: 'EUR',
            weightG: 250,
          ),
        );
      }
    }

    Future<void> tall(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 4000));
      await _settle(tester);
    }

    testWidgets('an empty library says so, without the period switch', (
      tester,
    ) async {
      await _pumpApp(tester, location: '/you/stats');
      expect(find.text('No stats yet'), findsOneWidget);
      expect(find.byType(SegmentedButton<StatsPeriod>), findsNothing);
    });

    testWidgets('the blocks come in order, under the bottom bar of You', (
      tester,
    ) async {
      await _pumpApp(tester, location: '/you/stats', seed: seedRich);
      await tall(tester);
      final titles = [
        'SPENDING',
        'YOUR RHYTHM',
        'TOP RATED',
        'RATINGS',
        'FAVOURITE ORIGINS',
        'FAVOURITE ROASTERS',
        'YOUR TASTE',
      ];
      double? last;
      for (final t in titles) {
        expect(find.text(t), findsOneWidget, reason: t);
        final y = tester.getTopLeft(find.text(t)).dy;
        if (last != null) expect(y, greaterThan(last), reason: t);
        last = y;
      }
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('12 months'), findsOneWidget);
    });

    testWidgets('a block without data does not show, not even its title', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        location: '/you/stats',
        seed: (r) async {
          final id = await r.saveCoffee(Coffee(name: 'Plain'));
          await r.savePurchase(
            Purchase(
              coffeeId: id,
              date: today.subtract(const Duration(days: 3)),
            ),
          );
        },
      );
      await tall(tester);
      // The numbers and the switch are always there.
      expect(find.text('coffees'), findsOneWidget);
      for (final t in [
        'SPENDING',
        'YOUR RHYTHM',
        'TOP RATED',
        'RATINGS',
        'FAVOURITE ORIGINS',
        'FAVOURITE ROASTERS',
        'YOUR TASTE',
      ]) {
        expect(find.text(t), findsNothing, reason: t);
      }
    });

    testWidgets('All time swaps the letters of the months for years', (
      tester,
    ) async {
      await _pumpApp(tester, location: '/you/stats', seed: seedRich);
      await tall(tester);
      expect(find.text(monthLetter[today.month - 1]), findsWidgets);
      expect(find.text('${today.year}'), findsNothing);
      await tester.tap(find.text('All time'));
      await _settle(tester);
      expect(find.text('${today.year}'), findsOneWidget);
      expect(find.textContaining('a year on average'), findsOneWidget);
    });

    testWidgets('See all of Top rated opens the library by rating', (
      tester,
    ) async {
      await _pumpApp(tester, location: '/you/stats', seed: seedRich);
      await tall(tester);
      final top = find.ancestor(
        of: find.text('TOP RATED'),
        matching: find.byType(Row),
      );
      await tester.tap(
        find.descendant(of: top, matching: find.text('See all')),
      );
      await _settle(tester);
      final filter = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      ).read(filterProvider);
      expect(filter.sort, SortOption.rating);
      expect(filter.shelf, ShelfView.library);
    });

    testWidgets('the period is the same in the See all of origins', (
      tester,
    ) async {
      await _pumpApp(tester, location: '/you/stats', seed: seedRich);
      await tall(tester);
      await tester.tap(find.text('All time'));
      await _settle(tester);
      final origins = find.ancestor(
        of: find.text('FAVOURITE ORIGINS'),
        matching: find.byType(Row),
      );
      await tester.tap(
        find.descendant(of: origins, matching: find.text('See all')),
      );
      await _settle(tester);
      expect(find.widgetWithText(AppBar, 'Favourite origins'), findsOneWidget);
      // Stats is still underneath: the switch on top is the last one.
      final selector = tester.widget<SegmentedButton<StatsPeriod>>(
        find.byType(SegmentedButton<StatsPeriod>).last,
      );
      expect(selector.selected, {StatsPeriod.all});
    });

    testWidgets('a country opens the library on it', (tester) async {
      await _pumpApp(tester, location: '/you/stats', seed: seedRich);
      await tall(tester);
      await tester.tap(find.byKey(const ValueKey('origin-ET')));
      await _settle(tester);
      final filter = ProviderScope.containerOf(
        tester.element(find.byType(NavigationBar)),
      ).read(filterProvider);
      expect(filter.countries, {'ET'});
      expect(filter.shelf, ShelfView.library);
    });
  });

  group('settings', () {
    testWidgets('shows the main sections, without the equipment', (tester) async {
      await _pumpApp(tester, location: '/settings');
      for (final t in ['Currency', 'Default for new purchases.', 'Export library',
          'Import backup']) {
        await tester.scrollUntilVisible(find.text(t), 200,
            scrollable: find.byType(Scrollable).first);
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.text('My equipment'), findsNothing);
      expect(find.textContaining('Stats only'), findsNothing);
    });

    testWidgets('the sections come in their order', (tester) async {
      await _pumpApp(tester, location: '/settings');
      // Tall enough to build every section.
      await tester.binding.setSurfaceSize(const Size(500, 4000));
      await tester.pumpAndSettle();
      expect([for (final l in tester.widgetList<SectionLabel>(find.byType(SectionLabel))) l.text],
          ['Appearance', 'Freshness', 'Purchases', 'Backup', 'About']);
    });
  });

  group('recipes', () {
    testWidgets('a picked equipment left without recipes shows every recipe again',
        (tester) async {
      late int mokaRecipe;
      final repo = await _pumpApp(tester, location: '/recipes', seed: (r) async {
        final kenya = await r.saveCoffee(Coffee(name: 'Kenya Nyeri'));
        final brazil = await r.saveCoffee(Coffee(name: 'Brazil Cerrado'));
        final v60 = await r.saveEquipment(
            Equipment.fromTemplate(EquipmentType.pourOver, name: 'V60'));
        final moka = await r.saveEquipment(
            Equipment.fromTemplate(EquipmentType.moka, name: 'Moka'));
        await r.saveRecipe(Recipe(coffeeId: kenya, equipmentId: v60, drink: 'Filter'));
        mokaRecipe =
            await r.saveRecipe(Recipe(coffeeId: brazil, equipmentId: moka, drink: 'Moka'));
      });
      await tester.tap(find.widgetWithText(ChoiceChip, 'Moka'));
      await _settle(tester);
      expect(find.text('Kenya Nyeri'), findsNothing);
      expect(find.text('Brazil Cerrado'), findsOneWidget);

      await tester.runAsync(() => repo.deleteRecipe(mokaRecipe));
      await _settle(tester);
      expect(find.widgetWithText(ChoiceChip, 'Moka'), findsNothing);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All equipment')).selected,
          isTrue);
      expect(find.text('Kenya Nyeri'), findsOneWidget);
      expect(find.text('No recipes match'), findsNothing);
    });

    testWidgets('Equipment in the app bar opens My equipment', (tester) async {
      await _pumpApp(tester, location: '/recipes');
      expect(find.textContaining('Add your machines and brewers in Equipment'), findsOneWidget);
      await tester.tap(
          find.descendant(of: find.byType(AppBar), matching: find.text('Equipment')));
      await _settle(tester);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'My equipment'), findsOneWidget);
    });

    testWidgets('favourites are hearts; the bookmark is only the Wishlist', (tester) async {
      late int coffee;
      late int recipe;
      final repo = await _pumpApp(tester, seed: (r) async {
        coffee = await r.saveCoffee(Coffee(name: 'Kenya Nyeri', isFavorite: true));
        final v60 = await r.saveEquipment(
            Equipment.fromTemplate(EquipmentType.pourOver, name: 'V60'));
        recipe = await r.saveRecipe(Recipe(coffeeId: coffee, equipmentId: v60,
            drink: 'Filter', isFavorite: true));
        await r.saveRecipe(Recipe(coffeeId: coffee, equipmentId: v60, drink: 'Iced'));
      });
      Finder heart(IconData icon) => find.byWidgetPredicate((w) => w is Icon && w.icon == icon);
      // Inside [screen]: the bottom bar's Wishlist tab is the bookmark.
      Finder bookmarks(Type screen) => find.descendant(
          of: find.byType(screen),
          matching: find.byWidgetPredicate((w) =>
              w is Icon && (w.icon == Icons.bookmark || w.icon == Icons.bookmark_border)));

      // The card: one heart (the coffee's), the recipe line with its equipment.
      await tester.tap(find.text('Library'));
      await _settle(tester);
      final card = find.byType(CoffeeCard);
      expect(find.descendant(of: card, matching: heart(Icons.favorite)), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('V60 · Filter')), findsOneWidget);
      expect(find.descendant(of: card, matching: heart(RemembrewIcons.filter)), findsOneWidget);

      // Recipes tab: the row and the chip.
      await tester.tap(find.text('Recipes'));
      await _settle(tester);
      expect(heart(Icons.favorite), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Favourites'), findsOneWidget);
      expect(heart(Icons.favorite_border), findsOneWidget);
      expect(bookmarks(RecipesScreen), findsNothing);

      // The coffee's sheet: its heart and one per recipe, tappable.
      appRouter.push('/coffee/$coffee');
      await _settle(tester);
      expect(find.byTooltip('Remove from favourites'), findsNWidgets(2));
      expect(find.byTooltip('Mark as favourite'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Mark as favourite'));
      await tester.tap(find.byTooltip('Mark as favourite'));
      await _settle(tester);
      final recipes = (await tester.runAsync(() => repo.getDetail(coffee)))!.recipes;
      expect(recipes.every((r) => r.isFavorite), isTrue);

      // The recipe's own screen.
      appRouter.push('/recipe/$recipe');
      await _settle(tester);
      expect(find.widgetWithIcon(IconButton, Icons.favorite).hitTestable(), findsOneWidget);
      expect(bookmarks(RecipeScreen), findsNothing);
    });
  });

  group('equipment', () {
    testWidgets('a drink only asks for its volume', (tester) async {
      late int id;
      final repo = await _pumpApp(tester, seed: (r) async {
        id = await r.saveEquipment(magnificaStartPreset());
      });
      appRouter.push('/equipment/$id');
      await _settle(tester);
      expect(find.text('40 ml'), findsWidgets);
      await tester.tap(find.text('Espresso'));
      await tester.pumpAndSettle();
      expect(find.text('Espresso volume'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '55');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('55 ml'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await _settle(tester);
      final saved = (await tester.runAsync(() => repo.getEquipment(id)))!;
      expect(saved.drinkVolumes['Espresso'], 55);
    });
  });

  testWidgets('My tasting: notes are written, shown and cleared', (tester) async {
    late int id;
    final repo = await _pumpApp(tester, seed: (r) async {
      id = await r.saveCoffee(Coffee(name: 'Kieni', rating: 4));
    });
    Future<String?> saved() async =>
        (await tester.runAsync(() => repo.getCoffee(id)))!.personalNotes;
    Future<void> write(String text) async {
      final coffee = (await tester.runAsync(() => repo.getCoffee(id)))!;
      unawaited(showTastingEditor(tester.element(find.byType(CoffeeDetailScreen)), coffee));
      await _settle(tester);
      final field = find.byKey(const ValueKey('personal-notes'));
      await tester.scrollUntilVisible(field, 200, scrollable: find.byType(Scrollable).last);
      await tester.enterText(field, text);
      await tester.tap(find.text('Save'));
      await _settle(tester);
    }

    appRouter.push('/coffee/$id');
    await _settle(tester);
    await write('  Better with milk\nLess hot ');
    expect(await saved(), 'Better with milk\nLess hot');
    expect(find.text('Better with milk\nLess hot', skipOffstage: false), findsOneWidget);
    await write(' ');
    expect(await saved(), isNull);
  });

  testWidgets('a new recipe starts from the last one of that drink and equipment',
      (tester) async {
    late int fresh;
    await _pumpApp(tester, seed: (r) async {
      final equipment = await r.saveEquipment(magnificaStartPreset());
      final old = await r.saveCoffee(Coffee(name: 'Old'));
      fresh = await r.saveCoffee(Coffee(name: 'Fresh'));
      await r.saveRecipe(Recipe(coffeeId: old, equipmentId: equipment, drink: 'Espresso',
          values: {'grind': 4, 'volume': 47}));
    });
    appRouter.push('/coffee/$fresh');
    await _settle(tester);
    unawaited(showRecipeEditor(tester.element(find.byType(CoffeeDetailScreen)), coffeeId: fresh));
    await _settle(tester);
    expect(find.text('Starting from your last recipe for Espresso.'), findsOneWidget);
    expect(find.text('47'), findsOneWidget);
    // A drink never made there: the standard values, as always.
    await tester.tap(find.text('Espresso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Long').last);
    await tester.pumpAndSettle();
    expect(find.text('Starting from standard values for Long.'), findsOneWidget);
    expect(find.text('47'), findsNothing);
  });

  testWidgets('the screen stays on only while a recipe is on top', (tester) async {
    final asked = <Object?>[];
    const channel = MethodChannel('remembrew/screen');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => asked.add(call.arguments));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    late int coffee, first, second;
    await _pumpApp(tester, seed: (r) async {
      final equipment = await r.saveEquipment(magnificaStartPreset());
      coffee = await r.saveCoffee(Coffee(name: 'Kieni'));
      Future<int> recipe(String drink) =>
          r.saveRecipe(Recipe(coffeeId: coffee, equipmentId: equipment, drink: drink));
      first = await recipe('Espresso');
      second = await recipe('Long');
    });
    appRouter.push('/recipe/$first');
    await _settle(tester);
    expect(asked, [true]);
    // Another recipe takes its place: still on.
    appRouter.pushReplacement('/recipe/$second');
    await _settle(tester);
    expect(asked.last, isTrue);
    appRouter.push('/coffee/$coffee');
    await _settle(tester);
    expect(asked.last, isFalse);
    appRouter.pop();
    await _settle(tester);
    expect(asked.last, isTrue);
    appRouter.pop();
    await _settle(tester);
    expect(asked.last, isFalse);
  });
}
