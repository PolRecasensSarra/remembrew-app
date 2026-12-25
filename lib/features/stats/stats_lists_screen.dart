import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../domain/stats.dart';
import '../../l10n/l10n.dart';
import 'stats_screen.dart';

/// Every origin of the period, with the same period switch as Stats.
class StatsOriginsScreen extends ConsumerWidget {
  const StatsOriginsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _StatsListScreen(
    title: l10n.favouriteOrigins,
    rows: (s) => statsOriginRows(context, ref, s.countries),
  );
}

/// Every roaster of the period, with the same period switch as Stats.
class StatsRoastersScreen extends ConsumerWidget {
  const StatsRoastersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => _StatsListScreen(
    title: l10n.favouriteRoasters,
    rows: (s) => statsRoasterRows(context, ref, s.roasters),
  );
}

class _StatsListScreen extends ConsumerWidget {
  const _StatsListScreen({required this.title, required this.rows});
  final String title;
  final List<Widget> Function(StatsSummary stats) rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(statsSummaryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: stats.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (s) {
          final list = rows(s);
          return ListView(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 28),
            children: [
              const StatsPeriodSelector(),
              const SizedBox(height: 16),
              if (list.isNotEmpty)
                StatsCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Column(children: list),
                ),
            ],
          );
        },
      ),
    );
  }
}
