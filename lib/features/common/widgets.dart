import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/remembrew_icons.dart';
import '../../core/theme.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/tasting_words.dart';
import '../../domain/freshness.dart';
import '../../domain/models.dart';
import '../../l10n/l10n.dart';
import 'catalog_photo.dart';

/// Bag photo: the user's own, else the Coffee DB's, else a roast-coloured
/// placeholder.
class CoffeeThumb extends StatelessWidget {
  const CoffeeThumb({
    super.key,
    required this.coffee,
    this.size = 64,
    this.radius = 12,
    this.height,
  });
  final Coffee coffee;
  final double size;
  final double radius;

  /// For a photo that is not square; [size] is its width.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final path = coffee.photoPath;
    final hasPhoto = path != null && File(path).existsSync();
    final published = hasPhoto ? null : CatalogPhoto.ofSnapshot(coffee.catalogSnapshot);
    final drawing = CoffeeThumbDrawing(coffee: coffee);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: height ?? size,
        child: hasPhoto
            ? Image.file(File(path), fit: BoxFit.cover, cacheWidth: (size * 3).round())
            : published == null
            ? drawing
            : CatalogPhotoImage(
                path: published.thumb,
                cacheWidth: (size * 3).round(),
                fallback: drawing,
              ),
      ),
    );
  }
}

/// The gradient with the icon that stands for a bag without a photo: coloured
/// by the roast, filling the space it is given. With no [coffee], plain.
class CoffeeThumbDrawing extends StatelessWidget {
  const CoffeeThumbDrawing({super.key, this.coffee});
  final Coffee? coffee;

  @override
  Widget build(BuildContext context) {
    final coffee = this.coffee;
    final iconColor = _iconColor(context, coffee?.roastLevel);
    if (coffee == null) {
      return ColoredBox(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: LayoutBuilder(
          builder: (_, box) => Icon(
            Icons.coffee,
            color: iconColor,
            size: box.biggest.shortestSide * 0.45,
          ),
        ),
      );
    }
    final color = coffee.roastLevel == null
        ? Theme.of(context).colorScheme.secondaryContainer
        : AppTheme.roastColor(coffee.roastLevel!);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color.withValues(alpha: 0.75), color],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: LayoutBuilder(
        builder: (_, box) => Icon(
          coffee.form == CoffeeForm.ground ? RemembrewIcons.ground : RemembrewIcons.wholeBean,
          color: iconColor,
          size: box.biggest.shortestSide * 0.45,
        ),
      ),
    );
  }

  /// White, except on the light theme without a roast: over that background it
  /// would hardly show.
  static Color _iconColor(BuildContext context, RoastLevel? roast) =>
      roast == null && Theme.of(context).brightness == Brightness.light
      ? AppTheme.seed
      : Colors.white.withValues(alpha: 0.85);
}

/// The check of a coffee approved in the Coffee DB.
class VerifiedIcon extends StatelessWidget {
  const VerifiedIcon({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    Icons.verified,
    size: size,
    color: Theme.of(context).colorScheme.primary,
    semanticLabel: l10n.verified,
  );
}

/// The grey tag of a coffee of the Coffee DB nobody has checked yet.
class UnverifiedTag extends StatelessWidget {
  const UnverifiedTag({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        l10n.unverified,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }
}

/// A pill that slides up from the bottom while there is no connection, says for
/// a moment that it is back, and leaves. Put it over the content of a screen.
class OfflineBanner extends StatefulWidget {
  const OfflineBanner({super.key, required this.offline});
  final bool offline;

  /// How long "Back online" stays.
  static const backFor = Duration(seconds: 2);

  /// The room a list leaves at its end so the pill covers nothing.
  static const room = 64.0;

