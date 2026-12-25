import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/router.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../data/api/barcode_api.dart';
import '../../data/api/coffee_api.dart';
import '../../data/api/report_api.dart';
import '../../data/catalog/catalog_photos.dart';
import '../../data/catalog/catalog_sync.dart';
import '../../data/catalog/library_reconciler.dart' show EditingCoffees;
import '../../data/catalog/photo_encoder.dart';
import '../../data/catalog/upload_queue.dart';
import '../../data/freshness_notifications.dart';
import '../../data/sync/background_sync.dart';
import '../../data/sync/library_photo_api.dart';
import '../../data/sync/library_store.dart';
import '../../data/sync/library_sync.dart';
import '../../data/sync/library_sync_api.dart';
import '../../data/sync/photo_sync.dart';
import '../../data/widgets/widget_updater.dart';
import '../../l10n/l10n.dart';
import '../../l10n/language_host.dart';
import '../../main.dart';
import 'welcome_screen.dart';

/// Welcome without a session; the app, on that account's library, with one.
/// Every account gets its own providers, so nothing read from one library can
/// show up in another.
class SessionGate extends StatefulWidget {
  const SessionGate({
    super.key,
    required this.session,
    this.catalog,
    this.photos,
    this.barcodes,
    this.network,
    this.coffees,
    this.photoEncoder,
    this.librarySync,
    this.backgroundSync = const NoBackgroundSync(),
    this.appVersion = '',
    this.widgetRoutes,
    this.notificationRoutes,
  });

  final SessionController session;

  /// The catalog shared by every account.
  final CatalogSync? catalog;

  /// The catalog photos, shared by every account too.
  final CatalogPhotos? photos;

  final BarcodeApi? barcodes;

  /// Whether the phone has a network, now and on each change.
  final Stream<bool>? network;

  /// Sends new coffees to the Coffee DB; without it nothing is sent.
  final CoffeeApi? coffees;
  final PhotoEncoder? photoEncoder;

  /// The library in the cloud; without it nothing is synced.
  final LibrarySyncApi? librarySync;

  /// Uploads what is left after the app is gone.
  final BackgroundSync backgroundSync;

  /// A coffee the server refused is sent again by another version.
  final String appVersion;

  /// The routes asked for from the home screen widgets; those of the phone by
  /// default.
  final Stream<String>? widgetRoutes;

