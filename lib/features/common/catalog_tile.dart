import 'package:flutter/material.dart';

import '../../domain/catalog_coffee.dart';
import '../../domain/countries.dart';
import 'widgets.dart';

/// A coffee of the catalog in a list: thumbnail, name with its check, and
/// "roaster · country · process".
class CatalogCoffeeTile extends StatelessWidget {
  const CatalogCoffeeTile({super.key, required this.entry, this.onTap, this.inLibrary = false});
  final CatalogEntry entry;
  final VoidCallback? onTap;

  /// The library already has this coffee.
  final bool inLibrary;

  @override
  Widget build(BuildContext context) {
    final c = entry.toCoffee();
    final verified = entry.coffee.verified;
    final countries = {for (final o in c.origins) ?o.countryCode}.map(countryName).join('/');
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final subtitle = Text(
      [c.displayRoaster, if (countries.isNotEmpty) countries, ?c.processLabel].join(' · '),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    return Card(
      key: ValueKey(entry.id),
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CoffeeThumb(coffee: c, size: 48, radius: 8),
        title: Row(
          children: [
            Flexible(child: Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            if (verified) ...const [SizedBox(width: 6), VerifiedIcon(size: 18)],
          ],
        ),
        subtitle: verified && !inLibrary
            ? subtitle
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  subtitle,
                  if (inLibrary) ...[
                    const SizedBox(height: 4),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle, size: 15, color: scheme.primary),
                        const SizedBox(width: 4),
                        Text(
                          'In your library',
                          style: t.labelSmall?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (!verified) ...[const SizedBox(height: 4), const UnverifiedTag()],
                ],
              ),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
