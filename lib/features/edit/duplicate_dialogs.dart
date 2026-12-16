import 'package:flutter/material.dart';

import '../../domain/catalog_coffee.dart';
import '../catalog/catalog_coffee_screen.dart';
import '../common/catalog_tile.dart';

/// What the user said about the coffees found. Closing a sheet without an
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

Future<DuplicateChoice?> showExistsSheet(BuildContext context, CatalogEntry entry) => _show(
  context,
  title: 'This coffee already exists',
  entries: [entry],
  actions: (sheet) => [
    FilledButton(
      onPressed: () => Navigator.pop(sheet, UseThisOne(entry)),
      child: const Text('Use this one'),
    ),
    TextButton(onPressed: () => Navigator.pop(sheet), child: const Text('Keep editing')),
  ],
);

Future<DuplicateChoice?> showSimilarSheet(BuildContext context, List<CatalogEntry> entries) =>
    _show(
      context,
      title: 'Is it one of these?',
      entries: entries,
      actions: (sheet) => [
        OutlinedButton(
          onPressed: () => Navigator.pop(sheet, const DifferentCoffee()),
          child: const Text("No, it's a different coffee"),
        ),
      ],
    );

/// The coffees found, from the bottom. Tapping one opens its sheet of the
/// catalog, to look at it before using it; going back returns here.
Future<DuplicateChoice?> _show(
  BuildContext context, {
  required String title,
  required List<CatalogEntry> entries,
  required List<Widget> Function(BuildContext sheet) actions,
}) => showModalBottomSheet<DuplicateChoice>(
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
          Text(title, style: Theme.of(sheet).textTheme.titleLarge),
          const SizedBox(height: 12),
          for (final entry in entries)
            CatalogCoffeeTile(entry: entry, onTap: () => _look(sheet, entry)),
          const SizedBox(height: 4),
          ...actions(sheet),
        ],
      ),
    ),
  ),
);

Future<void> _look(BuildContext sheet, CatalogEntry entry) async {
  final route = MaterialPageRoute<bool>(
    builder: (page) =>
        CatalogCoffeeScreen(catalogId: entry.id, onUse: () => Navigator.pop(page, true)),
  );
  final use = await Navigator.of(sheet).push(route);
  // Saving starts once the page is gone, not while it is still leaving.
  await route.completed;
  if (use == true && sheet.mounted) Navigator.pop(sheet, UseThisOne(entry));
}
