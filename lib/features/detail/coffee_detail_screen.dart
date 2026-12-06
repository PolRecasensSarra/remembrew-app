import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../common/widgets.dart';
import '../common/moka_pot_icon.dart';
import '../common/two_column_masonry.dart';
import '../edit/tile_pickers.dart';
import 'recipes_section.dart';
import 'tasting_screen.dart';
import 'purchase_sheet.dart';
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

  /// Arrived here from creating the coffee: confirm it and offer to log a bag.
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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        showAppMessage(
          context,
          'Coffee added',
          icon: Icons.check_circle_outline,
          actionLabel: 'Log a bag',
          onAction: () => showPurchaseSheet(context, coffeeId: widget.coffeeId),
        );
      });
    }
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
    final hasPhoto = c.photoPath != null && File(c.photoPath!).existsSync();
    final heroColor =
        c.roastLevel == null ? scheme.primary : AppTheme.roastColor(c.roastLevel!);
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
                IconButton(
                  tooltip: c.isFavorite ? 'Remove from favourites' : 'Add to favourites',
                  icon: Icon(c.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                      color: c.isFavorite ? Colors.amber.shade700 : null),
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
                  child: hasPhoto
                      ? Image.file(File(c.photoPath!), fit: BoxFit.cover)
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [heroColor.withValues(alpha: 0.55), heroColor],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                          child: Center(
                            child: Icon(
                              c.form == CoffeeForm.ground ? Icons.grain : Icons.coffee,
                              size: 110,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
            sliver: SliverList.list(
              children: [
                // ---------------------------------------------------- header
                Text(c.displayRoaster.toUpperCase(),
                    style: t.labelMedium?.copyWith(
                        letterSpacing: 2, color: scheme.outline, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(c.name, style: t.headlineMedium),
                const SizedBox(height: 8),
                OriginFlags(origins: c.origins, style: t.bodyLarge),
                if (c.roasterNotes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    c.roasterNotes.join(' · '),
                    style: t.titleLarge?.copyWith(
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w400,
                      color: scheme.primary,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Only what tells one coffee from another, as roasters
                    // label a bag. Form and grade go to Details below.
                    if (c.scaScore != null) ScaBadge(score: c.scaScore!, large: true),
                    if (c.speciesLabel != null) _Tag(c.speciesLabel!),
                    if (c.isDecaf) const _Tag('Decaf'),
                    if (c.composition == Composition.blend) const _Tag('Blend'),
                    if (c.wouldBuyAgain == true) const _Tag('Would buy again', highlight: true),
                  ],
                ),

                _BagSection(detail: detail),

                // ---------------------------------------------------- specs
                // Origin first: every roaster leads with where it comes from.
                const SectionLabel('Origin & process'),
                _SpecGrid(coffee: c),

                // ---------------------------------------------------- roast
                // What the roast is for, then how dark, then the methods.
                if (c.roastLevel != null || c.bestFor.isNotEmpty) ...[
                  const SectionLabel('Roast'),
                  _RoastSection(coffee: c),
                ],

                // ------------------------------------------------- tasting
                SectionLabel('My tasting',
                    trailing: !c.hasTasting ? null : TextButton.icon(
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
                const SectionLabel('Details'),
                ListTile(
                  key: const ValueKey('details-type'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(c.form == CoffeeForm.ground ? Icons.grain : Icons.coffee_outlined),
                  title: Text([
                    c.isSpecialty ? 'Specialty' : 'Commercial',
                    c.form.label,
                    c.composition.label,
                  ].join(' · ')),
                  subtitle: const Text('Type'),
                ),
                ...[
                  if (c.barcode != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.qr_code_2),
                      title: Text(c.barcode!),
                      subtitle: const Text('Barcode'),
                    ),
                  if (c.sourceUrl != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.link),
                      title: Text(c.sourceUrl!, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: const Text('Source'),
                    ),
                ],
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
    Future<void> step(Purchase updated, String message, IconData icon) async {
      await repo.savePurchase(updated);
      if (!context.mounted) return;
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
          Text(opened ? 'Opened ${df.format(latest.openedDate!)}' : 'Unopened',
              style: t.titleSmall),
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
              opened ? 'Opened ${df.format(latest.openedDate!)}' : 'Unopened',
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

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.highlight = false});
  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: highlight ? scheme.primaryContainer : null,
        border: Border.all(color: highlight ? scheme.primaryContainer : scheme.outlineVariant),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: highlight ? scheme.onPrimaryContainer : scheme.onSurfaceVariant)),
    );
  }
}

class _SpecGrid extends StatelessWidget {
  const _SpecGrid({required this.coffee});
  final Coffee coffee;

  @override
  Widget build(BuildContext context) {
    final c = coffee;
    // A blend lists each component on its own line, so a farm or an
    // altitude is never read as belonging to the wrong country.
    final perComponent = c.origins.length > 1;
    final regions = c.origins
        .where((o) => (o.region ?? '').isNotEmpty)
        .map((o) => o.region!)
        .join(' · ');
    final specs = <(IconData, String, String?)>[
      if (!perComponent) (
        Icons.public,
        'Origin',
        c.origins.isEmpty
            ? null
            : c.origins
                .map((o) => '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}')
                .join(', ')
      ),
      if (!perComponent) (Icons.place_outlined, 'Region', regions.isEmpty ? null : regions),
      if (!perComponent) (Icons.landscape_outlined, 'Altitude', c.altitudeLabel),
      if (!perComponent) (Icons.water_drop_outlined, 'Process', c.processLabel),
      if (!perComponent) (Icons.eco_outlined, 'Variety', c.varietiesLabel),
      if (!perComponent) (Icons.agriculture_outlined, 'Producer', c.producerLabel),
      if (!perComponent) (Icons.event_outlined, 'Harvest', c.harvestLabel),
    ].where((s) => s.$3 != null && s.$3!.isNotEmpty).toList();

    if (perComponent) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final o in c.origins)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _OriginComponentTile(origin: o),
          ),
        if (specs.isNotEmpty) ...[
          const SizedBox(height: 4),
          _grid(context, specs),
        ],
      ]);
    }
    if (specs.isEmpty) {
      return Text('No origin details yet. Tap edit to complete the sheet.',
          style: Theme.of(context).textTheme.bodyMedium);
    }
    return _grid(context, specs);
  }

  /// Two columns of cards, each as tall as its own text. A card goes under
  /// the shorter column, so a value that wraps never leaves a gap.
  Widget _grid(BuildContext context, List<(IconData, String, String?)> specs) {
    return TwoColumnMasonry(
      spacing: 12,
      children: [for (final s in specs) _SpecCard(spec: s)],
    );
  }
}