  static const _green = Color(0xFF2E7D32);

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> with SingleTickerProviderStateMixin {
  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  Timer? _leave;

  /// What the pill says, also while it leaves.
  bool _back = false;

  @override
  void initState() {
    super.initState();
    if (widget.offline) _slide.forward();
  }

  @override
  void didUpdateWidget(OfflineBanner old) {
    super.didUpdateWidget(old);
    if (widget.offline == old.offline) return;
    _leave?.cancel();
    _back = !widget.offline;
    _slide.forward();
    if (_back) _leave = Timer(OfflineBanner.backFor, _slide.reverse);
  }

  @override
  void dispose() {
    _leave?.cancel();
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = _back ? Colors.white : scheme.onInverseSurface;
    final curve = CurvedAnimation(parent: _slide, curve: Curves.easeOut);
    final pill = SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Semantics(
          liveRegion: true,
          child: Material(
            color: _back ? OfflineBanner._green : scheme.inverseSurface,
            elevation: 3,
            shape: const StadiumBorder(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_back ? Icons.check : Icons.cloud_off, size: 18, color: color),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      _back ? l10n.backOnline : l10n.noConnection,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return AnimatedBuilder(
      animation: _slide,
      builder: (context, _) => _slide.isDismissed
          ? const SizedBox.shrink()
          : SlideTransition(
              position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(curve),
              child: FadeTransition(opacity: curve, child: pill),
            ),
    );
  }
}

/// Five segment roast scale (light → dark) highlighting the current level.
class RoastBar extends StatelessWidget {
  const RoastBar({super.key, required this.level, this.height = 8, this.showLabels = false});
  final RoastLevel? level;
  final double height;
  final bool showLabels;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (final r in RoastLevel.values) ...[
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: r == level ? height * 1.6 : height,
                  decoration: BoxDecoration(
                    color: level == null
                        ? scheme.outlineVariant
                        : AppTheme.roastColor(r)
                            .withValues(alpha: r == level ? 1 : 0.28),
                    borderRadius: BorderRadius.circular(height),
                    border: r == level
                        ? Border.all(color: scheme.onSurface, width: 1.5)
                        : null,
                  ),
                ),
              ),
              if (r != RoastLevel.dark) const SizedBox(width: 3),
            ],
          ],
        ),
        if (showLabels) ...[
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(l10n.barLight,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: level == RoastLevel.light ? FontWeight.bold : null)),
              Text(
                  (level == null
                          ? l10n.barNotSet
                          : (level == RoastLevel.light || level == RoastLevel.dark)
                              ? ''
                              : level!.label)
                      .toUpperCase(),
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(fontWeight: FontWeight.bold)),
              Text(l10n.barDark,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontWeight: level == RoastLevel.dark ? FontWeight.bold : null)),
            ],
          ),
        ],
      ],
    );
  }
}

class ScaBadge extends StatelessWidget {
  const ScaBadge({super.key, required this.score, this.large = false});
  final double score;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 12 : 8, vertical: large ? 6 : 3),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        'SCA ${decimalText(score)}',
        style: (large
                ? Theme.of(context).textTheme.labelLarge
                : Theme.of(context).textTheme.labelSmall)
            ?.copyWith(
                color: scheme.onTertiaryContainer, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class RatingStars extends StatelessWidget {
  const RatingStars({
    super.key,
    required this.rating,
    this.size = 16,
    this.color,
  });
  final double? rating;
  final double size;

  /// Star colour; null = the usual amber.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? Colors.amber.shade700;
    final r = rating ?? 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            r >= i
                ? Icons.star_rounded
                : (r >= i - 0.5 ? Icons.star_half_rounded : Icons.star_outline_rounded),
            size: size,
            color: rating == null ? Theme.of(context).disabledColor : color,
          ),
      ],
    );
  }
}

/// The rating in small: one star and its number ("★ 4.5").
class RatingNumber extends StatelessWidget {
  const RatingNumber({super.key, required this.rating});
  final double rating;

