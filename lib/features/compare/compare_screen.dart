import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../domain/tasting_words.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../edit/tile_pickers.dart';
import 'compare_drawings.dart';
import 'compare_head.dart';
import 'compare_providers.dart';

/// Two coffees side by side, of the library or of the catalog. [a] and [b] are
/// written as [compareKeyOf] does.
class CompareScreen extends ConsumerStatefulWidget {
  const CompareScreen({super.key, required this.a, required this.b});
  final String a;
  final String b;

  @override
  ConsumerState<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends ConsumerState<CompareScreen> {
  late String _a = widget.a;
  late String _b = widget.b;

  /// What is on each side, kept while the coffee it was changed for loads.
  CoffeeDetail? _left, _right;

  Future<void> _change({required bool left}) async {
    final (keep, leaving) = left ? (_b, _a) : (_a, _b);
    final picked = await context.push<String>('/compare-with?a=$keep&b=$leaving');
    if (picked == null || !mounted) return;
    setState(() => left ? _a = picked : _b = picked);
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(compareCoffeeProvider(_a));
    final b = ref.watch(compareCoffeeProvider(_b));
    if ([a, b].any((side) => !side.isLoading && side.value == null)) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(icon: Icons.coffee, title: l10n.coffeeNotFound),
      );
    }
    final left = _left = a.value ?? _left;
    final right = _right = b.value ?? _right;
    if (left == null || right == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      // Two columns have no room for text larger than this.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Scaffold(
          body: _View(
            left,
            right,
            onChangeA: () => _change(left: true),
            onChangeB: () => _change(left: false),
          ),
        ),
      ),
    );
  }
}

class _View extends ConsumerWidget {
  const _View(this.a, this.b, {required this.onChangeA, required this.onChangeB});
  final VoidCallback onChangeA, onChangeB;
  final CoffeeDetail a;
  final CoffeeDetail b;

