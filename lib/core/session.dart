import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api/account_api.dart';
import '../data/auth/auth_service.dart';
import '../data/coffee_repository.dart';
import '../data/freshness_notifications.dart';
import '../data/library_files.dart';
import '../data/photo_storage.dart';
import '../data/widgets/widget_updater.dart';
import '../domain/account.dart';
import '../l10n/l10n.dart';

sealed class SessionState {
  const SessionState();
}

/// Reading who is signed in, or switching libraries.
class SessionLoading extends SessionState {
  const SessionLoading();
}

class SignedOut extends SessionState {
  const SignedOut([this.notice]);

  /// Something to tell the user once.
  final String? notice;
}

class SignedIn extends SessionState {
  const SignedIn(this.account, this.library);

  final SignedInAccount account;
  final CoffeeRepository library;
}

class SessionFailed extends SessionState {
  const SessionFailed(this.error);

  final Object error;
}

/// Follows who is signed in and keeps that account's library open.
class SessionController extends ChangeNotifier {
  SessionController({
    required this.auth,
    required this.accountApi,
    required this.files,
    required this.prefs,
    this.clearWidgets = WidgetUpdater.clear,
  });

  final AuthService auth;
  final AccountApi accountApi;
  final LibraryFiles files;
  final SharedPreferences prefs;

  /// Empties the home screen widgets: they must not keep showing the library
  /// of someone who has left.
  final Future<void> Function() clearWidgets;

  SessionState get state => _state;
  SessionState _state = const SessionLoading();

  StreamSubscription<SignedInAccount?>? _subscription;
  Future<void> _queue = Future.value();

  /// Why the next sign-out happens, when the app started it.
  String? _notice;
  bool _leaving = false;

  void start() {
    _subscription ??= auth.changes.listen((account) {
      // One change at a time: opening and closing files must not overlap.
      _queue = _queue.then((_) => _apply(account));
    });
  }

  void _set(SessionState next) {
    _state = next;
    notifyListeners();
  }

  Future<void> _apply(SignedInAccount? account) async {
    try {
      final current = _state;
      if (current is SignedIn && account?.uid == current.account.uid) {
        if (account != current.account) _set(SignedIn(account!, current.library));
        return;
      }
      if (current is SignedIn) await _close(current.library);
      await files.finishPendingDelete();
      if (account == null) {
        await clearWidgets();
        // Signed out by something else than the user: say so once.
        final unexpected = current is SignedIn && !_leaving;
        final notice =
            _notice ?? (unexpected ? AuthProblem.accountGone.message : null);
        _notice = null;
        _leaving = false;
        _set(SignedOut(notice ?? (current is SignedOut ? current.notice : null)));
        return;
      }
      _set(const SessionLoading());
      final library = CoffeeRepository(await files.open(account.uid));
      PhotoStorage.accountFolder = account.uid;
      await FreshnessNotifications.reschedule(library,
          enabled: prefs.getBool('${account.uid}.freshnessNotifications') ?? false);
      _set(SignedIn(account, library));
    } catch (e) {
      _set(SessionFailed(e));
    }
  }

  Future<void> _close(CoffeeRepository library) async {
    // The app leaves the screen before its database closes.
    _set(const SessionLoading());
    await FreshnessNotifications.reschedule(library, enabled: false);
    PhotoStorage.accountFolder = null;
    await clearWidgets();
    await library.close();
  }

  /// Nothing on the phone is removed.
  Future<void> signOut() async {
    _leaving = true;
    await auth.signOut();
  }

  /// The account was deleted or disabled elsewhere: its files stay.
  Future<void> sessionGone() async {
    _notice = AuthProblem.accountGone.message;
    await auth.signOut();
  }

  /// Reads the account again (verified email, deleted elsewhere). Does
  /// nothing without a connection.
  Future<void> refresh() async {
    if (_state is! SignedIn) return;
    try {
      await auth.reload();
    } on AuthFailure catch (e) {
      if (e.problem == AuthProblem.accountGone) await sessionGone();
    }
  }

  /// Deletes the account in the cloud and, only then, its library on this
  /// phone. Call after signing in again. Throws without removing anything.
  Future<void> deleteAccount() async {
    final current = _state;
    if (current is! SignedIn) return;
    await accountApi.deleteMe();
    // Remembered first, so a cut here still removes the files next time.
    await prefs.setString(LibraryFiles.pendingDeleteKey, current.account.uid);
    _notice = l10n.accountDeleted;
    await auth.signOut();
  }

  /// Waits for the changes received so far to be applied.
  @visibleForTesting
  Future<void> get settled => _queue;

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
