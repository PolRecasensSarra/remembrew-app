package com.polrecasens.remembrew.widget

import android.content.Context
import android.content.res.Configuration
import com.polrecasens.remembrew.R
import java.time.LocalDate
import java.util.Locale

/** What the widgets say about how fresh a bag is, the same as the app in each language. */
enum class WidgetWords(
    private val stages: Map<Stage, String>,
    private val months: String,
    private val date: (month: String, day: Int) -> String,
    val readyTomorrow: String,
    val readyIn: (days: Int) -> String,
    /** After "Resting · ". */
    val butReadyTomorrow: String,
    val butReadyIn: (days: Int) -> String,
    val lastDay: String,
    val butLastDay: String,
    val daysLeft: (days: Int) -> String,
    val butDaysLeft: (days: Int) -> String,
    val dayNumber: (day: Int) -> String,
    val since: (date: String) -> String,
    val roasted: (date: String) -> String,
    val until: (date: String) -> String,
    val today: String,
) {
  ENGLISH(
      stages =
          mapOf(
              Stage.RESTING to "Resting",
              Stage.PEAK to "At its best",
              Stage.USE_SOON to "Use soon",
              Stage.PAST to "Past its best",
          ),
      months = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec",
      date = { month, day -> "$month $day" },
      readyTomorrow = "Ready tomorrow",
      readyIn = { "Ready in $it days" },
      butReadyTomorrow = "ready tomorrow",
      butReadyIn = { "ready in $it days" },
      lastDay = "Last day",
      butLastDay = "last day",
      daysLeft = { "$it days left" },
      butDaysLeft = { "$it days left" },
      dayNumber = { "day $it" },
      since = { "Since $it" },
      roasted = { "Roasted $it" },
      until = { "Until $it" },
      today = "Today",
  ),
  CATALAN(
      stages =
          mapOf(
              Stage.RESTING to "Reposant",
              Stage.PEAK to "En el seu punt",
              Stage.USE_SOON to "Gasta'l aviat",
              Stage.PAST to "Ha perdut frescor",
          ),
      months = "gen febr març abr maig juny jul ag set oct nov des",
      date = { month, day -> "$day $month" },
      readyTomorrow = "A punt demà",
      readyIn = { "Espera $it dies" },
      butReadyTomorrow = "a punt demà",
      butReadyIn = { "a punt d'aquí a $it dies" },
      lastDay = "Últim dia",
      butLastDay = "últim dia",
      daysLeft = { "Queden $it dies" },
      butDaysLeft = { "queden $it dies" },
      dayNumber = { "dia $it" },
      since = { "Des ${ofDay(it)}" },
      roasted = { "Torrat $it" },
      until = { "Fins ${toDay(it)}" },
      today = "Avui",
  ),
  SPANISH(
      stages =
          mapOf(
              Stage.RESTING to "Reposando",
              Stage.PEAK to "En su punto",
              Stage.USE_SOON to "Gástalo pronto",
              Stage.PAST to "Ha perdido frescura",
          ),
      months = "ene feb mar abr may jun jul ago sept oct nov dic",
      date = { month, day -> "$day $month" },
      readyTomorrow = "Listo mañana",
      readyIn = { "Listo en $it días" },
      butReadyTomorrow = "listo mañana",
      butReadyIn = { "listo en $it días" },
      lastDay = "Último día",
      butLastDay = "último día",
      daysLeft = { "Quedan $it días" },
      butDaysLeft = { "quedan $it días" },
      dayNumber = { "día $it" },
      since = { "Desde el $it" },
      roasted = { "Tostado $it" },
      until = { "Hasta el $it" },
      today = "Hoy",
  );

  fun stage(stage: Stage): String = stages.getValue(stage)

  fun date(day: LocalDate): String = date(months.split(" ")[day.monthValue - 1], day.dayOfMonth)

  companion object {
    /** Those of the language that the texts of [context] are in. */
    fun of(context: Context) =
        when (context.getString(R.string.widget_language)) {
          "ca" -> CATALAN
          "es" -> SPANISH
          else -> ENGLISH
        }
  }
}

// In Catalan the article changes before "1" and "11".
private fun elides(date: String) = date.startsWith("1 ") || date.startsWith("11 ")

private fun ofDay(date: String) = if (elides(date)) "de l'$date" else "del $date"

private fun toDay(date: String) = if (elides(date)) "a l'$date" else "al $date"

/** With the texts in [language], or in that of the phone without one. */
fun Context.inLanguage(language: String?): Context {
  if (language == null) return this
  val configuration = Configuration(resources.configuration)
  configuration.setLocale(Locale.forLanguageTag(language))
  return createConfigurationContext(configuration)
}
