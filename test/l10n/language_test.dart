import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/data/catalog/catalog_schema.g.dart';
import 'package:remembrew/domain/freshness.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/l10n/l10n.dart';
import 'package:remembrew/l10n/language_host.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  tearDown(() => useLanguage('en'));

  Future<void> pumpApp(
    WidgetTester tester, {
    List<Locale> phone = const [Locale('en')],
    Size size = const Size(400, 900),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.localesTestValue = phone;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    sqfliteFfiInit();
    final prefs = await SharedPreferences.getInstance();
    final db = await tester.runAsync(
      () => AppDatabase.open(databaseFactoryFfiNoIsolate, inMemoryDatabasePath),
    );
    addTearDown(() => tester.runAsync(db!.close));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(CoffeeRepository(db!)),
          sharedPrefsProvider.overrideWithValue(prefs),
          wrappedClockProvider.overrideWithValue(() => DateTime(2026, 11, 15)),
        ],
        child: const RemembrewApp(),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
  }

  testWidgets('follows the phone, and Settings changes it for good', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, phone: const [Locale('fr'), Locale('ca', 'ES')]);
    expect(find.text('Descobreix'), findsOneWidget);

    await tester.tap(find.text('Tu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Configuració'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Idioma'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('language-spanish')));
    await tester.pumpAndSettle();

    expect(find.text('Ajustes'), findsOneWidget);
    expect(find.text('Configuració'), findsNothing);
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).locale, const Locale('es'));
    final prefs = await SharedPreferences.getInstance();
    expect(AppLanguage.read(prefs), AppLanguage.spanish);
  });

  testWidgets('a phone in a language the app does not have shows English', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('fr')];
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    expect(AppLanguage.system.resolved, 'en');
    expect(AppLanguage.catalan.resolved, 'ca');
  });

  testWidgets('the phone changes its language with the app open', (tester) async {
    tester.platformDispatcher.localesTestValue = const [Locale('en')];
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    var changes = 0;
    await tester.pumpWidget(
      LanguageHost(
        language: AppLanguage.system,
        onChanged: () => changes++,
        builder: (_, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(builder: (_) => Text(l10n.tabDiscover)),
        ),
      ),
    );
    expect(find.text('Discover'), findsOneWidget);
    tester.platformDispatcher.localesTestValue = const [Locale('es')];
    await tester.pump();
    expect(find.text('Descubre'), findsOneWidget);
    expect(changes, 1);
  });

  for (final language in ['english', 'catalan', 'spanish']) {
    testWidgets('no tab is broken in two on a narrow phone: $language', (tester) async {
      SharedPreferences.setMockInitialValues({'language': language});
      await pumpApp(tester, size: const Size(320, 700));
      final words = find.descendant(of: find.byType(NavigationBar), matching: find.byType(RichText));
      for (final word in tester.renderObjectList<RenderParagraph>(words)) {
        expect(
          word.getMinIntrinsicWidth(double.infinity),
          lessThanOrEqualTo(word.size.width + .5),
          reason: word.text.toPlainText(),
        );
      }
    });
  }

  test('the short freshness keeps the days to act on', () {
    final coffee = Coffee(name: 'A', roastLevel: RoastLevel.medium);
    String short(int day) => Freshness.of(
      coffee,
      roastDate: DateTime(2026, 12, 1),
      now: DateTime(2026, 12, 1 + day),
    )!.shortSummary;
    expect(short(4), 'Ready in 3 days');
    expect(short(15), 'At its best');
    expect(short(38), '4 days left');
    useLanguage('ca');
    expect(short(4), 'Reposa 3 dies més');
    expect(short(15), 'En el seu punt');
    expect(short(38), 'Queden 4 dies');
    expect(short(60), 'Passat de punt');
  });
}
