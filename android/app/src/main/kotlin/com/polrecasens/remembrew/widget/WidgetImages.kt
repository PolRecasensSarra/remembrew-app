package com.polrecasens.remembrew.widget

import android.content.Context
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.Icon
import android.os.Build
import com.polrecasens.remembrew.R
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ShortBuffer
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Rounded corners in dp, clockwise from the top left. */
data class Corners(val tl: Float, val tr: Float, val br: Float, val bl: Float) {
  constructor(all: Float) : this(all, all, all, all)

  val none
    get() = tl == 0f && tr == 0f && br == 0f && bl == 0f
}

/** The bitmaps of the widgets, drawn at the exact size they are shown. */
class WidgetImages(private val context: Context) {
  /** More pixels than this are not worth their memory. */
  private val scale = min(context.resources.displayMetrics.density, 3f)
  private val cache = HashMap<Any, Bitmap>()

  private fun px(dp: Float) = max(1, (dp * scale).roundToInt())

  private fun bitmap(w: Int, h: Int, config: Bitmap.Config): Bitmap =
      Bitmap.createBitmap(w, h, config).apply { density = (scale * 160).roundToInt() }

  /**
   * The photo of [bag], or its drawing, for a frame of [w] x [h] dp. Without a roast it is
   * transparent and goes over `widget_photo_empty`. With [cover] the photo always fills the frame.
   */
  fun photo(
      bag: WidgetBag,
      w: Float,
      h: Float,
      corners: Corners,
      cover: Boolean = false,
  ): Bitmap =
      cache.getOrPut(
          listOf(bag.photo, bag.ownPhoto, bag.roastColor, bag.ground, w, h, corners, cover)
      ) {
        val width = px(w)
        val height = px(h)
        val photo = bag.photo?.let { decode(it, width, height) }
        val seeThrough = photo == null && bag.roastColor == null
        val out = bitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        if (photo == null) {
          drawing(canvas, bag)
        } else {
          val a = photo.width.toFloat() / photo.height
          val whole = !cover && !bag.ownPhoto && a >= 0.8f && w / h > 1.2f
          if (whole) wholeBag(canvas, photo) else fill(canvas, photo)
          // The warm tint of the photos of the app.
          canvas.drawColor(TINT, PorterDuff.Mode.MULTIPLY)
        }
        when {
          !corners.none -> rounded(out, corners)
          seeThrough -> out
          else -> light(out)
        }
      }

  /**
   * The same with half the memory. The rounding is spread over blocks of 8 x 8 pixels, so that the
   * colour of a plain background stays the same: Android's own dithering turns it pink or green.
   */
  private fun light(source: Bitmap): Bitmap {
    val w = source.width
    val pixels = IntArray(w * source.height)
    source.getPixels(pixels, 0, w, 0, 0, w, source.height)
    val out = ShortArray(pixels.size)
    for (i in pixels.indices) {
      val x = i % w
      val y = i / w
      var step = 0
      for (bit in 0..2) {
        val a = (x shr bit) and 1
        val b = (y shr bit) and 1
        step = (step shl 2) or ((a xor b) shl 1) or b
      }
      val add = (2 * step + 1) * 255 / 128
      val c = pixels[i]
      val red = (Color.red(c) * 31 + add) / 255
      val green = (Color.green(c) * 63 + add) / 255
      val blue = (Color.blue(c) * 31 + add) / 255
      out[i] = ((red shl 11) or (green shl 5) or blue).toShort()
    }
    return bitmap(w, source.height, Bitmap.Config.RGB_565).apply {
      copyPixelsFromBuffer(ShortBuffer.wrap(out))
    }
  }

  /**
   * [photo] in few enough bytes for a list before Android 12: those are stored on disk, where a
   * bitmap, or anything over 16 kB, cannot go.
   */
  @Suppress("DEPRECATION") // The other WebP formats are only for Android 11 or later.
  fun compressed(photo: Bitmap): Icon {
    val out = ByteArrayOutputStream()
    var quality = 90
    do {
      out.reset()
      photo.compress(Bitmap.CompressFormat.WEBP, quality, out)
      quality -= 15
    } while (out.size() > 15_000 && quality > 0)
    return Icon.createWithData(out.toByteArray(), 0, out.size())
  }

