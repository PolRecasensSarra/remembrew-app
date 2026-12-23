import '../../data/api/api_client.dart';
import '../../data/api/barcode_api.dart';
import '../../data/catalog/catalog_sync.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/enums.dart';
import '../../domain/gtin.dart';
import '../../domain/models.dart';

/// What a scanned or typed barcode turned out to be.
sealed class BarcodeLookupResult {
  const BarcodeLookupResult(this.code);

  final String code;

  /// The new coffee "Enter manually" starts the form with.
  Coffee get manualCoffee => Coffee(packages: [CoffeePackage(barcode: code)]);
}

/// A library coffee has the barcode, or is linked to the catalog coffee that
/// has it.
class BarcodeInLibrary extends BarcodeLookupResult {
  const BarcodeInLibrary(super.code, this.coffee);

  final Coffee coffee;
}

/// The copy of the catalog has it: open its sheet.
class BarcodeInCatalog extends BarcodeLookupResult {
  const BarcodeInCatalog(super.code, this.entry);

  final CatalogEntry entry;
}

/// Nothing to open: all there is to do is scan again, search by name
/// or enter it manually.
sealed class BarcodeUnresolved extends BarcodeLookupResult {
  const BarcodeUnresolved(super.code);
}

/// The Coffee DB has it, but it has not reached the copy yet.
class BarcodeJustAdded extends BarcodeUnresolved {
  const BarcodeJustAdded(super.code, {required this.coffeeId, required this.status});

  final String coffeeId;
  final CatalogStatus status;

  /// Linked without a snapshot, so its details fill in on their own.
  @override
  Coffee get manualCoffee => super.manualCoffee
    ..catalogId = coffeeId
    ..catalogStatus = status;
}

/// No coffee of the Coffee DB has it.
class BarcodeNotInCatalog extends BarcodeUnresolved {
  const BarcodeNotInCatalog(super.code);
}

/// Not in the library or the copy, and there is no connection to ask.
class BarcodeOffline extends BarcodeUnresolved {
  const BarcodeOffline(super.code);
}

/// The check failed for a reason other than the connection.
class BarcodeCheckFailed extends BarcodeUnresolved {
  const BarcodeCheckFailed(super.code);
}

/// Decides what a barcode is: the library, then the copy of the catalog, then
/// the API. Without camera or screen, so it can be tested.
class BarcodeLookup {
  const BarcodeLookup({
    required this.libraryByBarcode,
    required this.libraryByCatalogId,
    this.catalog,
    this.api,
  });

  /// `CoffeeRepository.findByBarcode`.
  final Future<List<Coffee>> Function(String barcode) libraryByBarcode;

  /// The library coffee linked to this catalog coffee, or null.
  final Future<Coffee?> Function(String catalogId) libraryByCatalogId;

  /// Null when the app has no copy of the catalog.
  final CatalogSync? catalog;

  /// Null in builds without a backend.
  final BarcodeApi? api;

  /// Never throws: a failure is a [BarcodeOffline] or a [BarcodeCheckFailed].
  Future<BarcodeLookupResult> lookUp(String barcode) async {
    final code = barcode.trim();
    try {
      final local = await _onPhone(code);
      if (local != null) return local;
      final api = this.api;
      if (api == null || !isCatalogBarcode(code)) return BarcodeNotInCatalog(code);
      final match = await api.find(code);
      if (match == null) return BarcodeNotInCatalog(code);
      await catalog?.sync();
      return await _onPhone(code) ??
          await _byId(code, match.coffeeId) ??
          BarcodeJustAdded(code, coffeeId: match.coffeeId, status: match.status);
    } on ApiOffline {
      return BarcodeOffline(code);
    } catch (_) {
      return BarcodeCheckFailed(code);
    }
  }

  /// The library by barcode, then the copy of the catalog.
  Future<BarcodeLookupResult?> _onPhone(String code) async {
    for (final form in gtinForms(code)) {
      final owned = await libraryByBarcode(form);
      if (owned.isNotEmpty) return BarcodeInLibrary(code, owned.first);
    }
    final entry = await catalog?.database.coffeeByBarcode(code);
    return entry == null ? null : _found(code, entry);
  }

  /// The coffee the API named, when the copy or the library knows it by its id
  /// but not by this barcode.
  Future<BarcodeLookupResult?> _byId(String code, String id) async {
    final entry = await catalog?.database.coffee(id);
    if (entry != null) return _found(code, entry);
    final owned = await libraryByCatalogId(id);
    return owned == null ? null : BarcodeInLibrary(code, owned);
  }

  Future<BarcodeLookupResult> _found(String code, CatalogEntry entry) async {
    final owned = await libraryByCatalogId(entry.id);
    return owned == null ? BarcodeInCatalog(code, entry) : BarcodeInLibrary(code, owned);
  }
}
