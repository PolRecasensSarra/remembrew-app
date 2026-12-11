import '../data/catalog/catalog_schema.g.dart';

final _separators = RegExp(r'[,;/|+&\n\r]|\s+(?:y|and)\s+', caseSensitive: false);

final Map<String, String> _known = {
  for (final v in catalogVarieties) v.toLowerCase(): v,
};

/// The spelling of the list of known varieties when [variety] matches one
/// without regard to case ("bourbon" → "Bourbon"); else [variety] itself.
String canonicalVariety(String variety) => _known[variety.toLowerCase()] ?? variety;

/// Splits free text such as "Bourbon, Caturra y Castillo" into varieties.
///
/// Splits on `, ; / | + &`, line breaks and the loose words "y" and "and";
/// trims, drops empty parts and repeats (ignoring case), keeps at most
/// [CatalogLimits.varieties] of at most [CatalogLimits.listItem] characters,
/// and spells the known ones as the list does. When nothing is left after
/// splitting, the whole text is one variety.
List<String> splitVarieties(String? text) {
  final raw = (text ?? '').trim();
  if (raw.isEmpty) return [];
  final out = <String>[];
  final seen = <String>{};
  for (final part in raw.split(_separators)) {
    final v = part.trim();
    if (v.isEmpty) continue;
    final cut = v.length > CatalogLimits.listItem ? v.substring(0, CatalogLimits.listItem) : v;
    if (seen.add(cut.toLowerCase())) out.add(canonicalVariety(cut));
    if (out.length == CatalogLimits.varieties) break;
  }
  if (out.isEmpty) {
    final cut = raw.length > CatalogLimits.listItem ? raw.substring(0, CatalogLimits.listItem) : raw;
    return [canonicalVariety(cut)];
  }
  return out;
}

/// [first] followed by the varieties of [more] it does not have yet (ignoring
/// case), up to the limit.
List<String> mergeVarieties(List<String> first, List<String> more) {
  final out = <String>[];
  final seen = <String>{};
  for (final v in [...first, ...more]) {
    if (seen.add(v.toLowerCase()) && out.length < CatalogLimits.varieties) out.add(v);
  }
  return out;
}
