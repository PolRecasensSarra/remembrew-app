import 'enums.dart';
import 'flavor_wheel.dart';

/// Inclusive integer/double range; null bounds mean "open".
class NumRange<T extends num> {
  const NumRange([this.min, this.max]);
  final T? min;
  final T? max;
  bool get isOpen => min == null && max == null;

  @override
  bool operator ==(Object other) =>
      other is NumRange<T> && other.min == min && other.max == max;
  @override
  int get hashCode => Object.hash(min, max);
}

/// Which coffees the library shows: the bags you have at home (open and
/// unopened), every coffee you have ever logged, or the coffees saved to buy
/// later (read-only).
enum ShelfView {
  atHome('At home'),
  library('Library'),
  wishlist('Wishlist');

  const ShelfView(this.label);
  final String label;
}

/// Every search / filter criterion of the library. Immutable.
class CoffeeFilter {
  const CoffeeFilter({
    this.query = '',
    this.countries = const {},
    this.specialty,
    this.roastLevels = const {},
    this.acidity = const NumRange<int>(),
    this.body = const NumRange<int>(),
    this.processes = const {},
    this.forms = const {},
    this.bestFor = const {},
    this.minSca,
    this.minAltitude,
    this.minRating,
    this.flavorCategories = const {},
    this.decaf,
    this.composition,
    this.roasters = const {},
    this.equipmentIds = const {},
    this.favoritesOnly = false,
    this.wouldBuyAgainOnly = false,
    this.sort = SortOption.recent,
    this.sortReversed = false,
    this.shelf = ShelfView.library,
    this.wishlistSort = WishlistSort.added,
  });

  final String query;
  final Set<String> countries;
  final bool? specialty;
  final Set<RoastLevel> roastLevels;
  final NumRange<int> acidity;
  final NumRange<int> body;
  final Set<ProcessMethod> processes;
  final Set<CoffeeForm> forms;
  final Set<BrewTarget> bestFor;
  final double? minSca;
  final int? minAltitude;
  final double? minRating;
  final Set<FlavorCategory> flavorCategories;
  final bool? decaf;
  final Composition? composition;
  final Set<String> roasters;

  /// Coffees with at least one recipe on any of these pieces of equipment.
  final Set<int> equipmentIds;
  final bool favoritesOnly;
  final bool wouldBuyAgainOnly;
  final SortOption sort;

  /// Flips the natural direction of [sort] (e.g. oldest first, Z → A).
  final bool sortReversed;

  /// The library screen starts on [ShelfView.atHome].
  final ShelfView shelf;

  /// Order of [ShelfView.wishlist], which ignores [sort].
  final WishlistSort wishlistSort;

  /// Number of active filters (excluding text query and sort).
  int get activeCount => [
        countries.isNotEmpty,
        specialty != null,
        roastLevels.isNotEmpty,
        !acidity.isOpen,
        !body.isOpen,
        processes.isNotEmpty,
        forms.isNotEmpty,
        bestFor.isNotEmpty,
        minSca != null,
        minAltitude != null,
        minRating != null,
        flavorCategories.isNotEmpty,
        decaf != null,
        composition != null,
        roasters.isNotEmpty,
        equipmentIds.isNotEmpty,
        favoritesOnly,
        wouldBuyAgainOnly,
      ].where((e) => e).length;

  CoffeeFilter clearFilters() =>
      CoffeeFilter(
          query: query,
          sort: sort,
          sortReversed: sortReversed,
          shelf: shelf,
          wishlistSort: wishlistSort);

  static const _keep = Object();

  CoffeeFilter copyWith({
    String? query,
    Set<String>? countries,
    Object? specialty = _keep,
    Set<RoastLevel>? roastLevels,
    NumRange<int>? acidity,
    NumRange<int>? body,
    Set<ProcessMethod>? processes,
    Set<CoffeeForm>? forms,
    Set<BrewTarget>? bestFor,
    Object? minSca = _keep,
    Object? minAltitude = _keep,
    Object? minRating = _keep,
    Set<FlavorCategory>? flavorCategories,
    Object? decaf = _keep,
    Object? composition = _keep,
    Set<String>? roasters,
    Set<int>? equipmentIds,
    bool? favoritesOnly,
    bool? wouldBuyAgainOnly,
    SortOption? sort,
    bool? sortReversed,
    ShelfView? shelf,
    WishlistSort? wishlistSort,
  }) =>
      CoffeeFilter(
        query: query ?? this.query,
        countries: countries ?? this.countries,
        specialty:
            identical(specialty, _keep) ? this.specialty : specialty as bool?,
        roastLevels: roastLevels ?? this.roastLevels,
        acidity: acidity ?? this.acidity,
        body: body ?? this.body,
        processes: processes ?? this.processes,
        forms: forms ?? this.forms,
        bestFor: bestFor ?? this.bestFor,
        minSca: identical(minSca, _keep) ? this.minSca : minSca as double?,
        minAltitude: identical(minAltitude, _keep)
            ? this.minAltitude
            : minAltitude as int?,
        minRating:
            identical(minRating, _keep) ? this.minRating : minRating as double?,
        flavorCategories: flavorCategories ?? this.flavorCategories,
        decaf: identical(decaf, _keep) ? this.decaf : decaf as bool?,
        composition: identical(composition, _keep)
            ? this.composition
            : composition as Composition?,
        roasters: roasters ?? this.roasters,
        equipmentIds: equipmentIds ?? this.equipmentIds,
        favoritesOnly: favoritesOnly ?? this.favoritesOnly,
        wouldBuyAgainOnly: wouldBuyAgainOnly ?? this.wouldBuyAgainOnly,
        sort: sort ?? this.sort,
        sortReversed: sortReversed ?? this.sortReversed,
        shelf: shelf ?? this.shelf,
        wishlistSort: wishlistSort ?? this.wishlistSort,
      );
}
