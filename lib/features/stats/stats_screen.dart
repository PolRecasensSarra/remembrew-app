import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/coffee_repository.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../common/widgets.dart';

/// Every stat beyond the six numbers on You: origins, roast levels,
/// processes and the top rated coffees. Opened from You › See all stats.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(statsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Stats')),
      body: stats.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (s) => s.byCountry.isEmpty &&
                s.byRoast.isEmpty &&
                s.byProcess.isEmpty &&
                s.topRated.isEmpty
            ? const EmptyState(
                icon: Icons.insights,
                title: 'No stats yet',
                message: 'Add origins, roast levels and ratings to your coffees to see them here.')
            : _StatsBody(stats: s),
      ),
    );
  }
}

class _StatsBody extends StatelessWidget {
  const _StatsBody({required this.stats});
  final LibraryStats stats;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        if (s.byCountry.isNotEmpty) ...[
          const SectionLabel('Origins tried'),
          _Bars(entries: {
            for (final e in s.byCountry.entries)
              '${countryByCode(e.key)?.flag ?? ''} ${countryName(e.key)}': e.value,
          }),
        ],
        if (s.byRoast.isNotEmpty) ...[
          const SectionLabel('Roast levels'),
          _Bars(
            entries: {
              for (final r in RoastLevel.values)
                if (s.byRoast[r] != null) r.label: s.byRoast[r]!,
            },
            colors: {
              for (final r in RoastLevel.values) r.label: AppTheme.roastColor(r),
            },
          ),
        ],
        if (s.byProcess.isNotEmpty) ...[
          const SectionLabel('Processes'),
          _Bars(entries: {for (final e in s.byProcess.entries) e.key.label: e.value}),
        ],
        if (s.topRated.isNotEmpty) ...[
          const SectionLabel('Top rated'),
          Card(
            child: Column(
              children: [
                for (final c in s.topRated)
                  ListTile(
                    leading: CoffeeThumb(coffee: c, size: 40, radius: 8),
                    title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(c.displayRoaster),
                    trailing: RatingStars(rating: c.rating, size: 14),
                    onTap: () => context.push('/coffee/${c.id}'),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Simple horizontal bar list (label, bar, count).
class _Bars extends StatelessWidget {
  const _Bars({required this.entries, this.colors});
  final Map<String, int> entries;
  final Map<String, Color>? colors;

  @override
  Widget build(BuildContext context) {
    final max = entries.values.fold<int>(1, (a, b) => a > b ? a : b);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final e in entries.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                SizedBox(
                    width: 130,
                    child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis)),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: e.value / max,
                      minHeight: 12,
                      color: colors?[e.key] ?? scheme.primary,
                      backgroundColor: scheme.surfaceContainerHighest,
                    ),
                  ),
                ),
                SizedBox(
                    width: 32,
                    child: Text('${e.value}',
                        textAlign: TextAlign.right,
                        style: Theme.of(context).textTheme.labelLarge)),
              ],
            ),
          ),
      ],
    );
  }
}