  private fun decode(path: String, w: Int, h: Int): Bitmap? =
      try {
        if (Build.VERSION.SDK_INT >= 28) {
          ImageDecoder.decodeBitmap(ImageDecoder.createSource(File(path))) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.setTargetSampleSize(sample(info.size.width, info.size.height, w, h))
          }
        } else {
          val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
          BitmapFactory.decodeFile(path, options)
          options.inSampleSize = sample(options.outWidth, options.outHeight, w, h)
          options.inJustDecodeBounds = false
          BitmapFactory.decodeFile(path, options)
        }
      } catch (_: Exception) {
        null
      }

  /** The most a photo can be reduced and still fill a frame of [w] x [h]. */
  private fun sample(width: Int, height: Int, w: Int, h: Int): Int {
    var sample = 1
    while (width / (sample * 2) >= w && height / (sample * 2) >= h) sample *= 2
    return sample
  }

  /** Covers the frame, centred. Tall photos a bit more, to lose their white edge. */
  private fun fill(canvas: Canvas, photo: Bitmap) {
    var zoom = max(canvas.width.toFloat() / photo.width, canvas.height.toFloat() / photo.height)
    if (photo.width.toFloat() / photo.height < 0.7f) zoom *= 1.08f
    val matrix = Matrix()
    matrix.setScale(zoom, zoom)
    matrix.postTranslate(
        (canvas.width - photo.width * zoom) / 2,
        (canvas.height - photo.height * zoom) / 2,
    )
    canvas.drawBitmap(photo, matrix, SMOOTH)
  }

  /**
   * A studio photo in a wide frame: the whole bag, with the plain background of its sides
   * stretched to the edges.
   */
  private fun wholeBag(canvas: Canvas, photo: Bitmap) {
    val height = canvas.height
    val full = height * 1.12f
    val width = (full * photo.width / photo.height).roundToInt()
    val zoom = full / photo.height
    val part = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val matrix = Matrix()
    matrix.setScale(width.toFloat() / photo.width, zoom)
    matrix.postTranslate(0f, -(full - height) * 2 / 5)
    Canvas(part).drawBitmap(photo, matrix, SMOOTH)

    val left = Math.floorDiv(canvas.width - width, 2)
    canvas.drawBitmap(part, left.toFloat(), 0f, null)
    if (left <= 0) return
    val strip = px(2.25f)
    val fade = min(px(7f), width)
    side(canvas, edge(part, 0, strip), 0, left, left, fade, 1)
    side(canvas, edge(part, width - strip, strip), left + width, canvas.width, left + width - 1, fade, -1)
  }

  /** Fills from [from] to [to] with [column], and melts the [fade] pixels of photo next to it. */
  private fun side(
      canvas: Canvas,
      column: IntArray,
      from: Int,
      to: Int,
      seam: Int,
      fade: Int,
      step: Int,
  ) {
    val line = Bitmap.createBitmap(column, 1, column.size, Bitmap.Config.ARGB_8888)
    val height = column.size.toFloat()
    canvas.drawBitmap(line, null, RectF(from.toFloat(), 0f, to.toFloat(), height), null)
    val paint = Paint()
    for (i in 0 until fade) {
      paint.alpha = (255 * (1 - i.toFloat() / fade)).roundToInt()
      val x = (seam + i * step).toFloat()
      canvas.drawBitmap(line, null, RectF(x, 0f, x + 1, height), paint)
    }
  }

  /** The [width] columns from [x], averaged in 24 bands and smoothed back to full height. */
  private fun edge(part: Bitmap, x: Int, width: Int): IntArray {
    val height = part.height
    val pixels = IntArray(width * height)
    part.getPixels(pixels, 0, width, x, 0, width, height)
    val bands = Array(BANDS) { FloatArray(3) }
    for ((b, band) in bands.withIndex()) {
      val top = b * height / BANDS
      val bottom = max(top + 1, (b + 1) * height / BANDS)
      for (i in top * width until bottom * width) {
        band[0] += Color.red(pixels[i]).toFloat()
        band[1] += Color.green(pixels[i]).toFloat()
        band[2] += Color.blue(pixels[i]).toFloat()
      }
      for (c in 0..2) band[c] /= ((bottom - top) * width).toFloat()
    }
    return IntArray(height) { y ->
      val at = (y + 0.5f) / height * BANDS - 0.5f
      val first = floor(at).toInt() - 1
      val rgb = FloatArray(3)
      var sum = 0f
      for (b in first..first + 3) {
        if (b !in 0 until BANDS) continue
        val weight = cubic(abs(at - b))
        sum += weight
        for (c in 0..2) rgb[c] += bands[b][c] * weight
      }
      fun channel(c: Int) = (rgb[c] / sum).roundToInt().coerceIn(0, 255)
      Color.rgb(channel(0), channel(1), channel(2))
    }
  }

  private fun cubic(x: Float) =
      when {
        x < 1 -> (1.5f * x - 2.5f) * x * x + 1
        x < 2 -> ((-0.5f * x + 2.5f) * x - 4) * x + 2
        else -> 0f
      }

  /** What stands for a bag without a photo: its roast and what is inside. */
  private fun drawing(canvas: Canvas, bag: WidgetBag) {
    val w = canvas.width.toFloat()
    val h = canvas.height.toFloat()
    bag.roastColor?.let { color ->
      val half = (w + h) / 4
      val paint = Paint(Paint.DITHER_FLAG)
      paint.shader =
          LinearGradient(
              w / 2 - half,
              h / 2 - half,
              w / 2 + half,
              h / 2 + half,
              onWhite(color, 0.75f),
              color,
              Shader.TileMode.CLAMP,
          )
      canvas.drawRect(0f, 0f, w, h, paint)
    }
    val id = if (bag.ground) R.drawable.widget_ic_ground else R.drawable.widget_ic_bean
    val icon = context.getDrawable(id)!!.mutate()
    val size = (min(w, h) * 0.45f).roundToInt()
    val x = ((w - size) / 2).roundToInt()
    val y = ((h - size) / 2).roundToInt()
    icon.setBounds(x, y, x + size, y + size)
    val night =
        context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK ==
            Configuration.UI_MODE_NIGHT_YES
    when {
      // `photoTint` gives it its colour.
      bag.roastColor == null -> {}
      // White hardly shows over a light roast.
      !night && Color.luminance(bag.roastColor) > 0.3f -> icon.setTint(context.getColor(R.color.widget_bean))
      else -> icon.alpha = 217
    }
    icon.draw(canvas)
  }

  private fun onWhite(color: Int, alpha: Float): Int {
    fun channel(c: Int) = (c * alpha + 255 * (1 - alpha)).roundToInt()
    return Color.rgb(channel(Color.red(color)), channel(Color.green(color)), channel(Color.blue(color)))
  }

  private fun rounded(source: Bitmap, corners: Corners): Bitmap {
    val out = bitmap(source.width, source.height, Bitmap.Config.ARGB_8888)
    val path = Path()
    val radii = FloatArray(8)
    listOf(corners.tl, corners.tr, corners.br, corners.bl).forEachIndexed { i, r ->
      radii[i * 2] = r * scale
      radii[i * 2 + 1] = r * scale
    }
    path.addRoundRect(
        RectF(0f, 0f, source.width.toFloat(), source.height.toFloat()),
        radii,
        Path.Direction.CW,
    )
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    paint.shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
    Canvas(out).drawPath(path, paint)
    return out
  }

  /** The freshness bar, [w] dp long: today's part in full colour, the others faded. */
  fun bar(freshness: WidgetFreshness, w: Float): Bitmap {
    val out = bitmap(px(w), px(8f), Bitmap.Config.ARGB_8888)
    val canvas = Canvas(out)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    val gap = 3 * scale
    val segments = freshness.segments
    val each = (out.width - gap * (segments.size - 1)) / segments.sumOf { it.days }
    var x = 0f
    for (s in segments) {
      paint.color = s.stage.color
      paint.alpha = if (s.stage == freshness.stage) 255 else 89
      val end = x + each * s.days
      canvas.drawRoundRect(x, 0f, end, out.height.toFloat(), 4 * scale, 4 * scale, paint)
      x = end + gap
    }
    return out
  }

  private companion object {
    val TINT = Color.rgb(0xF0, 0xE9, 0xE4)
    val SMOOTH = Paint(Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG)
    const val BANDS = 24
  }
}
