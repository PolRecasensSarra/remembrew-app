import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../detail/sensory_radar.dart';

/// Two coffees side by side: origin, roast, scores, tasting and buying.
class CompareScreen extends ConsumerWidget {
  const CompareScreen({super.key, required this.a, required this.b});
  final int a;
  final int b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final da = ref.watch(coffeeDetailProvider(a));
    final db = ref.watch(coffeeDetailProvider(b));
    final left = da.value;
    final right = db.value;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.compare)),
      body: (da.isLoading && left == null) || (db.isLoading && right == null)
          ? const Center(child: CircularProgressIndicator())
          : (left == null || right == null)
              ? EmptyState(icon: Icons.compare_arrows, title: l10n.coffeeNotFound)
              : _CompareView(a: left, b: right),
    );
  }
}

class _CompareView extends ConsumerWidget {
  const _CompareView({required this.a, required this.b});
  final CoffeeDetail a;
  final CoffeeDetail b;

  static String? _origin(Coffee c) => c.origins.isEmpty
      ? null
      : c.origins
          .map((o) => '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}')
          .join(', ');

  static String? _region(Coffee c) {
    final r = c.origins.map((o) => o.region).whereType<String>().where((s) => s.isNotEmpty);
    return r.isEmpty ? null : r.join(', ');
  }

  static String? _score(double? v) => v == null ? null : decimalText(v);

  static String? _pricePerKg(CoffeeDetail d) {
    for (final p in d.purchases) {
      final v = p.pricePerKg;
      if (v != null) return '${NumberFormat.simpleCurrency(name: p.currency).format(v)}/kg';
    }
    return null;
  }

  static String? _favouriteRecipe(CoffeeDetail d) {
    for (final r in d.recipes) {
      if (r.isFavorite) return '${d.equipment[r.equipmentId]?.name ?? ''} · ${r.title}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final ca = a.coffee;
    final cb = b.coffee;
    final scheme = Theme.of(context).colorScheme;
    final colorA = scheme.primary;
    final colorB = scheme.tertiary;

    Freshness? fresh(CoffeeDetail d) => freshnessOfCurrent(d);

    // Text rows: hidden when neither coffee has a value.
    Widget? textRow(String label, String? va, String? vb, {bool boldHigher = false, num? na, num? nb}) {
      if ((va == null || va.isEmpty) && (vb == null || vb.isEmpty)) return null;
      FontWeight? w(num? mine, num? other) =>
          boldHigher && mine != null && other != null && mine > other ? FontWeight.w800 : null;
      return _Row(
        label: label,
        left: Text(va ?? '–', style: t.bodyMedium?.copyWith(fontWeight: w(na, nb))),
        right: Text(vb ?? '–', style: t.bodyMedium?.copyWith(fontWeight: w(nb, na))),
      );
    }

    Widget? scaleRow(String label, int? va, int? vb) {
      if (va == null && vb == null) return null;
      Widget cell(int? v, Color c) => Row(children: [
            Expanded(child: PillScale(value: v, color: c)),
            const SizedBox(width: 6),
            SizedBox(width: 14, child: Text(v == null ? '–' : '$v', style: t.labelMedium)),
          ]);
      return _Row(label: label, left: cell(va, colorA), right: cell(vb, colorB));
    }

    Widget? tagsRow(String label, List<String> va, List<String> vb) {
      if (va.isEmpty && vb.isEmpty) return null;
      Widget cell(List<String> v) => v.isEmpty
          ? Text('–', style: t.bodyMedium)
          : Wrap(spacing: 4, runSpacing: 4, children: [for (final tag in v) FlavorTagChip(tag: tag)]);
      return _Row(label: label, left: cell(va), right: cell(vb));
    }

    final rows = <Widget?>[
      textRow(l10n.roaster, ca.displayRoaster, cb.displayRoaster),
      textRow(l10n.origin, _origin(ca), _origin(cb)),
      textRow(l10n.region, _region(ca), _region(cb)),
      textRow(l10n.altitude, ca.altitudeLabel, cb.altitudeLabel),
      textRow(l10n.process, ca.processLabel, cb.processLabel),
      textRow(l10n.variety, ca.varietiesLabel, cb.varietiesLabel),
      textRow(l10n.producer, ca.producerLabel, cb.producerLabel),
      textRow(l10n.species, ca.species?.label, cb.species?.label),
      textRow(l10n.form, ca.form.label, cb.form.label),
      if (ca.roastLevel != null || cb.roastLevel != null)
        _Row(
          label: l10n.roast,
          left: RoastBar(level: ca.roastLevel, showLabels: false),
          right: RoastBar(level: cb.roastLevel, showLabels: false),
        ),
      textRow(l10n.roastLevel, ca.roastLevel?.label, cb.roastLevel?.label),
      textRow(l10n.scaScore, _score(ca.scaScore), _score(cb.scaScore),
          boldHigher: true, na: ca.scaScore, nb: cb.scaScore),
      textRow(l10n.specialty, ca.isSpecialty ? l10n.yes : l10n.no, cb.isSpecialty ? l10n.yes : l10n.no),
      textRow(l10n.recommendedFor, ca.bestFor.map((e) => e.label).join(', '),
          cb.bestFor.map((e) => e.label).join(', ')),
    ];

    final tasting = <Widget?>[
      if (ca.rating != null || cb.rating != null)
        _Row(
          label: l10n.myRating,
          left: RatingStars(rating: ca.rating, size: 16),
          right: RatingStars(rating: cb.rating, size: 16),
        ),
      scaleRow(l10n.acidity, ca.acidity, cb.acidity),
      scaleRow(l10n.body, ca.body, cb.body),
      scaleRow(l10n.sweetness, ca.sweetness, cb.sweetness),
      scaleRow(l10n.bitterness, ca.bitterness, cb.bitterness),
      scaleRow(l10n.aftertaste, ca.aftertaste, cb.aftertaste),
      tagsRow(l10n.roastersNotes, ca.roasterNotes, cb.roasterNotes),
      tagsRow(l10n.aroma, ca.aromaTags, cb.aromaTags),
      tagsRow(l10n.flavour, ca.flavorTags, cb.flavorTags),
      textRow(l10n.wouldBuyAgain,
          ca.wouldBuyAgain == null ? null : (ca.wouldBuyAgain! ? l10n.yes : l10n.no),
          cb.wouldBuyAgain == null ? null : (cb.wouldBuyAgain! ? l10n.yes : l10n.no)),
    ];

    final buying = <Widget?>[
      textRow(l10n.price, _pricePerKg(a), _pricePerKg(b)),
      textRow(l10n.bagsBought, l10n.bags(a.purchases.length), l10n.bags(b.purchases.length)),
      textRow(l10n.favouriteRecipe, _favouriteRecipe(a), _favouriteRecipe(b)),
      if (fresh(a) != null || fresh(b) != null)
        _Row(
          label: l10n.freshness,
          left: fresh(a) == null ? const Text('–') : FreshnessBadge(freshness: fresh(a)!),
          right: fresh(b) == null ? const Text('–') : FreshnessBadge(freshness: fresh(b)!),
        ),
    ];

    final hasProfile = [ca.acidity, ca.body, ca.sweetness, ca.bitterness, ca.aftertaste,
      cb.acidity, cb.body, cb.sweetness, cb.bitterness, cb.aftertaste].any((v) => v != null);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _Header(coffee: ca, color: colorA)),
          const SizedBox(width: 12),
          Expanded(child: _Header(coffee: cb, color: colorB)),
        ]),
        SectionLabel(l10n.theCoffee),
        ...rows.whereType<Widget>(),
        SectionLabel(l10n.myTasting),
        if (hasProfile)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SizedBox(height: 240, child: _OverlayRadar(a: ca, b: cb, colorA: colorA, colorB: colorB)),
          ),
        ...tasting.whereType<Widget>(),
        SectionLabel(l10n.buying),
        ...buying.whereType<Widget>(),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.coffee, required this.color});
  final Coffee coffee;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.push('/coffee/${coffee.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CoffeeThumb(coffee: coffee, size: 72),
        const SizedBox(height: 8),
        Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(coffee.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
        ]),
        Text(coffee.displayRoaster,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
      ]),
    );
  }
}

