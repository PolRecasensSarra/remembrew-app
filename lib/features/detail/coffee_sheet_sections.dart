import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/remembrew_icons.dart';
import '../../core/theme.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../domain/product_link.dart';
import '../../domain/tasting_words.dart';
import '../../l10n/l10n.dart';
import '../common/catalog_photo.dart';
import '../common/two_column_masonry.dart';
import '../common/widgets.dart';
import '../edit/tile_pickers.dart';

// Read-only pieces of a coffee sheet, shared by the library sheet and the
// wishlist sheet and the sheet of a coffee of the Coffee DB.

/// Style for the buttons drawn over the coffee's photo: a round, mostly opaque
/// surface backing so the icon stays readable whatever the photo's colour.
ButtonStyle heroActionStyle(ColorScheme scheme) =>
    IconButton.styleFrom(backgroundColor: scheme.surface.withValues(alpha: 0.8));

/// The big picture at the top of a sheet: the user's photo, else the Coffee
/// DB's, else a gradient in the colour of the roast.
class CoffeeHeroImage extends StatelessWidget {
  const CoffeeHeroImage({super.key, required this.coffee});
  final Coffee coffee;

  @override
  Widget build(BuildContext context) {
    final c = coffee;
    final scheme = Theme.of(context).colorScheme;
    final hasPhoto = c.photoPath != null && File(c.photoPath!).existsSync();
    if (hasPhoto) return Image.file(File(c.photoPath!), fit: BoxFit.cover);
    final color = c.roastLevel == null ? scheme.primary : AppTheme.roastColor(c.roastLevel!);
    final drawing = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color.withValues(alpha: 0.55), color],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Center(
        child: Icon(
          c.form == CoffeeForm.ground ? RemembrewIcons.ground : RemembrewIcons.wholeBean,
          size: 110,
          color: Colors.white.withValues(alpha: 0.85),
        ),
      ),
    );
    final published = CatalogPhoto.ofSnapshot(c.catalogSnapshot);
    if (published == null) return drawing;
    return CatalogPhotoImage(path: published.front, fallback: drawing);
  }
}

/// Roaster, name, origin flags, roaster notes and the tags that tell one
/// coffee from another. With [personal], tags from the user's own tasting
/// ("Would buy again") are shown too.
class CoffeeSheetHeader extends StatelessWidget {
  const CoffeeSheetHeader({
    super.key,
    required this.coffee,
    this.personal = false,
    this.verified,
    this.note,
    this.compareKey,
  });
  final Coffee coffee;
  final bool personal;

  /// The coffee for the comparison (see `compareKeyOf`); null has no button.
  final String? compareKey;

  /// A discreet line under the name.
  final String? note;

  /// True adds the check to the name; false says it is waiting for review.
  /// Null says nothing: the coffee is not from the Coffee DB.
  final bool? verified;

  /// The quick facts: grade, process, species, the exceptions and, last, the
  /// user's own verdict. Each one only when it applies.
  List<Widget> _chips() {
    final c = coffee;
    return [
      if (c.scaScore != null)
        ScaBadge(score: c.scaScore!, large: true)
      else if (c.isSpecialty)
        CoffeeTag(l10n.specialty),
      // "Other" tells nothing about the coffee, here or below.
      for (final p in c.processes)
        if (p != ProcessMethod.other) CoffeeTag(p.label),
      if (c.species != Species.other)
        if (c.speciesLabel case final species?) CoffeeTag(species),
      if (c.isDecaf)
        CoffeeTag(switch (c.decafMethod) {
          null || DecafMethod.other => l10n.decaf,
          final m => l10n.decafWith(m.label),
        }),
      if (c.composition == Composition.blend) CoffeeTag(l10n.blend),
      if (c.packages.isNotEmpty && c.packages.every((p) => p.form == CoffeeForm.ground))
        CoffeeTag(l10n.ground),
      if (c.limitedEdition) CoffeeTag(l10n.limitedEdition),
      if (c.discontinued) CoffeeTag(l10n.discontinued, muted: true),
      if (personal && c.wouldBuyAgain == true)
        CoffeeTag(l10n.wouldBuyAgain, highlight: true),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = coffee;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(c.displayRoaster.toUpperCase(),
          style: t.labelMedium?.copyWith(
              letterSpacing: 2, color: scheme.outline, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Text.rich(
        TextSpan(children: [
          TextSpan(text: c.name),
          if (verified == true)
            const WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.only(left: 8),
                child: VerifiedIcon(size: 24),
              ),
            ),
        ]),
        style: t.headlineMedium,
      ),
      if (note != null) ...[
        const SizedBox(height: 8),
        Text(note!, style: t.bodySmall?.copyWith(color: scheme.outline)),
      ],
      if (verified == false) ...[
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const UnverifiedTag(),
            Text(l10n.waitingForReview, style: t.bodySmall?.copyWith(color: scheme.outline)),
          ],
        ),
      ],
      const SizedBox(height: 8),
      if (compareKey case final key?)
        Row(
          children: [
            if (c.origins.isNotEmpty) ...[
              Expanded(child: OriginFlags(origins: c.origins, style: t.bodyLarge)),
              const SizedBox(width: 8),
            ],
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              onPressed: () => context.push('/compare-with?a=$key'),
              icon: const Icon(Icons.compare_arrows, size: 18),
              label: Text(l10n.compare),
            ),
          ],
        )
      else
        OriginFlags(origins: c.origins, style: t.bodyLarge),
      if (c.roasterNotes.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(
          noteLabels(c.roasterNotes).join(' · '),
          style: t.titleLarge?.copyWith(
            fontStyle: FontStyle.italic,
            fontWeight: FontWeight.w400,
            color: scheme.primary,
          ),
        ),
      ],
      if (_chips() case final chips when chips.isNotEmpty) ...[
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: chips,
        ),
      ],
    ]);
  }
}

