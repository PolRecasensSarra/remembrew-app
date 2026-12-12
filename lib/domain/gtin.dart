// Barcodes of the Coffee DB (plan 4.5): a port of coffee-db's
// packages/core-ts/src/gtin.ts. test/gtin_test.dart runs the shared vectors
// (schema/test-vectors/gtin.json, synced with the catalog).

final _shape = RegExp(r'^(\d{8}|\d{12}|\d{13})$');

/// An EAN-8, UPC-A or EAN-13 with a correct check digit.
bool isValidGtin(String code) {
  if (!_shape.hasMatch(code)) return false;
  final digits = [for (final unit in code.codeUnits) unit - 0x30];
  final check = digits.removeLast();
  // From the right, the digits next to the check digit weigh 3, then 1, 3…
  var sum = 0;
  for (var i = 0; i < digits.length; i++) {
    sum += digits[digits.length - 1 - i] * (i.isEven ? 3 : 1);
  }
  return (10 - sum % 10) % 10 == check;
}

/// A code that may identify a coffee. Codes starting with 2 are shop and
/// variable-weight codes that repeat between shops.
bool isCatalogBarcode(String code) => isValidGtin(code) && !code.startsWith('2');

/// The ways [code] can be written: a UPC-A and the EAN-13 made of a 0 followed
/// by it are the same barcode.
List<String> gtinForms(String code) => [
  code,
  if (code.length == 12) '0$code',
  if (code.length == 13 && code.startsWith('0')) code.substring(1),
];
