import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../core/theme.dart';
import '../../domain/coffee_filter.dart';
import '../../domain/countries.dart' show Continent;
import '../../domain/duplicate_keys.dart' show normalizeText;
import '../../domain/enum_labels.dart';
import '../../l10n/l10n.dart';
import '../discover/active_filters.dart';

// The filter menu of Discover and of the library: the sheet, its pieces and
// the pills of the filters that are on.

/// The highest altitude of the menu, in metres.
const _altitudeMax = 2500;

/// Opens a filter menu: a sheet that takes up almost all the screen.
void showFilterMenu(BuildContext context, Widget menu) {
  final view = MediaQueryData.fromView(View.of(context));
  final height = view.size.height - view.viewPadding.top - 32;
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: false,
    showDragHandle: false,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (_) => SizedBox(height: height, child: menu),
  );
}

/// What every filter menu has around its sections: the handle, "Filters" and
/// "Reset", and the button. A "See all" page takes the place of the sections,
/// with its own header; going back closes it first.
class FilterMenuFrame extends StatelessWidget {
  const FilterMenuFrame({
    super.key,
    required this.menu,
    required this.onReset,
    required this.buttonLabel,
    required this.onButton,
    required this.onBack,
    this.seeAllTitle,
    this.seeAll,
  });

  /// The sections; null while they load.
  final Widget? menu;
  final VoidCallback onReset;
  final String buttonLabel;
  final VoidCallback? onButton;

  /// Closes the open "See all" page.
  final VoidCallback onBack;
  final String? seeAllTitle;
  final Widget? seeAll;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final view = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final onMenu = seeAll == null;

