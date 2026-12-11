import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import 'lookup_result.dart';

/// Client for the Open Food Facts public API (ODbL, no key required).
/// https://openfoodfacts.github.io/openfoodfacts-documentation/
class OpenFoodFactsClient {
  OpenFoodFactsClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _host = 'world.openfoodfacts.org';
  static const _userAgent = 'Remembrew/1.0 (Android; open source app)';
  static const _fields =
      'code,product_name,generic_name,brands,image_front_url,image_url,'
      'quantity,product_quantity,categories_tags,labels_tags,origins,'
      'origins_tags,manufacturing_places';

  Map<String, String> get _headers => {'User-Agent': _userAgent};

  /// Returns null when the barcode is not in the database.
  Future<LookupResult?> byBarcode(String barcode) async {
    final uri = Uri.https(
        _host, '/api/v2/product/${barcode.trim()}.json', {'fields': _fields});
    final http.Response res;
    try {
      res = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 12));
    } catch (e) {
      throw LookupException('Could not reach Open Food Facts. Check your connection.');
    }
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) {
      throw LookupException('Open Food Facts error (${res.statusCode}).');
    }
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw LookupException('Open Food Facts sent an unexpected answer.');
    }
    if (json['status'] != 1 || json['product'] is! Map<String, dynamic>) return null;
    return parseProduct(json['product'] as Map<String, dynamic>,
        barcode: barcode.trim());
  }

  static const _searchHost = 'search.openfoodfacts.org';

  /// Free text search restricted to the "coffees" category.
  ///
  /// Uses the Search-a-licious API. The legacy `/cgi/search.pl` endpoint is
  /// rate limited for anonymous clients (only a few searches per minute) and
  /// answers 503 when the limit is hit, so it is only a fallback.
  Future<List<LookupResult>> searchByName(String query) async {
    try {
      return await _searchALicious(query);
    } on LookupException {
      return _legacySearch(query);
    }
  }

  Future<List<LookupResult>> _searchALicious(String query) async {
    final cleaned = query.replaceAll('"', ' ').trim();
    final uri = Uri.https(_searchHost, '/search', {
      'q': '$cleaned categories:"en:coffees"',
      'page_size': '20',
      'langs': 'en,es,ca,fr,it',
    });
    final json = await _getJson(uri, 'search');
    final hits = (json['hits'] as List?) ?? const [];
    return [
      for (final p in hits.cast<Map<String, dynamic>>())
        if (_text(p['product_name']).isNotEmpty)
          parseProduct(p, barcode: p['code'] as String?),
    ];
  }

  Future<List<LookupResult>> _legacySearch(String query) async {
    final uri = Uri.https(_host, '/cgi/search.pl', {
      'search_terms': query,
      'tagtype_0': 'categories',
      'tag_contains_0': 'contains',
      'tag_0': 'coffees',
      'search_simple': '1',
      'json': '1',
      'page_size': '20',
      'fields': _fields,
    });
    final json = await _getJson(uri, 'search');
    final products = (json['products'] as List?) ?? const [];
    return [
      for (final p in products.cast<Map<String, dynamic>>())
        if (_text(p['product_name']).isNotEmpty)
          parseProduct(p, barcode: p['code'] as String?),
    ];
  }

  Future<Map<String, dynamic>> _getJson(Uri uri, String what) async {
    final http.Response res;
    try {
      res = await _client
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      throw LookupException('Could not reach Open Food Facts. Check your connection.');
    }
    if (res.statusCode == 429 || res.statusCode == 503) {
      throw LookupException(
          'Open Food Facts is busy right now. Wait a minute and try again.');
    }
    if (res.statusCode != 200) {
      throw LookupException('Open Food Facts $what failed (${res.statusCode}).');
    }
    try {
      return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw LookupException('Open Food Facts sent an unexpected answer.');
    }
  }

  /// Fields come as a string (product API) or a list (search API).
  static List<String> _list(Object? v) => switch (v) {
        List l => l.map((e) => e.toString()).toList(),
        String s when s.isNotEmpty => s.split(','),
        _ => const [],
      };

  static String _text(Object? v) => switch (v) {
        String s => s.trim(),
        List l when l.isNotEmpty => l.first.toString().trim(),
        _ => '',
      };

  /// Removes language prefixes such as "xx:" or "en:".
  static String _untag(String s) => s.replaceFirst(RegExp(r'^[a-z]{2}:'), '').trim();

  /// Maps an Open Food Facts product to a prefilled coffee.
  static LookupResult parseProduct(Map<String, dynamic> p, {String? barcode}) {
    final categories = {
      ..._list(p['categories_tags']),
      ..._list(p['categories']),
    }.map((c) => c.toLowerCase()).toSet();
    final labels = {
      ..._list(p['labels_tags']),
      ..._list(p['labels']),
    }.map((l) => l.toLowerCase()).toSet();

    bool hasCat(List<String> needles) =>
        categories.any((c) => needles.any((n) => c.contains(n)));

    final form = hasCat(['ground-coffee', 'cafes-moulus', 'cafe-molido'])
        ? CoffeeForm.ground
        : CoffeeForm.wholeBean;
    final decaf = hasCat(['decaffeinated']) || labels.any((l) => l.contains('decaf'));

    final originText = [
      ..._list(p['origins']),
      ..._list(p['origins_tags']),
    ].join(' ').replaceAll('en:', '').replaceAll('-', ' ');
    final countries = detectCountries(originText);

    final brandList = _list(p['brands']).map(_untag).where((b) => b.isNotEmpty);
    final brands = brandList.isEmpty ? null : brandList.first;
    final name = _text(p['product_name']);

    final species = labels.any((l) => l.contains('100-arabica')) ||
            categories.any((c) => c.contains('arabica'))
        ? Species.arabica
        : null;

    final grams = (p['product_quantity'] is num)
        ? (p['product_quantity'] as num).round()
        : int.tryParse('${p['product_quantity'] ?? ''}');

    return LookupResult(
      source: LookupSource.openFoodFacts,
      imageUrl: (p['image_front_url'] ?? p['image_url']) as String?,
      weightG: grams,
      coffee: Coffee(
        name: name.isEmpty ? _text(p['generic_name']) : name,
        roaster: brands,
        packages: [CoffeePackage(form: form, weightG: grams, barcode: barcode)],
        isDecaf: decaf,
        species: species,
        composition:
            countries.length > 1 ? Composition.blend : Composition.singleOrigin,
        origins: [for (final c in countries) Origin(countryCode: c)],
      ),
    );
  }
}
