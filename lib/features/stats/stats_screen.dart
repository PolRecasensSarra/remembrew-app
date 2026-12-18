import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../domain/stats.dart';
import '../common/widgets.dart';
import '../detail/sensory_radar.dart';
import 'world_map.dart';

/// Your library in numbers: spending, rhythm, ratings, origins, roasters and
/// taste, for the last 12 months or all time. Opened from You › See all stats.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(statsSummaryProvider);
    final library = ref.watch(statsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Stats')),
      body: stats.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (s) => library.when(
          skipLoadingOnReload: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (l) => l.coffeeCount == 0
              ? const EmptyState(
                  icon: Icons.insights,
                  title: 'No stats yet',
                  message:
                      'Add a few coffees to see where your beans come from.',
                )
              : _StatsBody(stats: s),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ shared

/// The switch between the last 12 months and all time. It is the same one on
/// Stats and on its "See all" screens.
class StatsPeriodSelector extends ConsumerWidget {
  const StatsPeriodSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(statsPeriodProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: SegmentedButton<StatsPeriod>(
        expandedInsets: EdgeInsets.zero,
        showSelectedIcon: true,
        segments: [
          for (final p in StatsPeriod.values)
            ButtonSegment(value: p, label: Text(p.label)),
        ],
        selected: {period},
        onSelectionChanged: (s) =>
            ref.read(statsPeriodProvider.notifier).set(s.first),
      ),
    );
  }
}

/// The card of the theme with the side margins of this screen.
class StatsCard extends StatelessWidget {
  const StatsCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.symmetric(horizontal: 16),
    child: Padding(padding: padding, child: child),
  );
}

/// A row of a list with bars: what leads it, a name, a bar and a number.
class StatsBarRow extends StatelessWidget {
  const StatsBarRow({
    super.key,
    required this.leading,
    required this.leadingWidth,
    required this.label,
    required this.labelWidth,
    required this.value,
    required this.max,
    required this.onTap,
    this.height = 40,
  });

