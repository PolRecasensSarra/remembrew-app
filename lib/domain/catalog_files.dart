// The files around the published coffees: `version.json` and the patches.
// From the network, so checked while being read (see catalog_coffee.dart).

import 'catalog_coffee.dart';

/// A data file of the catalog, relative to `/data/`.
typedef CatalogDataFile = ({String file, int bytes, String sha256});

/// The step from one published version to a later one.
typedef CatalogPatchRef = ({int from, int to, String file});

final _sha256 = RegExp(r'^[0-9a-f]{64}$');

/// `data/version.json`.
class CatalogVersion {
  const CatalogVersion({
    required this.version,
    required this.full,
    required this.roasters,
    required this.patches,
    this.popular,
  });

  final int version;
  final CatalogDataFile full;
  final CatalogDataFile roasters;
  final List<CatalogPatchRef> patches;

  /// The ids of the most popular coffees, most first (Discover). Null when the
  /// file has none: the older ones, or a value that is not a list of texts.
  final List<String>? popular;

  /// Null when it is not usable. A patch that is not is left out.
  static CatalogVersion? fromJson(Object? value) {
    if (value is! Map<String, Object?>) return null;
    final version = value['version'];
    final full = _dataFile(value['full']);
    final roasters = _dataFile(value['roasters']);
    final patches = value['patches'];
    if (version is! int || full == null || roasters == null || patches is! List) return null;
    final popular = value['popular'];
    return CatalogVersion(
      popular: popular is List && popular.every((id) => id is String)
          ? [for (final id in popular) id as String]
          : null,
      version: version,
      full: full,
      roasters: roasters,
      patches: [
        for (final p in patches)
          if (p case {'from': final int from, 'to': final int to, 'file': final String file})
            (from: from, to: to, file: file),
      ],
    );
  }

  /// The patches that take version [local] to this one, in order, or null
  /// when there is no such chain.
  List<CatalogPatchRef>? chainFrom(int local) {
    final chain = <CatalogPatchRef>[];
    var at = local;
    while (at < version) {
      CatalogPatchRef? next;
      for (final p in patches) {
        // The longest step, never backwards nor past the published version.
        if (p.from == at && p.to <= version && p.to > (next?.to ?? at)) next = p;
      }
      if (next == null) return null;
      chain.add(next);
      at = next.to;
    }
    return chain.isEmpty ? null : chain;
  }

  static CatalogDataFile? _dataFile(Object? value) {
    if (value case {
      'file': final String file,
      'bytes': final int bytes,
      'sha256': final String sha,
    } when bytes > 0 && _sha256.hasMatch(sha)) {
      return (file: file, bytes: bytes, sha256: sha);
    }
    return null;
  }
}

/// `data/patches/<from>-<to>.json.gz`.
class CatalogPatch {
  const CatalogPatch({
    required this.from,
    required this.to,
    this.upserts = const [],
    this.removals = const [],
    this.merges = const {},
    this.roasterUpserts = const [],
    this.roasterRemovals = const [],
  });

  final int from;
  final int to;
  final List<CatalogCoffee> upserts;
  final List<String> removals;

  /// Merged coffee id → id of the coffee that stays.
  final Map<String, String> merges;
  final List<CatalogRoaster> roasterUpserts;
  final List<String> roasterRemovals;

  /// Null when the shape is wrong. A single bad coffee or roaster is ignored.
  static CatalogPatch? fromJson(Object? value) {
    if (value case {
      'from': final int from,
      'to': final int to,
      'upserts': final List<Object?> upserts,
      'removals': final List<Object?> removals,
      'merges': final List<Object?> merges,
      'roasters': {
        'upserts': final List<Object?> roasterUpserts,
        'removals': final List<Object?> roasterRemovals,
      },
    }) {
      return CatalogPatch(
        from: from,
        to: to,
        upserts: [for (final c in upserts) ?CatalogCoffee.fromJson(c)],
        removals: removals.whereType<String>().toList(),
        merges: {
          for (final m in merges)
            if (m case {'id': final String id, 'into': final String into}) id: into,
        },
        roasterUpserts: [for (final r in roasterUpserts) ?CatalogRoaster.fromJson(r)],
        roasterRemovals: roasterRemovals.whereType<String>().toList(),
      );
    }
    return null;
  }
}
