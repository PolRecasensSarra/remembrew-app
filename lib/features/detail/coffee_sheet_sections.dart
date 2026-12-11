import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import '../../domain/countries.dart';
import '../../domain/enums.dart';
import '../../domain/models.dart';
import '../common/moka_pot_icon.dart';
import '../common/two_column_masonry.dart';
import '../common/widgets.dart';
import '../edit/tile_pickers.dart';

// Read-only pieces of a coffee sheet, shared by the library sheet and the
// wishlist sheet (and, later, coffees from the Coffee DB).

/// Style for the buttons drawn over the coffee's photo: a round, mostly opaque
/// surface backing so the icon stays readable whatever the photo's colour.
ButtonStyle heroActionStyle(ColorScheme scheme) =>
    IconButton.styleFrom(backgroundColor: scheme.surface.withValues(alpha: 0.8));

/// The big picture at the top of a sheet: the photo, or a gradient in the
/// colour of the roast.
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
    return DecoratedBox(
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
  }
}

/// Roaster, name, origin flags, roaster notes and the tags that tell one
/// coffee from another. With [personal], tags from the user's own tasting
/// ("Would buy again") are shown too.
class CoffeeSheetHeader extends StatelessWidget {
  const CoffeeSheetHeader({super.key, required this.coffee, this.personal = false});
  final Coffee coffee;
  final bool personal;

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
      Text(c.name, style: t.headlineMedium),
      if ((c.edition ?? '').isNotEmpty) ...[
        const SizedBox(height: 2),
        Text(c.edition!, style: t.titleMedium?.copyWith(color: scheme.onSurfaceVariant)),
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
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Only what tells one coffee from another, as roasters label a
          // bag. Form and grade go to Details.
          if (c.scaScore != null) ScaBadge(score: c.scaScore!, large: true),
          if (c.speciesLabel != null) CoffeeTag(c.speciesLabel!),
          if (c.isDecaf)
            CoffeeTag(c.decafMethod == null ? 'Decaf' : 'Decaf · ${c.decafMethod!.label}'),
          if (c.composition == Composition.blend) const CoffeeTag('Blend'),
          if (c.limitedEdition) const CoffeeTag('Limited edition'),
          if (c.discontinued) const CoffeeTag('No longer sold'),
          if (personal && c.wouldBuyAgain == true)
            const CoffeeTag('Would buy again', highlight: true),
        ],
      ),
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
      if ((c.description ?? '').trim().isNotEmpty) ...[
        const SectionLabel('From the roaster'),
        _RoasterDescription(text: c.description!.trim()),
      ],
    ]);
  }
}

/// The roaster's text, cut to four lines with "Show more" when it is longer.
class _RoasterDescription extends StatefulWidget {
  const _RoasterDescription({required this.text});
  final String text;

  @override
  State<_RoasterDescription> createState() => _RoasterDescriptionState();
}

class _RoasterDescriptionState extends State<_RoasterDescription> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge;
    return LayoutBuilder(builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: style),
        maxLines: 4,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: box.maxWidth);
      final longer = painter.didExceedMaxLines;
      painter.dispose();
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(widget.text,
            key: const ValueKey('roaster-description'),
            style: style,
            maxLines: _expanded ? null : 4,
            overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis),
        if (longer)
          TextButton(
            onPressed: () => setState(() => _expanded = !_expanded),
            child: Text(_expanded ? 'Show less' : 'Show more'),
          ),
      ]);
    });
  }
}

/// Type, formats, certifications, importer, the roaster's page and the
/// source link.
class CoffeeDetailsSection extends StatelessWidget {
  const CoffeeDetailsSection({super.key, required this.coffee});
  final Coffee coffee;

