package com.youtiaomusic.app

import android.content.Context
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.exoplayer.ExoPlayer
import java.io.File
import java.io.RandomAccessFile
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import kotlin.math.abs
import kotlinx.coroutines.*

internal data class MobileMixPlan(
  val kind: String,
  val outStartMs: Long,
  val inStartMs: Long,
  val durationMs: Long,
  val outPlaybackRate: Float,
  val loudnessRatio: Float,
  val bpmOut: Float,
  val bpmIn: Float
)

internal fun computeMixGains(loudnessRatio: Float, progress: Float): Pair<Float, Float> {
  val p = progress.coerceIn(0f, 1f)
  val r = loudnessRatio.coerceIn(0.5f, 2f)
  val outGain = 1f + (minOf(r, 1f) - 1f) * p
  val rPrime = maxOf(r, 1f)
  val inGain = (1f / rPrime) + (1f - 1f / rPrime) * p
  return outGain to inGain
}

internal fun computeBridgeRate(outPlaybackRate: Float, progress: Float): Float {
  if (!outPlaybackRate.isFinite() || abs(outPlaybackRate - 1f) <= 0.004f) return 1f
  val startRate = (1f / outPlaybackRate).coerceIn(0.88f, 1.12f)
  val p = progress.coerceIn(0f, 1f)
  if (p <= 0.35f) return startRate
  val ramp = ((p - 0.35f) / 0.60f).coerceIn(0f, 1f)
  return startRate + (1f - startRate) * ramp
}

private fun buildFlacTail(header: ByteArray, tail: ByteArray): ByteArray? {
  if (header.size < 42) return null
  if (header[0] != 0x66.toByte() || header[1] != 0x4C.toByte() || header[2] != 0x61.toByte() || header[3] != 0x43.toByte()) return null
  val blockLen = ((header[5].toInt() and 0xFF) shl 16) or ((header[6].toInt() and 0xFF) shl 8) or (header[7].toInt() and 0xFF)
  if (blockLen != 34) return null
  val info = header.copyOfRange(0, 42)
  info[4] = 0x80.toByte()
  info[21] = (info[21].toInt() and 0xF0).toByte()
  for (i in 22 until 42) info[i] = 0
  return info + tail
}

private fun fetchHttpRange(url: String, start: Long, end: Long): Pair<ByteArray, Long>? {
  val conn = (URL(url).openConnection() as HttpsURLConnection).apply {
    connectTimeout = 4000
    readTimeout = 5500
    setRequestProperty("Range", "bytes=$start-$end")
    setRequestProperty("Referer", "https://music.163.com/")
  }
  return try {
    val code = conn.responseCode
    if (code != 206 && code != 200) return null
    val data = conn.inputStream.use { it.readBytes() }
    val cr = conn.getHeaderField("Content-Range") ?: ""
    val total = Regex("/(\\d+)$").find(cr)?.groupValues?.get(1)?.toLongOrNull() ?: data.size.toLong()
    data to total
  } catch (_: Exception) {
    null
  } finally {
    conn.disconnect()
  }
}

