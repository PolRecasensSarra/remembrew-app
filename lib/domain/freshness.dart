import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show toBeginningOfSentenceCase;

import '../l10n/l10n.dart';
import 'enums.dart';
import 'models.dart';

/// Freshness of a coffee's current bag (see [currentBag]): null without one,
/// or when no bag is left at home.
Freshness? freshnessOfCurrent(CoffeeDetail d) {
  final p = currentBag(d.purchases);
  if (p == null || bagStateOf(p, d.purchases) == BagState.finished) return null;
  return Freshness.of(d.coffee, form: p.form, roastDate: p.roastDate, openedDate: p.openedDate);
}

/// Where a bag is in its life, from the roast date (and opening date).
enum FreshnessStage {
  resting(Color(0xFF7A8A99)),
  peak(Color(0xFF4E9A51)),
  useSoon(Color(0xFFE0A030)),
  past(Color(0xFFC0503A));

  const FreshnessStage(this.color);
  final Color color;

  String get label => switch (this) {
    resting => l10n.stageResting,
    peak => l10n.stagePeak,
    useSoon => l10n.stageUseSoon,
    past => l10n.stagePast,
  };
}

/// Freshness of one bag. Windows follow common specialty-roaster advice:
/// - Whole beans need to rest (degas) after roasting: ~5 days for filter,
///   ~10 for espresso, ~7 for omni roasts; then they are at their best for
///   about 6 weeks after the roast date.
/// - Once opened, whole beans are best within ~30 days.
/// - Ground coffee needs no rest but goes flat fast: best ~1 month after
///   roasting while sealed and ~1 week after opening.
/// The last week of the best window is shown as "Use soon".
class Freshness {
  Freshness._({
    required this.stage,
    required this.roastDate,
    required this.readyOn,
    required this.useSoonFrom,
    required this.bestUntil,
    required this.now,
  });

  final FreshnessStage stage;
  final DateTime roastDate;
  final DateTime readyOn;
  final DateTime useSoonFrom;
  final DateTime bestUntil;
  final DateTime now;

  int get daysSinceRoast => _days(roastDate, now);

  /// Calendar days: in UTC, as a day of a clock change has no 24 hours.
  static int _days(DateTime from, DateTime to) => DateTime.utc(to.year, to.month, to.day)
      .difference(DateTime.utc(from.year, from.month, from.day))
      .inDays;

  static DateTime _add(DateTime day, int days) => DateTime(day.year, day.month, day.day + days);

  static DateTime _min(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

  /// Rest after roasting, from what the coffee is recommended for. Ground
  /// coffee needs none; [form] as in [of].
  static int restDaysFor(Coffee c, [CoffeeForm? form]) {
    if ((form ?? c.form) == CoffeeForm.ground) return 0;
    final espresso = c.bestFor.contains(BrewTarget.espresso) || c.bestFor.contains(BrewTarget.milk);
    final filter = c.bestFor.any((b) => const {
          BrewTarget.filter,
          BrewTarget.frenchPress,
          BrewTarget.aeroPress,
          BrewTarget.coldBrew,
        }.contains(b));
    if (espresso && !filter) return 10;
    if (filter && !espresso) return 5;
    return 7;
  }

  /// Null when the roast date is unknown or the bag is finished. [form] is that
  /// of the bag; without it, the one of the coffee.
  static Freshness? of(Coffee coffee,
      {CoffeeForm? form,
      required DateTime? roastDate,
      DateTime? openedDate,
      DateTime? finishedDate,
      DateTime? now}) {
    if (roastDate == null || finishedDate != null) return null;
    final today = now ?? DateTime.now();
    final roast = DateTime(roastDate.year, roastDate.month, roastDate.day);
    final ground = (form ?? coffee.form) == CoffeeForm.ground;
    final readyOn = _add(roast, restDaysFor(coffee, form));
    var bestUntil = _add(roast, ground ? 30 : 42);
    if (openedDate != null) {
      final opened = DateTime(openedDate.year, openedDate.month, openedDate.day);
      bestUntil = _min(bestUntil, _add(opened, ground ? 7 : 30));
    }
    if (bestUntil.isBefore(readyOn)) bestUntil = readyOn;
    var useSoonFrom = _add(bestUntil, -7);
    if (useSoonFrom.isBefore(readyOn)) useSoonFrom = readyOn;

    final day = DateTime(today.year, today.month, today.day);
    final stage = day.isBefore(readyOn)
        ? FreshnessStage.resting
        : day.isBefore(useSoonFrom)
            ? FreshnessStage.peak
            : day.isBefore(bestUntil)
                ? FreshnessStage.useSoon
                : FreshnessStage.past;
    return Freshness._(
      stage: stage,
      roastDate: roast,
      readyOn: readyOn,
      useSoonFrom: useSoonFrom,
      bestUntil: bestUntil,
      now: today,
    );
  }

  /// For where [summary] does not fit: the days to act on ("Ready in 3 days"),
  /// or the stage when its day matters less. The colour says the rest.
  String get shortSummary => switch (stage) {
    FreshnessStage.resting when _days(now, readyOn) > 0 => l10n.restingShort(_days(now, readyOn)),
    FreshnessStage.resting || FreshnessStage.useSoon => toBeginningOfSentenceCase(
      summary.split(' · ').last,
    ),
    FreshnessStage.peak || FreshnessStage.past => stage.label,
  };

  /// Short line such as "Resting · ready in 3 days" or "At its best · day 12".
  String get summary {
    final ready = _days(now, readyOn), left = _days(now, bestUntil);
    return switch (stage) {
      FreshnessStage.resting when ready <= 0 => l10n.restingReadyToday,
      FreshnessStage.resting => l10n.restingReadyIn(ready),
      FreshnessStage.peak => l10n.peakDay(daysSinceRoast),
      FreshnessStage.useSoon when left <= 1 => l10n.useSoonLastDay,
      FreshnessStage.useSoon => l10n.useSoonLeft(left),
      FreshnessStage.past => l10n.pastDay(daysSinceRoast),
    };
  }
}
