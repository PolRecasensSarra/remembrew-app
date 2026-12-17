import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../domain/catalog_coffee.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../../domain/product_link.dart';
import '../common/catalog_photo.dart';
import '../common/moka_pot_icon.dart';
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
          c.form == CoffeeForm.ground ? Icons.grain : Icons.coffee,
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
  });
  final Coffee coffee;
  final bool personal;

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
        const CoffeeTag('Specialty'),
      // "Other" tells nothing about the coffee, here or below.
      for (final p in c.processes)
        if (p != ProcessMethod.other) CoffeeTag(p.label),
      if (c.species != Species.other)
        if (c.speciesLabel case final species?) CoffeeTag(species),
      if (c.isDecaf)
        CoffeeTag(switch (c.decafMethod) {
          null || DecafMethod.other => 'Decaf',
          final m => 'Decaf · ${m.label}',
        }),
      if (c.composition == Composition.blend) const CoffeeTag('Blend'),
      if (c.packages.isNotEmpty && c.packages.every((p) => p.form == CoffeeForm.ground))
        const CoffeeTag('Ground'),
      if (c.limitedEdition) const CoffeeTag('Limited edition'),
      if (c.discontinued) const CoffeeTag('Discontinued', muted: true),
      if (personal && c.wouldBuyAgain == true)
        const CoffeeTag('Would buy again', highlight: true),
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
            Text('Waiting for review', style: t.bodySmall?.copyWith(color: scheme.outline)),
          ],
        ),
      ],
      const SizedBox(height: 8),
      OriginFlags(origins: c.origins, style: t.bodyLarge),
      if (c.roasterNotes.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(
          c.roasterNotes.join(' · '),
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
      const SectionLabel('Origin & process'),
      emptyOriginMessage == null
          ? SpecGrid(coffee: c)
          : SpecGrid(coffee: c, emptyMessage: emptyOriginMessage!),
      // Every roaster says what a coffee is for ("Good for", "Uso
      // recomendado"); only a few give a light-to-dark level, so the use
      // comes first and the roast level after it.
      if (c.bestFor.isNotEmpty) ...[
        const SectionLabel('Recommended for'),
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
        const SectionLabel('Roast'),
        RoastBar(level: c.roastLevel, height: 10, showLabels: true),
      ],
      // The roaster's own text, only when there is one; cut short so it
      // never pushes the tasting far down.
      if ((c.description ?? '').trim().isNotEmpty) ...[
        const SectionLabel('From the roaster'),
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
            child: Text(_expanded ? 'Show less' : 'Show more'),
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

/// The formats as short lines: only the weights when there is one form, else
/// one line per form.
List<String> formatsSummary(List<CoffeePackage> packages) {
  final groups = _formatGroups(packages);
  if (groups.length == 1) {
    final (form, weights) = groups.single;
    return [weights.isEmpty ? form.label : weights];
  }
  return [
    for (final (form, weights) in groups)
      weights.isEmpty ? form.label : '${form.label} · $weights',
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
      const SectionLabel('Information'),
      Card(
        key: const ValueKey('details-card'),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (c.packages.isNotEmpty) _FormatsRow(packages: c.packages),
          if (c.packages.isNotEmpty && link != null)
            Divider(height: 1, thickness: 1, color: theme.colorScheme.outlineVariant),
          if (link != null) _WebsiteRow(link: link),
        ]),
      ),
    ]);
  }
}

/// The formats: on the right of their label when every line fits there, else
/// below it, across the card, each form under its own name.
class _FormatsRow extends StatelessWidget {
  const _FormatsRow({required this.packages});
  final List<CoffeePackage> packages;

  static const _key = ValueKey('details-formats');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant);
    final lines = formatsSummary(packages).map(_unbroken).toList();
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
          (16 + 32 + 14 + widthOf('Formats', theme.textTheme.bodyLarge) + 16 + 16);
      if (lines.every((line) => widthOf(line, style) <= room)) {
        return _InfoRow(
          key: _key,
          icon: Icons.scale_outlined,
          label: 'Formats',
          value: Text(lines.join('\n'), textAlign: TextAlign.end, style: style),
        );
      }
      final groups = _formatGroups(packages);
      return Padding(
        key: _key,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const _InfoIcon(Icons.scale_outlined),
            const SizedBox(width: 14),
            Text('Formats',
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
    });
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
  const _InfoRow({super.key, required this.icon, required this.label, required this.value});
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
        if (!opened && context.mounted) showAppMessage(context, 'Could not open the page');
      },
      child: _InfoRow(
        icon: Icons.language,
        label: 'Website',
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
    this.emptyMessage = 'No origin details yet. Tap edit to complete the sheet.',
  });
  final Coffee coffee;
  final String emptyMessage;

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
        'Origin',
        c.origins.every((o) => o.countryCode == null)
            ? null
            : c.origins
                .where((o) => o.countryCode != null)
                .map((o) => '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}')
                .join(', ')
      ),
      if (!perComponent) (Icons.place_outlined, 'Region', regions.isEmpty ? null : regions),
      if (!perComponent) (Icons.landscape_outlined, 'Altitude', c.altitudeLabel),
      if (!perComponent) (Icons.water_drop_outlined, 'Process', c.processLabel),
      if (!perComponent) (Icons.eco_outlined, 'Variety', c.varietiesLabel),
      if (!perComponent) (Icons.agriculture_outlined, 'Producer', c.producerLabel),
      if (!perComponent)
        (Icons.warehouse_outlined, 'Washing station', c.washingStationLabel),
      if (!perComponent) (Icons.event_outlined, 'Harvest', c.harvestLabel),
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
      return Text(emptyMessage,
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
      if (o.varieties.isNotEmpty) (Icons.eco_outlined, o.varieties.join(', ')),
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
          target == BrewTarget.moka
              ? MokaPotIcon(color: scheme.onSecondaryContainer)
              : Icon(icon, color: scheme.onSecondaryContainer),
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
