import '../../data/db/catalog_database.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/duplicate_keys.dart';
import '../../domain/gtin.dart';
import '../../domain/models.dart';

/// What the catalog copy says about a coffee about to be added.
sealed class DuplicateResult {
  const DuplicateResult();
}

class NoDuplicate extends DuplicateResult {
  const NoDuplicate();
}

/// It is already there.
class ExactDuplicate extends DuplicateResult {
  const ExactDuplicate(this.entry);
  final CatalogEntry entry;
}

/// One of these may be it (up to [maxSimilar]).
class SimilarCoffees extends DuplicateResult {
  const SimilarCoffees(this.entries);
  final List<CatalogEntry> entries;
}

const maxSimilar = 3;

/// Looks [coffee] up in [catalog]: by its barcodes, then by roaster and name,
/// then among the coffees of the same roaster that look like it. Works without
/// a connection; the server repeats it when the coffee is sent.
Future<DuplicateResult> checkDuplicate(CatalogDatabase? catalog, Coffee coffee) async {
  if (catalog == null) return const NoDuplicate();
  for (final code in coffee.barcodes) {
    if (!isCatalogBarcode(code.trim())) continue;
    final found = await catalog.coffeeByBarcode(code);
    if (found != null) return ExactDuplicate(found);
  }
  final roaster = coffee.roaster ?? '';
  final roasterKey = roasterNameKey(roaster);
  final nameKey = coffeeNameKey(coffee.name, roaster);
  if (roasterKey.isEmpty || nameKey.isEmpty) return const NoDuplicate();
  final same = await catalog.coffeesByKeys(roasterKey: roasterKey, nameKey: nameKey);
  if (same.isNotEmpty) return ExactDuplicate(same.first);

  final theirs = {for (final e in await catalog.coffeesByRoasterKey(roasterKey)) e.id: e};
  final similar = findSimilar(
    nameKey,
    _components(coffee.origins),
    [
      for (final e in theirs.values)
        SimilarCandidate(
          id: e.id,
          nameKey: coffeeNameKey(e.coffee.name, e.roasterName ?? ''),
          components: _components(e.coffee.origins),
        ),
    ],
    const {},
    maxSimilar,
  );
  if (similar.isEmpty) return const NoDuplicate();
  return SimilarCoffees([for (final s in similar) theirs[s.id]!]);
}

String _components(List<Origin> origins) => componentsKey([
  for (final o in origins)
    if (o.countryCode != null) (countryCode: o.countryCode!, process: o.process?.name),
]);
