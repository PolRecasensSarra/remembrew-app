package com.polrecasens.remembrew.widget

import android.content.Context
import android.graphics.Color
import es.antonborri.home_widget.HomeWidgetPlugin
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject

/** One bag of coffee, as the app wrote it (see `widget_data.dart`). */
data class WidgetBag(
    /** Its place in the list: two bags of the same coffee are two. */
    val id: Long,
    val coffeeId: Long,
    val name: String,
    val roaster: String?,
    val photo: String?,
    val ownPhoto: Boolean,
    val roastColor: Int?,
    val ground: Boolean,
    /** Null without a roast date. */
    val dates: BagDates?,
    /** Only for At home: whether it is open. */
    val open: Boolean,
)

/** What the widgets show. */
data class WidgetData(
    val openBags: List<WidgetBag>,
    val atHome: List<WidgetBag>,
    /** Country code to its number of coffees. */
    val origins: Map<String, Int>,
    /** The one chosen in the app; null to follow the phone. */
    val language: String?,
) {
  companion object {
    /** Null when nobody is signed in, or before the app has written anything. */
    fun read(context: Context): WidgetData? {
      val json = HomeWidgetPlugin.getData(context).getString("widgets", null) ?: return null
      return try {
        parse(JSONObject(json))
      } catch (_: Exception) {
        null
      }
    }

    private fun parse(json: JSONObject) =
        WidgetData(
            openBags = bags(json.getJSONArray("openBags")),
            atHome = bags(json.getJSONArray("atHome")),
            origins = counts(json.optJSONObject("origins") ?: JSONObject()),
            language = if (json.isNull("language")) null else json.getString("language"),
        )

    private fun counts(json: JSONObject) = json.keys().asSequence().associateWith(json::getInt)

    private fun bags(list: JSONArray) = List(list.length()) { bag(it.toLong(), list.getJSONObject(it)) }

    private fun bag(id: Long, json: JSONObject): WidgetBag {
      fun text(key: String) = if (json.isNull(key)) null else json.getString(key)
      fun day(key: String) = text(key)?.let(LocalDate::parse)
      return WidgetBag(
          id = id,
          coffeeId = json.getLong("coffeeId"),
          name = json.getString("name"),
          roaster = text("roaster"),
          photo = text("photo"),
          ownPhoto = json.getBoolean("ownPhoto"),
          roastColor = text("roastColor")?.let(Color::parseColor),
          ground = json.getBoolean("ground"),
          dates =
              day("roast")?.let { BagDates(it, day("ready")!!, day("useSoon")!!, day("best")!!) },
          open = json.optBoolean("open"),
      )
    }
  }
}
