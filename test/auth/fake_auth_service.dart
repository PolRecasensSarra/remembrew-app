import 'dart:async';

import 'package:remembrew/data/auth/auth_service.dart';
import 'package:remembrew/domain/account.dart';

class FakeUser {
  FakeUser(this.uid, this.email, this.password,
      {this.verified = false, Set<String>? providers})
      : providers = providers ?? {SignedInAccount.passwordProvider};

  final String uid;
  final String email;
  String? password;
  bool verified;
  final Set<String> providers;
}

/// Firebase Auth in memory, with the behaviour the app relies on.
class FakeAuthService implements AuthService {
  final users = <String, FakeUser>{};
  final calls = <String>[];
  FakeUser? current;

  /// The Google account the system chooser picks.
  String googleEmail = 'google@example.com';

  /// Thrown by the next call, once.
  AuthProblem? fail;

  /// The account was removed outside the app: the next reload says so.
  bool gone = false;

  final _changes = StreamController<SignedInAccount?>.broadcast(sync: true);
  String? _pendingGoogle;
  var _next = 1;

  FakeUser addUser(String email, String password, {Set<String>? providers}) =>
      users[email] = FakeUser('u${_next++}', email, password, providers: providers);

  SignedInAccount? get account => current == null
      ? null
      : SignedInAccount(
          uid: current!.uid,
          email: current!.email,
          emailVerified: current!.verified,
          providers: {...current!.providers},
        );

  @override
  Stream<SignedInAccount?> get changes async* {
    yield account;
    yield* _changes.stream;
  }

  void emit() => _changes.add(account);

  void _call(String name) {
    calls.add(name);
    final problem = fail;
    if (problem != null) {
      fail = null;
      throw AuthFailure(problem);
    }
  }

  void _enter(FakeUser user) {
    current = user;
    emit();
  }

  @override
  String? createdUid;

  @override
  Future<void> signUp(String email, String password) async {
    _call('signUp');
    if (users.containsKey(email)) throw const AuthFailure(AuthProblem.emailInUse);
    final user = addUser(email, password);
    createdUid = user.uid;
    _enter(user);
  }

  @override
  Future<void> signIn(String email, String password) async {
    _call('signIn');
    final user = users[email];
    if (user == null || user.password != password) {
      throw const AuthFailure(AuthProblem.wrongCredentials);
    }
    if (_pendingGoogle == email) user.providers.add(SignedInAccount.googleProvider);
    _pendingGoogle = null;
    _enter(user);
  }

  @override
  Future<void> signInWithGoogle() async {
    _call('signInWithGoogle');
    var user = users[googleEmail];
    if (user != null && !user.providers.contains(SignedInAccount.googleProvider)) {
      _pendingGoogle = googleEmail;
      throw const AuthFailure(AuthProblem.linkNeeded);
    }
    if (user == null) {
      user = users[googleEmail] = FakeUser('u${_next++}', googleEmail, null,
          verified: true, providers: {SignedInAccount.googleProvider});
      createdUid = user.uid;
    }
    _enter(user);
  }

  @override
  Future<void> sendVerification() async => _call('sendVerification');

  @override
  Future<void> reload() async {
    _call('reload');
    if (gone) throw const AuthFailure(AuthProblem.accountGone);
    emit();
  }

  @override
  Future<void> sendPasswordReset(String email) async => _call('sendPasswordReset');

  @override
  Future<void> changePassword(String currentPassword, String next) async {
    _call('changePassword');
    if (current!.password != currentPassword) {
      throw const AuthFailure(AuthProblem.wrongCredentials);
    }
    current!.password = next;
  }

  @override
  Future<void> reauthenticateWithPassword(String password) async {
    _call('reauthenticateWithPassword');
    if (current!.password != password) {
      throw const AuthFailure(AuthProblem.wrongCredentials);
    }
  }

  @override
  Future<void> reauthenticateWithGoogle() async => _call('reauthenticateWithGoogle');

  @override
  Future<void> signOut() async {
    _call('signOut');
    current = null;
    emit();
  }
}
