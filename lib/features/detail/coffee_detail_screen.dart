import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/enums.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../common/widgets.dart';
import 'added_sheet.dart';
import 'recipes_section.dart';
import 'tasting_screen.dart';
import 'coffee_sheet_sections.dart';
import 'purchase_sheet.dart';
import 'rate_sheet.dart';
import 'sensory_radar.dart';

class CoffeeDetailScreen extends ConsumerStatefulWidget {
  const CoffeeDetailScreen({
    super.key,
    required this.coffeeId,
    this.openPurchase = false,
    this.justCreated = false,
  });
  final int coffeeId;

  /// Opens the "new purchase" sheet right away (used after a re-scan).
  final bool openPurchase;

  /// Arrived here from adding the coffee: confirm it and offer to log a bag.
  final bool justCreated;

  @override
  ConsumerState<CoffeeDetailScreen> createState() => _CoffeeDetailScreenState();
}

class _CoffeeDetailScreenState extends ConsumerState<CoffeeDetailScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.openPurchase) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showPurchaseSheet(context, coffeeId: widget.coffeeId);
      });
    }
    if (widget.justCreated) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _offerBag());
    }
  }

  Future<void> _offerBag() async {
    if (!mounted) return;
    final detail = await ref.read(coffeeDetailProvider(widget.coffeeId).future);
    if (!mounted || detail == null || detail.purchases.isNotEmpty) return;
    final yes = await showAddedSheet(context, detail.coffee);
    if (yes && mounted) await showPurchaseSheet(context, coffeeId: widget.coffeeId);
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(coffeeDetailProvider(widget.coffeeId));
    return detail.when(
      skipLoadingOnReload: true,
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(appBar: AppBar(), body: Center(child: Text('$e'))),
      data: (d) => d == null
          ? Scaffold(
              appBar: AppBar(),
              body: const EmptyState(icon: Icons.coffee, title: 'Coffee not found'))
          : _DetailView(detail: d),
    );
  }
}

