import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';

/// Says that the coffee just scanned is already in the library. `'open'`,
/// `'buy'`, or anything else when it was closed.
Future<String?> showOwnedCard(BuildContext context, WidgetRef ref, Coffee coffee) async {
  // A coffee on the Wishlist is one you meant to buy: say so and make
  // logging the bag the main action.
  final wishlisted = await ref.read(repositoryProvider).isWishlisted(coffee.id!);
  if (!context.mounted) return null;
  return showDialog<String>(
    context: context,
    builder: (_) => _OwnedCard(coffee: coffee, wishlisted: wishlisted),
  );
}

/// The coffee just scanned is already one of yours. Pops `'open'`, `'buy'` or
/// `'scan'`.
class _OwnedCard extends StatelessWidget {
  const _OwnedCard({required this.coffee, required this.wishlisted});
  final Coffee coffee;
  final bool wishlisted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    void close(String action) => Navigator.pop(context, action);
    const buttonSize = Size.fromHeight(52);
    final main = wishlisted ? 'buy' : 'open';
    final other = wishlisted ? 'open' : 'buy';
    String label(String action) => switch (action) {
      'buy' => wishlisted ? l10n.iBoughtIt : l10n.logPurchase,
      _ => l10n.openCoffee,
    };
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      constraints: const BoxConstraints(minWidth: 280, maxWidth: 400),
      child: SingleChildScrollView(
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 16),
                    child: Center(child: CoffeeThumb(coffee: coffee, size: 132, radius: 20)),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(wishlisted ? Icons.bookmark : Icons.check_circle,
                          size: 16, color: colors.primary),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          wishlisted ? l10n.onYourWishlist : l10n.inYourLibrary,
                          style: theme.textTheme.labelMedium
                              ?.copyWith(fontWeight: FontWeight.w600, color: colors.primary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    coffee.name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (coffee.roaster?.isNotEmpty ?? false)
                    Text(
                      coffee.displayRoaster,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  const SizedBox(height: 22),
                  FilledButton(
                    style: FilledButton.styleFrom(minimumSize: buttonSize),
                    onPressed: () => close(main),
                    child: Text(label(main)),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    style: TextButton.styleFrom(minimumSize: buttonSize),
                    onPressed: () => close(other),
                    child: Text(label(other)),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                tooltip: l10n.close,
                icon: const Icon(Icons.close),
                color: colors.onSurfaceVariant,
                onPressed: () => close('scan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
