// PROTOTIP per a la maqueta: textos en català escrits aquí.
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
import '../discover/discover_cards.dart' show DarkDrawing, countryShapesProvider, methodDrawings;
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


/// The colour of each side, on every drawing of the page.
(Color, Color) _sides(BuildContext context) => Theme.of(context).brightness == Brightness.dark
    ? (const Color(0xFFE8A97E), const Color(0xFF79C2BE))
    : (const Color(0xFF9A5B34), const Color(0xFF1D7573));

class _View extends ConsumerWidget {
  const _View(this.a, this.b);
  final CoffeeDetail a;
  final CoffeeDetail b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    bool _twoLines(BuildContext context, List<String> names) => names.any((n) {
      final p = TextPainter(text: TextSpan(text: n, style: Theme.of(context).textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w800)),
          textDirection: Directionality.of(context), textScaler: MediaQuery.textScalerOf(context))..layout();
      final long = p.width > MediaQuery.sizeOf(context).width / 2 - 21;
      p.dispose();
      return long;
    });
    final theme = Theme.of(context);
    final t = theme.textTheme;
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final ca = a.coffee, cb = b.coffee;
    final (colA, colB) = _sides(context);
    final value = t.titleMedium!.copyWith(fontWeight: FontWeight.w700, height: 1.25);
    final small = t.bodySmall!.copyWith(color: scheme.onSurfaceVariant);

    Widget text(String v, [TextStyle? s]) => Text(v, textAlign: TextAlign.center, style: s ?? value);
    Widget none() => Text('–', textAlign: TextAlign.center, style: value.copyWith(color: scheme.outline));
    Widget pair(Widget? l, Widget? r, {CrossAxisAlignment align = CrossAxisAlignment.start, double gap = 12}) =>
        Row(crossAxisAlignment: l == null || r == null ? CrossAxisAlignment.center : align, children: [
          Expanded(child: Center(child: l ?? none())), SizedBox(width: gap), Expanded(child: Center(child: r ?? none()))]);
    Widget card(String title, Widget child, {EdgeInsets padding = const EdgeInsets.fromLTRB(16, 16, 16, 20)}) => Container(
          margin: const EdgeInsets.only(top: 12),
          padding: padding,
          decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(24)),
          child: Column(children: [
            Text(title, style: t.titleSmall!.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            child,
          ]),
        );

    // ---- notes
    Widget chips(List<String> v) => Column(children: [
          for (final (i, n) in v.take(5).indexed) ...[
            if (i > 0) const SizedBox(height: 6),
            Builder(builder: (context) {
              final c = categoryOfTag(n)?.color ?? scheme.outline;
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(color: c.withValues(alpha: dark ? .30 : .17), borderRadius: BorderRadius.circular(20)),
                child: Text(noteLabel(n), textAlign: TextAlign.center,
                    style: t.labelLarge!.copyWith(fontWeight: FontWeight.w600,
                        color: Color.lerp(c, dark ? Colors.white : Colors.black, dark ? .72 : .52))),
              );
            }),
          ],
        ]);
    // The notes both have come first, so that they meet on the same line.
    List<String> sorted(List<String> v, List<String> other) {
      final k = {for (final n in other) noteKey(n)};
      final both = [for (final n in v) if (k.contains(noteKey(n))) n]..sort((x, y) => noteKey(x).compareTo(noteKey(y)));
      return [...both, for (final n in v) if (!k.contains(noteKey(n))) n];
    }
    final na = sorted(ca.roasterNotes, cb.roasterNotes), nb = sorted(cb.roasterNotes, ca.roasterNotes);

    // ---- my tasting
    List<int?> profile(Coffee c) => [c.acidity, c.body, c.sweetness, c.bitterness, c.aftertaste];
    final pa = profile(ca), pb = profile(cb);

    // ---- brew
    bool several(Coffee c) => c.bestFor.where(methodDrawings.containsKey).length > 1;
    final little = several(ca) || several(cb);
    Widget brew(Set<BrewTarget> v) {
      final list = [for (final m in BrewTarget.values) if (v.contains(m) && methodDrawings.containsKey(m)) m];
      final size = little ? 60.0 : 78.0;
      return Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 10, children: [
        for (final m in list)
          SizedBox(width: little ? 66 : 100, child: Column(children: [
            SvgPicture.asset('assets/discover/brew/${methodDrawings[m]!.$1}.svg', width: size, height: size,
                colorMapper: dark ? const DarkDrawing() : null),
            const SizedBox(height: 6),
            text(m == BrewTarget.milk ? l10n.tileMilk : brewTargetShort(m), t.labelLarge!.copyWith(fontWeight: FontWeight.w600)),
          ])),
      ]);
    }
    bool drawn(Coffee c) => c.bestFor.any(methodDrawings.containsKey);

    // ---- roast
    Widget roast(RoastLevel v) => Column(children: [
          SizedBox(width: 74, height: 74, child: CustomPaint(painter: _Bean(AppTheme.roastColor(v), dark))),
          const SizedBox(height: 10),
          text(v.label),
        ]);

    // ---- origin
    final shapes = ref.watch(countryShapesProvider).value ?? const {};
    Widget? origin(Coffee c, Color color) {
      final codes = {for (final o in c.origins) ?o.countryCode}.toList();
      if (codes.isEmpty) return null;
      final regions = {for (final o in c.origins) if ((o.region ?? '').isNotEmpty) o.region!};
      return Column(children: [
        FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, k) in codes.take(2).indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            if (shapes[k] case final s?)
              SvgPicture.string(
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="-1 -1 ${s.width + 2} ${s.height + 2}"><path d="${s.path}"/></svg>',
                width: codes.length > 1 ? 58 : 100, height: 84, colorFilter: ColorFilter.mode(color, BlendMode.srcIn)),
          ],
        ])),
        const SizedBox(height: 10),
        text(codes.map(countryName).join(' · ')),
        if (codes.length == 1 && regions.isNotEmpty) text(regions.join(' · '), small),
      ]);
    }

    // ---- altitude
    (int, int)? alt(Coffee c) {
      final v = [for (final o in c.origins) ...[?o.altitudeMin, ?o.altitudeMax]]..sort();
      return v.isEmpty ? null : (v.first, v.last);
    }
    final aa = alt(ca), ab = alt(cb);
    String meters((int, int) v) => v.$1 == v.$2 ? '${v.$1} m' : '${v.$1}–${v.$2} m';

    // ---- details
    final details = <(String, String?, String?)>[
      (l10n.process, ca.processLabel, cb.processLabel),
      (l10n.variety, ca.varietiesLabel, cb.varietiesLabel),
      (l10n.species, ca.speciesLabel, cb.speciesLabel),
      if (ca.isDecaf != cb.isDecaf) ('Cafeïna', ca.isDecaf ? l10n.decaf : 'Amb cafeïna', cb.isDecaf ? l10n.decaf : 'Amb cafeïna'),
      if (ca.scaScore != null || cb.scaScore != null)
        (l10n.scaScore, ca.scaScore == null ? null : decimalText(ca.scaScore!), cb.scaScore == null ? null : decimalText(cb.scaScore!)),
    ].where((r) => r.$2 != null || r.$3 != null).toList();

    // ---- price
    Purchase? paid(CoffeeDetail d) {
      for (final p in d.purchases) { if (p.pricePerKg != null) return p; }
      return null;
    }
    final ppa = paid(a), ppb = paid(b);
    String money(double v, String c) => NumberFormat.simpleCurrency(name: c).format(v);
    Widget price(Purchase p) => Column(children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text.rich(TextSpan(children: [
            TextSpan(text: money(p.pricePerKg!, p.currency), style: t.titleLarge!.copyWith(fontWeight: FontWeight.w800)),
            TextSpan(text: ' /kg', style: small),
          ]))),
          const SizedBox(height: 2),
          text('${money(p.price!, p.currency)} · ${formatWeight(p.weightG!)}', small),
        ]);

    Widget rating(double v) => FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.star_rounded, size: 34, color: AppTheme.starColor(context)),
          const SizedBox(width: 4),
          Text(decimalText(v, 1), style: t.headlineLarge!.copyWith(fontWeight: FontWeight.w800, height: 1.1, letterSpacing: -.5)),
        ]));

    return Material(
      color: scheme.surface,
      child: CustomScrollView(slivers: [
        SliverPersistentHeader(pinned: true, delegate: _Head(ca, cb, MediaQuery.paddingOf(context).top, MediaQuery.textScalerOf(context).scale(14) / 14, _twoLines(context, [ca.name, cb.name]))),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 24 + MediaQuery.paddingOf(context).bottom),
          sliver: SliverList.list(children: [
            if (ca.rating != null || cb.rating != null)
              card(l10n.myRating, pair(ca.rating == null ? null : rating(ca.rating!), cb.rating == null ? null : rating(cb.rating!))),
            if (na.isNotEmpty || nb.isNotEmpty)
              card('Notes de tast', pair(na.isEmpty ? null : chips(na), nb.isEmpty ? null : chips(nb), gap: 8), padding: const EdgeInsets.fromLTRB(10, 16, 10, 20)),
            if ([...pa, ...pb].any((v) => v != null))
              card(l10n.myTasting, Column(children: [
                for (final (i, n) in [l10n.acidity, l10n.body, l10n.sweetness, l10n.bitterness, l10n.aftertaste].indexed)
                  if (pa[i] != null || pb[i] != null) _Mirror(n, pa[i], pb[i]),
              ])),
            if (drawn(ca) || drawn(cb))
              card(l10n.recommendedFor, pair(drawn(ca) ? brew(ca.bestFor) : null, drawn(cb) ? brew(cb.bestFor) : null)),
            if (ca.roastLevel != null || cb.roastLevel != null)
              card(l10n.roast, pair(ca.roastLevel == null ? null : roast(ca.roastLevel!), cb.roastLevel == null ? null : roast(cb.roastLevel!))),
            if (origin(ca, colA) != null || origin(cb, colB) != null)
              card(l10n.origin, pair(origin(ca, colA), origin(cb, colB))),
            if (aa != null || ab != null)
              card(l10n.altitude, Column(children: [
                const SizedBox(height: 4),
                SizedBox(height: 100, width: double.infinity, child: CustomPaint(painter: _Peaks(aa, ab, colA, colB, dark))),
                const SizedBox(height: 12),
                pair(aa == null ? null : text(meters(aa)), ab == null ? null : text(meters(ab))),
              ]), padding: const EdgeInsets.fromLTRB(0, 16, 0, 20)),
            if (details.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 12), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                decoration: BoxDecoration(color: scheme.surfaceContainerLow, borderRadius: BorderRadius.circular(24)),
                child: Column(children: [
                  for (final (i, (n, x, y)) in details.indexed) ...[
                    if (i > 0) Divider(height: 1, color: scheme.outlineVariant.withValues(alpha: .6)),
                    Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Column(children: [
                      Text(n, style: small.copyWith(fontWeight: FontWeight.w500)),
                      const SizedBox(height: 4),
                      pair(x == null ? null : text(x), y == null ? null : text(y)),
                    ])),
                  ],
                ])),
            if (ppa != null || ppb != null)
              card(l10n.price, pair(ppa == null ? null : price(ppa), ppb == null ? null : price(ppb))),
          ]),
        ),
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
    final (colA, colB) = _sides(context);
    Widget bar(int? v, Color c, Alignment from) => Expanded(child: Container(
          height: 14,
          decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(7)),
          alignment: from,
          child: v == null ? null : FractionallySizedBox(widthFactor: v / 5, heightFactor: 1,
              child: DecoratedBox(decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(7)))),
        ));
    Widget num(int? v) => SizedBox(width: MediaQuery.textScalerOf(context).scale(14) + 6,
        child: Text(v == null ? '–' : '$v', textAlign: TextAlign.center, style: t.titleMedium!.copyWith(fontWeight: FontWeight.w700, color: v == null ? scheme.outline : null)));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(children: [
        num(a), const SizedBox(width: 6), bar(a, colA, Alignment.centerRight),
        SizedBox(width: MediaQuery.textScalerOf(context).scale(66) + 10, child: Text(name, maxLines: 1, textAlign: TextAlign.center, style: t.bodyMedium)),
        bar(b, colB, Alignment.centerLeft), const SizedBox(width: 6), num(b),
      ]),
    );
  }
}

