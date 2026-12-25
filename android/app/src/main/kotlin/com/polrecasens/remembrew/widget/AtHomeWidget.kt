package com.polrecasens.remembrew.widget

import android.content.Context
import android.content.Intent
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import androidx.core.widget.RemoteViewsCompat
import com.polrecasens.remembrew.R

/** The bags at home: three side by side, or all of them in a list when it is tall. */
class AtHomeWidget : BaseWidget() {
  override fun views(
      context: Context,
      data: WidgetData,
      size: WidgetSize,
      images: WidgetImages,
      appWidgetId: Int,
  ): RemoteViews =
      when {
        size.h >= 230 -> tall(context, data.atHome, images, appWidgetId)
        data.atHome.isEmpty() -> empty(context, R.string.widget_at_home_none)
        else -> low(context, data.atHome, size, images)
      }

  private fun low(
      context: Context,
      bags: List<WidgetBag>,
      size: WidgetSize,
      images: WidgetImages,
  ): RemoteViews {
    val content = RemoteViews(context.packageName, R.layout.widget_at_home_low)
    content.removeAllViews(R.id.slots)
    val w = (size.w - 40) / 3
    for (i in 0 until 3) {
      val slot = RemoteViews(context.packageName, R.layout.widget_at_home_slot)
      val bag = bags.getOrNull(i)
      // An empty slot keeps its place, so the others do not grow.
      if (bag == null) {
        slot.setViewVisibility(R.id.page, View.INVISIBLE)
        content.addView(R.id.slots, slot)
        continue
      }
      slot.setImageViewBitmap(R.id.photo, images.photo(bag, w, size.h - 68, Corners(14f), cover = true))
      slot.photoBackground(R.id.photo, bag, R.drawable.widget_photo_empty_14)
      slot.photoTint(context, R.id.photo, bag)
      slot.text(context, R.id.name, bag.name, 14f)
      val freshness = bag.freshness(context)
      val status =
          when {
            freshness == null -> context.getString(bag.state())
            bag.open -> freshness.label
            freshness.stage == Stage.RESTING -> freshness.ready
            else -> context.getString(R.string.widget_unopened)
          }
      slot.dot(R.id.status_dot, freshness?.stage?.color ?: NO_DATE_COLOR)
      slot.text(context, R.id.status, status, fitted(context, status, 12f, w - 15))
      slot.setContentDescription(R.id.page, "${bag.name}, $status")
      slot.setOnClickPendingIntent(R.id.page, open(context, "/coffee/${bag.coffeeId}"))
      content.addView(R.id.slots, slot)
    }
    return framed(context, content)
  }

  private fun tall(
      context: Context,
      bags: List<WidgetBag>,
      images: WidgetImages,
      appWidgetId: Int,
  ): RemoteViews {
    val content = RemoteViews(context.packageName, R.layout.widget_at_home_tall)
    content.text(context, R.id.title, context.getString(R.string.widget_at_home), 18f)
    content.setOnClickPendingIntent(android.R.id.background, open(context))
    content.setContentDescription(R.id.scan, context.getString(R.string.widget_scan))
    content.setOnClickPendingIntent(R.id.scan, open(context, "/scan"))
    content.show(R.id.list, bags.isNotEmpty())
    content.show(R.id.empty, bags.isEmpty())
    if (bags.isEmpty()) {
      content.text(context, R.id.empty_text, context.getString(R.string.widget_at_home_none), 15f)
      return content
    }
    val items = RemoteViewsCompat.RemoteCollectionItems.Builder()
    items.setHasStableIds(true).setViewTypeCount(2)
    for ((g, open) in listOf(true, false).withIndex()) {
      val group = bags.filter { it.open == open }
      if (group.isEmpty()) continue
      items.addItem(-1L - g, title(context, if (open) R.string.widget_open_bags else R.string.widget_unopened))
      for (bag in group) {
        // A coffee can be in both groups.
        items.addItem(bag.coffeeId * 2 + g, row(context, bag, images))
      }
    }
    RemoteViewsCompat.setRemoteAdapter(context, content, appWidgetId, R.id.list, items.build())
    content.setPendingIntentTemplate(R.id.list, openTemplate(context))
    return content
  }

  private fun title(context: Context, text: Int): RemoteViews {
    val title = RemoteViews(context.packageName, R.layout.widget_at_home_title)
    title.text(context, R.id.title, context.getString(text), 13f)
    title.setOnClickFillInIntent(R.id.page, Intent().setData(uri("/")))
    return title
  }

  private fun row(context: Context, bag: WidgetBag, images: WidgetImages): RemoteViews {
    val row = RemoteViews(context.packageName, R.layout.widget_at_home_row)
    val photo = images.photo(bag, 56f, 56f, Corners(12f), cover = true)
    if (Build.VERSION.SDK_INT >= 31) {
      row.setImageViewBitmap(R.id.photo, photo)
    } else {
      row.setImageViewIcon(R.id.photo, images.compressed(photo))
    }
    row.photoBackground(R.id.photo, bag, R.drawable.widget_photo_empty_12)
    row.photoTint(context, R.id.photo, bag)
    row.text(context, R.id.name, bag.name, 15f)
    row.show(R.id.roaster, bag.roaster != null)
    row.text(context, R.id.roaster, bag.roaster ?: "", 13f)
    val freshness = bag.freshness(context)
    row.show(R.id.status_row, freshness != null)
    if (freshness != null) {
      row.dot(R.id.status_dot, freshness.stage.color)
      row.text(context, R.id.status, freshness.summary, 13f)
    }
    row.setContentDescription(
        R.id.page,
        "${bag.name}, ${freshness?.summary ?: context.getString(bag.state())}",
    )
    row.setOnClickFillInIntent(R.id.page, Intent().setData(uri("/coffee/${bag.coffeeId}")))
    return row
  }

  private fun framed(context: Context, content: RemoteViews): RemoteViews {
    val views = RemoteViews(context.packageName, R.layout.widget_frame)
    views.removeAllViews(android.R.id.background)
    views.addView(android.R.id.background, content)
    views.setOnClickPendingIntent(android.R.id.background, open(context))
    return views
  }

  private fun WidgetBag.freshness(context: Context) =
      dates?.let { WidgetFreshness(it, today(), WidgetWords.of(context)) }

  private fun WidgetBag.state() = if (open) R.string.widget_open else R.string.widget_unopened
}