private suspend fun readAudioSegment(uri: Uri, tail: Boolean, durationSec: Double): Pair<ByteArray, Double>? = withContext(Dispatchers.IO) {
  val maxBytes = 2097152
  if (uri.scheme != "https") {
    val file = File(uri.path ?: return@withContext null)
    if (!file.exists() || file.length() <= 0L) return@withContext null
    val total = file.length()
    RandomAccessFile(file, "r").use { raf ->
      if (!tail || total <= maxBytes) {
        val buf = ByteArray(minOf(maxBytes.toLong(), total).toInt())
        raf.readFully(buf)
        return@withContext buf to 0.0
      }
      val header = ByteArray(64)
      raf.readFully(header)
      val start = total - maxBytes
      raf.seek(start)
      val tailBuf = ByteArray(maxBytes)
      raf.readFully(tailBuf)
      val winStart = (durationSec * (start.toDouble() / total)).coerceAtLeast(0.0)
      val flac = buildFlacTail(header, tailBuf)
      return@withContext (flac ?: tailBuf) to winStart
    }
  }
  val url = uri.toString()
  if (!tail) {
    val first = fetchHttpRange(url, 0L, maxBytes - 1L) ?: return@withContext null
    val bytes = if (first.first.size > maxBytes) first.first.copyOf(maxBytes) else first.first
    return@withContext bytes to 0.0
  }
  val probe = fetchHttpRange(url, 0L, 4095L) ?: return@withContext null
  val total = probe.second
  if (total <= 0L) return@withContext null
  if (total <= maxBytes) {
    val full = fetchHttpRange(url, 0L, total - 1L) ?: return@withContext null
    return@withContext full.first to 0.0
  }
  val start = total - maxBytes
  val tailResp = fetchHttpRange(url, start, total - 1L) ?: return@withContext null
  val winStart = (durationSec * (start.toDouble() / total)).coerceAtLeast(0.0)
  val flac = buildFlacTail(probe.first, tailResp.first)
  (flac ?: tailResp.first) to winStart
}

internal suspend fun planMobileMix(
  context: Context,
  outUri: Uri,
  outDurationSec: Double,
  inUri: Uri,
  inDurationSec: Double,
  fadeSec: Int
): MobileMixPlan? = runCatching {
  val outSeg = readAudioSegment(outUri, tail = true, durationSec = outDurationSec) ?: return null
  val inSeg = readAudioSegment(inUri, tail = false, durationSec = inDurationSec) ?: return null
  val raw = withTimeout(9000) {
    planMixScript(context, outSeg.first, outSeg.second, outDurationSec.coerceAtLeast(30.0), inSeg.first, inDurationSec.coerceAtLeast(30.0), fadeSec.coerceAtLeast(2))
  }
  if (raw == "none") return null
  val parts = raw.split(",")
  if (parts.size < 8) return null
  val outStart = parts[1].toDoubleOrNull() ?: return null
  val inStart = parts[2].toDoubleOrNull() ?: return null
  val dur = parts[3].toDoubleOrNull() ?: return null
  if (dur < 1.5) return null
  MobileMixPlan(
    kind = parts[0],
    outStartMs = (outStart * 1000.0).toLong().coerceAtLeast(0L),
    inStartMs = (inStart * 1000.0).toLong().coerceAtLeast(0L),
    durationMs = (dur * 1000.0).toLong().coerceAtLeast(1500L),
    outPlaybackRate = (parts[4].toFloatOrNull() ?: 1f).coerceIn(0.88f, 1.12f),
    loudnessRatio = (parts[5].toFloatOrNull() ?: 1f).coerceIn(0.5f, 2f),
    bpmOut = parts[6].toFloatOrNull() ?: 0f,
    bpmIn = parts[7].toFloatOrNull() ?: 0f
  )
}.getOrNull()

internal suspend fun beatGrid(context: Context, uri: Uri): List<Int>? = runCatching {
  val seg = readAudioSegment(uri, tail = false, durationSec = 180.0) ?: return null
  withTimeout(4500) { audioScript(context, seg.first, 0, "beats") }.split(",").map { it.toInt() }
}.getOrNull()

internal class MixDeck(val index: Int, val song: Song, val uri: Uri, val quality: AudioQuality, context: Context) {
  val player = ExoPlayer.Builder(context).setHandleAudioBecomingNoisy(true).build()
  var shiftMs = 0L
  var rate = 1f
  var windowMs = 0L
  var plan: MobileMixPlan? = null
  var inSeekApplied = false
  var lastAppliedRate = 1f
  var startAtOutMs = 0L

  init {
    val meta = MediaMetadata.Builder().setTitle(song.title).setArtist(song.artists).setAlbumTitle(song.album)
    song.cover?.let { meta.setArtworkUri(Uri.parse(it)) }
    player.volume = 0f
    player.setMediaItem(MediaItem.Builder().setMediaId(song.id).setUri(uri).setMediaMetadata(meta.build()).build())
    player.prepare()
  }
}
