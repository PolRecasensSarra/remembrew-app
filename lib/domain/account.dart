/// Whose library this is. For now the library only lives on this phone;
/// accounts (sign in, sign out, delete) arrive with the Coffee DB.
sealed class Account {
  const Account();
}

/// No account: the library is saved on this phone only.
class LocalAccount extends Account {
  const LocalAccount();
}
