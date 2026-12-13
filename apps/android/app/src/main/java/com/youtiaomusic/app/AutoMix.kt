package com.youtiaomusic.app

import android.content.Context
import android.net.Uri
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.exoplayer.ExoPlayer
import java.io.File
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import kotlinx.coroutines.*

internal suspend fun beatGrid(context: Context, uri: Uri): List<Int>? = runCatching {
  val data = withContext(Dispatchers.IO) {
    val connection = if (uri.scheme == "https") (URL(uri.toString()).openConnection() as HttpsURLConnection).apply {
      connectTimeout = 4000
      readTimeout = 5000
      setRequestProperty("Range", "bytes=0-2097151")
      setRequestProperty("Referer", "https://music.163.com/")
    } else null
    try {
      val input = connection?.inputStream ?: File(requireNotNull(uri.path)).inputStream()
      input.use {
        val buf = ByteArray(2097152)
        var count = 0
        while (count < buf.size) {
          ensureActive()
          val n = it.read(buf, count, buf.size - count)
          if (n <= 0) break
          count += n
        }
        buf.copyOf(count)
      }
    } finally { connection?.disconnect() }
  }
  withTimeout(4500) { audioScript(context, data, 0, "beats") }.split(",").map { it.toInt() }
}.getOrNull()

internal class MixDeck(val index: Int, val song: Song, val uri: Uri, val quality: AudioQuality, context: Context) {
  val player = ExoPlayer.Builder(context).setHandleAudioBecomingNoisy(true).build()
  var shiftMs = 0L
  var rate = 1f
  var windowMs = 0L

  init {
    val meta = MediaMetadata.Builder().setTitle(song.title).setArtist(song.artists).setAlbumTitle(song.album)
    song.cover?.let { meta.setArtworkUri(Uri.parse(it)) }
    player.volume = 0f
    player.setMediaItem(MediaItem.Builder().setMediaId(song.id).setUri(uri).setMediaMetadata(meta.build()).build())
    player.prepare()
  }
}
