import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_tabs.dart';
import '../../core/providers.dart';
import '../../domain/account.dart';
import '../../domain/models.dart';
import '../../domain/stats.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../wrapped/wrapped_card.dart';

/// You tab: whose library this is, the headline numbers, the way to every
/// stat, and Settings behind the gear.
class YouScreen extends ConsumerStatefulWidget {
  const YouScreen({super.key});

  @override
  ConsumerState<YouScreen> createState() => _YouScreenState();
}

class _YouScreenState extends ConsumerState<YouScreen> {
  final _scroll = ScrollController();

  /// Left open from one day to another, the year in coffee comes and goes.
  late final _lifecycle = AppLifecycleListener(onResume: () => ref.invalidate(wrappedProvider));

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    scrollToTopOnReselect(ref, AppTab.you, _scroll);
    final stats = ref.watch(youStatsProvider);
    final wrapped = ref.watch(wrappedProvider).value;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.tabYou),
        actions: [
          IconButton(
            tooltip: l10n.settings,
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
          if (wrapped != null) ...[
            WrappedCard(year: wrapped.year),
            const SizedBox(height: 12),
          ],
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
            data: (s) => s.stats.coffeeCount == 0
                ? [
                    EmptyState(
                        icon: Icons.insights,
                        title: l10n.noStats,
                        message: l10n.noStatsInfo),
                  ]
                : [
                    const SizedBox(height: 12),
                    _CoffeesCard(stats: s.stats, covers: s.covers),
                    const SizedBox(height: 12),
                    _NumbersRow(stats: s.stats),
                    const SizedBox(height: 12),
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.insights_outlined),
                        title: Text(l10n.seeAllStats),
                        subtitle: Text(
                          l10n.seeAllStatsInfo,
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

/// Whose library this is; with an account, the way to it.
class _AccountHeader extends StatelessWidget {
  const _AccountHeader({required this.account});
  final Account account;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (title, subtitle, onTap) = switch (account) {
      LocalAccount() => (
          l10n.onThisPhone,
          l10n.onThisPhoneInfo,
          null
        ),
      SignedInAccount(:final email, :final emailVerified) => (
          email,
          emailVerified ? l10n.signedIn : l10n.verifyYourEmail,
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

/// How many coffees, with the bags and the kilos, next to a few of their photos.
class _CoffeesCard extends StatelessWidget {
  const _CoffeesCard({required this.stats, required this.covers});
  final StatsSummary stats;
  final List<Coffee> covers;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final kg = stats.grams / 1000;
    final bought = [
      if (stats.bagCount > 0) l10n.bags(stats.bagCount),
      if (stats.grams > 0) '${decimalText(kg, kg >= 100 ? 0 : 1)} kg',
    ].join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _FitText('${stats.coffeeCount}', _numberStyle(44)),
                  _FitText(
                    l10n.statCoffees(stats.coffeeCount),
                    TextStyle(
                      fontSize: 15,
                      height: 1.43,
                      letterSpacing: 0,
                      fontWeight: FontWeight.w500,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (bought.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    _FitText(bought, _labelStyle(scheme)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            _Covers(coffees: covers),
          ],
        ),
      ),
    );
  }
}

/// Up to three photos, each one over the next.
class _Covers extends StatelessWidget {
  const _Covers({required this.coffees});
  final List<Coffee> coffees;

  static const _width = 70.0;
  static const _height = 84.0;
  static const _step = 40.0;

  /// The gap in the colour of the card between a photo and the one under it.
  static const _gap = 3.0;

  @override
  Widget build(BuildContext context) {
    final card = Theme.of(context).colorScheme.surfaceContainerLow;
    return SizedBox(
      width: _width + _step * (coffees.length - 1),
      height: _height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = coffees.length - 1; i >= 0; i--)
            Positioned(
              left: _step * i - _gap,
              top: -_gap,
              child: Container(
                padding: const EdgeInsets.all(_gap),
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(12 + _gap),
                ),
                child: CoffeeThumb(
                  coffee: coffees[i],
                  size: _width,
                  height: _height,
                  radius: 12,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Roasters, origins and the average rating.
class _NumbersRow extends StatelessWidget {
  const _NumbersRow({required this.stats});
  final StatsSummary stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roasters = stats.roasters.length;
    final origins = stats.countries.length;
    Widget tile(String value, String label) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _FitText(value, _numberStyle(22)),
              const SizedBox(height: 2),
              _FitText(label, _labelStyle(scheme)),
            ],
          ),
        ),
      ),
    );
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          tile('$roasters', roasters == 1 ? l10n.roaster : l10n.roasters),
          const SizedBox(width: 12),
          tile('$origins', origins == 1 ? l10n.origin : l10n.origins),
          const SizedBox(width: 12),
          tile(switch (stats.ratingAverage) {
            final average? => decimalText(average, 1),
            null => '–',
          }, l10n.averageRating),
        ],
      ),
    );
  }
}

TextStyle _numberStyle(double size) => TextStyle(
  fontSize: size,
  fontWeight: FontWeight.w700,
  letterSpacing: -0.4,
  height: 1.15,
);

TextStyle _labelStyle(ColorScheme scheme) => TextStyle(
  fontSize: 13,
  letterSpacing: 0,
  height: 1.25,
  color: scheme.onSurfaceVariant,
);

/// One line of text that shrinks when it does not fit.
class _FitText extends StatelessWidget {
  const _FitText(this.text, this.style);
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text(text, maxLines: 1, style: style),
  );
}
