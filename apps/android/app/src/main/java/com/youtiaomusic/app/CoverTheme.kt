package com.youtiaomusic.app

import android.graphics.BitmapFactory
import androidx.compose.ui.graphics.Color
import java.net.URL
import java.util.concurrent.ConcurrentHashMap
import javax.net.ssl.HttpsURLConnection
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

data class CoverPalette(
  val accent: Color = Color(0xFFFF9EAD),
  val glowTop: Color = Color(0xFF4A2438),
  val glowMid: Color = Color(0xFF21121C),
  val glassTint: Color = Color(0xCC281B25),
  val dockTint: Color = Color(0xE018131C),
  val lightAccent: Color = Color(0xFFD63E62),
  val lightGlowTop: Color = Color(0xFFF7E0E7),
  val lightGlowMid: Color = Color(0xFFF6F0F3),
  val lightGlassTint: Color = Color(0xE6FAF6F8),
  val lightDockTint: Color = Color(0xEEFCFAFC)
)

object CoverThemeExtractor {
  val defaultPalette = CoverPalette()
  private val cache = ConcurrentHashMap<String, CoverPalette>()

  suspend fun extract(rawCover: String?): CoverPalette {
    val url = Catalog.media(rawCover, 120) ?: return defaultPalette
    cache[url]?.let { return it }
    return withContext(Dispatchers.IO) {
      val computed = runCatching {
        val conn = URL(url).openConnection() as HttpsURLConnection
        try {
          conn.connectTimeout = 5000
          conn.readTimeout = 6000
          conn.setRequestProperty("Referer", "https://music.163.com/")
          if (conn.responseCode != 200) return@runCatching defaultPalette
          val bmp = conn.inputStream.use { BitmapFactory.decodeStream(it) } ?: return@runCatching defaultPalette
          try {
            sampleBitmap(bmp)
          } finally {
            bmp.recycle()
          }
        } finally {
          conn.disconnect()
        }
      }.getOrDefault(defaultPalette)
      if (cache.size > 64) cache.clear()
      cache[url] = computed
      computed
    }
  }

  private fun sampleBitmap(bmp: android.graphics.Bitmap): CoverPalette {
    val stepX = max(1, bmp.width / 24)
    val stepY = max(1, bmp.height / 24)
    var rSum = 0.0
    var gSum = 0.0
    var bSum = 0.0
    var wSum = 0.0
    var y = 0
    while (y < bmp.height) {
      var x = 0
      while (x < bmp.width) {
        val px = bmp.getPixel(x, y)
        val r = (px shr 16) and 0xFF
        val g = (px shr 8) and 0xFF
        val b = px and 0xFF
        val hi = max(r, max(g, b))
        val spread = hi - min(r, min(g, b))
        if (hi >= 42 && spread >= 20) {
          val w = (spread / 100.0).coerceAtMost(1.0) * (hi / 130.0).coerceAtMost(1.0)
          rSum += r * w
          gSum += g * w
          bSum += b * w
          wSum += w
        }
        x += stepX
      }
      y += stepY
    }
    if (wSum < 1.5) return defaultPalette
    val red = (rSum / wSum).toFloat()
    val green = (gSum / wSum).toFloat()
    val blue = (bSum / wSum).toFloat()

    val avg = (red + green + blue) / 3f
    var ar = avg + (red - avg) * 1.25f
    var ag = avg + (green - avg) * 1.25f
    var ab = avg + (blue - avg) * 1.25f
    val peak = max(ar, max(ag, ab)).coerceAtLeast(1f)
    if (peak < 220f) {
      val scale = 228f / peak
      ar *= scale
      ag *= scale
      ab *= scale
    }
    ar = ar * 0.82f + 255f * 0.18f
    ag = ag * 0.82f + 255f * 0.18f
    ab = ab * 0.82f + 255f * 0.18f

    val gr = (red * 0.42f + 16f).coerceIn(0f, 255f).roundToInt()
    val gg = (green * 0.42f + 14f).coerceIn(0f, 255f).roundToInt()
    val gb = (blue * 0.42f + 20f).coerceIn(0f, 255f).roundToInt()

    val mr = (red * 0.2f + 11f).coerceIn(0f, 255f).roundToInt()
    val mg = (green * 0.2f + 10f).coerceIn(0f, 255f).roundToInt()
    val mb = (blue * 0.2f + 14f).coerceIn(0f, 255f).roundToInt()

    var lar = (avg + (red - avg) * 1.32f).coerceIn(0f, 255f)
    var lag = (avg + (green - avg) * 1.32f).coerceIn(0f, 255f)
    var lab = (avg + (blue - avg) * 1.32f).coerceIn(0f, 255f)
    val luma = 0.299f * lar + 0.587f * lag + 0.114f * lab
    if (luma > 136f) {
      val s = 126f / luma.coerceAtLeast(1f)
      lar *= s; lag *= s; lab *= s
    } else if (luma < 64f) {
      val b = 76f / luma.coerceAtLeast(1f)
      lar = (lar * b + 12f).coerceAtMost(220f)
      lag = (lag * b + 12f).coerceAtMost(220f)
      lab = (lab * b + 12f).coerceAtMost(220f)
    }

    val lgr = (red * 0.16f + 255f * 0.84f).coerceIn(0f, 255f).roundToInt()
    val lgg = (green * 0.16f + 255f * 0.84f).coerceIn(0f, 255f).roundToInt()
    val lgb = (blue * 0.16f + 255f * 0.84f).coerceIn(0f, 255f).roundToInt()

    val lmr = (red * 0.06f + 246f * 0.94f).coerceIn(0f, 255f).roundToInt()
    val lmg = (green * 0.06f + 246f * 0.94f).coerceIn(0f, 255f).roundToInt()
    val lmb = (blue * 0.06f + 248f * 0.94f).coerceIn(0f, 255f).roundToInt()

    val glr = (red * 0.07f + 237f).coerceIn(0f, 255f).roundToInt()
    val glg = (green * 0.07f + 237f).coerceIn(0f, 255f).roundToInt()
    val glb = (blue * 0.07f + 239f).coerceIn(0f, 255f).roundToInt()

    val dlr = (red * 0.05f + 242f).coerceIn(0f, 255f).roundToInt()
    val dlg = (green * 0.05f + 242f).coerceIn(0f, 255f).roundToInt()
    val dlb = (blue * 0.05f + 244f).coerceIn(0f, 255f).roundToInt()

    return CoverPalette(
      accent = Color(ar.coerceIn(0f, 255f).roundToInt(), ag.coerceIn(0f, 255f).roundToInt(), ab.coerceIn(0f, 255f).roundToInt()),
      glowTop = Color(gr, gg, gb),
      glowMid = Color(mr, mg, mb),
      glassTint = Color(gr, gg, gb, 212),
      dockTint = Color(mr, mg, mb, 232),
      lightAccent = Color(lar.coerceIn(0f, 255f).roundToInt(), lag.coerceIn(0f, 255f).roundToInt(), lab.coerceIn(0f, 255f).roundToInt()),
      lightGlowTop = Color(lgr, lgg, lgb),
      lightGlowMid = Color(lmr, lmg, lmb),
      lightGlassTint = Color(glr, glg, glb, 232),
      lightDockTint = Color(dlr, dlg, dlb, 240)
    )
  }
}
