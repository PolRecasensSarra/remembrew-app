import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/core/providers.dart';
import 'package:remembrew/core/router.dart';
import 'package:remembrew/data/coffee_repository.dart';
import 'package:remembrew/data/db/app_database.dart';
import 'package:remembrew/domain/coffee_filter.dart';
import 'package:remembrew/main.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers.dart';

/// Lets the futures of the database complete between frames.
Future<void> settle(WidgetTester tester, [int times = 6]) async {
  for (var i = 0; i < times; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Pumps the whole app at the library, with what [seed] saves, on a phone of
/// [size] with [filter] on and [prefs] saved.
Future<CoffeeRepository> pumpLibrary(
  WidgetTester tester, {
  required Future<void> Function(CoffeeRepository) seed,
  CoffeeFilter? filter,
  Size size = const Size(360, 780),
  double pixelRatio = 1,
  double textScale = 1,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = pixelRatio;
  tester.view.physicalSize = size * pixelRatio;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  SharedPreferences.setMockInitialValues({...prefs});
  final saved = await SharedPreferences.getInstance();
  sqfliteFfiInit();
  final path = tempDbPath('library');
  final repo = (await tester.runAsync(() async {
    final r = CoffeeRepository(await AppDatabase.open(databaseFactoryFfiNoIsolate, path));
    await seed(r);
    return r;
  }))!;
  addTearDown(() => tester.runAsync(repo.close));
  final container = ProviderContainer(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      sharedPrefsProvider.overrideWithValue(saved),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  if (filter != null) container.read(filterProvider.notifier).update(filter);
  appRouter.go('/');
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const RemembrewApp()),
  );
  await settle(tester);
  return repo;
}
