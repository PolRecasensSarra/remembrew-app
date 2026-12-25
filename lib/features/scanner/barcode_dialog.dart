import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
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
      title: Text(l10n.justAdded),
      content: Text(
        l10n.justAddedInfo,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d, false),
          child: Text(l10n.scanAgain),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(d, true),
          child: Text(l10n.enterManually),
        ),
      ],
    ),
  );
  return go ?? false;
}