    return PopScope(
      canPop: onMenu,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBack();
      },
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 32,
            height: 4,
            decoration: BoxDecoration(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 4),
          if (onMenu)
            SizedBox(
              height: 56,
              child: Padding(
                padding: const EdgeInsets.only(left: 20, right: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.filters,
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.only(left: 12, right: 8),
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: onReset,
                      child: Text(
                        l10n.resetFilters,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            SeeAllHeader(title: seeAllTitle!, onBack: onBack),
          Expanded(
            child: menu == null
                ? const Center(child: CircularProgressIndicator())
                : Stack(
                    children: [
                      Offstage(offstage: !onMenu, child: menu),
                      ?seeAll,
                    ],
                  ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                keyboard > 0 ? keyboard + 12 : max(24, view.bottom + 12),
              ),
              child: FilledButton(
                onPressed: onButton,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: null,
                  ),
                ),
                child: Text(buttonLabel),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The pill of a filter that is on; touching it anywhere turns it off.
class ActivePill extends StatelessWidget {
  const ActivePill(this.filter, {super.key, required this.onRemove});
  final ActiveFilter filter;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: l10n.removeThing(filter.label),
      excludeSemantics: true,
      onTap: onRemove,
      child: Material(
        key: ValueKey('active-${filter.group}-${filter.value}'),
        color: scheme.primary,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onRemove,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.only(left: 14, right: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (filter.star) ...[
                    Icon(Icons.star_rounded, size: 18, color: scheme.onPrimary),
                    const SizedBox(width: 4),
                  ],
                  if (filter.flag != null) ...[
                    Text(filter.flag!, style: const TextStyle(fontSize: 16)),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    filter.label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: scheme.onPrimary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.close, size: 18, color: scheme.onPrimary),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- pieces

/// The title of a section, with "See all" if it has one.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.first = false, this.top, this.onSeeAll});
  final String title;
  final bool first;
  final double? top;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final body = Stack(
      children: [
        if (onSeeAll != null)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 96,
            child: InkWell(
              key: ValueKey('open-see-all-${title.toLowerCase()}'),
              onTap: onSeeAll,
              child: const SizedBox.expand(),
            ),
          ),
        IgnorePointer(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, top ?? (first ? 8 : 24), 20, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      height: 19 / 16,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (onSeeAll != null)
                  Text(
                    l10n.seeAll,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: scheme.primary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    // The touch area of «See all» is 48 high even where the title is not.
    return onSeeAll == null ? body : TallerHit(above: 0, below: 8, child: body);
  }
}

/// Lets the touches in [above] pixels over the child and [below] pixels under
/// it reach it (what is there is empty).
class TallerHit extends SingleChildRenderObjectWidget {
  const TallerHit({super.key, required this.above, required this.below, super.child});
  final double above;
  final double below;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTallerHit(above, below);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderTallerHit)
      ..above = above
      ..below = below;
  }
}

class _RenderTallerHit extends RenderProxyBox {
  _RenderTallerHit(this.above, this.below);
  double above;
  double below;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (position.dx < 0 ||
        position.dx >= size.width ||
        position.dy < -above ||
        position.dy >= size.height + below) {
      return false;
    }
    final y = position.dy.clamp(0.0, size.height - 1);
    return child?.hitTest(result, position: Offset(position.dx, y)) ?? false;
  }
}

/// Pills that wrap.
class Pills extends StatelessWidget {
  const Pills(this.pills, {super.key});
  final List<Widget> pills;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Wrap(spacing: 8, runSpacing: 8, children: pills),
  );
}

/// An option of the menu as a pill: no border and no check.
class FilterPill extends StatelessWidget {
  const FilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.off = false,
    this.dot,
    this.selectedDot,
    this.star = false,
  });
  final String label;
  final bool selected;
  final bool off;
  final Color? dot;

  /// The colour of [dot] while it is marked, when it is another one.
  final Color? selectedDot;

  /// A star in front of the text, for the ratings.
  final bool star;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pill = Semantics(
      button: true,
      selected: selected,
      enabled: !off,
      label: label,
      excludeSemantics: true,
      onTap: off ? null : onTap,
      child: Material(
        color: selected ? scheme.primary : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: off ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: EdgeInsets.only(left: dot == null ? 14 : 12, right: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (star) ...[
                    Icon(
                      Icons.star_rounded,
                      size: 18,
                      color: selected ? scheme.onPrimary : AppTheme.starColor(context),
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (dot != null) ...[
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: selected ? selectedDot ?? dot : dot,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: selected ? scheme.onPrimary : scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return off ? Opacity(opacity: 0.38, child: pill) : pill;
  }
}

/// A row of circles that scrolls sideways. [extra]: room for the ring of the
/// marked ones (the first row).
class CircleRow extends StatefulWidget {
  const CircleRow({super.key, required this.children, this.extra = false});
  final List<Widget> children;
  final bool extra;

  @override
  State<CircleRow> createState() => CircleRowState();
}

class CircleRowState extends State<CircleRow> {
  final _first = GlobalKey();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Moves the row sideways, and only that, just enough to see the first marked
  /// one with 16 to spare on each side. Only the row of Origin does it.
  void reveal() {
    if (!widget.extra || !mounted || !_scroll.hasClients) return;
    final item = _first.currentContext?.findRenderObject();
    final row = context.findRenderObject();
    if (item is! RenderBox || row is! RenderBox) return;
    final left = item.localToGlobal(Offset.zero, ancestor: row).dx;
    final right = left + item.size.width;
    var delta = 0.0;
    if (left < 16) {
      delta = left - 16;
    } else if (right > row.size.width - 16) {
      delta = right - (row.size.width - 16);
    }
    if (delta == 0) return;
    final position = _scroll.position;
    final target = (position.pixels + delta).clamp(0.0, position.maxScrollExtent);
    _scroll.animateTo(target, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    var marked = false;
    final items = <Widget>[];
    for (final (i, child) in widget.children.indexed) {
      if (i > 0) items.add(const SizedBox(width: 10));
      if (!marked && child is Circle && child.selected) {
        marked = true;
        items.add(KeyedSubtree(key: _first, child: child));
      } else {
        items.add(child);
      }
    }
    return Padding(
      padding: EdgeInsets.only(top: widget.extra ? 5 : 0),
      child: SkipTopHit(
        skip: widget.extra ? 3 : 0,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          padding: EdgeInsets.fromLTRB(16, 0, 16, widget.extra ? 2 : 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: items),
        ),
      ),
    );
  }
}

/// Ignores the touches in the first [skip] pixels of the child (they belong to
/// the title over it, which has a touch area of 48).
class SkipTopHit extends SingleChildRenderObjectWidget {
  const SkipTopHit({super.key, required this.skip, super.child});
  final double skip;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSkipTopHit(skip);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSkipTopHit).skip = skip;
}

class _RenderSkipTopHit extends RenderProxyBox {
  _RenderSkipTopHit(this.skip);
  double skip;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      position.dy >= skip && super.hitTest(result, position: position);
}

/// A round option (country or brew method) with its name underneath.
class Circle extends StatelessWidget {
  const Circle({
    super.key,
    required this.label,
    required this.child,
    required this.selected,
    required this.off,
    required this.onTap,
  });
  final String label;
  final Widget child;
  final bool selected;
  final bool off;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final column = Semantics(
      button: true,
      selected: selected,
      enabled: !off,
      label: label,
      excludeSemantics: true,
      onTap: off ? null : onTap,
      child: InkWell(
        onTap: off ? null : onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: 68,
          child: Column(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHigh,
                      shape: BoxShape.circle,
                      boxShadow: selected
                          ? [
                              BoxShadow(color: scheme.primary, spreadRadius: 4.5),
                              BoxShadow(color: scheme.surface, spreadRadius: 2),
                            ]
                          : null,
                    ),
                    child: child,
                  ),
                  if (selected)
                    Positioned(
                      right: -5,
                      bottom: -3,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: scheme.surface, width: 2),
                        ),
                        child: Icon(Icons.check, size: 14, color: scheme.onPrimary),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 14 / 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? scheme.primary : scheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return off ? Opacity(opacity: 0.38, child: column) : column;
  }
}

// ----------------------------------------------------------------- altitude

class AltitudeSection extends StatelessWidget {
  const AltitudeSection({super.key, required this.f, required this.bars, required this.onChange});
  final CoffeeFilter f;

  /// Coffees per 100 m, from 0 up.
  final List<int> bars;
  final void Function(int? min, int? max) onChange;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final most = bars.reduce(max);
    final set = f.minAltitude != null || f.maxAltitude != null;
    final none = most == 0 && !set;
    final low = f.minAltitude ?? 0;
    final high = f.maxAltitude ?? _altitudeMax;

    final chart = SizedBox(
      height: 78,
      child: Stack(
        children: [
          // The bars go below, so the stops of the line are drawn over them.
          Positioned(
            left: 22,
            right: 22,
            bottom: 26,
            height: 52,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var k = 0; k < bars.length; k++) ...[
                  if (k > 0) const SizedBox(width: 2),
                  Expanded(
                    child: Container(
                      key: ValueKey('altitude-bar-$k'),
                      height: most == 0 ? 0 : 49 * bars[k] / most,
                      decoration: BoxDecoration(
                        color: !set || (k * 100 >= low && (k + 1) * 100 <= high)
                            ? scheme.primary
                            : scheme.outlineVariant,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 4,
                  activeTrackColor: scheme.primary,
                  inactiveTrackColor: scheme.outlineVariant,
                  disabledActiveTrackColor: scheme.primary,
                  disabledInactiveTrackColor: scheme.outlineVariant,
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                  rangeThumbShape: _AltitudeThumb(fill: scheme.surface, border: scheme.primary),
                  rangeTrackShape: const _FlatRangeTrack(),
                  rangeTickMarkShape: const RoundRangeSliderTickMarkShape(tickMarkRadius: 0),
                  showValueIndicator: ShowValueIndicator.never,
                ),
                child: RangeSlider(
                  values: RangeValues(low.toDouble(), high.toDouble()),
                  min: 0,
                  max: _altitudeMax.toDouble(),
                  divisions: 25,
                  semanticFormatterCallback: (v) => '${v.round()} m',
                  onChanged: (v) {
                    if (v.end - v.start < 100) return;
                    onChange(
                      v.start <= 0 ? null : v.start.round(),
                      v.end >= _altitudeMax ? null : v.end.round(),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  l10n.altitude,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    height: 19 / 16,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Text(
                altitudeText(f.minAltitude, f.maxAltitude) ?? l10n.any,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (none) Opacity(opacity: 0.38, child: IgnorePointer(child: chart)) else chart,
      ],
    );
  }
}

/// The line of the altitude: 4 high all along (the stock one makes the active
/// part 2 thicker).
class _FlatRangeTrack extends RoundedRectRangeSliderTrackShape {
  const _FlatRangeTrack();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset startThumbCenter,
    required Offset endThumbCenter,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
    double additionalActiveTrackHeight = 2,
  }) => super.paint(
    context,
    offset,
    parentBox: parentBox,
    sliderTheme: sliderTheme,
    enableAnimation: enableAnimation,
    startThumbCenter: startThumbCenter,
    endThumbCenter: endThumbCenter,
    isEnabled: isEnabled,
    isDiscrete: isDiscrete,
    textDirection: textDirection,
    additionalActiveTrackHeight: 0,
  );

  // Rounded, but the stops go where the maths says: 20 + 320 × value / 2500,
  // not pushed in by the height of the line.
  @override
  bool get isRounded => false;
}

/// The stop of the altitude line: a white circle with a ring.
class _AltitudeThumb extends RangeSliderThumbShape {
  const _AltitudeThumb({required this.fill, required this.border});
  final Color fill;
  final Color border;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(24, 24);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    bool isDiscrete = false,
    bool isEnabled = false,
    bool? isOnTop,
    required SliderThemeData sliderTheme,
    TextDirection? textDirection,
    Thumb? thumb,
    bool? isPressed,
  }) {
    final canvas = context.canvas;
    canvas.drawShadow(
      Path()..addOval(Rect.fromCircle(center: center, radius: 12)),
      Colors.black,
      1,
      true,
    );
    canvas.drawCircle(center, 12, Paint()..color = fill);
    canvas.drawCircle(
      center,
      11,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }
}

// ------------------------------------------------------------------ see all

class SeeAllRow {
  const SeeAllRow({
    required this.id,
    required this.name,
    required this.count,
    this.flag,
    this.group,
  });
  final String id;
  final String name;
  final int count;
  final String? flag;

  /// The continent, for countries.
  final Continent? group;

  /// The ones with most coffees first, then by name.
  static List<SeeAllRow> sorted(List<SeeAllRow> rows) => rows
    ..sort((a, b) {
      final more = b.count.compareTo(a.count);
      if (more != 0) return more;
      final byName = normalizeText(a.name).compareTo(normalizeText(b.name));
      return byName != 0 ? byName : a.name.compareTo(b.name);
    });
}

class SeeAllHeader extends StatelessWidget {
  const SeeAllHeader({super.key, required this.title, required this.onBack});
  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    child: Row(
      children: [
        const SizedBox(width: 4),
        IconButton(
          tooltip: l10n.back,
          icon: Icon(Icons.arrow_back, color: Theme.of(context).colorScheme.onSurface),
          onPressed: onBack,
        ),
        // The button is 48 wide with the icon in the middle: 10 from the icon.
        Transform.translate(
          offset: const Offset(-2, 0),
          child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
        ),
      ],
    ),
  );
}

class SeeAllPage extends StatefulWidget {
  const SeeAllPage({
    super.key,
    required this.rows,
    required this.selected,
    required this.isCountry,
    required this.onToggle,
    this.ignoreCase = true,
  });
  final List<SeeAllRow> rows;
  final Set<String> selected;
  final bool isCountry;
  final ValueChanged<String> onToggle;

  /// Whether "caturra" marked also marks the row of "Caturra".
  final bool ignoreCase;

  @override
  State<SeeAllPage> createState() => _SeeAllPageState();
}

class _SeeAllPageState extends State<SeeAllPage> {
  String _search = '';

  static const _continents = [
    Continent.southAmerica,
    Continent.africa,
    Continent.centralAmerica,
    Continent.asia,
    Continent.oceania,
  ];

  bool _isSelected(String id) => widget.ignoreCase
      ? widget.selected.any((s) => s.toLowerCase() == id.toLowerCase())
      : widget.selected.contains(id);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final query = normalizeText(_search);
    final rows = [
      for (final r in widget.rows)
        if (query.isEmpty || normalizeText(r.name).contains(query)) r,
    ];
    final children = <Widget>[];
    if (widget.isCountry) {
      final groups = <Continent?, List<SeeAllRow>>{};
      for (final r in rows) {
        groups.putIfAbsent(r.group, () => []).add(r);
      }
      for (final continent in [..._continents, null].where(groups.containsKey)) {
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
            child: Text(
              continent?.label ?? '',
              style: TextStyle(
                fontSize: 14,
                height: 16 / 14,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        );
        children.addAll(groups[continent]!.map(_row));
      }
    } else {
      children
        ..add(const SizedBox(height: 8))
        ..addAll(rows.map(_row));
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                hintText: l10n.search,
                prefixIcon: Icon(Icons.search),
                contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            ),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.only(bottom: 8), children: children),
        ),
      ],
    );
  }

  Widget _row(SeeAllRow r) {
    final scheme = Theme.of(context).colorScheme;
    final marked = _isSelected(r.id);
    final off = r.count == 0 && !marked;
    final row = InkWell(
      key: ValueKey('see-all-${r.id}'),
      onTap: () => widget.onToggle(r.id),
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              if (r.flag != null) ...[
                Text(r.flag!, style: const TextStyle(fontSize: 22, height: 1.2)),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Text(
                  r.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 16, color: scheme.onSurface),
                ),
              ),
              Text('${r.count}', style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
              const SizedBox(width: 14),
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: marked ? scheme.primary : null,
                  border: marked ? null : Border.all(color: scheme.outline, width: 2),
                ),
                child: marked ? Icon(Icons.check, size: 16, color: scheme.onPrimary) : null,
              ),
            ],
          ),
        ),
      ),
    );
    final semantic = Semantics(
      button: true,
      selected: marked,
      label: r.name,
      excludeSemantics: true,
      onTap: off ? null : () => widget.onToggle(r.id),
      child: off ? AbsorbPointer(child: row) : row,
    );
    return off ? Opacity(opacity: 0.38, child: semantic) : semantic;
  }
}