  @override
  Widget build(BuildContext context) {
    final text = decimalText(rating, 1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.star_rounded, size: 17, color: AppTheme.starColor(context)),
        const SizedBox(width: 3),
        Text(
          text,
          semanticsLabel: l10n.ratingOf5(text),
          // Digits of one width, so the stars line up from card to card.
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w700,
                height: 1,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ],
    );
  }
}

/// 0–5 rating with half stars.
///
/// - Tap the left half of a star for a half (e.g. 3.5), the right half for a
///   whole star (4). Each star is a 48 dp touch target.
/// - A "Clear" button appears once a rating is set.
/// - Screen readers get it as an adjustable control ("4.5 of 5 stars";
///   swipe up/down to change by half a star).
class RatingInput extends StatelessWidget {
  const RatingInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 32,
    this.showValue = true,
  });
  final double? value;
  final ValueChanged<double?> onChanged;
  final double size;

  /// The number and "Clear" next to the stars, once there is a rating.
  final bool showValue;

  static const _target = 48.0;

  String _describe(double? v) =>
      v == null ? l10n.notRated : l10n.ratingOf5(decimalText(v));

  @override
  Widget build(BuildContext context) {
    final color = Colors.amber.shade700;
    final r = value ?? 0;
    final next = (r + 0.5).clamp(0.5, 5.0);
    final prev = r - 0.5;
    // Wrap: on narrow screens the value and "Clear" move below the stars
    // instead of overflowing.
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          label: l10n.rating,
          value: _describe(value),
          increasedValue: _describe(next),
          decreasedValue: _describe(prev <= 0 ? null : prev),
          onIncrease: () => onChanged(next),
          onDecrease: () => onChanged(prev <= 0 ? null : prev),
          child: ExcludeSemantics(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 1; i <= 5; i++)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) =>
                      onChanged(d.localPosition.dx < _target / 2 ? i - 0.5 : i.toDouble()),
                  child: SizedBox(
                    width: _target,
                    height: _target,
                    child: Icon(
                      r >= i
                          ? Icons.star_rounded
                          : (r >= i - 0.5 ? Icons.star_half_rounded : Icons.star_outline_rounded),
                      size: size,
                      color: color,
                    ),
                  ),
                ),
            ]),
          ),
        ),
        if (showValue && value != null) ...[
          const SizedBox(width: 4),
          Text(decimalText(value!, 1), style: Theme.of(context).textTheme.titleMedium),
          TextButton(
            onPressed: () => onChanged(null),
            child: Text(l10n.clear),
          ),
        ],
      ],
    );
  }
}

/// Coloured dot + one-line freshness summary ("At its best · day 12").
class FreshnessBadge extends StatelessWidget {
  const FreshnessBadge({super.key, required this.freshness, this.style});
  final Freshness freshness;
  final TextStyle? style;

  bool _fits(BuildContext context, TextStyle? style, double width) {
    final whole = TextPainter(
      text: TextSpan(
        text: freshness.summary,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final fits = whole.width <= width;
    whole.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    final color = freshness.stage.color;
    final text = (style ?? Theme.of(context).textTheme.labelMedium)
        ?.copyWith(color: color, fontWeight: FontWeight.w600);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: LayoutBuilder(
          builder: (context, constraints) => Text(
            _fits(context, text, constraints.maxWidth)
                ? freshness.summary
                : freshness.shortSummary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text,
          ),
        ),
      ),
    ]);
  }
}

/// "1 coffee", "2 coffees". Pass [many] for irregular plurals.

/// Horizontal 1..max scale drawn as pills (acidity, body, …).
class PillScale extends StatelessWidget {
  const PillScale({super.key, required this.value, this.max = 5, this.color});
  final int? value;
  final int max;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.primary;
    return Row(
      children: [
        for (var i = 1; i <= max; i++) ...[
          Expanded(
            child: Container(
              height: 8,
              decoration: BoxDecoration(
                color: (value ?? 0) >= i ? c : scheme.outlineVariant.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          if (i < max) const SizedBox(width: 4),
        ],
      ],
    );
  }
}

/// N icons, the first [value] of them highlighted (temperature, strength).
class LevelIcons extends StatelessWidget {
  const LevelIcons({super.key, required this.value, required this.max, required this.icon, this.size = 22});
  final int value;
  final int max;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= max; i++)
          Icon(icon,
              size: size,
              color: i <= value ? scheme.primary : scheme.outlineVariant),
      ],
    );
  }
}

