// PROTOTIP per a la maqueta: textos en català escrits aquí.
import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../data/recently_viewed.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../domain/tasting_words.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';
import '../discover/discover_cards.dart' show countryShapesProvider;
import '../edit/tile_pickers.dart';

class CompareScreen extends ConsumerWidget {
  const CompareScreen({super.key, required this.a, required this.b});
  final String a;
  final String b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    CoffeeDetail? of(String id) {
      final n = int.tryParse(id);
      if (n != null) return ref.watch(coffeeDetailProvider(n)).value;
      final e = ref.watch(catalogCoffeeProvider(id)).value;
      return e == null ? null : CoffeeDetail(e.toCoffee(), const [], const [], const {});
    }

    final l = of(a), r = of(b);
    return Scaffold(
      body: l == null || r == null
          ? const Center(child: CircularProgressIndicator())
          : _View(l, r),
    );
  }
}

const _gap = 16.0;

class _View extends ConsumerWidget {
  const _View(this.a, this.b);
  final CoffeeDetail a;
  final CoffeeDetail b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool _twoLines(BuildContext context, List<String> names) => names.any((n) {
      final p = TextPainter(text: TextSpan(text: n, style: Theme.of(context).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
          textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context))..layout();
      final long = p.width > (MediaQuery.sizeOf(context).width - 32 - _gap) / 2;
      p.dispose();
      return long;
    });
    final theme = Theme.of(context);
    final t = theme.textTheme;
    final scheme = theme.colorScheme;
    final ca = a.coffee, cb = b.coffee;
    final big = t.titleMedium!.copyWith(fontWeight: FontWeight.w600, height: 1.25);

    Widget text(String v, {TextStyle? style}) => Text(v, textAlign: TextAlign.center, style: style ?? big);
    Widget none() => Text('–', textAlign: TextAlign.center, style: big.copyWith(color: scheme.outline));

    // One value per side; the same one is written once, across both.
    Widget? row(String label, String? x, String? y, {Widget Function(String)? show}) {
      if (x == null && y == null) return null;
      final draw = show ?? text;
      if (x == y) return _Line(label, same: draw(x!));
      return _Line(label, left: x == null ? none() : draw(x), right: y == null ? none() : draw(y));
    }

