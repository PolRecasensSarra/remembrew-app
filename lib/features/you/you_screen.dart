import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/app_tabs.dart';
import '../../core/providers.dart';
import '../../data/coffee_repository.dart';
import '../../domain/account.dart';
import '../common/widgets.dart';

/// You tab: whose library this is, the headline numbers, the way to every
/// stat, and Settings behind the gear.
class YouScreen extends ConsumerStatefulWidget {
  const YouScreen({super.key});

  @override
  ConsumerState<YouScreen> createState() => _YouScreenState();
}

class _YouScreenState extends ConsumerState<YouScreen> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    scrollToTopOnReselect(ref, AppTab.you, _scroll);
    final stats = ref.watch(statsProvider);
    final currency = ref.watch(settingsProvider.select((s) => s.currency));
    return Scaffold(
      appBar: AppBar(
        title: const Text('You'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _AccountHeader(account: ref.watch(accountProvider)),
          ...stats.when(
            skipLoadingOnReload: true,
            loading: () => const [
              Padding(
                padding: EdgeInsets.only(top: 48),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
            error: (e, _) => [Padding(padding: const EdgeInsets.only(top: 24), child: Text('$e'))],
            data: (s) => s.coffeeCount == 0
                ? const [
                    EmptyState(
                        icon: Icons.insights,
                        title: 'No stats yet',
                        message: 'Add a few coffees to see where your beans come from.'),
                  ]
                : [
                    const SizedBox(height: 16),
                    _Summary(stats: s, currency: currency),
                    if (s.uncountedByCurrency.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                        child: Text(
                          uncountedPurchasesNote(s.uncountedByCurrency),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ),
                    const SizedBox(height: 12),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.insights_outlined),
                        title: const Text('See all stats'),
                        subtitle: const Text(
                          'Spending, ratings, origins and more',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/you/stats'),
                      ),
                    ),
                  ],
          ),
        ],
      ),
    );
  }
}

/// "2 purchases in USD and 1 in GBP aren't counted in Spent."
String uncountedPurchasesNote(Map<String, int> byCurrency) {
  final parts = [
    for (final (i, e) in byCurrency.entries.indexed)
      i == 0 ? '${plural(e.value, 'purchase')} in ${e.key}' : '${e.value} in ${e.key}',
  ];
  final list = parts.length == 1
      ? parts.first
      : '${parts.take(parts.length - 1).join(', ')} and ${parts.last}';
  final total = byCurrency.values.fold<int>(0, (a, b) => a + b);
  return '$list ${total == 1 ? "isn't" : "aren't"} counted in Spent.';
}

/// Whose library this is; with an account, the way to it.
class _AccountHeader extends StatelessWidget {
  const _AccountHeader({required this.account});
  final Account account;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (title, subtitle, onTap) = switch (account) {
      LocalAccount() => (
          'On this phone',
          'Your library is only saved on this phone.',
          null
        ),
      SignedInAccount(:final email, :final emailVerified) => (
          email,
          emailVerified ? 'Signed in' : 'Verify your email',
          () => context.push('/settings/account'),
        ),
    };
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: scheme.secondaryContainer,
          foregroundColor: scheme.onSecondaryContainer,
          child: const Icon(Icons.person_outline),
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: onTap == null ? null : const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

/// The six headline numbers.
class _Summary extends StatelessWidget {
  const _Summary({required this.stats, required this.currency});
  final LibraryStats stats;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final s = stats;
    final money = NumberFormat.simpleCurrency(name: currency);
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      // Fixed height that grows with the system font size, so tiles never
      // clip on narrow phones (360 dp) or with large text.
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        mainAxisExtent: 52 + MediaQuery.textScalerOf(context).scale(52),
      ),
      children: [
        _StatTile(label: 'Coffees', value: '${s.coffeeCount}', icon: Icons.coffee),
        _StatTile(
            label: 'Specialty', value: '${s.specialtyCount}', icon: Icons.workspace_premium_outlined),
        _StatTile(label: 'Purchases', value: '${s.purchaseCount}', icon: Icons.shopping_bag_outlined),
        _StatTile(
            label: 'Spent ($currency)', value: money.format(s.totalSpent), icon: Icons.payments_outlined),
        _StatTile(
            label: 'Coffee bought',
            value: '${s.totalKg.toStringAsFixed(s.totalKg < 10 ? 2 : 1)} kg',
            icon: Icons.scale_outlined),
        _StatTile(
            label: 'Avg. rating',
            value: s.averageRating == null ? '–' : s.averageRating!.toStringAsFixed(1),
            icon: Icons.star_outline),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          mainAxisSize: MainAxisSize.max,
          children: [
            Icon(icon, color: scheme.primary, size: 20),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            ),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium),
          ],
        ),
      ),
    );
  }
}
