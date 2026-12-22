package com.polrecasens.remembrew.widget

import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

/** The dates of a bag. The app works them out; here they are only compared with today. */
data class BagDates(
    val roast: LocalDate,
    val ready: LocalDate,
    val useSoon: LocalDate,
    val best: LocalDate,
)

enum class Stage(val label: String, val color: Int) {
  RESTING("Resting", 0xFF7A8A99.toInt()),
  PEAK("At its best", 0xFF4E9A51.toInt()),
  USE_SOON("Use soon", 0xFFE0A030.toInt()),
  PAST("Past its best", 0xFFC0503A.toInt()),
}

/** The colour of a bag without a roast date. */
const val NO_DATE_COLOR = 0xFF84746A.toInt()

/** A part of the bar, as long as its [days]. */
data class Segment(val stage: Stage, val days: Int)

/** What the widgets say about a bag on the day [today]. */
class WidgetFreshness(private val dates: BagDates, private val today: LocalDate) {
  val stage =
      when {
        today < dates.ready -> Stage.RESTING
        today < dates.useSoon -> Stage.PEAK
        today < dates.best -> Stage.USE_SOON
        else -> Stage.PAST
      }

  private val toReady = days(today, dates.ready)
  private val toBest = days(today, dates.best)

  /** "Ready in 3 days", also for an unopened bag at home. */
  val ready = if (toReady == 1) "Ready tomorrow" else "Ready in $toReady days"

  /** The line under the stage. */
  val detail =
      when (stage) {
        Stage.RESTING -> ready
        Stage.PEAK -> "$toBest days left"
        Stage.USE_SOON -> if (toBest == 1) "Last day" else "$toBest days left"
        Stage.PAST -> "Since ${label(dates.best)}"
      }

  val startLabel = "Roasted ${label(dates.roast)}"
  val endLabel = if (stage == Stage.PAST) "Today" else "Until ${label(dates.best)}"

  /** The same line as `Freshness.summary` in the app. */
  val summary: String
    get() {
      val day = days(dates.roast, today)
      return when (stage) {
        Stage.RESTING -> "Resting · ready " + if (toReady == 1) "tomorrow" else "in $toReady days"
        Stage.PEAK -> "At its best · day $day"
        Stage.USE_SOON -> "Use soon · " + if (toBest == 1) "last day" else "$toBest days left"
        Stage.PAST -> "Past its best · day $day"
      }
    }

  /** The parts of the bar that last at least a day. */
  val segments: List<Segment>

  /** Where today is on the bar, from 0 to 1. */
  val marker: Float

  init {
    val rest = days(dates.roast, dates.ready)
    val peak = days(dates.ready, dates.useSoon)
    val soon = days(dates.useSoon, dates.best)
    val total = rest + peak + soon
    // At least a day, as the best-until day is already past; at most as long as
    // the rest, so an old bag does not squash it.
    val past = if (stage == Stage.PAST) (-toBest).coerceIn(1, maxOf(1, total)) else 0
    segments =
        listOf(
                Segment(Stage.RESTING, rest),
                Segment(Stage.PEAK, peak),
                Segment(Stage.USE_SOON, soon),
                Segment(Stage.PAST, past),
            )
            .filter { it.days > 0 }
    marker =
        if (past > 0) 1f else (days(dates.roast, today).toFloat() / total).coerceIn(0f, 1f)
  }

  private companion object {
    val format: DateTimeFormatter = DateTimeFormatter.ofPattern("MMM d", Locale.US)

    fun label(day: LocalDate): String = format.format(day)

    fun days(from: LocalDate, to: LocalDate) = ChronoUnit.DAYS.between(from, to).toInt()
  }
}