  /// The routes asked for from a notification; those of the phone by default.
  final Stream<String>? notificationRoutes;

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> with WidgetsBindingObserver {
  SessionController get _session => widget.session;

  /// Whose app is on screen.
  String? _uid;

  StreamSubscription<bool>? _network;
  StreamSubscription<String>? _widgetRoutes;
  StreamSubscription<String>? _notificationRoutes;

  /// Asked for from a widget or a notification, until the library is on screen.
  String? _pendingRoute;

  /// Null until [SessionGate.network] has said.
  bool? _online;

  /// The open library's coffees in the edit form, and its queue.
  EditingCoffees _editing = EditingCoffees();
  UploadQueue? _uploads;
  LibrarySync? _sync;

  /// A spinner stays while a phone with nothing gets the account's library.
  bool _restoring = false;
  bool _verified = false;

  AppLifecycleState _lifecycle = AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_changed);
    _changed();
    _network = widget.network?.distinct().listen(_networkChanged);
    _widgetRoutes = (widget.widgetRoutes ?? WidgetUpdater.routes)?.listen(_asked);
    _notificationRoutes =
        (widget.notificationRoutes ??
                (FreshnessNotifications.supported ? FreshnessNotifications.openedRoutes() : null))
            ?.listen(_asked);
  }

  void _asked(String route) {
    _pendingRoute = route;
    _openPending();
  }

  /// Opens what was tapped on a widget or a notification, once its library is on screen. Signed
  /// out it is dropped: it was about somebody's library.
  void _openPending() {
    if (_pendingRoute == null) return;
    final state = _session.state;
    if (state is SignedOut) _pendingRoute = null;
    if (state is! SignedIn || _restoring) return;
    // After the frame: a new session goes to the first tab before.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final route = _pendingRoute;
      if (!mounted || route == null || _session.state is! SignedIn || _restoring) return;
      _pendingRoute = null;
      if (appRouter.state.matchedLocation == route) return;
      // Pushed, so going back returns to where the user was, a half-filled
      // form included; Stats is a page of a tab.
      if (route == '/you/stats') {
        appRouter.go(route);
      } else {
        unawaited(appRouter.push(route));
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _networkChanged(bool online) {
    _online = online;
    // Nothing more will come now: in, with what there is.
    if (!online && _restoring) {
      setState(() => _restoring = false);
      _openPending();
    }
    // The check after getting it back needs someone signed in.
    if (_session.state is SignedIn) unawaited(widget.catalog?.networkChanged(online: online));
    if (online) {
      unawaited(_uploads?.request(UploadTrigger.network));
      unawaited(_sync?.request(SyncTrigger.network));
    }
  }

  @override
  void dispose() {
    _uploads?.dispose();
    _sync?.dispose();
    unawaited(_network?.cancel());
    unawaited(_widgetRoutes?.cancel());
    unawaited(_notificationRoutes?.cancel());
    _session.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final previous = _lifecycle;
    _lifecycle = state;
    // Losing the focus, not only `paused`: swiped away from the recent apps,
    // Android kills the app before it hears of being paused.
    if (state == AppLifecycleState.inactive && previous == AppLifecycleState.resumed) {
      unawaited(_leaving());
    }
    if (state == AppLifecycleState.paused) unawaited(_sync?.request(SyncTrigger.paused));
    if (state != AppLifecycleState.resumed) return;
    _session.refresh();
    if (_session.state case SignedIn(:final library)) {
      unawaited(widget.catalog?.syncIfStale());
      // Photos still missing, and the day.
      unawaited(WidgetUpdater.update(library, widget.photos));
    }
    unawaited(_uploads?.request(UploadTrigger.resumed));
    unawaited(_resumed());
  }

  /// Leaves the upload to Android, in case the app does not live to do it.
  Future<void> _leaving() async {
    final sync = _sync;
    final uid = _uid;
    if (sync == null || uid == null) return;
    try {
      if (await sync.hasUnsent()) await widget.backgroundSync.schedule(uid);
    } catch (e) {
      debugPrint('Background sync not scheduled: $e');
    }
  }

  Future<void> _resumed() async {
    final sync = _sync;
    if (sync == null) return;
    await _cancelBackground();
    // The background task may have written settings meanwhile.
    await _session.prefs.reload();
    if (sync != _sync) return;
    sync.settingsReloaded();
    await sync.request(SyncTrigger.resumed);
  }

  Future<void> _cancelBackground() async {
    try {
      await widget.backgroundSync.cancel();
    } catch (e) {
      debugPrint('Background sync not cancelled: $e');
    }
  }

  void _changed() {
    final state = _session.state;
    final uid = state is SignedIn ? state.account.uid : null;
    // The photos the open library shows are the last to be deleted.
    widget.photos?.keep = state is SignedIn ? () => libraryCatalogPhotos(state.library.db) : null;
    // A new session starts on the first tab.
    if (uid != null && uid != _uid) {
      appRouter.go('/');
      // What was heard about the network while nobody was signed in.
      if (_online case final online?) unawaited(widget.catalog?.networkChanged(online: online));
      // A library was opened: look for a newer catalog, without waiting.
      unawaited(widget.catalog?.syncIfStale());
    }
    if (uid != _uid) {
      // Before the library closes.
      _uploads?.dispose();
      _uploads = null;
      _sync?.dispose();
      _sync = null;
      if (_uid != null) unawaited(_cancelBackground());
      _restoring = false;
      _editing = EditingCoffees();
      if (state is SignedIn) {
        _openUploads(state);
        _openSync(state);
        unawaited(WidgetUpdater.update(state.library, widget.photos));
      }
    } else if (state is SignedIn && state.account.emailVerified && !_verified) {
      // Verified just now: what waited for it can go.
      unawaited(_uploads?.request(UploadTrigger.resumed));
    }
    _verified = state is SignedIn && state.account.emailVerified;
    _uid = uid;
    setState(() {});
    _openPending();
  }

  void _openUploads(SignedIn state) {
    final api = widget.coffees;
    final encoder = widget.photoEncoder;
    if (api == null || encoder == null) return;
    _uploads = UploadQueue(
      repository: state.library,
      catalog: widget.catalog?.database,
      api: api,
      encoder: encoder,
      prefs: _session.prefs,
      settingsPrefix: accountSettingsPrefix(state.account),
      editing: _editing,
      appVersion: widget.appVersion,
      emailVerified: () {
        final current = _session.state;
        return current is SignedIn && current.account.emailVerified;
      },
    );
    unawaited(_uploads!.request(UploadTrigger.opened));
  }

  void _openSync(SignedIn state) {
    final api = widget.librarySync;
    if (api == null) return;
    _sync = LibrarySync(
      repository: state.library,
      api: api,
      settings: SyncSettings(_session.prefs, accountSettingsPrefix(state.account)),
      onSessionExpired: _session.sessionGone,
      photos: PhotoSync(
        repository: state.library,
        api: LibraryPhotoApi(api.client),
        encoder: WebpPhotoEncoder(),
      ),
    );
    unawaited(_cancelBackground());
    // An account just created has nothing to wait for.
    if (_online == false || _session.auth.createdUid == state.account.uid) {
      unawaited(_sync!.request(SyncTrigger.opened));
      return;
    }
    _restoring = true;
    unawaited(_restore(_sync!, state));
  }

  /// The first sync. It is only waited for when this phone has nothing of the
  /// account: never synced and an empty library.
  Future<void> _restore(LibrarySync sync, SignedIn state) async {
    var empty = false;
    try {
      empty = await isUnsyncedAndEmpty(state.library.db);
    } catch (e) {
      debugPrint('Library not read: $e');
    }
    if (!mounted || sync != _sync) return;
    if (empty && _restoring) {
      await sync.restore();
    } else {
      unawaited(sync.request(SyncTrigger.opened));
    }
    if (!mounted || sync != _sync || !_restoring) return;
    setState(() => _restoring = false);
    _openPending();
  }

  @override
  Widget build(BuildContext context) {
    final state = _session.state;
    if (state is SignedIn && !_restoring) {
      return ProviderScope(
        key: ValueKey(state.account.uid),
        overrides: [
          repositoryProvider.overrideWithValue(state.library),
          sharedPrefsProvider.overrideWithValue(_session.prefs),
          accountProvider.overrideWithValue(state.account),
          sessionProvider.overrideWithValue(_session),
          authServiceProvider.overrideWithValue(_session.auth),
          accountApiProvider.overrideWithValue(_session.accountApi),
          catalogSyncProvider.overrideWithValue(widget.catalog),
          catalogPhotosProvider.overrideWithValue(widget.photos),
          barcodeApiProvider.overrideWithValue(widget.barcodes),
          reportApiProvider
              .overrideWithValue(ReportApi(_session.accountApi.client)),
          editingCoffeesProvider.overrideWithValue(_editing),
          uploadQueueProvider.overrideWithValue(_uploads),
          librarySyncProvider.overrideWithValue(_sync),
        ],
        child: const RemembrewApp(),
      );
    }
    final theme = _session.prefs.getString('themeMode');
    return LanguageHost(
      language: AppLanguage.read(_session.prefs),
      builder: (context, locale) => MaterialApp(
        title: 'Remembrew',
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.values.firstWhere((m) => m.name == theme,
            orElse: () => ThemeMode.system),
        home: switch (state) {
          SignedOut(:final notice) => WelcomeScreen(auth: _session.auth, notice: notice),
          SessionFailed(:final error) => Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(l10n.couldntOpenLibrary('$error'), textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      OutlinedButton(onPressed: _session.signOut, child: Text(l10n.signOut)),
                    ],
                  ),
                ),
              ),
            ),
          _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
        },
      ),
    );
  }
}
