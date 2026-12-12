import 'api_client.dart';

/// The account as the API knows it (`GET /v1/me`). No email or name: those
/// stay in Firebase Auth.
class Me {
  const Me({
    required this.notifyByEmail,
    required this.acceptedTermsVersion,
    required this.pendingCount,
    required this.approvedCount,
    required this.submittedToday,
    required this.banned,
    required this.isAdmin,
    required this.pendingLimit,
    required this.perDayLimit,
  });

  /// Validates an answer; extra fields are ignored. Throws [BadResponse].
  factory Me.fromJson(Map<String, Object?>? json) {
    final limits = json?['limits'];
    if (json == null || limits is! Map<String, Object?>) throw const BadResponse();
    T field<T>(Map<String, Object?> map, String name) {
      final value = map[name];
      if (value is! T) throw const BadResponse();
      return value;
    }

    return Me(
      notifyByEmail: field(json, 'notifyByEmail'),
      acceptedTermsVersion: field<int?>(json, 'acceptedTermsVersion'),
      pendingCount: field(json, 'pendingCount'),
      approvedCount: field(json, 'approvedCount'),
      submittedToday: field(json, 'submittedToday'),
      banned: field(json, 'banned'),
      isAdmin: field(json, 'isAdmin'),
      pendingLimit: field(limits, 'pending'),
      perDayLimit: field(limits, 'perDay'),
    );
  }

  final bool notifyByEmail;
  final int? acceptedTermsVersion;
  final int pendingCount;
  final int approvedCount;
  final int submittedToday;
  final bool banned;
  final bool isAdmin;
  final int pendingLimit;
  final int perDayLimit;
}

/// `/v1/me`: the signed-in account.
class AccountApi {
  const AccountApi(this._client);

  /// Calls a big library may need before the account is fully gone.
  static const maxDeleteCalls = 20;

  static const _path = '/v1/me';

  final ApiClient _client;

  /// The client of this backend, for its other endpoints.
  ApiClient get client => _client;

  Future<Me> getMe() async => Me.fromJson((await _client.send('GET', _path)).body);

  Future<Me> setNotifyByEmail(bool value) async => Me.fromJson(
      (await _client.send('PATCH', _path, body: {'notifyByEmail': value})).body);

  /// Deletes the account and its cloud data. Needs a sign-in of the last few
  /// minutes (else [ApiForbidden] with `reauthenticate`). Safe to call again
  /// if it fails halfway.
  Future<void> deleteMe() async {
    for (var call = 0; call < maxDeleteCalls; call++) {
      // A fresh token carries the time of the sign-in just made.
      final response = await _client.send('DELETE', _path, freshIdToken: call == 0);
      // 202: there is still data left to delete.
      if (response.status != 202) return;
    }
    throw const ApiInternal();
  }
}
