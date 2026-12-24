import 'package:flutter/material.dart';

import '../../core/remembrew_icons.dart';
import '../../core/theme.dart';
import '../../domain/enums.dart';
import '../../l10n/l10n.dart';

/// Icons shared by the form tiles and the coffee sheet.
IconData processIcon(ProcessMethod p) => switch (p) {
      ProcessMethod.washed => Icons.water_drop_outlined,
      ProcessMethod.natural => Icons.wb_sunny_outlined,
      ProcessMethod.honey => Icons.hive_outlined,
      ProcessMethod.anaerobic => RemembrewIcons.anaerobic,
      ProcessMethod.carbonicMaceration => RemembrewIcons.carbonicMaceration,
      ProcessMethod.wetHulled => Icons.grass_outlined,
      ProcessMethod.experimental => Icons.auto_awesome_outlined,
      ProcessMethod.other => Icons.more_horiz,
    };

IconData brewTargetIcon(BrewTarget t) => switch (t) {
      BrewTarget.espresso => RemembrewIcons.espresso,
      BrewTarget.milk => RemembrewIcons.milk,
      BrewTarget.filter => RemembrewIcons.filter,
      BrewTarget.frenchPress => RemembrewIcons.frenchPress,
      BrewTarget.aeroPress => RemembrewIcons.aeroPress,
      BrewTarget.moka => RemembrewIcons.moka,
      BrewTarget.coldBrew => RemembrewIcons.coldBrew,
      BrewTarget.omni => RemembrewIcons.omni,
    };

/// Its name where there is only room for a word.
String brewTargetShort(BrewTarget t) =>
    t == BrewTarget.frenchPress ? l10n.tileFrenchPress : t.label;

/// One selectable square: icon on top, short label below.
class OptionTile extends StatelessWidget {
  const OptionTile({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    required this.selected,
    required this.onTap,
  }) : assert(icon != null || leading != null);
  final IconData? icon;

  /// Custom top visual (e.g. a roast colour swatch) instead of [icon].
  final Widget? leading;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              leading ?? Icon(icon, size: 22, color: selected ? scheme.primary : fg),
              const SizedBox(height: 6),
              // One line that shrinks to fit: never splits a word.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: fg, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Tiles in rows of four, equal height per row.
class _TileGrid extends StatelessWidget {
  const _TileGrid({required this.children, this.cols = 4});
  final List<Widget> children;
  final int cols;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += cols) {
      final cells = children.sublist(i, (i + cols).clamp(0, children.length));
      rows.add(IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var j = 0; j < cols; j++) ...[
            Expanded(child: j < cells.length ? cells[j] : const SizedBox.shrink()),
            if (j < cols - 1) const SizedBox(width: 8),
          ],
        ]),
      ));
      if (i + cols < children.length) rows.add(const SizedBox(height: 8));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

/// Process as tiles. The four most common are always shown; "More
/// processes" reveals the rest (opened already if one of them is selected).
class ProcessTiles extends StatefulWidget {
  const ProcessTiles({super.key, required this.selected, required this.onChanged});
  final ProcessMethod? selected;
  final ValueChanged<ProcessMethod?> onChanged;

  static const common = [
    ProcessMethod.washed,
    ProcessMethod.natural,
    ProcessMethod.honey,
    ProcessMethod.anaerobic,
  ];

  @override
  State<ProcessTiles> createState() => _ProcessTilesState();
}

class _ProcessTilesState extends State<ProcessTiles> {
  late bool _expanded =
      widget.selected != null && !ProcessTiles.common.contains(widget.selected);

  @override
  Widget build(BuildContext context) {
    final values = _expanded ? ProcessMethod.values : ProcessTiles.common;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _TileGrid(children: [
        for (final p in values)
          OptionTile(
            icon: processIcon(p),
            label: p == ProcessMethod.carbonicMaceration ? l10n.tileCarbonic : p.label,
            selected: widget.selected == p,
            // Tapping the selected tile again clears it.
            onTap: () => widget.onChanged(widget.selected == p ? null : p),
          ),
      ]),
      TextButton.icon(
        onPressed: () => setState(() => _expanded = !_expanded),
        icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 18),
        label: Text(_expanded ? l10n.fewerProcesses : l10n.moreProcesses),
      ),
    ]);
  }
}

/// "Recommended for" as multi-select tiles (same icons as the coffee sheet).
class BrewTargetTiles extends StatelessWidget {
  const BrewTargetTiles({super.key, required this.selected, required this.onChanged});
  final Set<BrewTarget> selected;
  final ValueChanged<Set<BrewTarget>> onChanged;

  @override
  Widget build(BuildContext context) {
    return _TileGrid(children: [
      for (final b in BrewTarget.values)
        OptionTile(
          icon: brewTargetIcon(b),
          label: b == BrewTarget.milk ? l10n.tileMilk : brewTargetShort(b),
          selected: selected.contains(b),
          onTap: () => onChanged(
              selected.contains(b) ? ({...selected}..remove(b)) : {...selected, b}),
        ),
    ]);
  }
}

/// Species as a three-way segmented control; tap the selected one to clear.
class SpeciesSegments extends StatelessWidget {
  const SpeciesSegments({super.key, required this.selected, required this.onChanged});
  final Species? selected;
  final ValueChanged<Species?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<Species>(
        showSelectedIcon: false,
        emptySelectionAllowed: true,
        segments: [
          ButtonSegment(value: Species.arabica, label: Text(l10n.arabica)),
          ButtonSegment(value: Species.robusta, label: Text(l10n.robusta)),
          ButtonSegment(value: Species.arabicaRobusta, label: Text(l10n.speciesBlend)),
        ],
        selected: {if (selected != null && selected != Species.other) selected!},
        onSelectionChanged: (s) => onChanged(s.isEmpty ? null : s.first),
      ),
    );
  }
}


/// Roast level as five tiles, each showing its roast colour (light → dark).
class RoastTiles extends StatelessWidget {
  const RoastTiles({super.key, required this.selected, required this.onChanged});
  final RoastLevel? selected;
  final ValueChanged<RoastLevel?> onChanged;

  static String _short(RoastLevel r) => switch (r) {
        RoastLevel.light => l10n.roastLight,
        RoastLevel.mediumLight => l10n.barMediumLight,
        RoastLevel.medium => l10n.roastMedium,
        RoastLevel.mediumDark => l10n.barMediumDark,
        RoastLevel.dark => l10n.roastDark,
      };

  @override
  Widget build(BuildContext context) {
    return _TileGrid(cols: 5, children: [
      for (final r in RoastLevel.values)
        Tooltip(
          message: r.label,
          child: OptionTile(
            leading: Container(
              width: 26,
              height: 18,
              decoration: BoxDecoration(
                color: AppTheme.roastColor(r),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            label: _short(r),
            selected: selected == r,
            onTap: () => onChanged(selected == r ? null : r),
          ),
        ),
    ]);
  }
}
