import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../domain/account.dart';
import '../api/api_client.dart';
import 'auth_service.dart';

/// [AuthService] on Firebase Auth. Only calls into the SDKs, so it is left out
/// of the coverage count: what can be decided without them is in
/// [AuthProblem] and the session.
class FirebaseAuthService implements AuthService {
  FirebaseAuthService([FirebaseAuth? auth]) : _auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth _auth;
  AuthCredential? _pending;
  String? _pendingEmail;
  Future<void>? _googleReady;

  User get _user => _auth.currentUser ?? (throw const AuthFailure(AuthProblem.accountGone));

  @override
  Stream<SignedInAccount?> get changes => _auth.userChanges().map((user) => user == null
      ? null
      : SignedInAccount(
          uid: user.uid,
          email: user.email ?? '',
          emailVerified: user.emailVerified,
          providers: {for (final p in user.providerData) p.providerId},
        ));

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(AuthProblem.fromCode(e.code));
    } on GoogleSignInException catch (e) {
      throw AuthFailure(e.code == GoogleSignInExceptionCode.canceled
          ? AuthProblem.cancelled
          : AuthProblem.unknown);
    }
  }

  @override
  String? createdUid;

  @override
  Future<void> signUp(String email, String password) => _guard(() async {
        final result =
            await _auth.createUserWithEmailAndPassword(email: email, password: password);
        createdUid = result.user?.uid;
        await result.user?.sendEmailVerification();
      });

  @override
  Future<void> signIn(String email, String password) => _guard(() async {
        final result =
            await _auth.signInWithEmailAndPassword(email: email, password: password);
        final pending = _pending;
        if (pending != null && _pendingEmail?.toLowerCase() == email.toLowerCase()) {
          await result.user?.linkWithCredential(pending);
        }
        _pending = null;
      });

  Future<(AuthCredential, String)> _googleCredential() async {
    await (_googleReady ??= GoogleSignIn.instance.initialize());
    final account = await GoogleSignIn.instance.authenticate();
    final idToken = account.authentication.idToken;
    return (GoogleAuthProvider.credential(idToken: idToken), account.email);
  }

  @override
  Future<void> signInWithGoogle() => _guard(() async {
        final (credential, email) = await _googleCredential();
        try {
          final result = await _auth.signInWithCredential(credential);
          if (result.additionalUserInfo?.isNewUser == true) createdUid = result.user?.uid;
        } on FirebaseAuthException catch (e) {
          if (e.code == 'account-exists-with-different-credential') {
            _pending = credential;
            _pendingEmail = email;
          }
          rethrow;
        }
      });

  @override
  Future<void> sendVerification() => _guard(() => _user.sendEmailVerification());

  @override
  Future<void> reload() => _guard(() => _user.reload());

  @override
  Future<void> sendPasswordReset(String email) => _guard(() async {
        try {
          await _auth.sendPasswordResetEmail(email: email);
        } on FirebaseAuthException catch (e) {
          if (e.code != 'user-not-found') rethrow;
        }
      });

  @override
  Future<void> changePassword(String current, String next) => _guard(() async {
        await _reauthenticate(current);
        await _user.updatePassword(next);
      });

  Future<void> _reauthenticate(String password) => _user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: _user.email!, password: password));

  @override
  Future<void> reauthenticateWithPassword(String password) =>
      _guard(() => _reauthenticate(password));

  @override
  Future<void> reauthenticateWithGoogle() => _guard(() async {
        final (credential, _) = await _googleCredential();
        await _user.reauthenticateWithCredential(credential);
      });

  @override
  Future<void> signOut() => _guard(() async {
        _pending = null;
        // So the next Google sign-in asks which account again.
        if (_googleReady != null) await GoogleSignIn.instance.signOut();
        await _auth.signOut();
      });
}

/// The tokens of each API request, from the SDKs (which cache and renew them).
class FirebaseTokenSource implements TokenSource {
  @override
  Future<String> appCheckToken() async =>
      await FirebaseAppCheck.instance.getToken() ?? (throw const ApiUnavailable());

  @override
  Future<String> idToken({bool forceRefresh = false}) async {
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken(forceRefresh);
      return token ?? (throw const SessionExpired());
    } on FirebaseAuthException catch (e) {
      throw e.code == 'network-request-failed'
          ? const ApiOffline()
          : const SessionExpired();
    }
  }
}
