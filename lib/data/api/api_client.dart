import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'api_exception.dart';

export 'api_exception.dart';

/// Where the two tokens of every request come from.
abstract interface class TokenSource {
  /// The App Check token: proof that the request comes from the app.
  Future<String> appCheckToken();

  /// The signed-in user's ID token; [forceRefresh] asks for a new one.
  Future<String> idToken({bool forceRefresh = false});
}

/// A successful answer. [body] is the decoded JSON object, or null when there
/// is none. It comes from the network: validate it before use.
class ApiResponse {
  const ApiResponse(this.status, this.body, {this.bytes, this.headers = const {}});

  final int status;
  final Map<String, Object?>? body;

  /// The body as it came, for the calls made with `raw` (photos).
  final Uint8List? bytes;

  /// The response headers (lower-case names), for the calls made with `raw`.
  final Map<String, String> headers;
}

/// Calls to `/v1/*`: tokens, timeouts, retries and typed errors.
class ApiClient {
  ApiClient(
    this.baseUri,
    this._http,
    this._tokens, {
    this.timeout = const Duration(seconds: 15),
    Future<void> Function(Duration)? sleeper,
    Random? random,
  })  : _sleep = sleeper ?? Future<void>.delayed,
        _random = random ?? Random();

  /// Waits before the first, second and third retry.
  static const retryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
  ];

  final Uri baseUri;
  final Duration timeout;
  final http.Client _http;
  final TokenSource _tokens;
  final Future<void> Function(Duration) _sleep;
  final Random _random;

  /// Sends [method] [path]. Retries only what a retry can fix: no network, a
  /// timeout or a server error. Every write of the API is safe to repeat.
  /// Throws an [ApiException].
  Future<ApiResponse> send(
    String method,
    String path, {
    Object? body,
    bool freshIdToken = false,
  }) =>
      _send(() {
        final request = http.Request(method, baseUri.resolve(path));
        if (body != null) {
          request.headers['Content-Type'] = 'application/json';
          request.bodyBytes = utf8.encode(jsonEncode(body));
        }
        return request;
      }, freshIdToken: freshIdToken);

  /// Like [send], with a `multipart/form-data` body. No attempt is made once
  /// [cancelled] says so: the account asking may have gone.
  Future<ApiResponse> sendMultipart(
    String method,
    String path, {
    Map<String, String> fields = const {},
    Map<String, List<int>> files = const {},
    bool freshIdToken = false,
    bool Function()? cancelled,
  }) =>
      _send(() {
        if (cancelled?.call() ?? false) throw const ApiUnavailable();
        return http.MultipartRequest(method, baseUri.resolve(path))
          ..fields.addAll(fields)
          ..files.addAll([
            for (final file in files.entries)
              http.MultipartFile.fromBytes(file.key, file.value, filename: file.key),
          ]);
      }, freshIdToken: freshIdToken);

  /// Like [send], with [body] as it is and its [contentType] (a photo). The
  /// answer is JSON as usual.
  Future<ApiResponse> sendBytes(
    String method,
    String path,
    Uint8List body, {
    required String contentType,
    bool freshIdToken = false,
  }) =>
      _send(() {
        final request = http.Request(method, baseUri.resolve(path));
        request.headers['Content-Type'] = contentType;
        request.bodyBytes = body;
        return request;
      }, freshIdToken: freshIdToken);

  /// A `GET` whose answer is bytes, not JSON (a photo). Errors are JSON as
  /// always.
  Future<ApiResponse> getBytes(String path, {bool freshIdToken = false}) => _send(
        () => http.Request('GET', baseUri.resolve(path)),
        freshIdToken: freshIdToken,
        raw: true,
      );

  Future<ApiResponse> _send(
    http.BaseRequest Function() build, {
    required bool freshIdToken,
    bool raw = false,
  }) async {
    var refresh = freshIdToken;
    var renewed = false;
    var retries = 0;
    while (true) {
      final http.Response response;
      try {
        response = await _once(build, refresh);
      } on ApiException {
        rethrow;
      } catch (e) {
        if (e is! SocketException && e is! TimeoutException && e is! http.ClientException) {
          rethrow;
        }
        if (retries >= retryDelays.length) throw const ApiOffline();
        await _backOff(retries++);
        continue;
      }
      refresh = false;

      final status = response.statusCode;
      if (raw && status >= 200 && status < 300) {
        return ApiResponse(status, null, bytes: response.bodyBytes, headers: {
          for (final h in response.headers.entries) h.key.toLowerCase(): h.value,
        });
      }
      final json = _decode(response);
      if (status >= 200 && status < 300) {
        if (json == null && response.bodyBytes.isNotEmpty) throw const BadResponse();
        return ApiResponse(status, json);
      }
      if (status == 401 && !renewed) {
        renewed = true;
        refresh = true;
        continue;
      }
      final error = apiErrorOf(response, json);
      if (status >= 500 && error is! ApiLockdown && error is! ApiOffline &&
          retries < retryDelays.length) {
        await _backOff(retries++);
        continue;
      }
      throw error;
    }
  }

  Future<void> _backOff(int retry) =>
      _sleep(retryDelays[retry] + Duration(milliseconds: _random.nextInt(500)));

  Future<http.Response> _once(http.BaseRequest Function() build, bool refresh) async {
    final String appCheck;
    final String idToken;
    try {
      appCheck = await _tokens.appCheckToken();
      idToken = await _tokens.idToken(forceRefresh: refresh);
    } on ApiException {
      rethrow;
    } catch (e) {
      throw tokenErrorOf(e);
    }
    // Built after the tokens: a request can be sent only once.
    final request = build()
      // The tokens never follow a redirect to somewhere else.
      ..followRedirects = false
      ..headers['X-Firebase-AppCheck'] = appCheck
      ..headers['Authorization'] = 'Bearer $idToken';
    return _http.send(request).then(http.Response.fromStream).timeout(timeout);
  }

  static Map<String, Object?>? _decode(http.Response response) {
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      return json is Map<String, Object?> ? json : null;
    } on FormatException {
      return null;
    }
  }
}

