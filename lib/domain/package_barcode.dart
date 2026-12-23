import '../data/catalog/catalog_schema.g.dart' show CatalogLimits;
import 'gtin.dart';
import 'models.dart';

/// [packages] with the barcode of [bag], a format the user has in the hand: on
/// the same format when it is there without one. A bag that says no weight goes
/// to the first format without a barcode. [packages] is left alone.
List<CoffeePackage> withBarcodeOf(CoffeePackage bag, List<CoffeePackage> packages) {
  final next = [for (final p in packages) p.copy()];
  final code = bag.barcode?.trim() ?? '';
  if (code.isEmpty) return next;
  final known = {for (final p in next) ...gtinForms(p.barcode?.trim() ?? '')};
  if (known.contains(code)) return next;
  for (final p in next) {
    if ((p.barcode ?? '').trim().isNotEmpty) continue;
    if (bag.weightG != null && (p.weightG != bag.weightG || p.form != bag.form)) continue;
    p.barcode = code;
    return next;
  }
  if (next.length < CatalogLimits.packages) next.add(bag.copy()..barcode = code);
  return next;
}
