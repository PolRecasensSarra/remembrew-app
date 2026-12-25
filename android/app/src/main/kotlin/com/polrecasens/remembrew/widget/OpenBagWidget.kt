package com.polrecasens.remembrew.widget

import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.TypedValue
import android.widget.RemoteViews
import androidx.core.widget.RemoteViewsCompat
import com.polrecasens.remembrew.R
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** How fresh the open bags are, one page each. */
class OpenBagWidget : BaseWidget() {
  override fun views(
      context: Context,
      data: WidgetData,
      size: WidgetSize,
      images: WidgetImages,
      appWidgetId: Int,
  ): RemoteViews {
    val bags = data.openBags
    if (bags.isEmpty()) return empty(context, R.string.widget_open_bag_none)
    // Before Android 12 the pages do not fit the widget: only the last opened.
    if (bags.size == 1 || Build.VERSION.SDK_INT < 31) {
      val views = RemoteViews(context.packageName, R.layout.widget_frame)
      val page = page(context, bags.first(), size, images)
      page.setOnClickPendingIntent(R.id.page, open(context, route(bags.first())))
      // The frame has the same colour, and round corners also before Android 12.
      page.setInt(R.id.page, "setBackgroundResource", 0)
      views.removeAllViews(android.R.id.background)
      views.addView(android.R.id.background, page)
      return views
    }

    val views = RemoteViews(context.packageName, R.layout.widget_open_bag_pages)
    val dp = TypedValue.COMPLEX_UNIT_DIP
    // The front card of a StackView takes 90 % of it, at the bottom left, with a
    // 4 dp frame: this big, that card is the widget (and half a dp more on each
    // side, for the rounding) and the ones behind stay outside.
    val height = (size.h + 9.2f) / 0.9f
    views.setViewLayoutWidth(R.id.pages, (size.w + 9.2f) / 0.9f, dp)
    views.setViewLayoutHeight(R.id.pages, height, dp)
    views.setViewLayoutMargin(R.id.pages, RemoteViews.MARGIN_LEFT, -4.6f, dp)
    views.setViewLayoutMargin(R.id.pages, RemoteViews.MARGIN_TOP, size.h + 4.6f - height, dp)
    val items = RemoteViewsCompat.RemoteCollectionItems.Builder()
    items.setHasStableIds(true).setViewTypeCount(1)
    // Swiping up goes back one card in a StackView. It loops, so with the rest
    // backwards after the first one, up is the next bag and down the previous.
    for (i in listOf(0) + (bags.size - 1 downTo 1)) {
      val bag = bags[i]
      val page = page(context, bag, size, images)
      dots(context, page, i, bags.size)
      page.setOnClickFillInIntent(R.id.page, Intent().setData(uri(route(bag))))
      // A StackView lets its cards be smaller than it: this one never is.
      val card = RemoteViews(context.packageName, R.layout.widget_open_bag_page)
      card.setViewLayoutWidth(R.id.frame, size.w + 1, dp)
      card.setViewLayoutHeight(R.id.frame, size.h + 1, dp)
      card.removeAllViews(R.id.frame)
      card.addView(R.id.frame, page)
      items.addItem(bag.id, card)
    }
    RemoteViewsCompat.setRemoteAdapter(context, views, appWidgetId, R.id.pages, items.build())
    views.setDisplayedChild(R.id.pages, 0)
    views.setPendingIntentTemplate(R.id.pages, openTemplate(context))
    return views
  }

  private fun route(bag: WidgetBag) = "/coffee/${bag.coffeeId}"

  private fun page(
      context: Context,
      bag: WidgetBag,
      size: WidgetSize,
      images: WidgetImages,
  ): RemoteViews {
    val large = size.w >= 270
    val page =
        RemoteViews(
            context.packageName,
            if (large) R.layout.widget_open_bag_large else R.layout.widget_open_bag_small,
        )
    // From Android 12 the frame cuts the corners of the photo.
    val r = if (Build.VERSION.SDK_INT < 31) 16f else 0f
    val barWidth: Float
    if (large) {
      val w = min(150f, max(110f, size.w - 214))
      barWidth = size.w - w - 32
      page.setImageViewBitmap(R.id.photo, images.photo(bag, w, size.h, Corners(r, 0f, 0f, r)))
      page.photoBackground(R.id.photo, bag, R.drawable.widget_photo_empty_start)
      page.photoTint(context, R.id.photo, bag)
    } else {
      barWidth = size.w - 32
      val h = max(40f, size.h - 86)
      page.setImageViewBitmap(R.id.photo, images.photo(bag, size.w, h, Corners(r, r, 0f, 0f)))
      page.photoBackground(R.id.photo, bag, R.drawable.widget_photo_empty_top)
      page.photoTint(context, R.id.photo, bag)
    }

    page.text(context, R.id.name, bag.name, if (large) 15f else 13f)
    if (large) {
      page.show(R.id.roaster, bag.roaster != null && size.h >= 165)
      page.text(context, R.id.roaster, bag.roaster ?: "", 13f)
    }

    val freshness = bag.dates?.let { WidgetFreshness(it, today(), WidgetWords.of(context)) }
    val known = freshness != null
    page.show(R.id.status_row, known)
    page.show(R.id.add_date, !known)
    page.show(R.id.segments, known)
    page.show(R.id.marker, known)
    page.show(R.id.bar_empty, !known)
    if (large) {
      page.show(R.id.detail, known)
      page.show(R.id.labels, known)
    }
    val addDate = context.getString(R.string.widget_add_roast_date)
    if (freshness == null) {
      val addSize = fitted(context, addDate, if (large) 17f else 16f, barWidth - 1)
      page.text(context, R.id.add_date, addDate, addSize)
      page.setContentDescription(R.id.page, "${bag.name}, $addDate")
      return page
    }
    page.dot(R.id.status_dot, freshness.stage.color)
    val statusSize =
        fitted(context, freshness.label, if (large) 21f else 18f, barWidth - 19, bold = true)
    page.text(context, R.id.status, freshness.label, statusSize)
    page.setImageViewBitmap(R.id.segments, images.bar(freshness, barWidth))
    val density = context.resources.displayMetrics.density
    val x = ((barWidth - 4) * freshness.marker * density).roundToInt()
    page.setViewPadding(R.id.marker, x, 0, 0, 0)
    if (large) {
      page.text(context, R.id.detail, freshness.detail, 14f)
      val labels = freshness.startLabel + freshness.endLabel
      val labelSize = fitted(context, labels, 12f, barWidth - 8)
      page.text(context, R.id.start_label, freshness.startLabel, labelSize)
      page.text(context, R.id.end_label, freshness.endLabel, labelSize)
    }
    page.setContentDescription(
        R.id.page,
        "${bag.name}, ${freshness.label}, ${freshness.detail}",
    )
    return page
  }

  private fun dots(context: Context, page: RemoteViews, at: Int, count: Int) {
    page.removeAllViews(R.id.dots)
    for (i in 0 until count) {
      if (i > 0) page.addView(R.id.dots, RemoteViews(context.packageName, R.layout.widget_dot_gap))
      val dot = if (i == at) R.layout.widget_dot_on else R.layout.widget_dot_off
      page.addView(R.id.dots, RemoteViews(context.packageName, dot))
    }
  }
}
