import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/router.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../data/api/barcode_api.dart';
import '../../data/api/report_api.dart';
import '../../data/catalog/catalog_photos.dart';
import '../../data/catalog/catalog_sync.dart';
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
  });

  final SessionController session;

  /// The catalog shared by every account.
  final CatalogSync? catalog;

  /// The catalog photos, shared by every account too.
  final CatalogPhotos? photos;

  final BarcodeApi? barcodes;

  /// Whether the phone has a network, now and on each change.
  final Stream<bool>? network;

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> with WidgetsBindingObserver {
  SessionController get _session => widget.session;

  /// Whose app is on screen.
  String? _uid;

  StreamSubscription<bool>? _network;

  /// Null until [SessionGate.network] has said.
  bool? _online;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.addListener(_changed);
    _changed();
    _network = widget.network?.distinct().listen(_networkChanged);
  }

  void _networkChanged(bool online) {
    _online = online;
    // The check after getting it back needs someone signed in.
    if (_session.state is SignedIn) unawaited(widget.catalog?.networkChanged(online: online));
  }

  @override
  void dispose() {
    unawaited(_network?.cancel());
    _session.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _session.refresh();
    if (_session.state is SignedIn) unawaited(widget.catalog?.syncIfStale());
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
    _uid = uid;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final state = _session.state;
    if (state is SignedIn) {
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
        ],
        child: const RemembrewApp(),
      );
    }
    final theme = _session.prefs.getString('themeMode');
    return MaterialApp(
      title: 'Remembrew',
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
                    Text("Couldn't open your library: $error", textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    OutlinedButton(onPressed: _session.signOut, child: const Text('Sign out')),
                  ],
                ),
              ),
            ),
          ),
        _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
      },
    );
  }
}
