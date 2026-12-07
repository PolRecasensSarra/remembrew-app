import '../domain/models.dart';
import 'coffee_repository.dart';

/// Where the Wishlist reads a coffee's sheet from. Today the only catalog is
/// the library; the Coffee DB will replace it (COFFEE_DB plan, block 16),
/// and the Wishlist will not need to change.
abstract interface class CoffeeCatalog {
  /// The catalog sheet of [coffeeId], with nothing personal, or null when
  /// the catalog does not have it.
  Future<Coffee?> entry(int coffeeId);
}

/// The library acting as the catalog until the Coffee DB exists.
class LibraryCatalog implements CoffeeCatalog {
  const LibraryCatalog(this.repository);
  final CoffeeRepository repository;

  @override
  Future<Coffee?> entry(int coffeeId) async =>
      (await repository.getCoffee(coffeeId))?.asCatalogEntry();
}
