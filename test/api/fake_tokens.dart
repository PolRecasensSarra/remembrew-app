import 'package:remembrew/data/api/api_client.dart';

/// Tokens `id-0`, `id-1`… (one more per forced refresh).
class FakeTokens implements TokenSource {
  var refreshes = 0;
  Object? appCheckError;
  Object? idTokenError;

  @override
  Future<String> appCheckToken() async {
    if (appCheckError != null) throw appCheckError!;
    return 'app-check';
  }

  @override
  Future<String> idToken({bool forceRefresh = false}) async {
    if (idTokenError != null) throw idTokenError!;
    if (forceRefresh) refreshes++;
    return 'id-$refreshes';
  }
}
