import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_tabs.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/equipment.dart';
import '../../domain/models.dart';
import '../common/widgets.dart';
import '../common/equipment_glyph.dart';

/// Recipes tab: every recipe of every coffee, grouped by equipment.
class RecipesScreen extends ConsumerStatefulWidget {
  const RecipesScreen({super.key});

  @override
  ConsumerState<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends ConsumerState<RecipesScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  int? _equipmentId; // null = all
  bool _favoritesOnly = false;

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  bool _matches(RecipeListItem item) {
    final r = item.recipe;
    if (_equipmentId != null && r.equipmentId != _equipmentId) return false;
    if (_favoritesOnly && !r.isFavorite) return false;
    final q = _search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [item.coffee.name, item.coffee.roaster, r.drink, r.name, r.notes]
        .whereType<String>()
        .any((s) => s.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    scrollToTopOnReselect(ref, AppTab.recipes, _scroll);
    final recipes = ref.watch(allRecipesProvider);
    final equipment = ref.watch(equipmentListProvider).value ?? const <Equipment>[];
    final byId = {for (final e in equipment) e.id!: e};
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Recipes'),
        actions: [
          // The equipment groups the recipes, so it is managed from here.
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.tonalIcon(
              onPressed: () => context.push('/equipment'),
              icon: const Icon(Icons.coffee_maker_outlined, size: 18),
              label: const Text('Equipment'),
            ),
          ),
        ],
      ),
      body: recipes.when(
      skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (all) {
          if (all.isEmpty) {
            return EmptyState(
              icon: Icons.menu_book_outlined,
              title: 'No recipes yet',
              message: equipment.isEmpty
                  ? 'Add your machines and brewers in Equipment, then save how you brew each '
                      'coffee from its sheet.'
                  : 'Open a coffee and use "How I brew it" to save the equipment, drink and '
                      'settings you use. They all show up here.',
              action: equipment.isEmpty
                  ? FilledButton(
                      onPressed: () => context.push('/equipment'),
                      child: const Text('Add equipment'),
                    )
                  : null,
            );
          }
          final usedEquipment = {for (final i in all) i.recipe.equipmentId};
          // The picked equipment has no recipes left (deleted, or its last
          // recipe was): its chip is gone, so show every recipe again.
          if (!usedEquipment.contains(_equipmentId)) _equipmentId = null;
          final items = all.where(_matches).toList();

          // Group by equipment, keeping the provider's order inside groups.
          final groups = <int, List<RecipeListItem>>{};
          for (final i in items) {
            groups.putIfAbsent(i.recipe.equipmentId, () => []).add(i);
          }

          return ListView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search coffee, roaster or drink…',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: const Text('All equipment'),
                      selected: _equipmentId == null,
                      onSelected: (_) => setState(() => _equipmentId = null),
                    ),
                  ),
                  for (final e in equipment)
                    if (usedEquipment.contains(e.id))
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          avatar: equipmentGlyph(e.type, size: 18),
                          label: Text(e.name),
                          selected: _equipmentId == e.id,
                          onSelected: (_) => setState(() => _equipmentId = e.id),
                        ),
                      ),
                  FilterChip(
                    avatar: const Icon(Icons.favorite_border, size: 18),
                    label: const Text('Favourites'),
                    selected: _favoritesOnly,
                    onSelected: (v) => setState(() => _favoritesOnly = v),
                  ),
                ]),
              ),
              const SizedBox(height: 4),
              Text(
                plural(items.length, 'recipe'),
                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.outline),
              ),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 40),
                  child: EmptyState(
                      icon: Icons.search_off, title: 'No recipes match'),
                ),
              for (final entry in groups.entries) ...[
                SectionLabel(byId[entry.key]?.name ?? 'Equipment',
                    trailing: equipmentGlyph(byId[entry.key]?.type,
                        size: 18, color: scheme.primary)),
                for (final item in entry.value)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _RecipeRow(item: item, equipment: byId[entry.key]),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _RecipeRow extends StatelessWidget {
  const _RecipeRow({required this.item, required this.equipment});
  final RecipeListItem item;
  final Equipment? equipment;

  @override
  Widget build(BuildContext context) {
    final r = item.recipe;
    final c = item.coffee;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final summary = [
      for (final p in equipment?.params ?? const <EquipmentParam>[])
        if (r.values[p.key] != null && '${r.values[p.key]}'.isNotEmpty)
          p.kind == ParamKind.number || p.kind == ParamKind.choice || p.kind == ParamKind.text
              ? p.format(r.values[p.key])
              : '${p.label} ${p.format(r.values[p.key])}',
    ].join(' · ');

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/recipe/${r.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CoffeeThumb(coffee: c, size: 52, radius: 10),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                        child: Text(c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      if (r.isFavorite)
                        Icon(Icons.favorite,
                            size: 18,
                            color: AppTheme.favoriteColor(context),
                            semanticLabel: 'Favourite'),
                    ]),
                    Text(
                      [r.title, c.displayRoaster].join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyMedium?.copyWith(color: scheme.primary),
                    ),
                    if (summary.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(summary, style: t.bodySmall),
                    ],
                    if (r.rating != null) ...[
                      const SizedBox(height: 4),
                      RatingStars(rating: r.rating, size: 14),
                    ],
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