/// Origin & process, what it is recommended for, and the roast level, in the
/// order roasters label a bag.
class CoffeeSheetBody extends StatelessWidget {
  const CoffeeSheetBody({super.key, required this.coffee, this.emptyOriginMessage});
  final Coffee coffee;

  /// Shown when there are no origin details; null keeps [SpecGrid]'s default.
  final String? emptyOriginMessage;

  @override
  Widget build(BuildContext context) {
    final c = coffee;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Origin first: every roaster leads with where it comes from.
      SectionLabel(l10n.originAndProcess),
      emptyOriginMessage == null
          ? SpecGrid(coffee: c)
          : SpecGrid(coffee: c, emptyMessage: emptyOriginMessage!),
      // Every roaster says what a coffee is for ("Good for", "Uso
      // recomendado"); only a few give a light-to-dark level, so the use
      // comes first and the roast level after it.
      if (c.bestFor.isNotEmpty) ...[
        SectionLabel(l10n.recommendedFor),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final b in BrewTarget.values)
              if (c.bestFor.contains(b)) BestForTile(target: b),
          ],
        ),
      ],
      if (c.roastLevel != null) ...[
        SectionLabel(l10n.roast),
        RoastBar(level: c.roastLevel, height: 10, showLabels: true),
      ],
      // The roaster's own text, only when there is one; cut short so it
      // never pushes the tasting far down.
      if ((c.description ?? '').trim().isNotEmpty) ...[
        SectionLabel(l10n.fromTheRoaster),
        RoasterDescription(text: c.description!.trim()),
      ],
    ]);
  }
}

/// The roaster's text, cut to three lines with "Show more" when longer.
class RoasterDescription extends StatefulWidget {
  const RoasterDescription({super.key, required this.text});
  final String text;

  @override
  State<RoasterDescription> createState() => _RoasterDescriptionState();
}

class _RoasterDescriptionState extends State<RoasterDescription> {
  static const _lines = 3;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge;
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: style),
        maxLines: _lines,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: box.maxWidth);
      final longer = painter.didExceedMaxLines;
      painter.dispose();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.text,
            key: const ValueKey('roaster-description'),
            style: style,
            maxLines: _expanded ? null : _lines,
            overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis),
        if (longer)
          TextButton(
            key: const ValueKey('roaster-description-more'),
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Text(_expanded ? l10n.showLess : l10n.showMore),
          ),
      ]);
    });
  }
}

/// The weights of each form, in the order the forms appear. Repeated weights
/// are said once; empty when none is known.
List<(CoffeeForm, String)> _formatGroups(List<CoffeePackage> packages) {
  final forms = <CoffeeForm, Set<int>>{};
  for (final p in packages) {
    final weights = forms.putIfAbsent(p.form, () => <int>{});
    if (p.weightG case final w?) weights.add(w);
  }
  return [
    for (final MapEntry(key: form, value: weights) in forms.entries)
      (form, weights.map(formatWeight).join(' · ')),
  ];
}

/// Keeps each number with its unit, and each dot with what is before it, when
/// a long line wraps.
String _unbroken(String text) => text
    .replaceAllMapped(RegExp(r'(\d) (k?g)\b'), (m) => '${m[1]}\u00a0${m[2]}')
    .replaceAll(' ·', '\u00a0·');

/// A card with the formats and the roaster's website; nothing at all when
/// there is neither.
class CoffeeDetailsSection extends StatelessWidget {
  const CoffeeDetailsSection({super.key, required this.coffee});
  final Coffee coffee;

