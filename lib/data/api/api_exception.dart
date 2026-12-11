/// Why a call to the Coffee DB API failed. The app decides what to show by the
/// type, never by the server's text.
sealed class ApiException implements Exception {
  const ApiException();

  @override
  String toString() => '$runtimeType';
}

/// 409 `duplicate`. [existing] is the coffee that is already there, if sent.
class ApiDuplicate extends ApiException {
  const ApiDuplicate([this.existing]);

  final Map<String, Object?>? existing;
}

class ApiRateLimited extends ApiException {
  const ApiRateLimited();
}

/// The service is read-only for a while.
class ApiLockdown extends ApiException {
  const ApiLockdown();
}

/// The sign-in is no longer valid, even with a fresh token.
class SessionExpired extends ApiException {
  const SessionExpired();
}

class ApiForbidden extends ApiException {
  const ApiForbidden({this.reauthenticate = false});

  /// The action needs a recent sign-in: ask again and retry.
  final bool reauthenticate;
}

class ApiInvalid extends ApiException {
  const ApiInvalid();
}

class ApiNotFound extends ApiException {
  const ApiNotFound();
}

class ApiConflict extends ApiException {
  const ApiConflict();
}

class ApiTooLarge extends ApiException {
  const ApiTooLarge();
}

class ApiInternal extends ApiException {
  const ApiInternal();
}

/// No network, or the service cannot be reached.
class ApiOffline extends ApiException {
  const ApiOffline();
}

/// This build cannot prove it is the app (App Check), so it cannot ask.
class ApiUnavailable extends ApiException {
  const ApiUnavailable();
}

/// The answer does not have the expected shape.
class BadResponse extends ApiException {
  const BadResponse();
}