    Widget? score(String label, double? x, double? y, String Function(double) f,
        {bool star = false, bool lowWins = false}) {
      if (x == null && y == null) return null;
      Widget draw(double v, bool wins) {
        final color = wins ? scheme.primary : scheme.onSurface;
        return FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (star) ...[Icon(Icons.star_rounded, size: 24, color: AppTheme.starColor(context)), const SizedBox(width: 4)],
          Text(f(v), style: t.headlineSmall!.copyWith(fontWeight: wins ? FontWeight.w800 : FontWeight.w500, color: color, height: 1.2)),
        ]));
      }
      if (x == y) return _Line(label, same: draw(x!, false));
      bool wins(double? m, double? o) => m != null && o != null && (lowWins ? m < o : m > o);
      return _Line(label,
          left: x == null ? none() : draw(x, wins(x, y)), right: y == null ? none() : draw(y, wins(y, x)));
    }

    Widget notes(List<String> v) => Column(children: [
          for (final n in v)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(
                    color: categoryOfTag(n)?.color ?? scheme.outlineVariant, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                Flexible(child: Text(noteLabel(n), style: t.bodyLarge)),
              ]),
            ),
        ]);

    Widget? noteRow() {
      final x = ca.roasterNotes, y = cb.roasterNotes;
      if (x.isEmpty && y.isEmpty) return null;
      final keys = {for (final n in y) noteKey(n)};
      final both = [for (final n in x) if (keys.contains(noteKey(n))) n];
      final bk = {for (final n in both) noteKey(n)};
      List<String> own(List<String> v) => [for (final n in v) if (!bk.contains(noteKey(n))) n];
      final ox = own(x), oy = own(y);
      return _Line('Notes de tast',
          same: both.isEmpty ? null : Wrap(alignment: WrapAlignment.center, spacing: 16, children: [
            for (final n in both) IntrinsicWidth(child: notes([n]))]),
          left: ox.isEmpty && oy.isEmpty ? null : ox.isEmpty ? (x.isEmpty ? none() : const SizedBox()) : notes(ox),
          right: ox.isEmpty && oy.isEmpty ? null : oy.isEmpty ? (y.isEmpty ? none() : const SizedBox()) : notes(oy));
    }

    Widget brew(Set<BrewTarget> v) => Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 8, children: [
          for (final b in BrewTarget.values)
            if (v.contains(b))
              Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(brewTargetIcon(b), size: 28, color: scheme.primary),
                const SizedBox(height: 4),
                Text(b == BrewTarget.milk ? l10n.tileMilk : brewTargetShort(b), style: t.labelMedium),
              ]),
        ]);

    Widget? brewRow() {
      final x = ca.bestFor, y = cb.bestFor;
      if (x.isEmpty && y.isEmpty) return null;
      final both = x.intersection(y);
      if (both.length == x.length && both.length == y.length) return _Line(l10n.recommendedFor, same: brew(both));
      Widget own(Set<BrewTarget> v) => v.isEmpty ? none() : v.length == both.length ? const SizedBox() : brew(v.difference(both));
      return _Line(l10n.recommendedFor, same: both.isEmpty ? null : brew(both), left: own(x), right: own(y));
    }

    Widget roast(RoastLevel v) => Column(children: [
          SizedBox(width: 132, child: RoastBar(level: v, height: 10)),
          const SizedBox(height: 8),
          text(v.label),
        ]);
    Widget? varietyRow() {
      List<String> of(Coffee c) => {for (final o in c.origins) ...o.varieties}.toList();
      final x = of(ca), y = of(cb);
      if (x.isEmpty && y.isEmpty) return null;
      final ky = {for (final v in y) v.toLowerCase()};
      final both = [for (final v in x) if (ky.contains(v.toLowerCase())) v];
      final kb = {for (final v in both) v.toLowerCase()};
      List<String> rest(List<String> v) => [for (final e in v) if (!kb.contains(e.toLowerCase())) e];
      Widget own(List<String> v) => v.isEmpty ? none() : rest(v).isEmpty ? const SizedBox() : text(rest(v).join(', '));
      final equal = rest(x).isEmpty && rest(y).isEmpty;
      return _Line(l10n.variety, same: both.isEmpty ? null : text(both.join(', ')),
          left: equal ? null : own(x), right: equal ? null : own(y));
    }
    Widget? roastRow() {
      final x = ca.roastLevel, y = cb.roastLevel;
      if (x == null && y == null) return null;
      if (x == y) return _Line(l10n.roast, same: roast(x!));
      return _Line(l10n.roast, left: x == null ? none() : roast(x), right: y == null ? none() : roast(y));
    }

    final shapes = ref.watch(countryShapesProvider).value ?? const {};
    Widget origin(Coffee c, {bool region = true}) {
      final codes = {for (final o in c.origins) ?o.countryCode}.toList();
      final regions = {for (final o in c.origins) if ((o.region ?? '').isNotEmpty) o.region!};
      return Column(children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, k) in codes.take(2).indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            if (shapes[k] case final s?)
              SvgPicture.string(
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="-1 -1 ${s.width + 2} ${s.height + 2}"><path d="${s.path}"/></svg>',
                width: codes.length > 1 ? 52 : 72, height: 56,
                colorFilter: ColorFilter.mode(scheme.primary, BlendMode.srcIn)),
          ],
        ]),
        const SizedBox(height: 8),
        text(codes.map(countryName).join(' · ')),
        if (region && codes.length == 1 && regions.isNotEmpty)
          text(regions.join(' · '), style: t.bodySmall!.copyWith(color: scheme.onSurfaceVariant)),
      ]);
    }
    String? key(Coffee c) {
      final k = {for (final o in c.origins) ?o.countryCode}.toList()..sort();
      return k.isEmpty ? null : k.join();
    }
    Widget? originRow() {
      final x = key(ca), y = key(cb);
      if (x == null && y == null) return null;
      String reg(Coffee c) => c.origins.map((o) => o.region ?? '').join();
      if (x == y && reg(ca) == reg(cb)) return _Line(l10n.origin, same: origin(ca));
      if (x == y) {
        Widget own(String v) => v.isEmpty ? none() : text(v, style: t.bodyLarge);
        return _Line(l10n.origin, same: origin(ca, region: false), left: own(reg(ca)), right: own(reg(cb)));
      }
      return _Line(l10n.origin, left: x == null ? none() : origin(ca), right: y == null ? none() : origin(cb));
    }

    double? price(CoffeeDetail d) {
      for (final p in d.purchases) { if (p.pricePerKg != null) return p.pricePerKg; }
      return null;
    }

    List<int?> profile(Coffee c) => [c.acidity, c.body, c.sweetness, c.bitterness, c.aftertaste];
    final pa = profile(ca), pb = profile(cb);
    final hasProfile = [...pa, ...pb].any((v) => v != null);

    final lines = <Widget?>[
      score(l10n.myRating, ca.rating, cb.rating, (v) => decimalText(v, 1), star: true),
      noteRow(),
      if (hasProfile)
        _Line(l10n.myTasting, child: Column(children: [
          for (final (i, n) in [l10n.acidity, l10n.body, l10n.sweetness, l10n.bitterness, l10n.aftertaste].indexed)
            if (pa[i] != null || pb[i] != null) _Mirror(n, pa[i], pb[i]),
        ])),
      brewRow(),
      roastRow(),
      originRow(),
      row(l10n.process, ca.processLabel, cb.processLabel),
      row(l10n.altitude, ca.altitudeLabel, cb.altitudeLabel),
      varietyRow(),
      row(l10n.species, ca.speciesLabel, cb.speciesLabel),
      if (ca.isDecaf != cb.isDecaf)
        row('Cafeïna', ca.isDecaf ? l10n.decaf : 'Amb cafeïna', cb.isDecaf ? l10n.decaf : 'Amb cafeïna'),
      score(l10n.scaScore, ca.scaScore, cb.scaScore, (v) => decimalText(v)),
      score(l10n.price, price(a), price(b),
          (v) => '${NumberFormat.simpleCurrency(name: 'EUR').format(v)}/kg', lowWins: true),
    ].whereType<Widget>().toList();

    return CustomScrollView(slivers: [
      SliverAppBar(pinned: true, scrolledUnderElevation: 0, title: Text(l10n.compare)),
      SliverPersistentHeader(pinned: true, delegate: _Head(ca, cb, MediaQuery.textScalerOf(context).scale(14) / 14, _twoLines(context, [ca.name, cb.name]))),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 32 + MediaQuery.paddingOf(context).bottom),
        sliver: SliverList.list(children: lines),
      ),
    ]);
  }
}