class _DetailView extends ConsumerWidget {
  const _DetailView({required this.detail});
  final CoffeeDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = detail.coffee;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final repo = ref.read(repositoryProvider);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // The back, favourite and edit buttons sit on the photo, which can be
          // any colour: a white bag hides light icons, a black one dark icons.
          // A round surface-coloured backing keeps them readable on any photo;
          // once the bar collapses onto the surface it blends in.
          IconButtonTheme(
            data: IconButtonThemeData(style: heroActionStyle(scheme)),
            child: SliverAppBar(
              pinned: true,
              expandedHeight: 300,
              actionsPadding: const EdgeInsets.only(right: 8),
              actions: [
                _WishlistButton(coffeeId: c.id!),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: c.isFavorite ? 'Remove from favourites' : 'Add to favourites',
                  icon: Icon(c.isFavorite ? Icons.favorite : Icons.favorite_border,
                      color: c.isFavorite ? AppTheme.favoriteColor(context) : null),
                  onPressed: () => repo.setFavorite(c.id!, !c.isFavorite),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => context.push('/coffee/${c.id}/edit'),
                ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: Hero(
                  tag: 'coffee-thumb-${c.id}',
                  child: CoffeeHeroImage(coffee: c),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
            sliver: SliverList.list(
              children: [
                // ---------------------------------------------------- header
                CoffeeSheetHeader(
                  coffee: c,
                  personal: true,
                  verified: c.catalogId != null && c.catalogStatus == CatalogStatus.verified
                      ? true
                      : null,
                ),

                _BagSection(detail: detail),

                // ------------------------ origin, recommended for, roast
                CoffeeSheetBody(coffee: c),

                // ------------------------------------------------- tasting
                SectionLabel('My tasting',
                    trailing: !c.hasTastingNotes ? null : TextButton.icon(
                      onPressed: () => showTastingEditor(context, c),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Edit'),
                    )),
                _TastingCard(coffee: c),

                // ------------------------------------------------- machine
                SectionLabel('How I brew it',
                    trailing: TextButton.icon(
                      onPressed: () => showRecipeEditor(context, coffeeId: c.id!),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add'),
                    )),
                RecipesSection(detail: detail),

                // ----------------------------------------------- purchases
                SectionLabel('Purchases',
                    trailing: TextButton.icon(
                      onPressed: () => showPurchaseSheet(context, coffeeId: c.id!),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add'),
                    )),
                _PurchaseList(purchases: detail.purchases),

                // -------------------------------------------------- details
                CoffeeDetailsSection(coffee: c),
                const SizedBox(height: 12),
                Text(
                  'Added ${DateFormat.yMMMd().format(c.createdAt)}',
                  style: t.bodySmall?.copyWith(color: scheme.outline),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Puts the coffee on the wishlist, or takes it off.
class _WishlistButton extends ConsumerWidget {
  const _WishlistButton({required this.coffeeId});
  final int coffeeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(isWishlistedProvider(coffeeId)).value ?? false;
    final repo = ref.read(repositoryProvider);
    return IconButton(
      tooltip: on ? 'Remove from Wishlist' : 'Add to Wishlist',
      icon: Icon(on ? Icons.bookmark : Icons.bookmark_border),
      onPressed: () async {
        if (on) {
          final addedAt = await repo.wishlistAddedAt(coffeeId);
          await repo.removeFromWishlist(coffeeId);
          if (!context.mounted) return;
          showAppMessage(context, 'Removed from Wishlist',
              icon: Icons.bookmark_remove_outlined,
              actionLabel: 'Undo',
              onAction: () => repo.addToWishlist(coffeeId, addedAt: addedAt));
        } else {
          await repo.addToWishlist(coffeeId);
          if (!context.mounted) return;
          final router = GoRouter.of(context);
          showAppMessage(context, 'Added to Wishlist',
              icon: Icons.bookmark_added_outlined,
              actionLabel: 'View',
              onAction: () => router.go('/wishlist'));
        }
      },
    );
  }
}

/// "This bag": the current bag (the open one, else the next to open, else the
/// last finished), its freshness, and the step that moves it on.
class _BagSection extends ConsumerWidget {
  const _BagSection({required this.detail});
  final CoffeeDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final df = DateFormat.MMMd();
    final coffeeId = detail.coffee.id!;
    final latest = currentBag(detail.purchases);
    final state = bagStateOf(latest, detail.purchases);
    final repo = ref.read(repositoryProvider);

    // Moves the bag on and offers to undo it.
    Future<void> step(Purchase updated, String message, IconData icon,
        {bool askRating = false}) async {
      await repo.savePurchase(updated);
      if (!context.mounted) return;
      if (askRating) {
        await showRateSheet(context, detail.coffee,
            onRated: (v) => repo.saveCoffee(detail.coffee.copy()..rating = v));
        if (!context.mounted) return;
      }
      showAppMessage(context, message,
          icon: icon,
          actionLabel: 'Undo',
          onAction: () => repo.savePurchase(Purchase.fromRow(latest!.toRow())));
    }

    Widget body;
    if (latest == null) {
      body = Row(children: [
        Expanded(child: Text('No bag logged yet.', style: t.bodyMedium)),
        FilledButton.tonalIcon(
          onPressed: () => showPurchaseSheet(context, coffeeId: coffeeId),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Log a bag'),
        ),
      ]);
    } else if (state == BagState.finished) {
      final start = latest.openedDate ?? latest.date;
      final lasted = latest.finishedDate?.difference(start).inDays ?? 0;
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.check_circle_outline, size: 20, color: scheme.outline),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              latest.finishedDate == null
                  ? 'Finished'
                  : 'Finished ${df.format(latest.finishedDate!)}'
                      '${lasted > 0 ? ' · lasted ${plural(lasted, 'day')}' : ''}',
              style: t.titleSmall,
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.tonalIcon(
            onPressed: () => showPurchaseSheet(context, coffeeId: coffeeId),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Log a new bag'),
          ),
          if (latest.isFinished)
            TextButton(
              onPressed: () =>
                  repo.savePurchase(Purchase.fromRow(latest.toRow())..finishedDate = null),
              child: const Text('Not finished yet'),
            ),
        ]),
      ]);
    } else {
      final f = freshnessOfCurrent(detail);
      final opened = state == BagState.open;
      final ground = (latest.form ?? detail.coffee.form) == CoffeeForm.ground;
      final stateLine = [
        if (ground) 'Ground',
        if (opened)
          '${ground ? 'opened' : 'Opened'} ${df.format(latest.openedDate!)}'
        else
          ground ? 'unopened' : 'Unopened',
      ].join(' · ');
      // The stages of a bag's life, the current one lit. Grey while the roast
      // date is unknown, so the card keeps its shape either way.
      final stageBar = Row(key: const ValueKey('stage-bar'), children: [
        for (final stage in FreshnessStage.values) ...[
          Expanded(
            child: Container(
              height: 8,
              decoration: BoxDecoration(
                color: f == null
                    ? scheme.outlineVariant.withValues(alpha: 0.5)
                    : stage.color.withValues(alpha: stage == f.stage ? 1 : 0.25),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          if (stage != FreshnessStage.past) const SizedBox(width: 4),
        ],
      ]);
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (f == null) ...[
          Text(stateLine, style: t.titleSmall),
          const SizedBox(height: 12),
          stageBar,
          const SizedBox(height: 10),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Freshness shows once you add the roast date. ', style: t.bodySmall),
            TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: t.bodySmall?.copyWith(fontWeight: FontWeight.w600),
              ),
              onPressed: () => showPurchaseSheet(context, coffeeId: coffeeId, existing: latest),
              child: const Text('Add roast date'),
            ),
          ]),
        ] else ...[
          FreshnessBadge(freshness: f, style: t.titleSmall),
          const SizedBox(height: 12),
          stageBar,
          const SizedBox(height: 10),
          Text(
            [
              stateLine,
              'roasted ${df.format(f.roastDate)}',
              'best until ${df.format(f.bestUntil)}',
            ].join(' · '),
            style: t.bodySmall,
          ),
        ],
        const SizedBox(height: 12),
        // A bag is opened, then finished: one step at a time.
        if (opened)
          OutlinedButton.icon(
            onPressed: () => step(
              Purchase.fromRow(latest.toRow())..finishedDate = DateTime.now(),
              'Bag finished. It stays in your library',
              Icons.check_circle_outline,
              askRating: detail.coffee.rating == null,
            ),
            icon: const Icon(Icons.check_circle_outline, size: 18),
            label: const Text('Mark as finished'),
          )
        else
          FilledButton.tonalIcon(
            onPressed: () => step(
              Purchase.fromRow(latest.toRow())..openedDate = DateTime.now(),
              'Bag opened',
              Icons.lock_open_outlined,
            ),
            icon: const Icon(Icons.lock_open_outlined, size: 18),
            label: const Text('Open this bag'),
          ),
      ]);
    }

    // Other bags of this coffee still at home, besides the one shown.
    final others = bagsAtHome(detail.purchases).where((p) => p != latest).toList();
    final more = others.where((p) => p.openedDate == null).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(
        'This bag',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (others.isNotEmpty)
            Text(
              more == others.length ? '$more more unopened' : plural(others.length, 'more bag'),
              style: t.labelMedium?.copyWith(color: scheme.outline),
            ),
          // The whole bag is edited at once (dates, price, shop…), like the
          // bags in the purchase history further down.
          if (latest != null)
            IconButton(
              tooltip: 'Edit bag',
              icon: const Icon(Icons.edit_outlined, size: 20),
              color: scheme.primary,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              onPressed: () => showPurchaseSheet(context, coffeeId: coffeeId, existing: latest),
            ),
        ]),
      ),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: body)),
    ]);
  }
}


