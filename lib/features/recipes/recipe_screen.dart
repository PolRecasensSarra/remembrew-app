import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/equipment.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../common/equipment_glyph.dart';
import '../common/keep_screen_on.dart';
import '../detail/recipes_section.dart';

/// Full-screen view of one recipe, readable while brewing. The coffee is
/// shown as compact context; tapping it opens the coffee sheet.
class RecipeScreen extends ConsumerWidget {
  const RecipeScreen({super.key, required this.recipeId});
  final int recipeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(recipeDetailProvider(recipeId));
    return data.when(
      skipLoadingOnReload: true,
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(appBar: AppBar(), body: Center(child: Text('$e'))),
      data: (d) => d == null
          ? Scaffold(
              appBar: AppBar(),
              body: EmptyState(icon: Icons.menu_book_outlined, title: l10n.recipeNotFound),
            )
          : KeepScreenOn(child: _RecipeView(recipe: d.$1, detail: d.$2)),
    );
  }
}

class _RecipeView extends ConsumerWidget {
  const _RecipeView({required this.recipe, required this.detail});
  final Recipe recipe;
  final CoffeeDetail detail;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(l10n.deleteRecipeAsk),
        content: Text(l10n.deleteRecipeForInfo(detail.coffee.name, recipe.title)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(l10n.delete)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final repo = ref.read(repositoryProvider);
    context.pop(); // leave first so l10n.recipeNotFound never flashes
    await repo.deleteRecipe(recipe.id!);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final equipment = detail.equipment[recipe.equipmentId];
    final repo = ref.read(repositoryProvider);
    final shown = [
      for (final p in equipment?.params ?? const <EquipmentParam>[])
        if (recipe.values[p.key] != null && '${recipe.values[p.key]}'.isNotEmpty) p,
    ];
    final others = [for (final r in detail.recipes) if (r.id != recipe.id) r];

    return Scaffold(
      appBar: AppBar(
        title: Text(recipe.title),
        actions: [
          IconButton(
            tooltip: recipe.isFavorite ? l10n.removeFromFavourites : l10n.markAsFavourite,
            icon: Icon(recipe.isFavorite ? Icons.favorite : Icons.favorite_border,
                color: recipe.isFavorite ? AppTheme.favoriteColor(context) : null),
            onPressed: () => repo.saveRecipe(recipe.copy()..isFavorite = !recipe.isFavorite),
          ),
          IconButton(
            tooltip: l10n.edit,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final result =
                  await showRecipeEditor(context, coffeeId: recipe.coffeeId, existing: recipe);
              if (result == 'delete' && context.mounted) {
                final repo = ref.read(repositoryProvider);
                context.pop();
                await repo.deleteRecipe(recipe.id!);
              }
            },
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'duplicate') {
                showRecipeEditor(context,
                    coffeeId: recipe.coffeeId,
                    existing: recipe.copy()
                      ..id = null
                      ..isFavorite = false
                      ..name = [recipe.name, 'copy'].whereType<String>().join(' '));
              } else if (v == 'delete') {
                _delete(context, ref);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'duplicate', child: Text(l10n.duplicate)),
              PopupMenuItem(value: 'delete', child: Text(l10n.deleteRecipe)),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          _CoffeeContext(detail: detail),

          // ------------------------------------------------- equipment + values
          SectionLabel(equipment?.name ?? l10n.equipment,
              trailing: equipmentGlyph(equipment?.type,
                  size: 20, color: scheme.primary)),
          if ((equipment?.grinder ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(l10n.grinderNamed(equipment!.grinder!), style: t.bodyMedium),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
              child: shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(l10n.noSettingsTapEdit,
                          style: t.bodyMedium),
                    )
                  : Column(children: [
                      for (final p in shown)
                        RecipeValueRow(param: p, value: recipe.values[p.key], large: true),
                    ]),
            ),
          ),

          // ------------------------------------------------- result
          if (recipe.rating != null || (recipe.notes ?? '').isNotEmpty) ...[
            SectionLabel(l10n.result),
            if (recipe.rating != null)
              Row(children: [
                RatingStars(rating: recipe.rating, size: 26),
                const SizedBox(width: 10),
                Text(decimalText(recipe.rating!, 1), style: t.titleLarge),
              ]),
            if ((recipe.notes ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(recipe.notes!,
                    style: t.bodyLarge?.copyWith(fontStyle: FontStyle.italic)),
              ),
          ],

          // ------------------------------------------------- other recipes
          if (others.isNotEmpty) ...[
            SectionLabel(l10n.otherRecipes),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final o in others)
                ActionChip(
                  avatar: equipmentGlyph(detail.equipment[o.equipmentId]?.type,
                      fallback: Icons.coffee,
                      size: 18),
                  label: Text('${detail.equipment[o.equipmentId]?.name ?? ''} · ${o.title}'),
                  onPressed: () => context.pushReplacement('/recipe/${o.id}'),
                ),
            ]),
          ],
          const SizedBox(height: 16),
          Text(withDay(l10n.updatedOn(DateFormat.yMMMd().format(recipe.updatedAt))),
              style: t.bodySmall?.copyWith(color: scheme.outline)),
        ],
      ),
    );
  }
}

/// Compact coffee header: only what matters when brewing.
class _CoffeeContext extends StatelessWidget {
  const _CoffeeContext({required this.detail});
  final CoffeeDetail detail;

  @override
  Widget build(BuildContext context) {
    final c = detail.coffee;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final origin = c.origins
        .map((o) => '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}')
        .join(', ');
    final traits = [
      if (c.roastLevel != null) c.roastLevel!.roastLabel,
      ?c.processLabel,
    ].join(' · ');

    // Freshness: roast date of the most recent purchase that has one.
    DateTime? roasted;
    for (final p in detail.purchases) {
      if (p.roastDate != null) {
        roasted = p.roastDate;
        break;
      }
    }
    final days = roasted == null ? null : DateTime.now().difference(roasted).inDays;
    final freshness = freshnessOfCurrent(detail);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/coffee/${c.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CoffeeThumb(coffee: c, size: 64, radius: 12),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.name, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text([c.displayRoaster, if (origin.isNotEmpty) origin].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium),
                if (traits.isNotEmpty || c.scaScore != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    if (traits.isNotEmpty)
                      Flexible(child: Text(traits, style: t.bodySmall)),
                    if (c.scaScore != null) ...[
                      const SizedBox(width: 8),
                      ScaBadge(score: c.scaScore!),
                    ],
                  ]),
                ],
                if (freshness != null) ...[
                  const SizedBox(height: 6),
                  FreshnessBadge(freshness: freshness),
                ] else if (roasted != null) ...[
                  const SizedBox(height: 6),
                  Row(children: [
                    Icon(Icons.local_fire_department_outlined, size: 16, color: scheme.primary),
                    const SizedBox(width: 4),
                    Text(
                      '${withDay(l10n.roastedOn(DateFormat.MMMd().format(roasted)))} · '
                      '${days == 0 ? l10n.today.toLowerCase() : l10n.daysAgo(days!).toLowerCase()}',
                      style: t.bodySmall?.copyWith(color: scheme.primary),
                    ),
                  ]),
                ],
              ]),
            ),
            Icon(Icons.chevron_right, color: scheme.outline),
          ]),
        ),
      ),
    );
  }
}