  final Widget leading;
  final double leadingWidth;
  final String label;
  final double labelWidth;
  final int value;
  final int max;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            SizedBox(width: leadingWidth, child: leading),
            const SizedBox(width: 12),
            SizedBox(
              width: labelWidth,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: max == 0 ? 0 : value / max,
                  minHeight: 10,
                  color: scheme.primary,
                  backgroundColor: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 22,
              child: Text(
                '$value',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The rows of favourite origins, the same on Stats and on its "See all".
List<Widget> statsOriginRows(
  BuildContext context,
  WidgetRef ref,
  List<(String, int)> rows,
) {
  final max = rows.isEmpty ? 0 : rows.first.$2;
  return [
    for (final (code, n) in rows)
      StatsBarRow(
        key: ValueKey('origin-$code'),
        leading: Text(
          countryByCode(code)?.flag ?? '',
          style: const TextStyle(fontSize: 20),
        ),
        leadingWidth: 24,
        label: countryName(code),
        labelWidth: 92,
        value: n,
        max: max,
        onTap: () => _openLibrary(
          context,
          ref,
          CoffeeFilter(shelf: ShelfView.library, countries: {code}),
        ),
      ),
  ];
}

/// The roasters of the list, the same on Stats and on its "See all".
List<Widget> statsRoasterRows(
  BuildContext context,
  WidgetRef ref,
  List<StatsRoaster> rows,
) {
  final max = rows.isEmpty ? 0 : rows.first.bags;
  return [
    for (final r in rows)
      StatsBarRow(
        key: ValueKey('roaster-${r.name}'),
        leading: CoffeeThumb(coffee: r.covers.first, size: 32, radius: 6),
        leadingWidth: 32,
        label: r.name,
        labelWidth: 118,
        value: r.bags,
        max: max,
        height: 48,
        onTap: () => _openLibrary(
          context,
          ref,
          CoffeeFilter(shelf: ShelfView.library, roasters: {r.name}),
        ),
      ),
  ];
}

void _openLibrary(BuildContext context, WidgetRef ref, CoffeeFilter filter) {
  ref.read(filterProvider.notifier).update(filter);
  context.go('/');
}

NumberFormat _money(String currency) =>
    NumberFormat.simpleCurrency(name: currency, decimalDigits: 0);

// -------------------------------------------------------------------- body

class _StatsBody extends ConsumerWidget {
  const _StatsBody({required this.stats});
  final StatsSummary stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = stats;
    final currency = ref.watch(settingsProvider.select((x) => x.currency));
    final period = ref.watch(statsPeriodProvider);
    return DefaultTextStyle.merge(
      style: const TextStyle(letterSpacing: 0, height: 1.17),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 28),
        children: [
          const StatsPeriodSelector(),
          _Numbers(stats: s),
          if (s.spent > 0) ...[
            const SectionHeader('Spending', compact: true),
            _SpendingCard(
              key: ValueKey(period),
              stats: s,
              period: period,
              currency: currency,
            ),
          ],
          if (s.gramsPerDay != null || s.bagDays != null) ...[
            const SectionHeader('Your rhythm', compact: true),
            _RhythmCard(stats: s),
          ],
          if (s.topRated.isNotEmpty) ...[
            SectionHeader(
              'Top rated',
              compact: true,
              onSeeAll: () {
                _openLibrary(
                  context,
                  ref,
                  const CoffeeFilter(
                    shelf: ShelfView.library,
                    sort: SortOption.rating,
                  ),
                );
              },
            ),
            _TopRatedRow(coffees: s.topRated),
          ],
          if (s.ratedCount > 0) ...[
            const SectionHeader('Ratings', compact: true),
            _RatingsCard(stats: s),
          ],
          if (s.countries.isNotEmpty) ...[
            SectionHeader(
              'Favourite origins',
              compact: true,
              onSeeAll: () => context.push('/you/stats/origins'),
            ),
            _OriginsCard(countries: s.countries),
          ],
          if (s.roasters.isNotEmpty) ...[
            SectionHeader(
              'Favourite roasters',
              compact: true,
              onSeeAll: () => context.push('/you/stats/roasters'),
            ),
            _RoastersRow(roasters: s.roasters.take(5).toList()),
          ],
          if (s.taste != null ||
              s.roastCounts.isNotEmpty ||
              s.processCounts.isNotEmpty) ...[
            const SectionHeader('Your taste', compact: true),
            _TasteCard(stats: s),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- numbers

class _Numbers extends StatelessWidget {
  const _Numbers({required this.stats});
  final StatsSummary stats;

  static String _kg(int grams) {
    final kg = grams / 1000;
    return '${kg.toStringAsFixed(kg >= 100 ? 0 : 1)} kg';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget cell(String value, String label, {required bool first}) => Expanded(
      child: Container(
        padding: EdgeInsets.only(left: first ? 0 : 16),
        decoration: first
            ? null
            : BoxDecoration(
                border: Border(left: BorderSide(color: scheme.outlineVariant)),
              ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              style: const TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
                height: 1.1,
              ),
            ),
            Text(
              label,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 4),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            cell('${stats.coffeeCount}', 'coffees', first: true),
            cell('${stats.bagCount}', 'bags', first: false),
            cell(_kg(stats.grams), 'of coffee', first: false),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- spending

/// The dashes of the line of the average, here and in the chart.
const _averageDash = [3.0, 2.0];

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + _averageDash[0], size.width), size.height / 2),
        paint,
      );
      x += _averageDash[0] + _averageDash[1];
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

class _SpendingCard extends StatefulWidget {
  const _SpendingCard({
    super.key,
    required this.stats,
    required this.period,
    required this.currency,
  });
  final StatsSummary stats;
  final StatsPeriod period;
  final String currency;

  @override
  State<_SpendingCard> createState() => _SpendingCardState();
}

class _SpendingCardState extends State<_SpendingCard> {
  static const _chartHeight = 120.0;
  static const _labelsHeight = 19.0;
  static const _gap = 6.0;

  int? _selected;
  bool _tip = false;

  int get _last => widget.stats.spendBars.length - 1;
  int get _current => _selected ?? _last;

  void _tapBar(int? i) {
    setState(() {
      if (i == null || (_tip && i == _current)) {
        _selected = null;
        _tip = false;
      } else {
        _selected = i;
        _tip = true;
      }
    });
  }

  String _barLabel(DateTime d) => widget.period == StatsPeriod.year
      ? DateFormat('MMMMM').format(d)
      : '${d.year}';

  @override
  Widget build(BuildContext context) {
    final s = widget.stats;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final money = _money(widget.currency);
    final yearly = widget.period == StatsPeriod.all;
    final bars = s.spendBars;
    final maxAmount = bars.map((b) => b.$2).reduce(math.max);
    final maxY = maxAmount * 1.01;
    return StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                money.format(s.spent),
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'spent',
                style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 16,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 2,
                      child: CustomPaint(
                        painter: _DashPainter(
                          scheme.outline.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${money.format(s.spendAverage)} a ${yearly ? 'year' : 'month'} on average',
                      style: TextStyle(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                if (s.pricePerKg != null)
                  Text(
                    '${money.format(s.pricePerKg)}/kg',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          TapRegion(
            onTapOutside: (_) {
              if (_tip) _tapBar(null);
            },
            child: SizedBox(
              height: _chartHeight,
              child: LayoutBuilder(
                builder: (context, box) {
                  final n = bars.length;
                  final barWidth = (box.maxWidth - _gap * (n - 1)) / n;
                  final plotHeight = _chartHeight - _labelsHeight;
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: BarChart(
                          BarChartData(
                            alignment: BarChartAlignment.spaceBetween,
                            minY: 0,
                            maxY: maxY,
                            gridData: const FlGridData(show: false),
                            borderData: FlBorderData(show: false),
                            titlesData: FlTitlesData(
                              leftTitles: const AxisTitles(),
                              rightTitles: const AxisTitles(),
                              topTitles: const AxisTitles(),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: _labelsHeight,
                                  getTitlesWidget: (v, meta) => SideTitleWidget(
                                    meta: meta,
                                    space: _gap,
                                    child: Text(
                                      _barLabel(bars[v.toInt()].$1),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            extraLinesData: ExtraLinesData(
                              horizontalLines: [
                                HorizontalLine(
                                  y: s.spendAverage,
                                  color: scheme.outline.withValues(alpha: 0.7),
                                  strokeWidth: 1.5,
                                  dashArray: [3, 2],
                                ),
                              ],
                            ),
                            barTouchData: BarTouchData(
                              handleBuiltInTouches: false,
                              touchExtraThreshold: EdgeInsets.only(
                                top: plotHeight,
                              ),
                              touchCallback: (event, response) {
                                if (event is! FlTapUpEvent) return;
                                _tapBar(response?.spot?.touchedBarGroupIndex);
                              },
                            ),
                            barGroups: [
                              for (var i = 0; i < n; i++)
                                BarChartGroupData(
                                  x: i,
                                  barRods: [
                                    BarChartRodData(
                                      toY: bars[i].$2,
                                      width: barWidth,
                                      color: i == _current
                                          ? scheme.primary
                                          : scheme.primary.withValues(
                                              alpha: 0.32,
                                            ),
                                      borderRadius: const BorderRadius.only(
                                        topLeft: Radius.circular(5),
                                        topRight: Radius.circular(5),
                                        bottomLeft: Radius.circular(2),
                                        bottomRight: Radius.circular(2),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                          duration: Duration.zero,
                        ),
                      ),
                      if (_tip)
                        Positioned.fill(
                          child: CustomSingleChildLayout(
                            delegate: _TipLayout(
                              centerX:
                                  barWidth / 2 + _current * (barWidth + _gap),
                              bottom:
                                  _labelsHeight +
                                  bars[_current].$2 / maxY * plotHeight +
                                  8,
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.inverseSurface,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${yearly ? bars[_current].$1.year : DateFormat('MMM').format(bars[_current].$1)}'
                                ' · ${money.format(bars[_current].$2)}',
                                style: t.labelMedium?.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onInverseSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Puts the balloon over its bar, without leaving the chart sideways.
class _TipLayout extends SingleChildLayoutDelegate {
  _TipLayout({required this.centerX, required this.bottom});
  final double centerX;
  final double bottom;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = (centerX - childSize.width / 2)
        .clamp(0.0, math.max(0.0, size.width - childSize.width))
        .toDouble();
    return Offset(x, size.height - bottom - childSize.height);
  }

  @override
  bool shouldRelayout(_TipLayout old) =>
      old.centerX != centerX || old.bottom != bottom;
}

// ----------------------------------------------------------------- rhythm

class _RhythmCard extends StatelessWidget {
  const _RhythmCard({required this.stats});
  final StatsSummary stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget part(int value, String unit, String label) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$value',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const WidgetSpan(child: SizedBox(width: 2)),
              TextSpan(
                text: unit,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            height: 1.3,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    final parts = [
      if (stats.gramsPerDay != null)
        part(stats.gramsPerDay!, 'g', 'of coffee\na day'),
      if (stats.bagDays != null)
        part(stats.bagDays!, 'days', 'a 250 g bag\nlasts'),
    ];
    return StatsCard(
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, p) in parts.indexed)
              Expanded(
                child: Container(
                  margin: EdgeInsets.only(left: i == 0 ? 0 : 14),
                  padding: EdgeInsets.only(left: i == 0 ? 0 : 14),
                  decoration: i == 0
                      ? null
                      : BoxDecoration(
                          border: Border(
                            left: BorderSide(color: scheme.outlineVariant),
                          ),
                        ),
                  child: p,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------- top rated

/// Amber of the Stats mockup (darker in light mode).
Color _amberOf(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFFFB300)
        : const Color(0xFFC77700);

String _ratingText(double r) => r == r.roundToDouble() ? '${r.round()}' : '$r';

class _TopRatedRow extends StatelessWidget {
  const _TopRatedRow({required this.coffees});
  final List<Coffee> coffees;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 194,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: coffees.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final c = coffees[i];
          return SizedBox(
            width: 112,
            child: InkWell(
              key: ValueKey('top-${c.id}'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => context.push('/coffee/${c.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      CoffeeThumb(
                        coffee: c,
                        size: 112,
                        height: 140,
                        radius: 14,
                      ),
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: Container(
                          height: 24,
                          padding: const EdgeInsets.fromLTRB(5, 0, 8, 0),
                          decoration: BoxDecoration(
                            color: scheme.surface,
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.18),
                                blurRadius: 3,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.star_rounded, size: 15, color: _amberOf(context)),
                              const SizedBox(width: 2),
                              Text(
                                _ratingText(c.rating!),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleSmall?.copyWith(
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0,
                      height: 1.17,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    c.displayRoaster,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      letterSpacing: 0,
                      height: 1.17,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- ratings

class _RatingsCard extends StatelessWidget {
  const _RatingsCard({required this.stats});
  final StatsSummary stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final avg = stats.ratingAverage!;
    final max = stats.ratingRows.values.fold<int>(0, math.max);
    final small = TextStyle(fontSize: 13, color: scheme.onSurfaceVariant);
    return StatsCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                avg.toStringAsFixed(1),
                style: const TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1,
                  height: 1,
                ),
              ),
              const SizedBox(height: 6),
              RatingStars(
                rating: (avg * 2).floor() / 2,
                size: 16,
                color: _amberOf(context),
              ),
              const SizedBox(height: 4),
              Text('${plural(stats.ratedCount, 'coffee')} rated', style: small),
            ],
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              children: [
                for (var r = 5; r >= 1; r--)
                  SizedBox(
                    height: 20,
                    child: Row(
                      children: [
                        Text('$r', style: small),
                        const SizedBox(width: 6),
                        Padding(
                          padding: const EdgeInsets.only(right: 2),
                          child: Icon(
                            Icons.star_rounded,
                            size: 13,
                            color: _amberOf(context),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: max == 0 ? 0 : stats.ratingRows[r]! / max,
                              minHeight: 8,
                              color: _amberOf(context),
                              backgroundColor: scheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 16,
                          child: Text(
                            '${stats.ratingRows[r]}',
                            textAlign: TextAlign.right,
                            style: small.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- origins

class _OriginsCard extends ConsumerWidget {
  const _OriginsCard({required this.countries});
  final List<(String, int)> countries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return StatsCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, box) {
              // The map goes 4 px past the card's padding on each side.
              final w = box.maxWidth + 8;
              return SizedBox(
                height: w * 429.9 / 1000,
                child: OverflowBox(
                  minWidth: w,
                  maxWidth: w,
                  child: WorldMap(
                    counts: {for (final c in countries) c.$1: c.$2},
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${countries.length}',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                countries.length == 1 ? 'country tried' : 'countries tried',
                style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...statsOriginRows(context, ref, countries.take(5).toList()),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------- roasters

class _RoastersRow extends ConsumerWidget {
  const _RoastersRow({required this.roasters});
  final List<StatsRoaster> roasters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SizedBox(
      height: 182,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: roasters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) => _StatsRoasterCard(
          roasters[i],
          onTap: () => _openLibrary(
            context,
            ref,
            CoffeeFilter(
              shelf: ShelfView.library,
              roasters: {roasters[i].name},
            ),
          ),
        ),
      ),
    );
  }
}

/// Looks like the roaster of Discover, but with the coffees of your library.
class _StatsRoasterCard extends StatelessWidget {
  const _StatsRoasterCard(this.roaster, {required this.onTap});
  final StatsRoaster roaster;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SizedBox(
      width: 128,
      child: InkWell(
        key: ValueKey('stats-roaster-${roaster.name}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                width: 128,
                height: 128,
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surface,
                  child: GridView.count(
                    crossAxisCount: 2,
                    mainAxisSpacing: 2,
                    crossAxisSpacing: 2,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    children: [
                      for (var i = 0; i < 4; i++)
                        i < roaster.covers.length
                            ? CoffeeThumb(
                                coffee: roaster.covers[i],
                                size: 63,
                                radius: 0,
                              )
                            : const CoffeeThumbDrawing(),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              roaster.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.titleSmall?.copyWith(
                fontWeight: FontWeight.w500,
                letterSpacing: 0,
                height: 1.17,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              plural(roaster.bags, 'bag'),
              style: t.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                letterSpacing: 0,
                height: 1.17,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ taste

class _TasteCard extends StatelessWidget {
  const _TasteCard({required this.stats});
  final StatsSummary stats;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const heading = TextStyle(fontSize: 14, fontWeight: FontWeight.w500);
    final s = stats;

    final processColors = [
      scheme.primary,
      for (final k in [0.62, 0.38, 0.20])
        Color.lerp(scheme.surfaceContainerLow, scheme.primary, k)!,
    ];

    var first = true;
    Widget section(String title, List<(String, int, Color)> items) {
      final top = first ? 0.0 : 18.0;
      first = false;
      return Padding(
        padding: EdgeInsets.only(top: top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: heading),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: SizedBox(
                height: 14,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, e) in items.indexed) ...[
                      if (i > 0) const SizedBox(width: 2),
                      Expanded(
                        flex: e.$2,
                        child: ColoredBox(color: e.$3),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                for (final e in items)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: e.$3,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        e.$1,
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${e.$2}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final children = <Widget>[];
    if (s.taste != null) {
      first = false;
      children
        ..add(
          const Text('From the coffees you rated 4★ or more', style: heading),
        )
        ..add(
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 6),
            child: SizedBox(height: 210, child: SensoryRadar.values(s.taste!)),
          ),
        );
    }
    if (s.roastCounts.isNotEmpty) {
      children.add(
        section('Roast', [
          for (final e in s.roastCounts.entries)
            (e.key.label, e.value, AppTheme.roastColor(e.key)),
        ]),
      );
    }
    if (s.processCounts.isNotEmpty) {
      children.add(
        section('Process', [
          for (final (i, e) in s.processCounts.indexed)
            (e.$1.label, e.$2, processColors[i]),
        ]),
      );
    }
    return StatsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}
