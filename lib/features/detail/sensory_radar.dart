import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../domain/models.dart';
import '../../l10n/l10n.dart';

/// Radar chart of the 1–5 sensory profile.
class SensoryRadar extends StatelessWidget {
  SensoryRadar({super.key, required Coffee coffee})
    : values = [
        for (final v in [
          coffee.acidity,
          coffee.body,
          coffee.sweetness,
          coffee.bitterness,
          coffee.aftertaste,
        ])
          (v ?? 0).toDouble(),
      ];

  /// Five values, in the order Acidity, Body, Sweetness, Bitterness,
  /// Aftertaste.
  const SensoryRadar.values(this.values, {super.key});

  final List<double> values;

  static const _titleOffset = 0.18;

  static List<String> get _names => [
    l10n.acidity,
    l10n.body,
    l10n.sweetness,
    l10n.bitterness,
    l10n.aftertaste,
  ];

  /// How far from the chart the name of side [i] goes. Those at the sides are
  /// centred on their place: a long word would step on the chart, so it goes
  /// further away.
  static double titleOffset(BuildContext context, String name, int i) {
    if (i != 1 && i != 4) return _titleOffset;
    final word = TextPainter(
      text: TextSpan(
        text: name,
        style: Theme.of(context).textTheme.labelMedium,
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final half = word.width / 2;
    word.dispose();
    return _titleOffset + max(0, half - 17) * 0.01;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    RadarDataSet fixed(double v) => RadarDataSet(
      dataEntries: [for (final _ in _names) RadarEntry(value: v)],
      fillColor: Colors.transparent,
      borderColor: Colors.transparent,
      entryRadius: 0,
      borderWidth: 0,
    );

    final style = Theme.of(context).textTheme.labelMedium;
    return RadarChart(
      RadarChartData(
        radarShape: RadarShape.polygon,
        tickCount: 5,
        ticksTextStyle: const TextStyle(color: Colors.transparent, fontSize: 1),
        tickBorderData: BorderSide(color: scheme.outlineVariant),
        gridBorderData: BorderSide(color: scheme.outlineVariant),
        radarBorderData: BorderSide(color: scheme.outline),
        titlePositionPercentageOffset: _titleOffset,
        titleTextStyle: style,
        getTitle: (i, _) => RadarChartTitle(
          text: _names[i],
          positionPercentageOffset: titleOffset(context, _names[i], i),
        ),
        dataSets: [
          // Invisible sets pin the scale to 0..5.
          fixed(0),
          fixed(5),
          RadarDataSet(
            dataEntries: [for (final v in values) RadarEntry(value: v)],
            fillColor: scheme.primary.withValues(alpha: 0.25),
            borderColor: scheme.primary,
            borderWidth: 2,
            entryRadius: 3,
          ),
        ],
      ),
    );
  }
}
