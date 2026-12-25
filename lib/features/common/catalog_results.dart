import 'package:flutter/material.dart';

import '../../data/db/catalog_database.dart';
import '../../domain/catalog_coffee.dart';
import '../../l10n/l10n.dart';
import 'catalog_tile.dart';

/// What a search of the Coffee DB found, as tiles: the verified ones, with a
/// chip to include the unverified ones, or the unverified ones alone when
/// there is no verified one. Not for an empty result: the screen says that.
class CatalogResults extends StatefulWidget {
  const CatalogResults({
    super.key,
    required this.result,
    required this.onOpen,
    this.inLibrary = const {},
  });

  final CatalogSearchResult result;
  final void Function(CatalogEntry entry) onOpen;

  /// Ids of the coffees the library already has: they say so.
  final Set<String> inLibrary;

  @override
  State<CatalogResults> createState() => _CatalogResultsState();
}

class _CatalogResultsState extends State<CatalogResults> {
  bool _unverified = false;

  Widget _tile(CatalogEntry entry) => CatalogCoffeeTile(
    entry: entry,
    inLibrary: widget.inLibrary.contains(entry.id),
    onTap: () => widget.onOpen(entry),
  );

  @override
  Widget build(BuildContext context) {
    final found = widget.result;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (found.verifiedCount == 0)
          for (final entry in found.unverified) _tile(entry)
        else ...[
          if (found.unverifiedCount > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilterChip(
                  label: Text(l10n.includeUnverified(found.unverifiedCount)),
                  selected: _unverified,
                  onSelected: (on) => setState(() => _unverified = on),
                ),
              ),
            ),
          for (final entry in found.verified) _tile(entry),
          if (_unverified)
            for (final entry in found.unverified) _tile(entry),
        ],
      ],
    );
  }
}
