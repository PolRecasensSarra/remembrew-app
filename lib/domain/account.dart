/// Whose library this is.
sealed class Account {
  const Account();
}

/// No account: the library is saved on this phone only. Builds without a
/// backend (tests, the Windows preview).
class LocalAccount extends Account {
  const LocalAccount();
}

/// A signed-in account. Only what the app shows: no name, no photo.
class SignedInAccount extends Account {
  const SignedInAccount({
    required this.uid,
    required this.email,
    this.emailVerified = false,
    this.providers = const {},
  });

  /// Sign-in methods, as Firebase names them.
  static const passwordProvider = 'password';
  static const googleProvider = 'google.com';

  final String uid;
  final String email;
  final bool emailVerified;
  final Set<String> providers;

  bool get hasPassword => providers.contains(passwordProvider);

  @override
  bool operator ==(Object other) =>
      other is SignedInAccount &&
      other.uid == uid &&
      other.email == email &&
      other.emailVerified == emailVerified &&
      other.providers.length == providers.length &&
      other.providers.containsAll(providers);

  @override
  int get hashCode =>
      Object.hash(uid, email, emailVerified, Object.hashAllUnordered(providers));
}
