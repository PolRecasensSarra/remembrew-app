package com.polrecasens.remembrew.widget

import java.time.LocalDate
import java.util.TimeZone
import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetFreshnessTest {
  private val roast = LocalDate.of(2026, 12, 10)

  private fun bag(roast: LocalDate, rest: Long, best: Long) =
      BagDates(roast, roast.plusDays(rest), roast.plusDays(best - 7), roast.plusDays(best))

  /** Rests 7 days, at its best until day 40. */
  private fun on(day: Long, words: WidgetWords = WidgetWords.ENGLISH) =
      WidgetFreshness(bag(roast, 7, 40), roast.plusDays(day), words)

  @Test
  fun `the stage changes on the exact day`() {
    assertEquals(Stage.RESTING, on(6).stage)
    assertEquals(Stage.PEAK, on(7).stage)
    assertEquals(Stage.PEAK, on(32).stage)
    assertEquals(Stage.USE_SOON, on(33).stage)
    assertEquals(Stage.USE_SOON, on(39).stage)
    assertEquals(Stage.PAST, on(40).stage)
  }

  @Test
  fun `resting counts down to the ready day`() {
    assertEquals("Ready in 3 days", on(4).detail)
    assertEquals("Resting · ready in 3 days", on(4).summary)
    assertEquals("Ready tomorrow", on(6).detail)
    assertEquals("Resting · ready tomorrow", on(6).summary)
  }

  @Test
  fun `at its best and use soon count the days left`() {
    assertEquals("28 days left", on(12).detail)
    assertEquals("At its best · day 12", on(12).summary)
    assertEquals("2 days left", on(38).detail)
    assertEquals("Use soon · 2 days left", on(38).summary)
    assertEquals("Last day", on(39).detail)
    assertEquals("Use soon · last day", on(39).summary)
  }

  @Test
  fun `past its best says since when`() {
    assertEquals("Since Jan 19", on(51).detail)
    assertEquals("Past its best · day 51", on(51).summary)
  }

  @Test
  fun `the labels are the two ends of the bar`() {
    assertEquals("Roasted Dec 10", on(12).startLabel)
    assertEquals("Until Jan 19", on(12).endLabel)
    assertEquals("Today", on(40).endLabel)
  }

  private fun said(words: WidgetWords) =
      listOf(4L, 6L, 12L, 38L, 39L, 51L).map { on(it, words) }.flatMap { listOf(it.detail, it.summary) }

  @Test
  fun `in Catalan`() {
    assertEquals(
        listOf(
            "Espera 3 dies",
            "Reposant · a punt d'aquí a 3 dies",
            "A punt demà",
            "Reposant · a punt demà",
            "Queden 28 dies",
            "En el seu punt · dia 12",
            "Queden 2 dies",
            "Gasta'l aviat · queden 2 dies",
            "Últim dia",
            "Gasta'l aviat · últim dia",
            "Des del 19 gen",
            "Ha perdut frescor · dia 51",
        ),
        said(WidgetWords.CATALAN),
    )
    assertEquals("Torrat 10 des", on(12, WidgetWords.CATALAN).startLabel)
    assertEquals("Fins al 19 gen", on(12, WidgetWords.CATALAN).endLabel)
    assertEquals("Avui", on(40, WidgetWords.CATALAN).endLabel)
    val first = WidgetFreshness(bag(LocalDate.of(2026, 11, 22), 7, 40), roast, WidgetWords.CATALAN)
    assertEquals("Fins a l'1 gen", first.endLabel)
  }

  @Test
  fun `in Spanish`() {
    assertEquals(
        listOf(
            "Listo en 3 días",
            "Reposando · listo en 3 días",
            "Listo mañana",
            "Reposando · listo mañana",
            "Quedan 28 días",
            "En su punto · día 12",
            "Quedan 2 días",
            "Gástalo pronto · quedan 2 días",
            "Último día",
            "Gástalo pronto · último día",
            "Desde el 19 ene",
            "Ha perdido frescura · día 51",
        ),
        said(WidgetWords.SPANISH),
    )
    assertEquals("Tostado 10 dic", on(12, WidgetWords.SPANISH).startLabel)
    assertEquals("Hasta el 19 ene", on(12, WidgetWords.SPANISH).endLabel)
    assertEquals("Hoy", on(40, WidgetWords.SPANISH).endLabel)
  }

  @Test
  fun `the bar ends on the best-until day`() {
    assertEquals(
        listOf(Segment(Stage.RESTING, 7), Segment(Stage.PEAK, 26), Segment(Stage.USE_SOON, 7)),
        on(12).segments,
    )
    assertEquals(12 / 40f, on(12).marker, 0.0001f)
  }

  @Test
  fun `once past, the bar ends today`() {
    assertEquals(Segment(Stage.PAST, 1), on(40).segments.last())
    assertEquals(Segment(Stage.PAST, 9), on(49).segments.last())
    assertEquals(1f, on(49).marker, 0f)
    // An old bag does not squash the other parts.
    assertEquals(Segment(Stage.PAST, 40), on(240).segments.last())
  }

  @Test
  fun `ground coffee has no rest`() {
    val ground = WidgetFreshness(bag(roast, 0, 30), roast, WidgetWords.ENGLISH)
    assertEquals(Stage.PEAK, ground.stage)
    assertEquals(Stage.PEAK, ground.segments.first().stage)
    assertEquals(0f, ground.marker, 0f)
  }

  @Test
  fun `a roast date to come leaves the marker at the start`() {
    assertEquals(0f, on(-3).marker, 0f)
    assertEquals("Ready in 10 days", on(-3).detail)
  }

  @Test
  fun `a bag past from its first day`() {
    val odd = WidgetFreshness(BagDates(roast, roast, roast, roast), roast, WidgetWords.ENGLISH)
    assertEquals(listOf(Segment(Stage.PAST, 1)), odd.segments)
    assertEquals(1f, odd.marker, 0f)
  }

  @Test
  fun `clock changes lose no day`() {
    val zone = TimeZone.getDefault()
    TimeZone.setDefault(TimeZone.getTimeZone("Europe/Madrid"))
    try {
      for (start in listOf(LocalDate.of(2027, 3, 26), LocalDate.of(2026, 10, 23))) {
        val f = WidgetFreshness(bag(start, 7, 40), start.plusDays(4), WidgetWords.ENGLISH)
        assertEquals("Ready in 3 days", f.detail)
        assertEquals(4 / 40f, f.marker, 0.0001f)
        assertEquals(40, f.segments.sumOf { it.days })
      }
    } finally {
      TimeZone.setDefault(zone)
    }
  }
}