  @override
  Widget build(BuildContext context) {
    final c = coffee;
    final link = parseProductLink(c.productUrl);
    if (c.packages.isEmpty && link == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(l10n.information),
      Card(
        key: const ValueKey('details-card'),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (c.packages.isNotEmpty)
            _FormatsRow(key: const ValueKey('details-formats'), packages: c.packages),
          if (c.packages.isNotEmpty && link != null)
            Divider(height: 1, thickness: 1, color: theme.colorScheme.outlineVariant),
          if (link != null) _WebsiteRow(link: link),
        ]),
      ),
    ]);
  }
}

/// The formats: with one form whose weights fit, on the right of their label;
/// else below it, across the card, each form under its own name.
class _FormatsRow extends StatelessWidget {
  const _FormatsRow({super.key, required this.packages});
  final List<CoffeePackage> packages;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant);
    final groups = _formatGroups(packages);
    if (groups.length > 1) return _below(context, groups, style);
    final (form, weights) = groups.single;
    final value = weights.isEmpty ? form.label : _unbroken(weights);
    return LayoutBuilder(builder: (context, box) {
      double widthOf(String text, TextStyle? style) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final width = painter.width;
        painter.dispose();
        return width;
      }

      // What the row takes besides the value: padding, icon, label and gaps.
      final room = box.maxWidth -
          (16 + 32 + 14 + widthOf(l10n.formats, theme.textTheme.bodyLarge) + 16 + 16);
      if (widthOf(value, style) > room) return _below(context, groups, style);
      return _InfoRow(
        icon: Icons.scale_outlined,
        label: l10n.formats,
        value: Text(value, textAlign: TextAlign.end, style: style),
      );
    });
  }

  Widget _below(BuildContext context, List<(CoffeeForm, String)> groups, TextStyle? style) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const _InfoIcon(Icons.scale_outlined),
          const SizedBox(width: 14),
          Text(l10n.formats,
              style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurface)),
        ]),
        // Under the label, past the icon.
        Padding(
          padding: const EdgeInsets.only(left: 46),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (form, weights) in groups) ...[
              const SizedBox(height: 8),
              if (groups.length > 1)
                Text(form.label,
                    style: theme.textTheme.labelMedium?.copyWith(color: scheme.outline)),
              if (weights.isNotEmpty)
                Text(_unbroken(weights), style: style)
              else if (groups.length == 1)
                Text(form.label, style: style),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// The icon of a row of the information card, in a square.
class _InfoIcon extends StatelessWidget {
  const _InfoIcon(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, size: 19, color: scheme.onSecondaryContainer),
    );
  }
}

/// One row of the information card: an icon in a square, what it is and, on
/// the right, its value.
class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(children: [
          _InfoIcon(icon),
          const SizedBox(width: 14),
          Text(label, style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurface)),
          const SizedBox(width: 16),
          Expanded(child: value),
        ]),
      ),
    );
  }
}

/// The roaster's website; a tap opens the coffee's page in the browser.
class _WebsiteRow extends ConsumerWidget {
  const _WebsiteRow({required this.link});
  final Uri link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return InkWell(
      key: const ValueKey('details-product-page'),
      onTap: () async {
        var opened = false;
        try {
          opened = await ref.read(openLinkProvider)(link);
        } on Exception {
          // No browser: said below.
        }
        if (!opened && context.mounted) showAppMessage(context, l10n.couldNotOpenPage);
      },
      child: _InfoRow(
        icon: Icons.language,
        label: l10n.website,
        value: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Flexible(
            child: Text(
              productLinkSite(link),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge
                  ?.copyWith(color: primary, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 4),
          Icon(Icons.arrow_outward, size: 18, color: primary),
        ]),
      ),
    );
  }
}

/// A rounded label in the coffee sheet (SCA, Arabica, Decaf…).
class CoffeeTag extends StatelessWidget {
  const CoffeeTag(this.text, {super.key, this.highlight = false, this.muted = false});
  final String text;
  final bool highlight;

  /// Filled grey, for what is no longer true of the coffee.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: highlight
            ? scheme.primaryContainer
            : (muted ? scheme.surfaceContainerHighest : null),
        border: Border.all(
            color: highlight
                ? scheme.primaryContainer
                : (muted ? scheme.surfaceContainerHighest : scheme.outlineVariant)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: highlight ? scheme.onPrimaryContainer : scheme.onSurfaceVariant)),
    );
  }
}

/// Origin and process of a coffee: one card per detail, or one tile per
/// component for a blend.
class SpecGrid extends StatelessWidget {
  const SpecGrid({
    super.key,
    required this.coffee,
    this.emptyMessage,
  });
  final Coffee coffee;

