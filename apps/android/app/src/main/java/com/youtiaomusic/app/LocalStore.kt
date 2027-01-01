package com.youtiaomusic.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.File
import java.net.URL
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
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
  val downloads: List<DownloadedItem> = emptyList(),
  val lastQueue: List<Song> = emptyList(),
  val lastQueueIndex: Int = -1,
  val fadeSeconds: Int = 2,
  val themeMode: String = "system",
  val syncAllowLanQuick: Boolean = false
)

class LocalStore(private val context: Context) {
  private val prefs = context.getSharedPreferences("youtiaomusic_store", Context.MODE_PRIVATE)

  private fun secretKey(): SecretKey {
    val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    val existing = ks.getKey(COOKIE_KEY_ALIAS, null) as? SecretKey
    if (existing != null) return existing
    val spec = KeyGenParameterSpec.Builder(
      COOKIE_KEY_ALIAS,
      KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
    )
      .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
      .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
      .setKeySize(256)
      .build()
    return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
      init(spec)
      generateKey()
    }
  }

  private fun encryptCookie(plain: String): String? = runCatching {
    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
    cipher.init(Cipher.ENCRYPT_MODE, secretKey())
    val iv = cipher.iv
    val body = cipher.doFinal(plain.toByteArray(Charsets.UTF_8))
    val combined = ByteArray(iv.size + body.size)
    System.arraycopy(iv, 0, combined, 0, iv.size)
    System.arraycopy(body, 0, combined, iv.size, body.size)
    Base64.encodeToString(combined, Base64.NO_WRAP)
  }.getOrNull()

  private fun decryptCookie(encoded: String): String = runCatching {
    val raw = Base64.decode(encoded, Base64.NO_WRAP)
    if (raw.size <= 12) return ""
    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
    cipher.init(Cipher.DECRYPT_MODE, secretKey(), GCMParameterSpec(128, raw, 0, 12))
    String(cipher.doFinal(raw, 12, raw.size - 12), Charsets.UTF_8)
  }.getOrDefault("")

  private fun loadCookie(): String {
    val enc = prefs.getString("cookie_enc", "").orEmpty()
    if (enc.isNotEmpty()) {
      if (prefs.contains("cookie")) prefs.edit().remove("cookie").apply()
      return decryptCookie(enc)
    }
    val legacy = prefs.getString("cookie", "").orEmpty()
    if (legacy.isNotEmpty()) {
      saveCookie(legacy)
      return legacy
    }
    return ""
  }

  fun load(): UserPrefs {
    val cookie = loadCookie()
    val playQuality = AudioQuality.fromKey(prefs.getString("playQuality", null))
    val downloadQuality = AudioQuality.fromKey(prefs.getString("downloadQuality", AudioQuality.LOSSLESS.apiLevel))
    val lyricSource = LyricSourcePref.fromKey(prefs.getString("lyricSource", null))
    val showTranslation = prefs.getBoolean("showTranslation", true)
    val showRomanization = prefs.getBoolean("showRomanization", false)
    val recent = decodeSongs(prefs.getString("recentTracks", "[]").orEmpty())
    val liked = decodeSongs(prefs.getString("localLikedSongs", "[]").orEmpty())
    val downloads = decodeDownloads(prefs.getString("downloads", "[]").orEmpty())
      .filter { File(it.filePath).exists() }
    val lastQueue = decodeSongs(prefs.getString("lastQueue", "[]").orEmpty())
    val lastIdx = prefs.getInt("lastQueueIndex", -1).takeIf { it in lastQueue.indices } ?: -1
    val fadeSec = prefs.getInt("fadeSeconds", 2).coerceIn(0, 6)
    val themeMode = prefs.getString("themeMode", "system").orEmpty().let {
      if (it == "light" || it == "dark" || it == "system") it else "system"
    }
    val syncAllowLanQuick = prefs.getBoolean("syncAllowLanQuick", false)
    return UserPrefs(cookie, playQuality, downloadQuality, lyricSource, showTranslation, showRomanization, recent, liked, downloads, lastQueue, lastIdx, fadeSec, themeMode, syncAllowLanQuick)
  }

  fun saveCookie(value: String) {
    if (value.isBlank()) {
      prefs.edit().remove("cookie_enc").remove("cookie").apply()
      return
    }
    val encrypted = encryptCookie(value) ?: return
    prefs.edit().putString("cookie_enc", encrypted).remove("cookie").apply()
  }
  fun savePlayQuality(q: AudioQuality) { prefs.edit().putString("playQuality", q.apiLevel).apply() }
  fun saveSyncAllowLanQuick(enabled: Boolean) { prefs.edit().putBoolean("syncAllowLanQuick", enabled).apply() }
  fun saveDownloadQuality(q: AudioQuality) { prefs.edit().putString("downloadQuality", q.apiLevel).apply() }
  fun saveLyricSource(s: LyricSourcePref) { prefs.edit().putString("lyricSource", s.key).apply() }
  fun saveShowTranslation(v: Boolean) { prefs.edit().putBoolean("showTranslation", v).apply() }
  fun saveShowRomanization(v: Boolean) { prefs.edit().putBoolean("showRomanization", v).apply() }
  fun saveRecent(songs: List<Song>) { prefs.edit().putString("recentTracks", encodeSongs(songs)).apply() }
  fun saveLocalLiked(songs: List<Song>) { prefs.edit().putString("localLikedSongs", encodeSongs(songs)).apply() }
  fun saveDownloads(items: List<DownloadedItem>) { prefs.edit().putString("downloads", encodeDownloads(items)).apply() }
  fun saveLastQueue(songs: List<Song>, index: Int) {
    prefs.edit().putString("lastQueue", encodeSongs(songs)).putInt("lastQueueIndex", index).apply()
  }
  var autoMix: Boolean
    get() = prefs.getBoolean("autoMix", false)
    set(value) { prefs.edit().putBoolean("autoMix", value).apply() }

  var autoSmartOrder: Boolean
    get() = prefs.getBoolean("autoSmartOrder", false)
    set(value) { prefs.edit().putBoolean("autoSmartOrder", value).apply() }

  internal fun loadMixFeatures(): MutableMap<String, TrackMixFeature> {
    val map = LinkedHashMap<String, TrackMixFeature>()
    val raw = prefs.getString("mixFeatures", "{}").orEmpty()
    runCatching {
      val obj = JSONObject(raw)
      val keys = obj.keys()
      while (keys.hasNext()) {
        val k = keys.next()
        val o = obj.optJSONObject(k) ?: continue
        val bpm = o.optDouble("bpm", 0.0).toFloat()
        if (bpm > 0f) {
          val num = o.optInt("n", 0)
          val mode = if (o.optString("m") == "A") 'A' else 'B'
          map[k] = TrackMixFeature(bpm, num, mode)
        }
      }
    }
    return map
  }

  internal fun saveMixFeatures(features: Map<String, TrackMixFeature>) {
    val entries = features.entries.toList()
    val start = (entries.size - 500).coerceAtLeast(0)
    val obj = JSONObject()
    for (i in start until entries.size) {
      val (k, f) = entries[i]
      obj.put(k, JSONObject().apply {
        put("bpm", f.bpm.toDouble())
        put("n", f.camelotNumber)
        put("m", f.camelotMode.toString())
      })
    }
    prefs.edit().putString("mixFeatures", obj.toString()).apply()
  }

  fun saveFadeSeconds(sec: Int) { prefs.edit().putInt("fadeSeconds", sec).apply() }
  fun saveThemeMode(mode: String) { prefs.edit().putString("themeMode", mode).apply() }

  suspend fun downloadTrack(song: Song, url: String, quality: AudioQuality): DownloadedItem =
    withContext(Dispatchers.IO) {
      val dir = File(context.filesDir, "downloads").apply { mkdirs() }
      val ext = when {
        url.contains(".flac", ignoreCase = true) -> "flac"
        url.contains(".m4a", ignoreCase = true) -> "m4a"
        else -> "mp3"
      }
      val outFile = File(dir, "${song.id}.$ext")
      val tmpFile = File(dir, "${song.id}.$ext.part")
      val conn = URL(url).openConnection() as HttpsURLConnection
      try {
        conn.connectTimeout = 10_000
        conn.readTimeout = 60_000
        conn.setRequestProperty("Referer", "https://music.163.com/")
        if (conn.responseCode != 200) throw IllegalStateException("HTTP ${conn.responseCode}")
        conn.inputStream.use { input ->
          tmpFile.outputStream().use { output -> AudioTagger.copyTagged(input, output, ext, song) }
        }
        val expected = conn.contentLengthLong
        if (tmpFile.length() == 0L || (expected > 0L && ext == "m4a" && tmpFile.length() != expected)) {
          throw IllegalStateException("音频下载不完整")
        }
        if (outFile.exists()) outFile.delete()
        if (!tmpFile.renameTo(outFile)) {
          tmpFile.copyTo(outFile, overwrite = true)
          tmpFile.delete()
        }
      } finally {
        runCatching { if (tmpFile.exists()) tmpFile.delete() }
        conn.disconnect()
      }
      DownloadedItem(song, outFile.absolutePath, quality, outFile.length())
    }

  fun deleteDownloadFile(path: String) {
    runCatching { File(path).delete() }
  }

  fun exportDownloadToMusic(item: DownloadedItem, displayName: String): Boolean = runCatching {
    val src = File(item.filePath)
    if (!src.exists()) return false
    val ext = src.extension.ifBlank { "mp3" }
    val safeName = displayName.replace(Regex("""[\\/:*?"<>|]"""), "_").trim().ifBlank { item.song.id }
    val mime = when (ext.lowercase()) {
      "flac" -> "audio/flac"
      "m4a" -> "audio/mp4"
      else -> "audio/mpeg"
    }
    val values = android.content.ContentValues().apply {
      put(android.provider.MediaStore.Audio.Media.DISPLAY_NAME, "$safeName.$ext")
      put(android.provider.MediaStore.Audio.Media.MIME_TYPE, mime)
      put(android.provider.MediaStore.Audio.Media.RELATIVE_PATH, android.os.Environment.DIRECTORY_MUSIC + "/YoutiaoMusic")
      put(android.provider.MediaStore.Audio.Media.IS_PENDING, 1)
    }
    val resolver = context.contentResolver
    val uri = resolver.insert(android.provider.MediaStore.Audio.Media.EXTERNAL_CONTENT_URI, values) ?: return false
    try {
      val stream = resolver.openOutputStream(uri) ?: throw IllegalStateException("无法打开导出流")
      stream.use { out -> src.inputStream().use { AudioTagger.copyTagged(it, out, ext, item.song) } }
      val done = android.content.ContentValues().apply {
        put(android.provider.MediaStore.Audio.Media.IS_PENDING, 0)
      }
      resolver.update(uri, done, null, null)
      true
    } catch (t: Throwable) {
      runCatching { resolver.delete(uri, null, null) }
      throw t
    }
  }.getOrDefault(false)

  private fun lyricCacheDir(): File = File(context.cacheDir, "lyrics_cache").apply { mkdirs() }

  fun readCachedLyrics(songId: String, pref: LyricSourcePref): ParsedLyrics? = runCatching {
    val file = File(lyricCacheDir(), "${songId}_${pref.key}.json")
    if (!file.exists()) return null
    val o = JSONObject(file.readText())
    val arr = o.optJSONArray("lines") ?: JSONArray()
    val lines = (0 until arr.length()).map { i ->
      val lo = arr.getJSONObject(i)
      val wArr = lo.optJSONArray("words") ?: JSONArray()
      val words = (0 until wArr.length()).map { wi ->
        val wo = wArr.getJSONObject(wi)
        LyricWord(wo.optLong("s"), wo.optLong("e"), wo.optString("t"))
      }
      LyricLine(
        timeMs = lo.optLong("timeMs"),
        endMs = lo.optLong("endMs"),
        text = lo.optString("text"),
        translation = lo.optString("translation"),
        romanization = lo.optString("romanization"),
        agent = lo.optString("agent", "v1"),
        words = words
      )
    }
    ParsedLyrics(lines, o.optString("plain"), o.optBoolean("synced"), o.optString("source", "netease"))
  }.getOrNull()

  fun writeCachedLyrics(songId: String, pref: LyricSourcePref, parsed: ParsedLyrics) {
    runCatching {
      val file = File(lyricCacheDir(), "${songId}_${pref.key}.json")
      val linesArr = JSONArray().apply {
        parsed.lines.forEach { line ->
          put(JSONObject().apply {
            put("timeMs", line.timeMs)
            put("endMs", line.endMs)
            put("text", line.text)
            put("translation", line.translation)
            put("romanization", line.romanization)
            put("agent", line.agent)
            put("words", JSONArray().apply {
              line.words.forEach { w ->
                put(JSONObject().apply {
                  put("s", w.startMs)
                  put("e", w.endMs)
                  put("t", w.text)
                })
              }
            })
          })
        }
      }
      val root = JSONObject().apply {
        put("lines", linesArr)
        put("plain", parsed.plain)
        put("synced", parsed.synced)
        put("source", parsed.source)
      }
      file.writeText(root.toString())
    }
  }

  fun lyricCacheBytes(): Long = runCatching {
    lyricCacheDir().listFiles()?.sumOf { it.length() } ?: 0L
  }.getOrDefault(0L)

  fun clearLyricCache() {
    runCatching { lyricCacheDir().listFiles()?.forEach { it.delete() } }
  }

  private fun songToJson(s: Song): JSONObject = JSONObject().apply {
    put("id", s.id)
    put("title", s.title)
    put("artists", s.artists)
    put("primaryArtistId", s.primaryArtistId)
    put("album", s.album)
    put("cover", s.cover ?: JSONObject.NULL)
    put("durationMs", s.durationMs)
    put("explicit", s.explicit)
    if (s.artistCredits.isNotEmpty()) {
      put("artistCredits", JSONArray().apply {
        s.artistCredits.forEach { c ->
          put(JSONObject().apply {
            put("id", c.id)
            put("name", c.name)
          })
        }
      })
    }
  }

  private fun jsonToSong(o: JSONObject): Song {
    val credits = mutableListOf<ArtistCredit>()
    val arr = o.optJSONArray("artistCredits")
    if (arr != null) {
      for (i in 0 until arr.length()) {
        val c = arr.optJSONObject(i) ?: continue
        val name = c.optString("name").trim()
        if (name.isNotEmpty()) credits.add(ArtistCredit(c.optLong("id", 0L), name))
      }
    }
    return Song(
      id = o.optString("id"),
      title = o.optString("title"),
      artists = o.optString("artists"),
      primaryArtistId = o.optLong("primaryArtistId", 0L),
      album = o.optString("album"),
      cover = o.optString("cover").takeIf { it.isNotBlank() && it != "null" },
      durationMs = o.optLong("durationMs", 0L),
      artistCredits = credits,
      explicit = o.optBoolean("explicit", false)
    )
  }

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

  companion object {
    private const val COOKIE_KEY_ALIAS = "youtiaomusic_cookie_v1"
  }
}
