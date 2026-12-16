import 'package:flutter/material.dart';

import '../../domain/catalog_coffee.dart';
import '../common/catalog_tile.dart';

/// What the user said about the coffees found. Closing either without an
/// answer (null) goes back to the form.
sealed class DuplicateChoice {
  const DuplicateChoice();
}

class UseThisOne extends DuplicateChoice {
  const UseThisOne(this.entry);
  final CatalogEntry entry;
}

class DifferentCoffee extends DuplicateChoice {
  const DifferentCoffee();
}

Future<DuplicateChoice?> showExistsDialog(BuildContext context, CatalogEntry entry) =>
    showDialog<DuplicateChoice>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('This coffee already exists'),
        content: SizedBox(
          width: double.maxFinite,
          child: CatalogCoffeeTile(entry: entry, chevron: false),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Back')),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, UseThisOne(entry)),
            child: const Text('Use this one'),
          ),
        ],
      ),
    );

Future<DuplicateChoice?> showSimilarSheet(BuildContext context, List<CatalogEntry> entries) =>
    showModalBottomSheet<DuplicateChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Is it one of these?', style: Theme.of(sheet).textTheme.titleLarge),
              const SizedBox(height: 12),
              for (final entry in entries)
                CatalogCoffeeTile(
                  entry: entry,
                  onTap: () => Navigator.pop(sheet, UseThisOne(entry)),
                ),
              const SizedBox(height: 4),
              OutlinedButton(
                onPressed: () => Navigator.pop(sheet, const DifferentCoffee()),
                child: const Text("No, it's a different coffee"),
              ),
            ],
          ),
        ),
      ),
    );
