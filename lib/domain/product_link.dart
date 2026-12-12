import '../data/catalog/catalog_schema.g.dart' show CatalogLimits;

/// The link to a coffee on its roaster's website, or null when [text] is not
/// one. Same rule as the catalog: https, a real domain, 500 characters.
Uri? parseProductLink(String? text) {
  final link = text?.trim() ?? '';
  if (link.isEmpty || link.length > CatalogLimits.url || link.contains(RegExp(r'\s'))) {
    return null;
  }
  final uri = Uri.tryParse(link);
  if (uri == null || !uri.isScheme('https')) return null;
  return RegExp(r'^([a-z0-9-]+\.)+[a-z][a-z0-9-]+$').hasMatch(uri.host) ? uri : null;
}

/// What the form says about a product link; null when it is fine or empty.
String? productLinkError(String? text) =>
    (text ?? '').trim().isEmpty || parseProductLink(text) != null
        ? null
        : 'Use a full link that starts with https://';

/// The site alone, as people know it: "nomadcoffee.es".
String productLinkSite(Uri link) =>
    link.host.startsWith('www.') ? link.host.substring(4) : link.host;