  @override
  Widget build(BuildContext context) {
    final c = coffee;
    final certs = [
      for (final cert in Certification.values)
        if (c.certifications.contains(cert)) cert.label,
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionLabel('Details'),
      ListTile(
        key: const ValueKey('details-type'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(c.form == CoffeeForm.ground ? Icons.grain : Icons.coffee_outlined),
        title: Text([
          c.isSpecialty ? 'Specialty' : 'Commercial',
          c.form.label,
          c.composition.label,
        ].join(' · ')),
        subtitle: const Text('Type'),
      ),
      for (var i = 0; i < c.packages.length; i++)
        ListTile(
          key: ValueKey('details-format-$i'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(c.packages[i].form == CoffeeForm.ground ? Icons.grain : Icons.coffee_outlined),
          title: Text(c.packages[i].label),
          subtitle: Text((c.packages[i].barcode ?? '').isEmpty ? 'Format' : c.packages[i].barcode!),
        ),
      if (certs.isNotEmpty)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.verified_outlined),
          title: Text(certs.join(' · ')),
          subtitle: const Text('Certifications'),
        ),
      if ((c.importer ?? '').isNotEmpty)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.local_shipping_outlined),
          title: Text(c.importer!),
          subtitle: const Text('Importer'),
        ),
      if ((c.productUrl ?? '').isNotEmpty)
        ListTile(
          key: const ValueKey('details-product-url'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.link),
          title: Text(c.productUrl!, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: const Text("Roaster's page"),
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: c.productUrl!));
            if (context.mounted) {
              showAppMessage(context, 'Link copied', icon: Icons.link);
            }
          },
        ),
      if (c.sourceUrl != null)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.link),
          title: Text(c.sourceUrl!, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: const Text('Source'),
        ),
    ]);
  }
}

/// A rounded label in the coffee sheet (SCA, Arabica, Decaf…).
class CoffeeTag extends StatelessWidget {
  const CoffeeTag(this.text, {super.key, this.highlight = false});
  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: highlight ? scheme.primaryContainer : null,
        border: Border.all(color: highlight ? scheme.primaryContainer : scheme.outlineVariant),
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
    final processDetail = c.origins
        .map((o) => (o.processDetail ?? '').trim())
        .where((d) => d.isNotEmpty)
        .toSet()
        .join(' · ');
    final specs = <(IconData, String, String?, String?)>[
      if (!perComponent) (
        Icons.public,
        'Origin',
        c.origins.every((o) => o.countryCode == null)
            ? null
            : c.origins
                .where((o) => o.countryCode != null)
                .map((o) => '${countryByCode(o.countryCode)?.flag ?? ''} ${countryName(o.countryCode)}')
                .join(', '),
        null,
      ),
      if (!perComponent) (Icons.place_outlined, 'Region', regions.isEmpty ? null : regions, null),
      if (!perComponent) (Icons.landscape_outlined, 'Altitude', c.altitudeLabel, null),
      if (!perComponent)
        (
          Icons.water_drop_outlined,
          'Process',
          c.processLabel ?? (processDetail.isEmpty ? null : processDetail),
          c.processLabel == null || processDetail.isEmpty ? null : processDetail,
        ),
      if (!perComponent) (Icons.eco_outlined, 'Variety', c.varietiesLabel, null),
      if (!perComponent) (Icons.agriculture_outlined, 'Producer', c.producerLabel, null),
      if (!perComponent)
        (Icons.factory_outlined, 'Washing station', c.washingStationLabel, null),
      if (!perComponent) (Icons.event_outlined, 'Harvest', c.harvestLabel, null),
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
  Widget _grid(BuildContext context, List<(IconData, String, String?, String?)> specs) {
    return TwoColumnMasonry(
      spacing: 12,
      children: [for (final s in specs) _SpecCard(spec: s)],
    );
  }
}

/// One detail of the origin grid: an icon and label above the value.
class _SpecCard extends StatelessWidget {
  const _SpecCard({required this.spec});
  final (IconData, String, String?, String?) spec;

  @override
  Widget build(BuildContext context) {
    final (icon, label, value, detail) = spec;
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
            if (detail != null)
              Text(detail, style: Theme.of(context).textTheme.bodyMedium),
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
    final detail = (o.processDetail ?? '').trim();
    final details = <(IconData, String)>[
      if (o.process != null)
        (Icons.water_drop_outlined,
            detail.isEmpty ? o.process!.label : '${o.process!.label} ($detail)'),
      if (o.process == null && detail.isNotEmpty) (Icons.water_drop_outlined, detail),
      if ((o.producer ?? '').isNotEmpty) (Icons.agriculture_outlined, o.producer!),
      if ((o.washingStation ?? '').isNotEmpty)
        (Icons.factory_outlined, o.washingStation!),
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
