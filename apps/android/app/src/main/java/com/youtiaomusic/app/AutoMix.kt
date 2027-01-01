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
  val bpmIn: Float,
  val outKey: String = "",
  val inKey: String = "",
  val bassSwapProgress: Float = 0.5f,
  val vocalClash: Float = 0f,
  val vocalDuck: Boolean = false,
  val bridgeWavBytes: ByteArray? = null
)

internal data class TrackMixFeature(
  val bpm: Float,
  val camelotNumber: Int,
  val camelotMode: Char
)

internal data class SmartReorderResult(
  val tracks: List<Song>,
  val knownCount: Int,
  val changed: Boolean
)

internal fun parseCamelotLabel(label: String): Pair<Int, Char>? {
  val clean = label.trim().uppercase()
  val match = Regex("^(\\d{1,2})([AB])$").matchEntire(clean) ?: return null
  val num = match.groupValues[1].toIntOrNull() ?: return null
  if (num !in 1..12) return null
  return num to match.groupValues[2][0]
}

internal fun foldTempoRatio(outInterval: Double, inInterval: Double): Double {
  var ratio = outInterval / inInterval
  while (ratio > 1.4142) ratio /= 2.0
  while (ratio < 0.7071) ratio *= 2.0
  return ratio
}

internal fun camelotDistance(a: TrackMixFeature, b: TrackMixFeature): Int {
  if (a.camelotNumber < 1 || b.camelotNumber < 1) return 2
  val diff = abs(a.camelotNumber - b.camelotNumber)
  val wheel = minOf(diff, 12 - diff)
  if (a.camelotMode == b.camelotMode) return wheel
  return if (wheel == 0) 1 else wheel + 1
}

internal fun mixCompatibilityScore(a: TrackMixFeature, b: TrackMixFeature): Double {
  if (a.bpm <= 0f || b.bpm <= 0f) return 0.0
  val ratio = foldTempoRatio(60.0 / a.bpm, 60.0 / b.bpm)
  val speedDiff = abs(ratio - 1.0)
  val tempoScore = when {
    speedDiff <= 0.08 -> 70.0 - (speedDiff / 0.08) * 18.0
    speedDiff <= 0.25 -> 45.0 - ((speedDiff - 0.08) / 0.17) * 28.0
    else -> (15.0 - (speedDiff - 0.25) * 40.0).coerceAtLeast(0.0)
  }
  val keyDist = camelotDistance(a, b)
  val keyScore = when (keyDist) {
    0 -> 30.0
    1 -> 26.0
    2 -> 15.0
    else -> (10.0 - keyDist * 2.0).coerceAtLeast(0.0)
  }
  return tempoScore + keyScore
}

internal fun smartReorderAndroidQueue(
  queue: List<Song>,
  currentIndex: Int,
  features: Map<String, TrackMixFeature>,
  preserveImmediateNext: Boolean = false
): SmartReorderResult {
  if (currentIndex !in queue.indices) return SmartReorderResult(queue, 0, false)
  val upcomingStart = currentIndex + 1
  val upcoming = queue.subList(upcomingStart, queue.size)
  if (upcoming.size < 2) return SmartReorderResult(queue, 0, false)
  val knownCount = upcoming.count { (features[it.id]?.bpm ?: 0f) > 0f }
  if (knownCount < 2) return SmartReorderResult(queue, knownCount, false)

  val prefixEnd: Int
  val anchorSong: Song
  val candidates: List<Song>
  if (preserveImmediateNext) {
    if (upcoming.size < 3) return SmartReorderResult(queue, knownCount, false)
    prefixEnd = upcomingStart + 1
    anchorSong = upcoming[0]
    candidates = upcoming.subList(1, upcoming.size)
  } else {
    prefixEnd = upcomingStart
    anchorSong = queue[currentIndex]
    candidates = upcoming
  }

  val known = mutableListOf<Pair<Song, TrackMixFeature>>()
  val unknown = mutableListOf<Song>()
  for (song in candidates) {
    val feat = features[song.id]
    if (feat != null && feat.bpm > 0f) known.add(song to feat) else unknown.add(song)
  }
  if (known.size <= 1) return SmartReorderResult(queue, knownCount, false)

  val ordered = mutableListOf<Song>()
  val pool = known.toMutableList()
  var anchor: TrackMixFeature = features[anchorSong.id]?.takeIf { it.bpm > 0f } ?: run {
    val first = pool.removeAt(0)
    ordered.add(first.first)
    first.second
  }
  while (pool.isNotEmpty()) {
    var bestIdx = 0
    var bestScore = -1.0
    for (i in pool.indices) {
      val score = mixCompatibilityScore(anchor, pool[i].second)
      if (score > bestScore) {
        bestScore = score
        bestIdx = i
      }
    }
    val picked = pool.removeAt(bestIdx)
    ordered.add(picked.first)
    anchor = picked.second
  }

  val nextTail = ordered + unknown
  val changed = nextTail.indices.any { nextTail[it].id != candidates[it].id }
  if (!changed) return SmartReorderResult(queue, knownCount, false)
  return SmartReorderResult(queue.subList(0, prefixEnd) + nextTail, knownCount, true)
}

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
  val (raw, bridgeWav) = withTimeout(18000) {
    planAndRenderFourStemMixScript(context, outSeg.first, outSeg.second, outDurationSec.coerceAtLeast(30.0), inSeg.first, inDurationSec.coerceAtLeast(30.0), fadeSec.coerceAtLeast(2))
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
    bpmIn = parts[7].toFloatOrNull() ?: 0f,
    outKey = parts.getOrNull(8)?.trim().orEmpty(),
    inKey = parts.getOrNull(9)?.trim().orEmpty(),
    bassSwapProgress = (parts.getOrNull(10)?.toFloatOrNull() ?: 0.5f).coerceIn(0.25f, 0.75f),
    vocalClash = (parts.getOrNull(11)?.toFloatOrNull() ?: 0f).coerceIn(0f, 1f),
    vocalDuck = parts.getOrNull(12)?.trim() == "1",
    bridgeWavBytes = bridgeWav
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
  var bridgePlayer: ExoPlayer? = null
  var bridgeFile: File? = null
  var bridgeActive = false

  init {
    val meta = MediaMetadata.Builder().setTitle(song.title).setArtist(song.artists).setAlbumTitle(song.album)
    song.cover?.let { meta.setArtworkUri(Uri.parse(it)) }
    player.volume = 0f
    player.setMediaItem(MediaItem.Builder().setMediaId(song.id).setUri(uri).setMediaMetadata(meta.build()).build())
    player.prepare()
  }

  fun attachBridgeFile(context: Context, file: File) {
    releaseBridge()
    bridgeFile = file
    val bp = ExoPlayer.Builder(context).setHandleAudioBecomingNoisy(true).build()
    bp.volume = 0f
    bp.setMediaItem(MediaItem.fromUri(Uri.fromFile(file)))
    bp.prepare()
    bridgePlayer = bp
  }

  fun releaseBridge() {
    bridgeActive = false
    bridgePlayer?.release()
    bridgePlayer = null
    bridgeFile?.delete()
    bridgeFile = null
  }
}