/// A bean in the colour of its roast.
class _Bean extends CustomPainter {
  const _Bean(this.color, this.dark);
  final Color color;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.translate(12 * k, 12 * k);
    canvas.rotate(.5);
    canvas.translate(-12 * k, -12 * k);
    final box = Rect.fromCenter(center: Offset(12 * k, 12 * k), width: 15 * k, height: 21.5 * k);
    final light = Color.lerp(color, Colors.white, .22)!, deep = Color.lerp(color, Colors.black, .28)!;
    canvas.drawOval(box, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [light, color, deep], stops: const [0, .5, 1]).createShader(box));
    if (dark) canvas.drawOval(box, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.white.withValues(alpha: .16));
    final crease = Path()..moveTo(12 * k, 1.9 * k)..cubicTo(7.8 * k, 7.4 * k, 16.2 * k, 16.6 * k, 12 * k, 22.1 * k);
    canvas.drawPath(crease, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5 * k..strokeCap = StrokeCap.round..color = Color.lerp(color, Colors.black, .5)!);
  }

  @override
  bool shouldRepaint(_Bean old) => old.color != color;
}

/// A mountain for each coffee, as high as it grows, on the same scale.
class _Peaks extends CustomPainter {
  const _Peaks(this.a, this.b, this.colA, this.colB, this.dark);
  final (int, int)? a, b;
  final Color colA, colB;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    void peak(double cx, (int, int)? alt, Color c, bool flip) {
      if (alt == null) return;
      canvas.save();
      if (flip) { canvas.translate(2 * cx, 0); canvas.scale(-1, 1); }
      final most = [a?.$2 ?? 0, b?.$2 ?? 0].reduce((x, y) => x > y ? x : y);
      final top = h - (alt.$2 / most).clamp(.18, 1.0) * (h - 4);
      double y(double f) => h - (h - top) * f;
      final half = w * .205;
      // The far ridge.
      final far = Path()..moveTo(cx - half * .2, h)..lineTo(cx + half * .52, y(.66))..quadraticBezierTo(cx + half * .6, y(.70), cx + half * .68, y(.62))..lineTo(cx + half * 1.05, h)..close();
      canvas.drawPath(far, Paint()..color = c.withValues(alpha: .38));
      final main = Path()..moveTo(cx - half, h)..lineTo(cx - half * .46, y(.52))..lineTo(cx - half * .34, y(.56))
        ..lineTo(cx - 5, y(.96))..quadraticBezierTo(cx, y(1.03), cx + 5, y(.96))..lineTo(cx + half * .3, y(.6))..lineTo(cx + half * .42, y(.56))..lineTo(cx + half * .86, h)..close();
      canvas.drawPath(main, Paint()..color = c);
      // Snow on the top.
      canvas.save();
      canvas.clipPath(main);
      final s = (h - top) * .24;
      final snow = Path()..moveTo(cx - 40, top - 6)..lineTo(cx - 40, top + s)..lineTo(cx - s * .42, top + s)..lineTo(cx - s * .16, top + s * .74)..lineTo(cx + s * .1, top + s * 1.12)..lineTo(cx + s * .32, top + s * .8)..lineTo(cx + 40, top + s)..lineTo(cx + 40, top - 6)..close();
      canvas.drawPath(snow, Paint()..color = Color.lerp(c, Colors.white, dark ? .8 : .72)!);
      canvas.restore();
      canvas.restore();
    }
    peak(w * .25, a, colA, false);
    peak(w * .75, b, colB, true);
    canvas.drawLine(Offset(20, h), Offset(w - 20, h), Paint()..strokeWidth = 2..strokeCap = StrokeCap.round..color = (dark ? Colors.white : Colors.black).withValues(alpha: .10));
  }

  @override
  bool shouldRepaint(_Peaks old) => old.a != a || old.b != b || old.colA != colA;
}

