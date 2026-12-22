package com.polrecasens.remembrew.widget

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.widget.RemoteViews
import androidx.core.graphics.PathParser
import com.polrecasens.remembrew.R
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import org.json.JSONObject

/** The countries of the coffees, painted like the map of Stats. */
class OriginsMapWidget : BaseWidget() {
  override fun views(
      context: Context,
      data: WidgetData,
      size: WidgetSize,
      images: WidgetImages,
      appWidgetId: Int,
  ): RemoteViews {
    val views = RemoteViews(context.packageName, R.layout.widget_origins_map)
    // As wide as the widget; less only where it would be cut at the bottom.
    val width = min(size.w - 20, (size.h - 14) * WIDTH / HEIGHT)
    val (off, on) = map(context, data.origins, width)
    views.setImageViewBitmap(R.id.map_off, off)
    views.setImageViewBitmap(R.id.map_on, on)
    val count = data.origins.size
    val label =
        context.getString(if (count == 1) R.string.widget_origin else R.string.widget_origins)
    views.text(context, R.id.count, "$count", 34f)
    views.text(context, R.id.label, label, 14f)
    views.setContentDescription(android.R.id.background, "$count $label")
    views.setOnClickPendingIntent(android.R.id.background, open(context, "/you/stats"))
    return views
  }

  /**
   * The countries without coffees and those with, the more the stronger: both white, so each
   * takes its colour in the layout, light or dark.
   */
  private fun map(context: Context, origins: Map<String, Int>, width: Float): Pair<Bitmap, Bitmap> {
    val scale = min(context.resources.displayMetrics.density, 3f)
    val w = max(1, (width * scale).roundToInt())
    val h = max(1, (width * HEIGHT / WIDTH * scale).roundToInt())
    fun layer() =
        Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).apply {
          density = (scale * 160).roundToInt()
        }
    val off = layer()
    val on = layer()
    fun canvas(layer: Bitmap) = Canvas(layer).apply { scale(w / WIDTH, h / HEIGHT) }
    val offCanvas = canvas(off)
    val onCanvas = canvas(on)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    val most = origins.values.maxOrNull() ?: 1

    val json = context.assets.open(FILE).bufferedReader().use { JSONObject(it.readText()) }
    val countries = json.getJSONObject("countries")
    for (code in countries.keys()) {
      val path = PathParser.createPathFromPathData(countries.getString(code))
      val coffees = origins[code] ?: 0
      paint.color = Color.WHITE
      if (coffees > 0) paint.alpha = (255 * (0.45f + 0.55f * coffees / most)).roundToInt()
      (if (coffees > 0) onCanvas else offCanvas).drawPath(path, paint)
    }
    paint.color = Color.WHITE
    val unnamed = json.getJSONArray("unnamed")
    for (i in 0 until unnamed.length()) {
      offCanvas.drawPath(PathParser.createPathFromPathData(unnamed.getString(i)), paint)
    }
    return off to on
  }

  private companion object {
    /** The map of Stats, already projected to this size. */
    const val FILE = "flutter_assets/assets/stats/world_map.json"
    const val WIDTH = 1000f
    const val HEIGHT = 429.9f
  }
}
