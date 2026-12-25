import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../data/recently_viewed.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/models.dart';

/// What a coffee is called in the routes of the comparison: its id in the
/// library or, when it is not there, its id in the catalog.
String compareKeyOf(Coffee c) => '${c.id ?? c.catalogId}';

/// The coffee of a [compareKeyOf]. One of the catalog that is in the library
/// comes from the library, with its rating, tasting and bags. Null when it is
/// nowhere.
final compareCoffeeProvider = FutureProvider.autoDispose.family<CoffeeDetail?, String>((
  ref,
  key,
) async {
  final id = int.tryParse(key);
  if (id != null) return ref.watch(coffeeDetailProvider(id).future);
  ref.watch(dataRevisionProvider);
  final repo = ref.watch(repositoryProvider);
  // One deleted from the catalog is still in the Wishlist's own copy.
  final entry =
      await ref.watch(catalogCoffeeProvider(key).future) ??
      (ref.mounted ? await ref.watch(wishlistEntryProvider(key).future) : null);
  final mine =
      await repo.libraryCoffeeFor(key) ??
      (entry == null ? null : await repo.libraryCoffeeFor(entry.id));
  if (!ref.mounted) return null;
  if (mine != null) return ref.watch(coffeeDetailProvider(mine).future);
  return entry == null ? null : CoffeeDetail(entry.toCoffee(), const [], const [], const {});
});

typedef CompareChoices = ({List<Coffee> recent, List<Coffee> wishlist, List<Coffee> library});

/// The coffees offered before searching, whatever the filters of the library.
final compareChoicesProvider = FutureProvider.autoDispose<CompareChoices>((ref) async {
  ref.watch(dataRevisionProvider);
  final repo = ref.watch(repositoryProvider);
  final seen = ref.watch(recentlyViewedProvider);
  final library = [for (final i in await repo.search(const CoffeeFilter())) i.coffee];
  final wishlist = [for (final i in await repo.wishlist()) i.coffee];
  final mine = {for (final c in library.reversed) ?c.catalogId: c};
  final recent = <Coffee>[];
  final offered = <String>{};
  for (final id in seen) {
    if (!ref.mounted) break;
    var coffee = mine[id];
    if (coffee == null) {
      // One merged into another is the other, which can be in the library.
      final entry = await ref.watch(catalogCoffeeProvider(id).future);
      coffee = mine[entry?.id] ?? entry?.toCoffee();
    }
    if (coffee != null && offered.add(compareKeyOf(coffee))) recent.add(coffee);
  }
  return (recent: recent, wishlist: wishlist, library: library);
});
