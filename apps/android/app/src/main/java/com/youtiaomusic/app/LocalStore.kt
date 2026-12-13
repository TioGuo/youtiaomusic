package com.youtiaomusic.app

import android.content.Context
import java.io.File
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

data class UserPrefs(
  val cookie: String = "",
  val playQuality: AudioQuality = AudioQuality.EXHIGH,
  val downloadQuality: AudioQuality = AudioQuality.LOSSLESS,
  val lyricSource: LyricSourcePref = LyricSourcePref.AUTO,
  val showTranslation: Boolean = true,
  val showRomanization: Boolean = false,
  val recentTracks: List<Song> = emptyList(),
  val localLikedSongs: List<Song> = emptyList(),
  val downloads: List<DownloadedItem> = emptyList()
)

class LocalStore(private val context: Context) {
  private val prefs = context.getSharedPreferences("youtiaomusic_store", Context.MODE_PRIVATE)

  fun load(): UserPrefs {
    val cookie = prefs.getString("cookie", "").orEmpty()
    val playQuality = AudioQuality.fromKey(prefs.getString("playQuality", null))
    val downloadQuality = AudioQuality.fromKey(prefs.getString("downloadQuality", AudioQuality.LOSSLESS.apiLevel))
    val lyricSource = LyricSourcePref.fromKey(prefs.getString("lyricSource", null))
    val showTranslation = prefs.getBoolean("showTranslation", true)
    val showRomanization = prefs.getBoolean("showRomanization", false)
    val recent = decodeSongs(prefs.getString("recentTracks", "[]").orEmpty())
    val liked = decodeSongs(prefs.getString("localLikedSongs", "[]").orEmpty())
    val downloads = decodeDownloads(prefs.getString("downloads", "[]").orEmpty())
      .filter { File(it.filePath).exists() }
    return UserPrefs(cookie, playQuality, downloadQuality, lyricSource, showTranslation, showRomanization, recent, liked, downloads)
  }

  fun saveCookie(value: String) { prefs.edit().putString("cookie", value).apply() }
  fun savePlayQuality(q: AudioQuality) { prefs.edit().putString("playQuality", q.apiLevel).apply() }
  fun saveDownloadQuality(q: AudioQuality) { prefs.edit().putString("downloadQuality", q.apiLevel).apply() }
  fun saveLyricSource(s: LyricSourcePref) { prefs.edit().putString("lyricSource", s.key).apply() }
  fun saveShowTranslation(v: Boolean) { prefs.edit().putBoolean("showTranslation", v).apply() }
  fun saveShowRomanization(v: Boolean) { prefs.edit().putBoolean("showRomanization", v).apply() }
  fun saveRecent(songs: List<Song>) { prefs.edit().putString("recentTracks", encodeSongs(songs)).apply() }
  fun saveLocalLiked(songs: List<Song>) { prefs.edit().putString("localLikedSongs", encodeSongs(songs)).apply() }
  fun saveDownloads(items: List<DownloadedItem>) { prefs.edit().putString("downloads", encodeDownloads(items)).apply() }

  suspend fun downloadTrack(song: Song, url: String, quality: AudioQuality): DownloadedItem =
    withContext(Dispatchers.IO) {
      val dir = File(context.filesDir, "downloads").apply { mkdirs() }
      val ext = when {
        url.contains(".flac", ignoreCase = true) -> "flac"
        url.contains(".m4a", ignoreCase = true) -> "m4a"
        else -> "mp3"
      }
      val outFile = File(dir, "${song.id}.$ext")
      val conn = URL(url).openConnection() as HttpsURLConnection
      try {
        conn.connectTimeout = 10_000
        conn.readTimeout = 60_000
        conn.setRequestProperty("Referer", "https://music.163.com/")
        if (conn.responseCode != 200) throw IllegalStateException("HTTP ${conn.responseCode}")
        conn.inputStream.use { input ->
          outFile.outputStream().use { output -> input.copyTo(output) }
        }
      } finally {
        conn.disconnect()
      }
      DownloadedItem(song, outFile.absolutePath, quality, outFile.length())
    }

  fun deleteDownloadFile(path: String) {
    runCatching { File(path).delete() }
  }

  private fun songToJson(s: Song): JSONObject = JSONObject().apply {
    put("id", s.id)
    put("title", s.title)
    put("artists", s.artists)
    put("primaryArtistId", s.primaryArtistId)
    put("album", s.album)
    put("cover", s.cover ?: JSONObject.NULL)
    put("durationMs", s.durationMs)
  }

  private fun jsonToSong(o: JSONObject): Song = Song(
    id = o.optString("id"),
    title = o.optString("title"),
    artists = o.optString("artists"),
    primaryArtistId = o.optLong("primaryArtistId", 0L),
    album = o.optString("album"),
    cover = o.optString("cover").takeIf { it.isNotBlank() && it != "null" },
    durationMs = o.optLong("durationMs", 0L)
  )

  private fun encodeSongs(songs: List<Song>): String = JSONArray().apply {
    songs.forEach { put(songToJson(it)) }
  }.toString()

  private fun decodeSongs(raw: String): List<Song> = runCatching {
    val arr = JSONArray(raw)
    (0 until arr.length()).mapNotNull { i ->
      val s = jsonToSong(arr.getJSONObject(i))
      if (s.id.isNotEmpty()) s else null
    }
  }.getOrDefault(emptyList())

  private fun encodeDownloads(items: List<DownloadedItem>): String = JSONArray().apply {
    items.forEach { item ->
      put(JSONObject().apply {
        put("song", songToJson(item.song))
        put("filePath", item.filePath)
        put("quality", item.quality.apiLevel)
        put("sizeBytes", item.sizeBytes)
      })
    }
  }.toString()

  private fun decodeDownloads(raw: String): List<DownloadedItem> = runCatching {
    val arr = JSONArray(raw)
    (0 until arr.length()).mapNotNull { i ->
      val o = arr.getJSONObject(i)
      val song = jsonToSong(o.getJSONObject("song"))
      val path = o.optString("filePath")
      if (song.id.isEmpty() || path.isEmpty()) null
      else DownloadedItem(song, path, AudioQuality.fromKey(o.optString("quality")), o.optLong("sizeBytes"))
    }
  }.getOrDefault(emptyList())
}
