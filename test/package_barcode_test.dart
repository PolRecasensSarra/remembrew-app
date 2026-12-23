import 'package:flutter_test/flutter_test.dart';
import 'package:remembrew/domain/enums.dart';
import 'package:remembrew/domain/models.dart';
import 'package:remembrew/domain/package_barcode.dart';

const _ean = '8412345678905';

void main() {
  List<(CoffeeForm, int?, String?)> read(List<CoffeePackage> list) =>
      [for (final p in list) (p.form, p.weightG, p.barcode)];
  const bean = CoffeeForm.wholeBean, ground = CoffeeForm.ground;

  test('a scanned bag without weight goes to the first format without a barcode', () {
    final before = [
      CoffeePackage(weightG: 250, barcode: '1'),
      CoffeePackage(weightG: 500),
      CoffeePackage(weightG: 1000),
    ];
    expect(read(withBarcodeOf(CoffeePackage(barcode: ' $_ean '), before)), [
      (bean, 250, '1'),
      (bean, 500, _ean),
      (bean, 1000, null),
    ]);
    // What was given is left alone.
    expect(before[1].barcode, isNull);
  });

  test('a bag with weight goes to its own format, or is one more', () {
    final formats = [CoffeePackage(weightG: 250), CoffeePackage(weightG: 1000)];
    expect(read(withBarcodeOf(CoffeePackage(weightG: 1000, barcode: _ean), formats)), [
      (bean, 250, null),
      (bean, 1000, _ean),
    ]);
    final mine = CoffeePackage(form: ground, weightG: 250, barcode: _ean);
    expect(read(withBarcodeOf(mine, formats)).last, (ground, 250, _ean));
    expect(withBarcodeOf(mine, formats), hasLength(3));
  });

  test('nothing to add: no barcode, one it has, or no room', () {
    final full = [for (var i = 1; i <= 10; i++) CoffeePackage(weightG: i, barcode: '$i')];
    expect(read(withBarcodeOf(CoffeePackage(), full)), read(full));
    expect(read(withBarcodeOf(CoffeePackage(barcode: _ean), full)), read(full));
    // The same barcode, written as UPC-A.
    final upc = [CoffeePackage(barcode: '0012345678905'), CoffeePackage(weightG: 250)];
    expect(read(withBarcodeOf(CoffeePackage(barcode: '012345678905'), upc)), read(upc));
  });
}
