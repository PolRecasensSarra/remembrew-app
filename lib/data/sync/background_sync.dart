import 'package:workmanager/workmanager.dart';

import '../../core/env.dart';

/// The name of the pending upload, one at a time, and of its task.
const backgroundSyncName = 'library-sync';
const backgroundSyncTask = 'librarySync';

/// Uploads what is left once there is network, even if the app is not opened
/// again.
abstract interface class BackgroundSync {
  Future<void> schedule(String uid);
  Future<void> cancel();
}

/// Where there is no WorkManager (desktop, tests).
class NoBackgroundSync implements BackgroundSync {
  const NoBackgroundSync();

  @override
  Future<void> schedule(String uid) async {}

  @override
  Future<void> cancel() async {}
}

/// [BackgroundSync] on Android's WorkManager. Only calls into the plugin, so it
/// is left out of the coverage count.
class WorkmanagerBackgroundSync implements BackgroundSync {
  const WorkmanagerBackgroundSync(this.env);

  final AppEnv env;

  @override
  Future<void> schedule(String uid) => Workmanager().registerOneOffTask(
        backgroundSyncName,
        backgroundSyncTask,
        existingWorkPolicy: ExistingWorkPolicy.replace,
        constraints: Constraints(networkType: NetworkType.connected),
        initialDelay: Duration.zero,
        backoffPolicy: BackoffPolicy.exponential,
        backoffPolicyDelay: const Duration(minutes: 1),
        inputData: {'uid': uid, 'flavor': env.name},
      );

  @override
  Future<void> cancel() => Workmanager().cancelByUniqueName(backgroundSyncName);
}
