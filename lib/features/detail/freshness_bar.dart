import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../domain/freshness.dart';
import '../../l10n/l10n.dart';
import '../common/widgets.dart';

/// A bag's freshness timeline: resting → at its best → use soon → past,
/// each segment as long as it lasts, with a marker on today. The bar ends on
/// the best-until day, or on today once that day has come.
class FreshnessTimeline extends StatelessWidget {
  const FreshnessTimeline({super.key, required this.freshness});
  final Freshness freshness;

  /// Calendar days: in UTC, so a clock change does not lose one.
  static int _days(DateTime a, DateTime b) =>
      DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

  @override
  Widget build(BuildContext context) {
    final f = freshness;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final df = DateFormat.MMMd();

    final rest = _days(f.roastDate, f.readyOn);
    final peak = _days(f.readyOn, f.useSoonFrom);
    final soon = _days(f.useSoonFrom, f.bestUntil);
    final total = rest + peak + soon;
    // At least a day, as the best-until day is already past; at most as long as
    // the rest, so an old bag does not squash it.
    final int past =
        f.stage == FreshnessStage.past ? _days(f.bestUntil, f.now).clamp(1, max(1, total)) : 0;
    final at = past > 0 ? 1.0 : (_days(f.roastDate, f.now) / total).clamp(0.0, 1.0);

    final segments = [
      (FreshnessStage.resting, rest),
      (FreshnessStage.peak, peak),
      (FreshnessStage.useSoon, soon),
      (FreshnessStage.past, past),
    ].where((s) => s.$2 > 0).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FreshnessBadge(freshness: f, style: t.titleSmall),
        const SizedBox(height: 12),
        SizedBox(
          height: 18,
          child: LayoutBuilder(
            builder: (context, c) {
              final x = (c.maxWidth - 4) * at;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 5,
                    child: Row(
                      children: [
                        for (var i = 0; i < segments.length; i++) ...[
                          Expanded(
                            flex: segments[i].$2,
                            child: Container(
                              height: 8,
                              decoration: BoxDecoration(
                                color: segments[i].$1.color.withValues(
                                  alpha: segments[i].$1 == f.stage ? 1 : 0.35,
                                ),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                          if (i < segments.length - 1) const SizedBox(width: 3),
                        ],
                      ],
                    ),
                  ),
                  // Today.
                  Positioned(
                    left: x,
                    top: 0,
                    child: Container(
                      width: 4,
                      height: 18,
                      decoration: BoxDecoration(
                        color: scheme.onSurface,
                        borderRadius: BorderRadius.circular(2),
                        border: Border.all(color: scheme.surface, width: 1),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        // With large text they go one under the other.
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(withDay(l10n.roastedOn(df.format(f.roastDate))), style: t.bodySmall),
              Text(past > 0 ? l10n.today : withDay(l10n.bestUntil(df.format(f.bestUntil))), style: t.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}