  /// Said when nothing is known, instead of asking to complete the sheet.
  final String? emptyMessage;

  @override
  Widget build(BuildContext context) {
    final c = coffee;
    // A blend lists each component on its own line, so a farm or an
    // altitude is never read as belonging to the wrong country.
    final perComponent = c.origins.length > 1;
    final regions = c.origins
        .where((o) => (o.region ?? '').isNotEmpty)
        .map((o) => o.region!)
        .join(' · ');
    final specs = <(IconData, String, String?)>[
      if (!perComponent) (
        Icons.public,
        l10n.origin,
        c.origins.every((o) => o.countryCode == null)
            ? null
            : c.origins
                .where((o) => o.countryCode != null)
                .map((o) => '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}')
                .join(', ')
      ),
      if (!perComponent) (Icons.place_outlined, l10n.region, regions.isEmpty ? null : regions),
      if (!perComponent) (Icons.landscape_outlined, l10n.altitude, c.altitudeLabel),
      if (!perComponent) (Icons.water_drop_outlined, l10n.process, c.processLabel),
      if (!perComponent) (RemembrewIcons.variety, l10n.variety, c.varietiesLabel),
      if (!perComponent) (Icons.agriculture_outlined, l10n.producer, c.producerLabel),
      if (!perComponent)
        (Icons.warehouse_outlined, l10n.washedAt, c.washingStationLabel),
      if (!perComponent) (Icons.event_outlined, l10n.harvest, c.harvestLabel),
    ].where((s) => s.$3 != null && s.$3!.isNotEmpty).toList();

    if (perComponent) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final o in c.origins)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OriginComponentTile(origin: o),
          ),
        if (specs.isNotEmpty) ...[
          const SizedBox(height: 4),
          _grid(context, specs),
        ],
      ]);
    }
    if (specs.isEmpty) {
      return Text(emptyMessage ?? l10n.emptyOrigin,
          style: Theme.of(context).textTheme.bodyMedium);
    }
    return _grid(context, specs);
  }

  /// Two columns of cards, each as tall as its own text. A card goes under
  /// the shorter column, so a value that wraps never leaves a gap.
  Widget _grid(BuildContext context, List<(IconData, String, String?)> specs) {
    return TwoColumnMasonry(
      spacing: 12,
      children: [for (final s in specs) _SpecCard(spec: s)],
    );
  }
}

/// One detail of the origin grid: an icon and label above the value.
class _SpecCard extends StatelessWidget {
  const _SpecCard({required this.spec});
  final (IconData, String, String?) spec;

  @override
  Widget build(BuildContext context) {
    final (icon, label, value) = spec;
    return Card(
      key: ValueKey('spec-$label'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 16, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall),
              ),
            ]),
            const SizedBox(height: 6),
            Text(value!,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

/// One component of a blend: country and region, then farm, altitude,
/// process, varieties, harvest and share when known.
class OriginComponentTile extends StatelessWidget {
  const OriginComponentTile({super.key, required this.origin});
  final Origin origin;

  @override
  Widget build(BuildContext context) {
    final o = origin;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final title = [
      '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}'.trim(),
      if ((o.region ?? '').isNotEmpty) o.region!,
    ].join(' · ');
    final details = <(IconData, String)>[
      if (o.process != null) (Icons.water_drop_outlined, o.process!.label),
      if ((o.producer ?? '').isNotEmpty) (Icons.agriculture_outlined, o.producer!),
      if ((o.washingStation ?? '').isNotEmpty) (Icons.warehouse_outlined, o.washingStation!),
      if (o.altitudeLabel != null) (Icons.landscape_outlined, o.altitudeLabel!),
      if (o.varieties.isNotEmpty) (RemembrewIcons.variety, o.varieties.join(', ')),
      if ((o.harvest ?? '').isNotEmpty) (Icons.event_outlined, o.harvest!),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
            ),
            if (o.percent != null)
              Text('${o.percent}%',
                  style: t.titleSmall?.copyWith(color: scheme.primary)),
          ]),
          if (details.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 14, runSpacing: 4, children: [
              for (final (icon, text) in details)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 16, color: scheme.primary),
                  const SizedBox(width: 4),
                  Text(text, style: t.bodyMedium),
                ]),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// A brew method the roaster recommends the coffee for.
class BestForTile extends StatelessWidget {
  const BestForTile({super.key, required this.target});
  final BrewTarget target;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = brewTargetIcon(target);
    return Container(
      width: 88,
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, color: scheme.onSecondaryContainer),
          const SizedBox(height: 6),
          Text(target.label,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: scheme.onSecondaryContainer)),
        ],
      ),
    );
  }
}
