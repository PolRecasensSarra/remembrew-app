import '../../domain/account.dart';

/// Why a sign-in action failed, with what to tell the user.
enum AuthProblem {
  weakPassword('Use at least $minPasswordLength characters.'),
  invalidEmail("That email address isn't valid."),
  wrongCredentials('Wrong email or password.'),
  emailInUse('An account with this email already exists. Sign in instead.'),
  linkNeeded('This email already has an account. Sign in with your password '
      'to link Google.'),
  tooManyRequests('Too many attempts. Try again later.'),
  offline('No connection. Try again later.'),
  accountGone('This account is no longer available.'),
  cancelled(''),
  unknown('Something went wrong. Try again.');

  const AuthProblem(this.message);

  final String message;

  /// The problem behind a Firebase Auth error [code].
  static AuthProblem fromCode(String code) => switch (code) {
        'weak-password' || 'password-does-not-meet-requirements' => weakPassword,
        'invalid-email' || 'missing-email' => invalidEmail,
        'invalid-credential' ||
        'wrong-password' ||
        'invalid-login-credentials' ||
        'user-mismatch' =>
          wrongCredentials,
        'email-already-in-use' => emailInUse,
        'account-exists-with-different-credential' => linkNeeded,
        'too-many-requests' => tooManyRequests,
        'network-request-failed' => offline,
        'user-disabled' || 'user-not-found' || 'user-token-expired' => accountGone,
        _ => unknown,
      };
}

/// The shortest password the app and Firebase accept.
const minPasswordLength = 10;

class AuthFailure implements Exception {
  const AuthFailure(this.problem);

  final AuthProblem problem;

  @override
  String toString() => 'AuthFailure(${problem.name})';
}

/// Sign-in, kept behind an interface so tests never reach Firebase. Every
/// action throws an [AuthFailure].
abstract interface class AuthService {
  /// The signed-in account (null: nobody), first the current one and then on
  /// every change.
  Stream<SignedInAccount?> get changes;

  /// The uid of the account created by this run of the app, if any. Such an
  /// account has nothing in the cloud yet.
  String? get createdUid;

  /// Creates an account and sends the verification email.
  Future<void> signUp(String email, String password);

  /// Also links a Google sign-in left pending by [AuthProblem.linkNeeded].
  Future<void> signIn(String email, String password);

  Future<void> signInWithGoogle();

  Future<void> sendVerification();

  /// Reads the account again (verified email, deleted elsewhere…).
  Future<void> reload();

  /// Never says whether an account exists.
  Future<void> sendPasswordReset(String email);

  Future<void> changePassword(String current, String next);

  /// Proves again who is signing in, needed before deleting the account.
  Future<void> reauthenticateWithPassword(String password);

  Future<void> reauthenticateWithGoogle();

  Future<void> signOut();
}