class OriginFlags extends StatelessWidget {
  const OriginFlags({super.key, required this.origins, this.style});
  final List<Origin> origins;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (origins.isEmpty) return const SizedBox.shrink();
    final text = origins
        .map((o) => '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}')
        .join('  ·  ');
    return Text(text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style ?? Theme.of(context).textTheme.bodySmall);
  }
}

/// A section title in capitals, with an optional "See all" at its right.
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    super.key,
    this.onSeeAll,
    this.compact = false,
  });
  final String title;
  final VoidCallback? onSeeAll;

  /// Tighter variant (no minimum height) used by Stats.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(title.toUpperCase(), style: SectionLabel.styleOf(context)),
        ),
        if (onSeeAll != null)
          TextButton(
            onPressed: onSeeAll,
            style: compact
                ? TextButton.styleFrom(
                    padding: const EdgeInsets.all(8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  )
                : null,
            child: Text(l10n.seeAll),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 8, 6),
      child: compact
          ? row
          : ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: row,
            ),
    );
  }
}

/// Small uppercase label used as section heading.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  /// How the label is written, for headings that look the same.
  static TextStyle? styleOf(BuildContext context) =>
      Theme.of(context).textTheme.labelMedium?.copyWith(
            letterSpacing: 1.6,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.primary,
          );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: styleOf(context),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Read-only flavour tag chips, tinted with their flavour-wheel category.
class FlavorTagWrap extends StatelessWidget {
  const FlavorTagWrap({super.key, required this.tags});
  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [for (final t in tags) FlavorTagChip(tag: t)],
    );
  }
}

class FlavorTagChip extends StatelessWidget {
  const FlavorTagChip({super.key, required this.tag, this.onDeleted});
  final String tag;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final cat = categoryOfTag(tag);
    final scheme = Theme.of(context).colorScheme;
    final base = cat?.color ?? scheme.secondary;
    return Chip(
      label: Text(noteLabel(tag)),
      visualDensity: VisualDensity.compact,
      side: BorderSide(color: base.withValues(alpha: 0.5)),
      backgroundColor: base.withValues(alpha: 0.14),
      avatar: CircleAvatar(backgroundColor: base, radius: 5),
      onDeleted: onDeleted,
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 16),
            Text(title, style: t.titleLarge, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(message!, style: t.bodyMedium, textAlign: TextAlign.center),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// Short feedback at the bottom of the screen. Replaces any message already
/// showing and always auto-dismisses after 4 s, even when it has an action.
void showAppMessage(
  BuildContext context,
  String message, {
  IconData? icon,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final iconColor = Theme.of(context).colorScheme.onInverseSurface;
  messenger.showSnackBar(SnackBar(
    content: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Text(message, maxLines: 3, overflow: TextOverflow.ellipsis),
        ),
      ],
    ),
    duration: const Duration(seconds: 4),
    persist: false,
    action: actionLabel == null || onAction == null
        ? null
        : SnackBarAction(label: actionLabel, onPressed: onAction),
  ));
}

/// The chip that opens a filter sheet; tinted and counting while filtering.
class FiltersChip extends StatelessWidget {
  const FiltersChip({super.key, required this.count, required this.onPressed});
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = count > 0;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        tooltip: l10n.filters,
        avatar: Icon(Icons.tune, size: 18,
            color: active ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
        label: Text(active ? l10n.filtersCount(count) : l10n.filters),
        backgroundColor: active ? scheme.secondaryContainer : null,
        side: active ? BorderSide.none : null,
        onPressed: onPressed,
      ),
    );
  }
}