  /// Whether a name does not fit in one line of its half.
  static bool _twoLines(BuildContext context, List<String> names) => names.any((name) {
    final painter = TextPainter(
      text: TextSpan(
        text: name,
        style: Theme.of(context).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w800),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final long = painter.width > MediaQuery.sizeOf(context).width / 2 - 21;
    painter.dispose();
    return long;
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = theme.textTheme;
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final ca = a.coffee, cb = b.coffee;
    final (colA, colB) = compareColors(context);
    final value = t.titleMedium!.copyWith(fontWeight: FontWeight.w700, height: 1.25);
    final small = t.bodySmall!.copyWith(color: scheme.onSurfaceVariant);

    Widget text(String v, [TextStyle? s]) =>
        Text(v, textAlign: TextAlign.center, style: s ?? value);
    Widget none() => Text(
      '–',
      textAlign: TextAlign.center,
      style: value.copyWith(color: scheme.outline),
    );
    Widget pair(
      Widget? l,
      Widget? r, {
      CrossAxisAlignment align = CrossAxisAlignment.start,
      double gap = 12,
    }) => Row(
      crossAxisAlignment: l == null || r == null ? CrossAxisAlignment.center : align,
      children: [
        Expanded(child: Center(child: l ?? none())),
        SizedBox(width: gap),
        Expanded(child: Center(child: r ?? none())),
      ],
    );
    Widget card(
      String title,
      Widget child, {
      EdgeInsets padding = const EdgeInsets.fromLTRB(16, 16, 16, 20),
    }) => Container(
      margin: const EdgeInsets.only(top: 12),
      padding: padding,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: t.titleSmall!.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );

    // ---- notes
    Widget chips(List<String> v) => Column(
      children: [
        for (final (i, n) in v.take(5).indexed) ...[
          if (i > 0) const SizedBox(height: 6),
          Builder(
            builder: (context) {
              final c = categoryOfTag(n)?.color ?? scheme.outline;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: c.withValues(alpha: dark ? .30 : .17),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  noteLabel(n),
                  textAlign: TextAlign.center,
                  style: t.labelLarge!.copyWith(
                    fontWeight: FontWeight.w600,
                    color: Color.lerp(c, dark ? Colors.white : Colors.black, dark ? .72 : .52),
                  ),
                ),
              );
            },
          ),
        ],
      ],
    );
    // The notes both have come first, so that they meet on the same line.
    List<String> sorted(List<String> notes, List<String> other) {
      // Each note once, also when it is written in two ways.
      final v = {for (final n in notes.reversed) noteKey(n): n}.values.toList().reversed.toList();
      final k = {for (final n in other) noteKey(n)};
      final both = [
        for (final n in v)
          if (k.contains(noteKey(n))) n,
      ]..sort((x, y) => noteKey(x).compareTo(noteKey(y)));
      return [
        ...both,
        for (final n in v)
          if (!k.contains(noteKey(n))) n,
      ];
    }

    final na = sorted(ca.roasterNotes, cb.roasterNotes),
        nb = sorted(cb.roasterNotes, ca.roasterNotes);

    // ---- my tasting
    List<int?> profile(Coffee c) => [c.acidity, c.body, c.sweetness, c.bitterness, c.aftertaste];
    final pa = profile(ca), pb = profile(cb);

    // ---- brew: a short list on each side
    Set<BrewTarget> brews(Coffee c) => {
      for (final m in c.bestFor)
        if (m == BrewTarget.omni) ...[BrewTarget.espresso, BrewTarget.filter] else m,
    };
    final ba = brews(ca), bb = brews(cb);
    // As wide as its longest name, so that the icons line up.
    Widget brew(Set<BrewTarget> v) => IntrinsicWidth(
      child: Column(
        children: [
          for (final (i, m) in [
            for (final m in BrewTarget.values)
              if (v.contains(m)) m,
          ].indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              children: [
                Icon(brewTargetIcon(m), size: 24, color: scheme.onSurfaceVariant),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    m == BrewTarget.milk ? l10n.tileMilk : brewTargetShort(m),
                    style: value,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );

    // ---- roast
    Widget roast(RoastLevel v) => Column(
      children: [
        SizedBox(
          width: 74,
          height: 74,
          child: CustomPaint(painter: RoastBean(AppTheme.roastColor(v), dark)),
        ),
        const SizedBox(height: 10),
        text(v.label),
      ],
    );

    // ---- origin: a list like that of the brew, with the flag as its icon
    // Smaller when a word is wider than its column, not to break it.
    Widget place(String v, TextStyle style) {
      final width = (MediaQuery.sizeOf(context).width - 24 - 20 - 8) / 2 - 34;
      final scaler = MediaQuery.textScalerOf(context);
      final painter = TextPainter(textDirection: Directionality.of(context), textScaler: scaler);
      var widest = 0.0;
      for (final word in v.split(' ')) {
        painter
          ..text = TextSpan(text: word, style: style)
          ..layout();
        widest = math.max(widest, painter.width);
      }
      painter.dispose();
      final fits = widest <= width ? 1.0 : (width - 1) / widest;
      return Text(v, style: style.copyWith(fontSize: style.fontSize! * fits));
    }

    Widget? origin(Coffee c) {
      final codes = {for (final o in c.origins) ?o.countryCode}.toList();
      if (codes.isEmpty) return null;
      final regions = {
        for (final o in c.origins)
          if ((o.region ?? '').isNotEmpty) o.region!,
      };
      return IntrinsicWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, code) in codes.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(
                children: [
                  ExcludeSemantics(
                    child: SizedBox(
                      width: 24,
                      child: Text(
                        countryByCode(code)?.flag ?? '',
                        // As large as an icon, whatever the text of the phone.
                        textScaler: TextScaler.noScaling,
                        style: value.copyWith(fontSize: 19, height: 1),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(child: place(countryName(code), value)),
                ],
              ),
            ],
            if (codes.length == 1 && regions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 34),
                child: place(regions.join(' · '), small),
              ),
          ],
        ),
      );
    }

    // ---- altitude
    (int, int)? alt(Coffee c) {
      final v = [
        for (final o in c.origins) ...[?o.altitudeMin, ?o.altitudeMax],
      ]..sort();
      return v.isEmpty || v.last <= 0 ? null : (v.first, v.last);
    }

    final aa = alt(ca), ab = alt(cb);

    // ---- details
    // "Other" tells nothing about the coffee.
    String? process(Coffee c) {
      final known = [
        for (final p in c.processes)
          if (p != ProcessMethod.other) p.label,
      ];
      return known.isEmpty ? null : known.join(' · ');
    }

    String? species(Coffee c) => c.species == Species.other ? null : c.speciesLabel;
    final details = <(String, String?, String?)>[
      (l10n.process, process(ca), process(cb)),
      (l10n.variety, ca.varietiesLabel, cb.varietiesLabel),
      (l10n.species, species(ca), species(cb)),
      if (ca.isDecaf != cb.isDecaf)
        (
          l10n.caffeine,
          ca.isDecaf ? l10n.decaf : l10n.withCaffeine,
          cb.isDecaf ? l10n.decaf : l10n.withCaffeine,
        ),
      if (ca.scaScore != null || cb.scaScore != null)
        (
          l10n.scaScore,
          ca.scaScore == null ? null : decimalText(ca.scaScore!),
          cb.scaScore == null ? null : decimalText(cb.scaScore!),
        ),
    ].where((r) => r.$2 != null || r.$3 != null).toList();

    // ---- price
    Purchase? paid(CoffeeDetail d) {
      for (final p in d.purchases) {
        if (p.pricePerKg != null) return p;
      }
      return null;
    }

    final ppa = paid(a), ppb = paid(b);
    String money(double v, String c) => NumberFormat.simpleCurrency(name: c).format(v);
    Widget price(Purchase p) => Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: money(p.pricePerKg!, p.currency),
                  style: t.titleLarge!.copyWith(fontWeight: FontWeight.w800),
                ),
                TextSpan(text: ' /kg', style: small),
              ],
            ),
          ),
        ),
        const SizedBox(height: 2),
        text('${money(p.price!, p.currency)} · ${formatWeight(p.weightG!)}', small),
      ],
    );

    Widget rating(double v) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 34, color: AppTheme.starColor(context)),
          const SizedBox(width: 4),
          Text(
            decimalText(v, 1),
            semanticsLabel: l10n.ratingOf5(decimalText(v, 1)),
            style: t.headlineLarge!.copyWith(
              fontWeight: FontWeight.w800,
              height: 1.1,
              letterSpacing: -.5,
            ),
          ),
        ],
      ),
    );

    return Material(
      color: scheme.surface,
      child: CustomScrollView(
        slivers: [
          SliverPersistentHeader(
            pinned: true,
            delegate: CompareHead(
              a: ca,
              b: cb,
              top: MediaQuery.paddingOf(context).top,
              scale: MediaQuery.textScalerOf(context).scale(14) / 14,
              twoLines: _twoLines(context, [ca.name, cb.name]),
              onChangeA: onChangeA,
              onChangeB: onChangeB,
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(12, 0, 12, 24 + MediaQuery.paddingOf(context).bottom),
            sliver: SliverList.list(
              children: [
                if (ca.rating != null || cb.rating != null)
                  card(
                    l10n.myRating,
                    pair(
                      ca.rating == null ? null : rating(ca.rating!),
                      cb.rating == null ? null : rating(cb.rating!),
                    ),
                  ),
                if (na.isNotEmpty || nb.isNotEmpty)
                  card(
                    l10n.tastingNotes,
                    pair(na.isEmpty ? null : chips(na), nb.isEmpty ? null : chips(nb), gap: 8),
                    padding: const EdgeInsets.fromLTRB(10, 16, 10, 20),
                  ),
                if ([...pa, ...pb].any((v) => v != null))
                  card(
                    l10n.myTasting,
                    Column(
                      children: [
                        for (final (i, n) in [
                          l10n.acidity,
                          l10n.body,
                          l10n.sweetness,
                          l10n.bitterness,
                          l10n.aftertaste,
                        ].indexed)
                          if (pa[i] != null || pb[i] != null) TasteMirror(n, pa[i], pb[i]),
                      ],
                    ),
                  ),
                if (ba.isNotEmpty || bb.isNotEmpty)
                  card(
                    l10n.recommendedFor,
                    pair(ba.isEmpty ? null : brew(ba), bb.isEmpty ? null : brew(bb)),
                  ),
                if (ca.roastLevel != null || cb.roastLevel != null)
                  card(
                    l10n.roast,
                    pair(
                      ca.roastLevel == null ? null : roast(ca.roastLevel!),
                      cb.roastLevel == null ? null : roast(cb.roastLevel!),
                    ),
                  ),
                if (origin(ca) != null || origin(cb) != null)
                  card(
                    l10n.origin,
                    pair(origin(ca), origin(cb), gap: 8),
                    padding: const EdgeInsets.fromLTRB(10, 16, 10, 20),
                  ),
                if (aa != null || ab != null)
                  card(
                    l10n.altitude,
                    Column(
                      children: [
                        const SizedBox(height: 4),
                        SizedBox(
                          height: 100,
                          width: double.infinity,
                          child: CustomPaint(painter: AltitudePeaks(aa, ab, colA, colB, dark)),
                        ),
                        const SizedBox(height: 12),
                        pair(
                          aa == null ? null : text(ca.altitudeLabel!),
                          ab == null ? null : text(cb.altitudeLabel!),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.fromLTRB(0, 16, 0, 20),
                  ),
                if (details.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      children: [
                        for (final (i, (n, x, y)) in details.indexed) ...[
                          if (i > 0)
                            Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: .6)),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Column(
                              children: [
                                Text(n, style: small.copyWith(fontWeight: FontWeight.w500)),
                                const SizedBox(height: 4),
                                pair(x == null ? null : text(x), y == null ? null : text(y)),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                if (ppa != null || ppb != null)
                  card(
                    l10n.price,
                    pair(ppa == null ? null : price(ppa), ppb == null ? null : price(ppb)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
