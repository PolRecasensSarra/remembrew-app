import 'dart:io' show Directory, Platform;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show appFlavor, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:workmanager/workmanager.dart';

import 'core/env.dart';
import 'core/firebase_bootstrap.dart';
import 'core/providers.dart';
import 'core/router.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'data/api/account_api.dart';
import 'data/api/api_client.dart';
import 'data/api/barcode_api.dart';
import 'data/api/coffee_api.dart';
import 'data/api/content_client.dart';
import 'data/catalog/catalog_photos.dart';
import 'data/catalog/photo_encoder.dart';
import 'data/auth/firebase_auth_service.dart';
import 'data/catalog/catalog_sync.dart';
import 'data/coffee_repository.dart';
import 'data/db/app_database.dart';
import 'data/db/catalog_database.dart';
import 'data/freshness_notifications.dart';
import 'data/library_files.dart';
import 'data/sync/background_sync.dart';
import 'data/sync/background_sync_task.dart';
import 'data/sync/library_sync_api.dart';
import 'data/widgets/widget_updater.dart';
import 'features/auth/session_gate.dart';
import 'l10n/l10n.dart';
import 'l10n/language_host.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Mona Sans',
    ], await rootBundle.loadString('assets/fonts/MonaSans-OFL.txt'));
  });
  final env = AppEnv.fromFlavor(appFlavor);
  await startFirebase(env);
  // sqflite only has a native factory on Android/iOS. Desktop (Windows, Linux,
  // macOS) needs the FFI-backed one, or the first database call throws
  // "databaseFactory not initialized".
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  final prefs = await SharedPreferences.getInstance();
  useLanguage(AppLanguage.read(prefs).resolved);
  await FreshnessNotifications.init();

  if (env.hasBackend) {
    final api = ApiClient(Uri.parse(env.apiBase), http.Client(), FirebaseTokenSource());
    // Each account has its own library, opened once someone is signed in.
    final session = SessionController(
      auth: FirebaseAuthService(),
      accountApi: AccountApi(api),
      files: LibraryFiles(
        factory: databaseFactory,
        databasesDir: await getDatabasesPath(),
        documentsDir: (await getApplicationDocumentsDirectory()).path,
        prefs: prefs,
      ),
      prefs: prefs,
    )..start();
    final catalog = await _openCatalog(env);
    final photos = catalog == null
        ? null
        : CatalogPhotos(
            content: catalog.content,
            directory: Directory(p.join(
                (await getApplicationDocumentsDirectory()).path, CatalogPhotos.folderName)),
          );
    final info = await PackageInfo.fromPlatform();
    var background = const NoBackgroundSync() as BackgroundSync;
    if (Platform.isAndroid) {
      await Workmanager().initialize(callbackDispatcher);
      background = WorkmanagerBackgroundSync(env);
    }
    runApp(SessionGate(
        session: session,
        catalog: catalog,
        photos: photos,
        barcodes: BarcodeApi(api),
        coffees: CoffeeApi(api),
        photoEncoder: WebpPhotoEncoder(),
        librarySync: LibrarySyncApi(api),
        backgroundSync: background,
        appVersion: '${info.version}+${info.buildNumber}',
        network: Connectivity()
            .onConnectivityChanged
            .map((r) => r.any((x) => x != ConnectivityResult.none))));
    return;
  }

  final dbPath = p.join(await getDatabasesPath(), AppDatabase.fileName);
  final db = await AppDatabase.open(databaseFactory, dbPath,
      legacyGrindMax: prefs.getInt(SettingsNotifier.legacyGrindMaxKey) ?? 13);

  final repo = CoffeeRepository(db);
  FreshnessNotifications.reschedule(repo,
      enabled: prefs.getBool(SettingsNotifier.freshnessNotificationsKey) ?? false);
  WidgetUpdater.update(repo, null);

  runApp(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      sharedPrefsProvider.overrideWithValue(prefs),
    ],
    child: const RemembrewApp(),
  ));
}

/// The catalog copy, opened without any network. The app opens without it if
/// that fails.
Future<CatalogSync?> _openCatalog(AppEnv env) async {
  try {
    final database = await CatalogDatabase.open(
        databaseFactory, p.join(await getDatabasesPath(), CatalogDatabase.fileName));
    final sync = CatalogSync(
      database: database,
      content: ContentClient(
          Uri.parse(env.contentBase), http.Client(), FirebaseTokenSource()),
    );
    await sync.load();
    return sync;
  } catch (e) {
    debugPrint('Catalog unavailable: $e');
    return null;
  }
}

class RemembrewApp extends ConsumerWidget {
  const RemembrewApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final language = ref.watch(settingsProvider.select((s) => s.language));
    // Keeps the library up to date with the Coffee DB.
    ref.watch(libraryReconcilerProvider);
    // Keep freshness reminders in sync with the library and settings.
    void reschedule() {
      final s = ref.read(settingsProvider);
      FreshnessNotifications.reschedule(ref.read(repositoryProvider),
          enabled: s.freshnessNotifications);
    }

    void updateOutside() {
      reschedule();
      WidgetUpdater.update(ref.read(repositoryProvider), ref.read(catalogPhotosProvider));
    }

    ref.listen(dataRevisionProvider, (_, _) => updateOutside());
    ref.listen(settingsProvider.select((s) => s.freshnessNotifications),
        (_, _) => reschedule());
    return LanguageHost(
      language: language,
      // The reminders already scheduled and the home screen widgets.
      onChanged: updateOutside,
      builder: (context, locale) => MaterialApp.router(
          title: 'Remembrew',
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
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
        ),
    );
  }
}