class _TastingCard extends ConsumerWidget {
  const _TastingCard({required this.coffee});
  final Coffee coffee;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = coffee;
    final t = Theme.of(context).textTheme;
    final hasProfile = [c.acidity, c.body, c.sweetness, c.bitterness, c.aftertaste]
        .any((v) => v != null);

    if (!c.hasTastingNotes) {
      // Nothing written yet, at most the stars: rate it with one tap, and
      // keep "Add tasting notes" in sight until there are notes to show.
      // Stars alone or would-buy-again alone never leave an empty card.
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('How did you find it?', style: t.titleMedium),
            const SizedBox(height: 4),
            RatingInput(
              value: c.rating,
              onChanged: (v) =>
                  ref.read(repositoryProvider).saveCoffee(c.copy()..rating = v),
            ),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: () => showTastingEditor(context, c),
              icon: const Icon(Icons.rate_review_outlined, size: 18),
              label: const Text('Add tasting notes'),
            ),
          ]),
        ),
      );
    }

    Widget scale(String label, int? v, String low, String high) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              SizedBox(width: 92, child: Text(label, style: t.bodyMedium)),
              Expanded(child: PillScale(value: v)),
              SizedBox(
                width: 28,
                child: Text(v == null ? '–' : '$v',
                    textAlign: TextAlign.right, style: t.labelLarge),
              ),
            ],
          ),
        );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (c.rating != null) ...[
              Row(
                children: [
                  RatingStars(rating: c.rating, size: 26),
                  const SizedBox(width: 10),
                  Text(c.rating!.toStringAsFixed(1), style: t.titleLarge),
                ],
              ),
              const SizedBox(height: 16),
            ],
            if (hasProfile) ...[
              scale('Acidity', c.acidity, 'Low', 'Bright'),
              scale('Body', c.body, 'Light', 'Heavy'),
              scale('Sweetness', c.sweetness, 'Low', 'High'),
              scale('Bitterness', c.bitterness, 'Low', 'High'),
              scale('Aftertaste', c.aftertaste, 'Short', 'Long'),
              SizedBox(height: 220, child: SensoryRadar(coffee: c)),
              const SizedBox(height: 8),
            ],
            if (c.aromaTags.isNotEmpty || (c.aromaNotes ?? '').isNotEmpty) ...[
              Text('Aroma', style: t.titleSmall),
              const SizedBox(height: 6),
              if (c.aromaTags.isNotEmpty) FlavorTagWrap(tags: c.aromaTags),
              if ((c.aromaNotes ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(c.aromaNotes!, style: t.bodyMedium),
                ),
              const SizedBox(height: 14),
            ],
            if (c.flavorTags.isNotEmpty || (c.flavorNotes ?? '').isNotEmpty) ...[
              Text('Flavour', style: t.titleSmall),
              const SizedBox(height: 6),
              if (c.flavorTags.isNotEmpty) FlavorTagWrap(tags: c.flavorTags),
              if ((c.flavorNotes ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(c.flavorNotes!, style: t.bodyMedium),
                ),
              const SizedBox(height: 14),
            ],
            if ((c.personalNotes ?? '').isNotEmpty) ...[
              Text('Notes', style: t.titleSmall),
              const SizedBox(height: 6),
              Text(c.personalNotes!, style: t.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}

class _PurchaseList extends ConsumerWidget {
  const _PurchaseList({required this.purchases});
  final List<Purchase> purchases;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (purchases.isEmpty) {
      return Text('No purchases logged yet.',
          style: Theme.of(context).textTheme.bodyMedium);
    }
    final df = DateFormat.yMMMd();
    return Card(
      child: Column(
        children: [
          for (final p in purchases)
            ListTile(
              leading: const Icon(Icons.shopping_bag_outlined),
              title: Text([
                df.format(p.date),
                if (p.shop != null && p.shop!.isNotEmpty) p.shop!,
              ].join(' · ')),
              subtitle: Text([
                if (p.price != null)
                  NumberFormat.simpleCurrency(name: p.currency).format(p.price),
                if (p.weightG != null) '${p.weightG} g',
                if (p.pricePerKg != null)
                  '${NumberFormat.simpleCurrency(name: p.currency).format(p.pricePerKg)}/kg',
                if (p.roastDate != null) 'roasted ${df.format(p.roastDate!)}',
              ].join(' · ')),
              onTap: () =>
                  showPurchaseSheet(context, coffeeId: p.coffeeId, existing: p),
            ),
        ],
      ),
    );
  }
}
