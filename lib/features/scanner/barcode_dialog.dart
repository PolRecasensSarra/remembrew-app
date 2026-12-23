import 'package:flutter/material.dart';

import 'barcode_lookup.dart';

/// Says that the coffee was added to the catalog a few minutes ago. True for
/// "Enter manually", false to scan again (also when the dialog is dismissed).
Future<bool> showBarcodeDialog(
  BuildContext context,
  BarcodeJustAdded result,
) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Just added'),
      content: const Text(
        'This coffee was added to the catalog a few minutes ago. Scan it again later, '
        'or enter it manually now and its details will fill in on their own.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d, false),
          child: const Text('Scan again'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(d, true),
          child: const Text('Enter manually'),
        ),
      ],
    ),
  );
  return go ?? false;
}