/// One detail of the origin grid: an icon and label above the value.
class _SpecCard extends StatelessWidget {
  const _SpecCard({required this.spec});
  final (IconData, String, String?) spec;

  @override
  Widget build(BuildContext context) {
    final (icon, label, value) = spec;
    return Card(
      key: ValueKey('spec-$label'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 16, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall),
              ),
            ]),
            const SizedBox(height: 6),
            Text(value!,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// One component of a blend: country and region, then farm, altitude,
/// process, varieties, harvest and share when known.
class _OriginComponentTile extends StatelessWidget {
  const _OriginComponentTile({required this.origin});
  final Origin origin;

  @override
  Widget build(BuildContext context) {
    final o = origin;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final title = [
      '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}'.trim(),
      if ((o.region ?? '').isNotEmpty) o.region!,
    ].join(' · ');
    final details = <(IconData, String)>[
      if (o.process != null) (Icons.water_drop_outlined, o.process!.label),
      if ((o.producer ?? '').isNotEmpty) (Icons.agriculture_outlined, o.producer!),
      if (o.altitudeLabel != null) (Icons.landscape_outlined, o.altitudeLabel!),
      if ((o.varieties ?? '').isNotEmpty) (Icons.eco_outlined, o.varieties!),
      if ((o.harvest ?? '').isNotEmpty) (Icons.event_outlined, o.harvest!),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
            ),
            if (o.percent != null)
              Text('${o.percent}%',
                  style: t.titleSmall?.copyWith(color: scheme.primary)),
          ]),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 14, runSpacing: 4, children: [
              for (final (icon, text) in details)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 16, color: scheme.primary),
                  const SizedBox(width: 4),
                  Text(text, style: t.bodyMedium),
                ]),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// The roast as specialty roasters label it: what it is developed for
/// (filter, espresso or omni) as the headline, the light-to-dark bar only
/// when the level is known, then the brew methods it suits.
class _RoastSection extends StatelessWidget {
  const _RoastSection({required this.coffee});
  final Coffee coffee;

  @override
  Widget build(BuildContext context) {
    final c = coffee;
    final t = Theme.of(context).textTheme;
    final profile = c.roastProfile;
    // The profile already says filter / espresso / omni; the tiles list the
    // other methods so nothing shows twice.
    final shown = switch (profile) {
      RoastProfile.filter => {BrewTarget.filter, BrewTarget.omni},
      RoastProfile.espresso => {BrewTarget.espresso, BrewTarget.omni},
      RoastProfile.omni => {BrewTarget.filter, BrewTarget.espresso, BrewTarget.omni},
      null => <BrewTarget>{},
    };
    final methods = [
      for (final b in BrewTarget.values)
        if (c.bestFor.contains(b) && !shown.contains(b)) b,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (profile != null) ...[
        Text(profile.label, key: const ValueKey('roast-profile'), style: t.titleMedium),
        const SizedBox(height: 12),
      ],
      if (c.roastLevel != null) ...[
        RoastBar(level: c.roastLevel, height: 8, showLabels: true),
        const SizedBox(height: 16),
      ],
      if (methods.isNotEmpty) ...[
        Text(profile == null ? 'Recommended for' : 'Also good for', style: t.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [for (final b in methods) _BestForTile(target: b)],
        ),
      ],
    ]);
  }
}

class _BestForTile extends StatelessWidget {
  const _BestForTile({required this.target});
  final BrewTarget target;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = brewTargetIcon(target);
    return Container(
      width: 88,
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          target == BrewTarget.moka
              ? MokaPotIcon(color: scheme.onSecondaryContainer)
              : Icon(icon, color: scheme.onSecondaryContainer),
          const SizedBox(height: 6),
          Text(target.label,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: scheme.onSecondaryContainer)),
        ],
      ),
    );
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
    final empty = !c.hasTasting;

    if (empty) {
      // Not tasted yet: rate it with one tap, or open the full tasting.
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('How did you find it?', style: t.titleMedium),
            const SizedBox(height: 4),
            RatingInput(
              value: null,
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

/// Style for the buttons drawn over the coffee's photo: a round, mostly opaque
/// surface backing so the icon stays readable whatever the photo's colour.
ButtonStyle heroActionStyle(ColorScheme scheme) =>
    IconButton.styleFrom(backgroundColor: scheme.surface.withValues(alpha: 0.8));
