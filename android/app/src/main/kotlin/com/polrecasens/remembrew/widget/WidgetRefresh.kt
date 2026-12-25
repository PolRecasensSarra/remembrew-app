package com.polrecasens.remembrew.widget

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import java.time.LocalDate
import java.time.ZoneId

/** Draws the widgets again every day, as the days left change with the date. */
object WidgetRefresh {
  private val widgets = 
      listOf(OpenBagWidget::class.java, AtHomeWidget::class.java, OriginsMapWidget::class.java)

  /** One alarm for 00:01 tomorrow. It does not wake the phone up. */
  fun schedule(context: Context) {
    val at = LocalDate.now().plusDays(1).atTime(0, 1).atZone(ZoneId.systemDefault())
    alarms(context).set(AlarmManager.RTC, at.toInstant().toEpochMilli(), intent(context))
  }

  fun cancelIfUnused(context: Context) {
    if (widgets.all { ids(context, it).isEmpty() }) alarms(context).cancel(intent(context))
  }

  /** Draws every widget; each one schedules the next day. */
  fun drawAll(context: Context) {
    for (widget in widgets) {
      val ids = ids(context, widget)
      if (ids.isEmpty()) continue
      context.sendBroadcast(
          Intent(context, widget)
              .setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
              .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
      )
    }
  }

  private fun ids(context: Context, widget: Class<*>): IntArray =
      AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, widget))

  private fun alarms(context: Context) = context.getSystemService(AlarmManager::class.java)

  private fun intent(context: Context): PendingIntent =
      PendingIntent.getBroadcast(
          context,
          0,
          Intent(context, WidgetRefreshReceiver::class.java),
          PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
      )
}

/** Midnight, or the clock, the time zone or the language of the phone changed. */
class WidgetRefreshReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) = WidgetRefresh.drawAll(context)
}
