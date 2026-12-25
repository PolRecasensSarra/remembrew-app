/// The task WorkManager runs, with or without the app. The wiring is native
/// code, so the file is left out of the coverage count; [runBackgroundSync] is
/// tested with fakes.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/env.dart';
import '../../core/firebase_bootstrap.dart';
import '../../l10n/l10n.dart';
import '../api/api_client.dart';
import '../auth/firebase_auth_service.dart';
import '../coffee_repository.dart';
import '../freshness_notifications.dart';
import '../library_files.dart';
import 'library_store.dart';
import 'library_sync.dart';
import 'library_sync_api.dart';

/// Android cuts a task at 10 minutes.
const backgroundSyncLimit = Duration(minutes: 8);

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) => _run(inputData));
}

Future<bool> _run(Map<String, dynamic>? inputData) async {
  try {
    WidgetsFlutterBinding.ensureInitialized();
    final env = AppEnv.fromFlavor(inputData?['flavor'] as String?);
    if (!env.hasBackend) return true;
    await startFirebase(env);
    await FreshnessNotifications.init();
    final prefs = await SharedPreferences.getInstance();
    useLanguage(AppLanguage.read(prefs).resolved);
    final files = LibraryFiles(
      factory: databaseFactory,
      databasesDir: await getDatabasesPath(),
      documentsDir: (await getApplicationDocumentsDirectory()).path,
      prefs: prefs,
    );
    final api = LibrarySyncApi(
        ApiClient(Uri.parse(env.apiBase), http.Client(), FirebaseTokenSource()));
    return runBackgroundSync(
      inputData,
      // Auth takes a moment to read the session from disk, and may say
      // "nobody" before it has.
      signedInUid: () async {
        final first = await FirebaseAuth.instance.authStateChanges().first;
        debugPrint('Background sync: first auth answer has a user: ${first != null}');
        if (first != null) return first.uid;
        final user = await FirebaseAuth.instance
            .authStateChanges()
            .firstWhere((user) => user != null)
            .timeout(const Duration(seconds: 10), onTimeout: () => null);
        return user?.uid;
      },
      open: (uid) => files.open(uid, singleInstance: false),
      engine: (repository, uid) => LibrarySync(
        repository: repository,
        api: api,
        settings: SyncSettings(prefs, '$uid.'),
        // Signing out needs the app.
        onSessionExpired: () async {},
        // Photos only move with the app open (card BumxdFXf).
      ),
    );
  } catch (e) {
    debugPrint('Background sync failed: $e');
    return false;
  }
}

/// Uploads what the account in [inputData] has left. True when there is nothing
/// more to do here; false for WorkManager to try again later.
Future<bool> runBackgroundSync(
  Map<String, dynamic>? inputData, {
  required Future<String?> Function() signedInUid,
  required Future<Database> Function(String uid) open,
  required LibrarySync Function(CoffeeRepository repository, String uid) engine,
  Duration limit = backgroundSyncLimit,
}) async {
  CoffeeRepository? repository;
  LibrarySync? sync;
  try {
    final uid = inputData?['uid'];
    // Signed out, or another account: not this task's library any more.
    if (uid is! String || await signedInUid() != uid) {
      debugPrint('Background sync: not this account any more');
      return true;
    }
    repository = CoffeeRepository(await open(uid));
    if ((await repository.db.query('sync_outbox', limit: 1)).isEmpty) {
      debugPrint('Background sync: nothing to upload');
      return true;
    }
    sync = engine(repository, uid);
    final outcome = await sync.runOnce().timeout(limit);
    debugPrint('Background sync: ${outcome.name}');
    return outcome != SyncOutcome.retryLater;
  } catch (e) {
    debugPrint('Background sync failed: $e');
    return false;
  } finally {
    sync?.dispose();
    await repository?.close();
  }
}
