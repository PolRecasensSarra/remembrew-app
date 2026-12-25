import 'package:flutter/material.dart';

import '../../domain/catalog_coffee.dart';
import '../../domain/countries.dart';
import '../../l10n/l10n.dart';
import '../common/catalog_tile.dart';
import '../common/widgets.dart';

/// What [showLabelSheet] gives back when the user wants to search by name.
const labelSearchByName = 'search';

/// The coffees that the text of a photo can be, over the photo. Gives back the
/// [CatalogEntry] chosen, [labelSearchByName], or null when it is closed.
Future<Object?> showLabelSheet(
  BuildContext context, {
  required List<CatalogEntry> found,
  required Set<String> inLibrary,
}) {
  final scheme = Theme.of(context).colorScheme;
  return showModalBottomSheet<Object>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    barrierColor: Colors.transparent,
    backgroundColor: scheme.surfaceContainerLow,
    elevation: 0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _LabelSheet(found: found, inLibrary: inLibrary),
  );
}

class _LabelSheet extends StatelessWidget {
  const _LabelSheet({required this.found, required this.inLibrary});
  final List<CatalogEntry> found;
  final Set<String> inLibrary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 14),
          Center(
            child: Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
            child: Text(
              found.length == 1 ? l10n.isThisIt : l10n.whichOne,
              style: theme.textTheme.titleLarge,
            ),
          ),
          for (final entry in found)
            _Row(entry: entry, owned: inLibrary.contains(entry.id)),
          const SizedBox(height: 8),
          Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              0,
              24,
              28 + MediaQuery.paddingOf(context).bottom,
            ),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: () => Navigator.pop(context, labelSearchByName),
              icon: const Icon(Icons.search, size: 20),
              label: Text(l10n.searchByName),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.entry, required this.owned});
  final CatalogEntry entry;
  final bool owned;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final coffee = entry.toCoffee();
    final countries = {
      for (final o in coffee.origins) ?o.countryCode,
    }.map(countryName).join('/');
    final grey = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final detail = [
      if (countries.isNotEmpty) countries,
      ?coffee.processLabel,
    ].join(' · ');
    return InkWell(
      onTap: () => Navigator.pop(context, entry),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Row(
          children: [
            CoffeeThumb(coffee: coffee, size: 72, radius: 14),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: coffee.name),
                        if (entry.coffee.verified)
                          const WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: VerifiedIcon(size: 18),
                            ),
                          ),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    coffee.displayRoaster,
                    style: grey,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      style: grey,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (!entry.coffee.verified) ...const [
                    SizedBox(height: 4),
                    UnverifiedTag(),
                  ],
                  if (owned) ...const [SizedBox(height: 4), InLibraryTag()],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}