/// Label above two aligned values.
class _Row extends StatelessWidget {
  const _Row({required this.label, required this.left, required this.right});
  final String label;
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6))),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label.toUpperCase(),
            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.outline)),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: left),
          const SizedBox(width: 12),
          Expanded(child: right),
        ]),
      ]),
    );
  }
}

class _OverlayRadar extends StatelessWidget {
  const _OverlayRadar({required this.a, required this.b, required this.colorA, required this.colorB});
  final Coffee a;
  final Coffee b;
  final Color colorA;
  final Color colorB;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labels = [l10n.acidity, l10n.body, l10n.sweetness, l10n.bitterness, l10n.aftertaste];
    List<int?> values(Coffee c) => [c.acidity, c.body, c.sweetness, c.bitterness, c.aftertaste];
    RadarDataSet set(List<int?> v, Color color, {bool hidden = false}) => RadarDataSet(
          dataEntries: [for (final x in v) RadarEntry(value: (x ?? 0).toDouble())],
          fillColor: hidden ? Colors.transparent : color.withValues(alpha: 0.18),
          borderColor: hidden ? Colors.transparent : color,
          borderWidth: hidden ? 0 : 2,
          entryRadius: hidden ? 0 : 3,
        );
    return RadarChart(
      RadarChartData(
        radarShape: RadarShape.polygon,
        tickCount: 5,
        ticksTextStyle: const TextStyle(color: Colors.transparent, fontSize: 1),
        tickBorderData: BorderSide(color: scheme.outlineVariant),
        gridBorderData: BorderSide(color: scheme.outlineVariant),
        radarBorderData: BorderSide(color: scheme.outline),
        titlePositionPercentageOffset: 0.18,
        titleTextStyle: Theme.of(context).textTheme.labelMedium,
        getTitle: (i, _) => RadarChartTitle(
          text: labels[i],
          positionPercentageOffset: SensoryRadar.titleOffset(context, labels[i], i),
        ),
        dataSets: [
          set(List.filled(5, 0), colorA, hidden: true),
          set(List.filled(5, 5), colorA, hidden: true),
          set(values(a), colorA),
          set(values(b), colorB),
        ],
      ),
    );
  }
}
