package com.polrecasens.remembrew.widget

import android.app.ActivityOptions
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import com.polrecasens.remembrew.MainActivity
import com.polrecasens.remembrew.R
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.time.LocalDate
import kotlin.math.max
import kotlin.math.min

/** What a widget has to be drawn, in dp. */
data class WidgetSize(val w: Float, val h: Float)

/** What every widget does the same: its size, its frame and its daily refresh. */
abstract class BaseWidget : HomeWidgetProvider() {
  /** The widget with [data], for a frame of [size]. */
  protected abstract fun views(
      context: Context,
      data: WidgetData,
      size: WidgetSize,
      images: WidgetImages,
      appWidgetId: Int,
  ): RemoteViews

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    for (id in appWidgetIds) draw(context, appWidgetManager, id)
    WidgetRefresh.schedule(context)
  }

  override fun onAppWidgetOptionsChanged(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetId: Int,
      newOptions: Bundle,
  ) = draw(context, appWidgetManager, appWidgetId)

  override fun onDisabled(context: Context) = WidgetRefresh.cancelIfUnused(context)

  private fun draw(context: Context, manager: AppWidgetManager, id: Int) {
    try {
      manager.updateAppWidget(id, both(context, manager.getAppWidgetOptions(id), id))
    } catch (e: Exception) {
      // The old drawing is better than a widget that says it cannot load.
      Log.w("RemembrewWidget", "Not drawn: ${javaClass.simpleName}", e)
    }
  }

  /** The widget upright and on its side: the launcher takes the one it needs. */
  private fun both(system: Context, options: Bundle, id: Int): RemoteViews {
    val data = WidgetData.read(system) ?: return empty(system, null)
    val context = system.inLanguage(data.language)
    val images = WidgetImages(context)
    fun of(w: String, h: String): WidgetSize? {
      val width = options.getInt(w)
      val height = options.getInt(h)
      return if (width > 0 && height > 0) WidgetSize(width.toFloat(), height.toFloat()) else null
    }
    val portrait =
        of(
            AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH,
            AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,
        ) ?: WidgetSize(364f, 184f)
    val landscape =
        of(
            AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,
            AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,
        ) ?: portrait
    val upright = views(context, data, portrait, images, id)
    if (landscape == portrait) return upright
    return RemoteViews(views(context, data, landscape, images, id), upright)
  }

  companion object {
    fun today(): LocalDate = LocalDate.now()

    /** The bean with [text] under it, or alone. Tapping it opens the app. */
    fun empty(context: Context, text: Int?): RemoteViews {
      val views = RemoteViews(context.packageName, R.layout.widget_empty)
      if (text != null) {
        views.setViewVisibility(R.id.empty_text, View.VISIBLE)
        views.text(context, R.id.empty_text, context.getString(text), 15f)
      }
      views.setOnClickPendingIntent(android.R.id.background, open(context))
      return views
    }

    fun uri(route: String): Uri = Uri.parse("remembrew://widget$route")

    /** Opens the app at [route]; at "/", just as it was. */
    fun open(context: Context, route: String = "/"): PendingIntent =
        HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, uri(route))

    /**
     * The same for the items of a list, which fill in their own route: like
     * `HomeWidgetLaunchIntent.getActivity`, but mutable and without one.
     */
    fun openTemplate(context: Context): PendingIntent {
      val intent = Intent(context, MainActivity::class.java)
      intent.action = HomeWidgetLaunchIntent.HOME_WIDGET_LAUNCH_ACTION
      var flags = PendingIntent.FLAG_UPDATE_CURRENT
      if (Build.VERSION.SDK_INT >= 31) flags = flags or PendingIntent.FLAG_MUTABLE
      if (Build.VERSION.SDK_INT < 34) return PendingIntent.getActivity(context, 1, intent, flags)
      val allowed = ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED
      val options = ActivityOptions.makeBasic()
      if (Build.VERSION.SDK_INT >= 35) {
        options.setPendingIntentCreatorBackgroundActivityStartMode(allowed)
      } else {
        options.pendingIntentBackgroundActivityStartMode = allowed
      }
      return PendingIntent.getActivity(context, 1, intent, flags, options.toBundle())
    }
  }
}

/** [value] at [size] dp, growing with the letter size of the system up to 15 %. */
fun RemoteViews.text(context: Context, id: Int, value: CharSequence, size: Float) {
  val resources = context.resources
  val scale = min(resources.configuration.fontScale, 1.15f)
  setTextViewText(id, value)
  setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_PX, size * resources.displayMetrics.density * scale)
}

/**
 * [size], or less when [value] does not fit in [width] dp: a word in one language can be much
 * longer in another. Never under [least], where it is cut instead.
 */
fun fitted(
    context: Context,
    value: String,
    size: Float,
    width: Float,
    bold: Boolean = false,
    least: Float = 10f,
): Float {
  val paint = Paint()
  paint.typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
  // Measured big, as small sizes are rounded.
  paint.textSize = 100f
  val scale = min(context.resources.configuration.fontScale, 1.15f)
  val needed = paint.measureText(value) / 100 * size * scale
  return if (needed <= width) size else max(least, size * width / needed)
}

fun RemoteViews.show(id: Int, visible: Boolean) =
    setViewVisibility(id, if (visible) View.VISIBLE else View.GONE)

/** Only a bag without photo or roast needs something behind its drawing. */
fun RemoteViews.photoBackground(id: Int, bag: WidgetBag, drawable: Int) =
    setInt(id, "setBackgroundResource", if (bag.roastColor == null) drawable else 0)

/**
 * The colour of the drawing of a bag without photo or roast. From Android 12 it follows the mode of
 * the system, like what is behind it. Anything else keeps its own colours.
 */
fun RemoteViews.photoTint(context: Context, id: Int, bag: WidgetBag) {
  when {
    bag.photo != null || bag.roastColor != null -> setInt(id, "setColorFilter", Color.TRANSPARENT)
    Build.VERSION.SDK_INT >= 31 -> setColor(id, "setColorFilter", R.color.widget_bean)
    else -> setInt(id, "setColorFilter", context.getColor(R.color.widget_bean))
  }
}

/** The dot of a stage. */
fun RemoteViews.dot(id: Int, color: Int) = setInt(id, "setColorFilter", color)