/// The typed error of a token that could not be got. Without a network the App
/// Check SDK fails with errors of its own: only their text tells it apart.
ApiException tokenErrorOf(Object error) {
  final text = '$error'.toLowerCase();
  return text.contains('network') || text.contains('unable to resolve host')
      ? const ApiOffline()
      : const ApiUnavailable();
}

/// The typed error of a response that is not a success. [json] is its decoded
/// body, or null. Shared by every client of the Coffee DB.
ApiException apiErrorOf(http.Response response, Map<String, Object?>? json) {
  final error = json?['error'];
  final fields = error is Map<String, Object?> ? error : const <String, Object?>{};
  final byCode = switch (fields['code']) {
    'duplicate' => ApiDuplicate(
        fields['existing'] is Map<String, Object?>
            ? fields['existing'] as Map<String, Object?>
            : null),
    'rateLimited' => const ApiRateLimited(),
    'lockdown' => const ApiLockdown(),
    'unauthorized' => const SessionExpired(),
    'forbidden' => ApiForbidden(reauthenticate: fields['reauthenticate'] == true),
    'invalid' => const ApiInvalid(),
    'notFound' => const ApiNotFound(),
    'conflict' => const ApiConflict(),
    'tooLarge' => const ApiTooLarge(),
    'internal' => const ApiInternal(),
    _ => null,
  };
  if (byCode != null) return byCode;
  // Not from the API: Cloudflare's own limits (429, error 1027) mean the
  // same to the user as having no network.
  if (response.statusCode == 429 || response.body.contains('error code: 1027')) {
    return const ApiOffline();
  }
  if (response.statusCode == 401) return const SessionExpired();
  if (response.statusCode >= 500) return const ApiInternal();
  return const BadResponse();
}