/// What is compared, over its two values; [same] goes across both sides.
class _Line extends StatelessWidget {
  const _Line(this.label, {this.left, this.right, this.same, this.child});
  final String label;
  final Widget? left, right, same, child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge!.copyWith(color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        if (same != null)
          Container(
            width: double.infinity,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: scheme.secondaryContainer.withValues(alpha: .6), borderRadius: BorderRadius.circular(16)),
            child: same,
          ),
        if (same != null && left != null) const SizedBox(height: 10),
        if (left != null)
          IntrinsicHeight(child: Row(children: [
            Expanded(child: Center(child: left!)),
            Container(width: 1, margin: const EdgeInsets.symmetric(horizontal: (_gap - 1) / 2), color: scheme.outlineVariant),
            Expanded(child: Center(child: right!)),
          ])),
        ?child,
      ]),
    );
  }
}

/// A 1–5 score of both, growing from the middle to each one's side.
class _Mirror extends StatelessWidget {
  const _Mirror(this.name, this.a, this.b);
  final String name;
  final int? a, b;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    Widget bar(int? v, bool flip) {
      final steps = [
        for (var i = 1; i <= 5; i++)
          Expanded(child: Container(
            height: 12, margin: const EdgeInsets.symmetric(horizontal: 1.5),
            decoration: BoxDecoration(
              color: (v ?? 0) >= i ? scheme.primary : scheme.outlineVariant.withValues(alpha: .45),
              borderRadius: BorderRadius.circular(4)))),
      ];
      return Expanded(child: Row(children: flip ? steps.reversed.toList() : steps));
    }
    Widget num(int? v, int? o) => SizedBox(width: MediaQuery.textScalerOf(context).scale(14) + 4, child: Text(v == null ? '–' : '$v', textAlign: TextAlign.center,
        style: t.titleMedium!.copyWith(fontWeight: (v ?? 0) > (o ?? 0) ? FontWeight.w800 : FontWeight.w500)));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        num(a, b), const SizedBox(width: 6), bar(a, true),
        SizedBox(width: MediaQuery.textScalerOf(context).scale(76) + 8, child: Text(name, maxLines: 1, textAlign: TextAlign.center, style: t.bodyMedium)),
        bar(b, false), const SizedBox(width: 6), num(b, a),
      ]),
    );
  }
}

/// The two coffees: big on top, a thin strip once the page moves.
class _Head extends SliverPersistentHeaderDelegate {
  const _Head(this.a, this.b, this.scale, this.twoLines);
  final bool twoLines;
  final Coffee a, b;
  final double scale;

