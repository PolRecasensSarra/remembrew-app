import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/countries.dart';
import '../../domain/equipment.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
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
              body: const EmptyState(icon: Icons.menu_book_outlined, title: 'Recipe not found'),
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
        title: const Text('Delete recipe?'),
        content: Text('"${recipe.title}" for ${detail.coffee.name} will be permanently deleted. '
            'This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final repo = ref.read(repositoryProvider);
    context.pop(); // leave first so "Recipe not found" never flashes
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
            tooltip: recipe.isFavorite ? 'Remove from favourites' : 'Mark as favourite',
            icon: Icon(recipe.isFavorite ? Icons.favorite : Icons.favorite_border,
                color: recipe.isFavorite ? AppTheme.favoriteColor(context) : null),
            onPressed: () => repo.saveRecipe(recipe.copy()..isFavorite = !recipe.isFavorite),
          ),
          IconButton(
            tooltip: 'Edit',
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
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
              PopupMenuItem(value: 'delete', child: Text('Delete recipe')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          _CoffeeContext(detail: detail),

          // ------------------------------------------------- equipment + values
          SectionLabel(equipment?.name ?? 'Equipment',
              trailing: equipmentGlyph(equipment?.type,
                  size: 20, color: scheme.primary)),
          if ((equipment?.grinder ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Grinder: ${equipment!.grinder}', style: t.bodyMedium),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
              child: shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text('No settings saved. Tap edit to add them.',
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
            const SectionLabel('Result'),
            if (recipe.rating != null)
              Row(children: [
                RatingStars(rating: recipe.rating, size: 26),
                const SizedBox(width: 10),
                Text(recipe.rating!.toStringAsFixed(1), style: t.titleLarge),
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
            const SectionLabel('Other recipes for this coffee'),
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
          Text('Updated ${DateFormat.yMMMd().format(recipe.updatedAt)}',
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
      if (c.roastLevel != null) '${c.roastLevel!.label} roast',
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
                      'Roasted ${DateFormat.MMMd().format(roasted)} · '
                      '${days == 0 ? 'today' : days == 1 ? '1 day ago' : '$days days ago'}',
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
