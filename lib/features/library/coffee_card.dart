import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:intl/intl.dart';
import '../../core/theme.dart';
import '../../domain/freshness.dart';

import '../../domain/models.dart';
import '../../domain/tasting_words.dart';
import '../../l10n/l10n.dart';
import '../common/equipment_glyph.dart';
import '../common/widgets.dart';

class CoffeeCard extends ConsumerWidget {
  const CoffeeCard({
    super.key,
    required this.item,
    this.selected,
    this.onTap,
    this.onLongPress,
    this.showState = true,
    this.hero = true,
    this.personal = true,
    this.brief = false,
    this.note,
  });

  /// A discreet line about the coffee itself.
  final String? note;

  /// Shows what is the user's own: rating, favourite heart and favourite
  /// recipe. Off on the read-only Wishlist, which shows only the bag.
  final bool personal;

  /// Leaves out the tasting notes and the favourite recipe: a bag that is still
  /// closed is not being brewed.
  final bool brief;

  /// Flies the photo to the coffee's page. Off for the second card of a coffee
  /// shown twice (open and unopened), as a hero tag must be unique.
  final bool hero;
  final CoffeeListItem item;

  /// Says where the bag is (Open, Unopened, Finished…). Off under the At home
  /// sections, whose headers already say it.
  final bool showState;

  /// Non-null while picking coffees to compare: shows a check mark.
  final bool? selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = item.coffee;
    // A Wishlist card shows the catalog sheet only: no freshness of a bag,
    // no tasting, just a discreet tag if it is at home or was bought before.
    final freshness = personal && item.state.atHome
        ? Freshness.of(c,
            form: item.bagForm, roastDate: item.roastDate, openedDate: item.openedDate)
        : null;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final notes =
        c.roasterNotes.isNotEmpty || !personal ? c.roasterNotes : c.flavorTags;
    final badge = personal ? null : item.wishlistBadge;

    final isSelected = selected == true;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: isSelected ? BorderSide(color: scheme.primary, width: 2) : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap ?? () => context.push('/coffee/${c.id}'),
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(children: [
                if (hero)
                  Hero(tag: 'coffee-thumb-${c.id}', child: CoffeeThumb(coffee: c, size: 76))
                else
                  CoffeeThumb(coffee: c, size: 76),
                if (selected != null)
                  Positioned(
                    top: 4,
                    left: 4,
                    child: Icon(
                      isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                      color: isSelected ? scheme.primary : Colors.white,
                      shadows: const [Shadow(blurRadius: 4, color: Colors.black45)],
                    ),
                  ),
              ]),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            c.displayRoaster.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.labelSmall?.copyWith(color: scheme.outline),
                          ),
                        ),
                        if (personal && c.isFavorite)
                          Icon(Icons.favorite,
                              size: 18,
                              color: AppTheme.favoriteColor(context),
                              semanticLabel: l10n.favourite),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: c.name),
                        // Several bags of it in this section.
                        if (!showState && item.bagCount > 1)
                          TextSpan(
                            text: '  ×${item.bagCount}',
                            style: t.labelLarge?.copyWith(color: scheme.outline),
                          ),
                      ]),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    OriginFlags(origins: c.origins),
                    if (!brief && notes.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        noteLabels(notes).take(3).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall?.copyWith(fontStyle: FontStyle.italic),
                      ),
                    ],
                    if (note != null) ...[
                      const SizedBox(height: 4),
                      Text(note!, style: t.labelMedium?.copyWith(color: scheme.outline)),
                    ],
                    if (showState || freshness != null) ...[
                      const SizedBox(height: 4),
                      _BagLine(item: item, freshness: freshness, showState: showState),
                    ],
                    if (!brief && personal && item.favoriteRecipe != null) ...[
                      const SizedBox(height: 4),
                      Row(children: [
                        // The glyph of its equipment, not a heart: the only
                        // heart on the card is the coffee's own.
                        equipmentGlyph(item.favoriteRecipeType,
                            size: 14, color: scheme.primary),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(item.favoriteRecipeTitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.labelMedium?.copyWith(color: scheme.primary)),
                        ),
                      ]),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (c.scaScore != null) ...[
                          ScaBadge(score: c.scaScore!),
                          const SizedBox(width: 8),
                        ] else if (c.isSpecialty) ...[
                          Text(l10n.specialty,
                              style: t.labelSmall?.copyWith(color: scheme.tertiary)),
                          const SizedBox(width: 8),
                        ],
                        // Takes the remaining width; the rating shrinks instead of
                        // overflowing on narrow phones.
                        if (badge != null) ...[
                          const Spacer(),
                          Container(
                            key: const ValueKey('wishlist-badge'),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(badge,
                                style: t.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                          ),
                        ],
                        if (personal && c.rating != null)
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: RatingNumber(rating: c.rating!),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where the bag is and how fresh: "Open · At its best · day 12",
/// "Unopened", "Finished Oct 12", "No bag logged".
class _BagLine extends StatelessWidget {
  const _BagLine({required this.item, required this.freshness, required this.showState});
  final CoffeeListItem item;
  final Freshness? freshness;
  final bool showState;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context)
        .textTheme
        .labelMedium
        ?.copyWith(color: Theme.of(context).colorScheme.outline);
    final f = freshness;
    if (!showState) return f == null ? const SizedBox.shrink() : FreshnessBadge(freshness: f);
    final state = switch (item.state) {
      BagState.finished when item.finishedDate != null =>
        withDay(l10n.bagFinishedOn(DateFormat.MMMd().format(item.finishedDate!))),
      final s => s.label,
    };
    if (f == null) return Text(state, style: style);
    return Row(children: [
      Text('$state · ', style: style),
      Flexible(child: FreshnessBadge(freshness: f)),
    ]);
  }
}
