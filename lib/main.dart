import 'dart:io' show Platform;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show appFlavor;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'core/env.dart';
import 'core/firebase_bootstrap.dart';
import 'core/providers.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'data/coffee_repository.dart';
import 'data/db/app_database.dart';
import 'data/freshness_notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await startFirebase(AppEnv.fromFlavor(appFlavor));
  // sqflite only has a native factory on Android/iOS. Desktop (Windows, Linux,
  // macOS) needs the FFI-backed one, or the first database call throws
  // "databaseFactory not initialized".
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  final dbPath = p.join(await getDatabasesPath(), AppDatabase.fileName);
  final prefs = await SharedPreferences.getInstance();
  final db = await AppDatabase.open(databaseFactory, dbPath,
      legacyGrindMax: prefs.getInt(SettingsNotifier.legacyGrindMaxKey) ?? 13);

  await FreshnessNotifications.init();
  final repo = CoffeeRepository(db);
  FreshnessNotifications.reschedule(repo,
      enabled: prefs.getBool(SettingsNotifier.freshnessNotificationsKey) ?? false);

  runApp(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      sharedPrefsProvider.overrideWithValue(prefs),
    ],
    child: const RemembrewApp(),
  ));
}

class RemembrewApp extends ConsumerWidget {
  const RemembrewApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    // Keep freshness reminders in sync with the library and settings.
    void reschedule() {
      final s = ref.read(settingsProvider);
      FreshnessNotifications.reschedule(ref.read(repositoryProvider),
          enabled: s.freshnessNotifications);
    }

    ref.listen(dataRevisionProvider, (_, _) => reschedule());
    ref.listen(settingsProvider.select((s) => s.freshnessNotifications),
        (_, _) => reschedule());
    return MaterialApp.router(
      title: 'Remembrew',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      // Lets horizontal lists (quick filters, chips) be dragged with a mouse
      // or trackpad too, not only with a finger.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: PointerDeviceKind.values.toSet(),
      ),
      routerConfig: appRouter,
    );
  }
}