  @override
  double get maxExtent => 196 + (twoLines ? 68 : 44) * scale;
  @override
  double get minExtent => 60;
  @override
  bool shouldRebuild(_Head old) => old.a != a || old.b != b;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final p = (shrink / (maxExtent - minExtent)).clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    Widget side(Coffee c) => Expanded(child: LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth;
      final fade = (1 - p * 2.2).clamp(0.0, 1.0);
      final small = ((p - .6) * 2.5).clamp(0.0, 1.0);
      final size = lerpDouble(w, 40, p)!;
      return Stack(clipBehavior: Clip.hardEdge, children: [
        Positioned(left: 0, top: lerpDouble(0, 8, p), child: CoffeeThumb(coffee: c, size: size, height: lerpDouble(150, 40, p), radius: lerpDouble(16, 10, p)!)),
        if (fade > 0) Positioned(left: 0, right: 0, top: 160, child: Opacity(opacity: fade, child: Column(children: [
          Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: t.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
          Text(c.displayRoaster, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: t.bodySmall!.copyWith(color: scheme.onSurfaceVariant)),
        ]))),
        if (fade > 0) Positioned(left: 0, right: 0, top: maxExtent - 40, child: Opacity(opacity: fade, child: Center(child: SizedBox(height: 36, child: TextButton.icon(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: () {}, icon: const Icon(Icons.swap_horiz, size: 18), label: const Text('Canvia')))))),
        if (small > 0) Positioned(left: 50, right: 0, top: 8, height: 40, child: Opacity(opacity: small, child: Align(
          alignment: Alignment.centerLeft,
          child: Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.labelLarge!.copyWith(fontWeight: FontWeight.w700, height: 1.2))))),
      ]);
    }));
    return Material(
      color: scheme.surface,
      child: Stack(children: [
        Positioned.fill(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          side(a), const SizedBox(width: _gap), side(b)]))),
        if (p == 1) Positioned(left: 0, right: 0, bottom: 0, child: Divider(height: 1, color: scheme.outlineVariant)),
      ]),
    );
  }
}

/// Picking the other coffee.
class ComparePicker extends ConsumerWidget {
  const ComparePicker({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = int.tryParse(id);
    final me = n != null ? ref.watch(coffeeDetailProvider(n)).value?.coffee : ref.watch(catalogCoffeeProvider(id)).value?.toCoffee();
    final wish = ref.watch(wishlistProvider).value?.items ?? const [];
    final lib = ref.watch(coffeeListProvider).value?.items ?? const [];
    final byCatalog = {for (final i in lib) ?i.coffee.catalogId: i.coffee};
    final seen = <Coffee>[
      for (final r in ref.watch(recentlyViewedProvider))
        if (r != id && r != me?.catalogId)
          ?(byCatalog[r] ?? ref.watch(catalogCoffeeProvider(r)).value?.toCoffee()),
    ].take(3).toList();
    final shown = {for (final c in seen) c.catalogId};
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget tile(Coffee c) {
      final where = {for (final o in c.origins) ?o.countryCode}.map(countryName).join(' · ');
      return InkWell(
        onTap: () => context.push('/compare?a=$id&b=${c.id ?? c.catalogId}'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(children: [
            CoffeeThumb(coffee: c, size: 56),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium!.copyWith(fontWeight: FontWeight.w700)),
              Text([c.displayRoaster, if (where.isNotEmpty) where].join(' · '), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium!.copyWith(color: scheme.onSurfaceVariant)),
            ])),
            if (c.rating != null) ...[const SizedBox(width: 8), RatingNumber(rating: c.rating!)],
          ]),
        ),
      );
    }
    Widget head(String s) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SectionLabel(s));
    return Scaffold(
      appBar: AppBar(title: const Text('Compara amb…')),
      body: ListView(padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom), children: [
        const Padding(padding: EdgeInsets.fromLTRB(16, 4, 16, 0), child: TextField(
          decoration: InputDecoration(hintText: 'Busca qualsevol cafè', prefixIcon: Icon(Icons.search), isDense: true))),
        if (seen.isNotEmpty) ...[head(l10n.recentlyViewed), for (final c in seen) tile(c)],
        if (wish.any((i) => !shown.contains(i.coffee.catalogId))) ...[
          head(l10n.wishlist), for (final i in wish) if (!shown.contains(i.coffee.catalogId)) tile(i.coffee)],
        head(l10n.library),
        for (final i in lib) if (i.coffee.id != me?.id && !shown.contains(i.coffee.catalogId)) tile(i.coffee),
      ]),
    );
  }
}
