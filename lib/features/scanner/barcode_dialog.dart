import 'package:flutter/material.dart';

import 'barcode_lookup.dart';

/// Says why there is no coffee to open. True for "Enter manually", false to
/// scan again (also when the dialog is dismissed).
Future<bool> showBarcodeDialog(BuildContext context, BarcodeUnresolved result) async {
  final code = result.code;
  final notOnPhone =
      "Barcode $code isn't in the copy on your phone. Try again with a connection, "
      'or enter it manually.';
  final (title, message) = switch (result) {
    BarcodeJustAdded() => (
      'Just added',
      'This coffee was added to the Coffee DB a few minutes ago. Scan it again later, '
          'or enter it manually now and its details will fill in on their own.',
    ),
    BarcodeNotInCatalog() => (
      'Not in the Coffee DB yet',
      'No coffee has the barcode $code. Enter it manually and the barcode will be saved '
          'with it.',
    ),
    BarcodeOffline() => ("You're offline", notOnPhone),
    BarcodeCheckFailed() => ("Couldn't check the barcode", notOnPhone),
  };
  final manual = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Scan again')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Enter manually')),
      ],
    ),
  );
  return manual ?? false;
}
