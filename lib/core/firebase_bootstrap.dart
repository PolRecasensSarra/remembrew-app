import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';

import 'env.dart';

/// Starts Firebase and App Check for a build with a backend. Which project it
/// talks to comes from the flavor's `google-services.json`.
///
/// Only native calls, so it is left out of the coverage count.
Future<void> startFirebase(AppEnv env) async {
  if (!env.hasBackend) return;
  await Firebase.initializeApp();
  const debugToken = String.fromEnvironment('APP_CHECK_DEBUG_TOKEN');
  await FirebaseAppCheck.instance.activate(
    providerAndroid: env == AppEnv.prod
        ? const AndroidPlayIntegrityProvider()
        // Without a token the SDK makes one up and prints it in logcat.
        : const AndroidDebugProvider(
            debugToken: debugToken == '' ? null : debugToken),
  );
}
