import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException, gzip;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../domain/catalog_coffee.dart';
import 'api_client.dart';

/// The public files of the content server (`/data/*` and `/img/*`): App Check
/// only, never the ID token. Every method throws an [ApiException], the same
/// types as [ApiClient]; nothing is retried.
class ContentClient {
  ContentClient(
    this.baseUri,
    this._http,
    this._tokens, {
    this.timeout = const Duration(seconds: 15),
  });

  static const versionLimit = 256 * 1024;
  static const fileLimit = 20 * 1024 * 1024;
  static const unzippedLimit = 100 * 1024 * 1024;

  /// The data files that can be asked for.
  static final dataFilePattern = RegExp(r'^(coffees-\d+|roasters-\d+|patches/\d+-\d+)\.json\.gz$');

  final Uri baseUri;
  final Duration timeout;
  final http.Client _http;
  final TokenSource _tokens;

  /// `data/version.json`, decoded.
  Future<Map<String, Object?>> versionFile() async =>
      _object(await _get('/data/version.json', versionLimit));

  /// The bytes of a data [file] named by `version.json`, still gzipped.
  Future<Uint8List> dataFile(String file) async {
    if (!dataFilePattern.hasMatch(file)) throw const BadResponse();
    return _get('/data/$file', fileLimit);
  }

  /// The bytes of a catalog photo; [path] as published (see [CatalogPhoto]).
  Future<Uint8List> image(String path) async {
    if (!CatalogPhoto.pathPattern.hasMatch(path)) throw const BadResponse();
    return _get(path, fileLimit);
  }

  /// The JSON object inside a gzip file of at most [limit] bytes unzipped.
  static Map<String, Object?> unzipJson(Uint8List bytes, {int limit = unzippedLimit}) {
    final out = _Capped(limit);
    try {
      final input = gzip.decoder.startChunkedConversion(out);
      // In slices, so the limit stops a bomb early.
      for (var i = 0; i < bytes.length; i += 4096) {
        input.add(Uint8List.sublistView(bytes, i, i + 4096 < bytes.length ? i + 4096 : null));
      }
      input.close();
    } on FormatException {
      throw const BadResponse();
    }
    return _object(out.bytes.takeBytes());
  }

  static Map<String, Object?> _object(Uint8List bytes) {
    try {
      final json = jsonDecode(utf8.decode(bytes));
      if (json is Map<String, Object?>) return json;
    } on FormatException {
      // Below.
    }
    throw const BadResponse();
  }

  Future<Uint8List> _get(String path, int limit) async {
    final abort = Completer<void>();
    try {
      return await _send(path, limit, abort.future).timeout(timeout);
    } on SocketException {
      throw const ApiOffline();
    } on TimeoutException {
      throw const ApiOffline();
    } on http.ClientException {
      throw const ApiOffline();
    } finally {
      // Drops the connection of a request that was given up on.
      abort.complete();
    }
  }

  Future<Uint8List> _send(String path, int limit, Future<void> abort) async {
    final String appCheck;
    try {
      appCheck = await _tokens.appCheckToken();
    } on ApiException {
      rethrow;
    } catch (e) {
      // Without a network the App Check SDK fails too, with errors of its own:
      // only their text tells it apart.
      final text = '$e'.toLowerCase();
      throw text.contains('network') || text.contains('unable to resolve host')
          ? const ApiOffline()
          : const ApiUnavailable();
    }
    final request = http.AbortableRequest('GET', baseUri.resolve(path), abortTrigger: abort)
      // The token never follows a redirect to somewhere else.
      ..followRedirects = false
      ..headers['X-Firebase-AppCheck'] = appCheck;
    final response = await _http.send(request);
    final body = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (body.length + chunk.length > limit) throw const ApiTooLarge();
      body.add(chunk);
    }
    final bytes = body.takeBytes();
    switch (response.statusCode) {
      case 200:
        return bytes;
      // Here these two can only be about App Check.
      case 401 || 403:
        throw const ApiUnavailable();
      case 404:
        throw const ApiNotFound();
      default:
        throw apiErrorOf(http.Response.bytes(bytes, response.statusCode), null);
    }
  }
}

/// Collects the output of a decoder, up to [limit] bytes.
class _Capped extends ByteConversionSink {
  _Capped(this.limit);

  final int limit;
  final bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    if (bytes.length + chunk.length > limit) throw const ApiTooLarge();
    bytes.add(chunk);
  }

  @override
  void close() {}
}