/// The two coffees: their photos edge to edge, a thin strip once the page moves.
class _Head extends SliverPersistentHeaderDelegate {
  const _Head(this.a, this.b, this.top, this.scale, this.twoLines);
  final bool twoLines;
  final Coffee a, b;
  final double top, scale;

  double get _photo => top + 190;
  @override
  double get maxExtent => _photo + 24 + (twoLines ? 62 : 43) * scale + 40;
  @override
  double get minExtent => top + 60;
  @override
  bool shouldRebuild(_Head old) => old.a != a || old.b != b || old.scale != scale;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) {
    final p = (shrink / (maxExtent - minExtent)).clamp(0.0, 1.0);
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final (colA, colB) = _sides(context);
    final fade = (1 - p * 1.8).clamp(0.0, 1.0);
    final thin = ((p - .7) / .3).clamp(0.0, 1.0);
    final back = scheme.surface;
    Widget photo(Coffee c) => Expanded(child: ColorFiltered(
        colorFilter: const ColorFilter.mode(Color(0xFFF3EEEA), BlendMode.modulate),
        child: LayoutBuilder(builder: (_, box) => CoffeeThumb(coffee: c, size: box.maxWidth, height: _photo, radius: 0))));
    Widget words(Coffee c, Color color) => Expanded(child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Column(children: [
            Container(width: 28, height: 4, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 8),
            Expanded(child: Column(children: [
              Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: t.titleMedium!.copyWith(fontWeight: FontWeight.w800, height: 1.2)),
              const SizedBox(height: 2),
              Text(c.displayRoaster, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: t.bodySmall!.copyWith(color: scheme.onSurfaceVariant)),
            ])),
            SizedBox(height: 36, child: TextButton(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14), foregroundColor: scheme.primary),
              onPressed: () {}, child: const Text('Canvia'))),
          ]),
        ));
    Widget strip(Coffee c, Color color) => Expanded(child: Row(children: [
          Container(padding: const EdgeInsets.all(2), decoration: BoxDecoration(border: Border.all(color: color, width: 2), borderRadius: BorderRadius.circular(12)),
              child: CoffeeThumb(coffee: c, size: 34, radius: 8)),
          const SizedBox(width: 8),
          Expanded(child: Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.labelLarge!.copyWith(fontWeight: FontWeight.w700, height: 1.15))),
        ]));
    return Material(
      color: back,
      elevation: thin == 1 ? 2 : 0,
      shadowColor: Colors.black38,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(bottom: Radius.circular(24 * (1 - thin)))),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned(left: 0, right: 0, top: -shrink * .6, height: _photo, child: Opacity(opacity: 1 - thin, child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [photo(a), const SizedBox(width: 2), photo(b)]))),
        Positioned(left: 0, right: 0, top: _photo - shrink, height: maxExtent - _photo, child: ColoredBox(color: back, child: Opacity(opacity: fade, child: Padding(
          padding: const EdgeInsets.only(top: 12), child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [words(a, colA), words(b, colB)]))))),
        if (thin > 0) Positioned.fill(child: Opacity(opacity: thin, child: ColoredBox(color: back, child: Padding(
          padding: EdgeInsets.fromLTRB(56, top, 12, 0), child: Row(children: [strip(a, colA), const SizedBox(width: 10), strip(b, colB)]))))),
        Positioned(left: 8, top: top + 6, child: IconButton(
          style: IconButton.styleFrom(backgroundColor: scheme.surface.withValues(alpha: .8 * (1 - thin))),
          onPressed: () => context.pop(), icon: const Icon(Icons.arrow_back))),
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
