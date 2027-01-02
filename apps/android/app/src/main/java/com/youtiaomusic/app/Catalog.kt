package com.youtiaomusic.app

import java.net.URLEncoder
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject

enum class AudioQuality(val apiLevel: String, val label: String, val bitrate: Int, val subtitle: String) {
  STANDARD("standard", "标准", 128000, "128 kbps · 流畅省流"),
  EXHIGH("exhigh", "极高", 320000, "320 kbps · 极高立体声"),
  LOSSLESS("lossless", "无损", 999000, "FLAC · CD 级无损"),
  HIRES("hires", "Hi-Res", 999000, "Hi-Res · 高解析度母带");

  companion object {
    fun fromKey(key: String?): AudioQuality = entries.firstOrNull { it.apiLevel == key } ?: EXHIGH
  }
}

enum class LyricSourcePref(val key: String) {
  AUTO("auto"),
  NETEASE("netease");

  companion object {
    fun fromKey(key: String?): LyricSourcePref = entries.firstOrNull { it.key == key } ?: AUTO
  }
}

enum class SearchKind(val label: String) {
  TRACKS("歌曲"),
  ARTISTS("艺人"),
  PLAYLISTS("歌单")
}

enum class PlayMode(val label: String) {
  SEQUENTIAL("列表顺序"),
  LOOP("列表循环"),
  REPEAT("单曲循环"),
  SHUFFLE("随机播放")
}

data class ArtistCredit(val id: Long, val name: String)

data class ArtistRef(val id: Long, val name: String, val cover: String? = null, val description: String = "")

data class SongComment(
  val id: Long, val author: String, val avatar: String?, val text: String, val date: String,
  val quote: String?, val liked: Boolean, val likes: Int
)

data class CommentPage(val hot: List<SongComment>, val latest: List<SongComment>, val total: Int, val next: Int?)

data class Song(
  val id: String,
  val title: String,
  val artists: String,
  val primaryArtistId: Long = 0L,
  val album: String = "",
  val cover: String? = null,
  val durationMs: Long = 0L,
  val artistCredits: List<ArtistCredit> = emptyList(),
  val explicit: Boolean = false
) {
  fun resolvedArtists(): List<ArtistCredit> {
    if (artistCredits.isNotEmpty()) {
      val seen = linkedSetOf<String>()
      return artistCredits.filter { credit ->
        val name = credit.name.trim()
        name.isNotEmpty() && seen.add(if (credit.id > 0L) credit.id.toString() else name)
      }
    }
    val parts = artists.split("/").map { it.trim() }.filter { it.isNotEmpty() && it != "未知艺人" }
    return parts.mapIndexed { idx, name ->
      ArtistCredit(id = if (idx == 0) primaryArtistId else 0L, name = name)
    }
  }
}

data class PlaylistSummary(
  val id: Long,
  val name: String,
  val cover: String?,
  val subtitle: String,
  val playCount: Long = 0L,
  val group: String? = null
)

data class PlaylistDetail(
  val id: Long,
  val name: String,
  val cover: String?,
  val description: String,
  val tracks: List<Song>
)

data class ArtistDetail(
  val id: Long,
  val name: String,
  val cover: String?,
  val description: String,
  val songs: List<Song>
)

data class AccountInfo(
  val id: Long,
  val nickname: String,
  val avatar: String?,
  val isVip: Boolean
)

data class QrCheckResult(
  val status: String,
  val cookie: String = "",
  val nickname: String = ""
)

data class SmsLoginResult(
  val ok: Boolean,
  val cookie: String = "",
  val message: String = ""
)

data class CookieLoginResult(
  val ok: Boolean,
  val cookie: String = "",
  val account: AccountInfo? = null,
  val message: String = ""
)

data class StreamResolution(
  val url: String,
  val quality: AudioQuality,
  val isTrial: Boolean
)

data class DownloadedItem(
  val song: Song,
  val filePath: String,
  val quality: AudioQuality,
  val sizeBytes: Long
)

data class LyricWord(
  val startMs: Long,
  val endMs: Long,
  val text: String
)

data class LyricLine(
  val timeMs: Long,
  val endMs: Long,
  val text: String,
  val translation: String = "",
  val romanization: String = "",
  val agent: String = "v1",
  val words: List<LyricWord> = emptyList(),
  val isBackground: Boolean = false
)

data class ParsedLyrics(
  val lines: List<LyricLine>,
  val plain: String,
  val synced: Boolean,
  val source: String
)

data class BrowseCategory(
  val title: String,
  val subtitle: String,
  val query: String,
  val startColor: Long,
  val endColor: Long
)

val BROWSE_CATEGORIES = listOf(
  BrowseCategory("华语流行", "热门金曲与新声", "华语流行", 0xFFA93A5C, 0xFF561E36),
  BrowseCategory("欧美热单", "节奏与旋律精选", "欧美流行", 0xFF2B5B84, 0xFF172F4B),
  BrowseCategory("深夜民谣", "木吉他与故事感", "民谣", 0xFF6C4B3B, 0xFF35221B),
  BrowseCategory("电子律动", "Synthwave & House", "电子", 0xFF4E3A8E, 0xFF231A4A),
  BrowseCategory("日韩精选", "J-Pop / K-Pop", "日语", 0xFF9C4B38, 0xFF4C211A),
  BrowseCategory("说唱节奏", "中文与海外 Hip-Hop", "说唱", 0xFF7B5A23, 0xFF3B2A10),
  BrowseCategory("轻音乐", "专注与放松时刻", "纯音乐", 0xFF246B62, 0xFF123834),
  BrowseCategory("影视原声", "经典电影与动漫", "OST", 0xFF6F346B, 0xFF331736)
)

object Catalog {
  @Volatile
  private var sessionCookie: String = ""

  fun setSessionCookie(cookie: String) {
    sessionCookie = cookie.trim()
  }

  fun getSessionCookie(): String = sessionCookie

  fun media(raw: String?, size: Int = 0): String? {
    if (raw.isNullOrBlank()) return null
    val parsed = runCatching { URL(raw) }.getOrNull() ?: return null
    val host = parsed.host?.lowercase() ?: return null
    if (parsed.protocol !in listOf("http", "https") || parsed.userInfo != null || parsed.port != -1) return null
    if (!(host == "music.126.net" || host.endsWith(".126.net") || host.endsWith(".127.net") || host == "music.163.com" || host.endsWith(".163.com"))) return null
    val secure = raw.replaceFirst(Regex("^http:", RegexOption.IGNORE_CASE), "https:")
    if (size > 0 && (host == "music.126.net" || host.endsWith(".music.126.net"))) {
      val base = secure.substringBefore("?")
      return "$base?param=${size}y${size}"
    }
    return secure
  }

  private fun encode(value: String): String = URLEncoder.encode(value, "UTF-8")

  private data class HttpBox(val body: String, val setCookie: String)

  private val authCookieKeys = setOf("MUSIC_U", "__csrf", "MUSIC_R_T")

  fun normalizeAuthCookie(raw: String): String {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return ""
    val pairs = linkedMapOf<String, String>()
    trimmed.split(Regex("[;\r\n]+")).forEach { frag ->
      val clean = frag.trim()
      val eq = clean.indexOf('=')
      if (eq > 0) {
        val k = clean.substring(0, eq).trim()
        val v = clean.substring(eq + 1).trim()
        if (k in authCookieKeys && v.isNotEmpty() && !pairs.containsKey(k)) {
          pairs[k] = "$k=$v"
        }
      }
    }
    if (!pairs.containsKey("MUSIC_U") && !trimmed.contains('=') && trimmed.length >= 24 && !trimmed.any(Char::isWhitespace)) {
      pairs["MUSIC_U"] = "MUSIC_U=$trimmed"
    }
    if (!pairs.containsKey("MUSIC_U")) return ""
    return pairs.values.joinToString("; ")
  }

  private suspend fun fetchFull(
    fullUrl: String,
    withCookie: Boolean = true,
    timeoutMs: Int = 12000,
    method: String = "GET",
    formBody: String? = null,
    cookieOverride: String? = null
  ): HttpBox =
    withContext(Dispatchers.IO) {
      val conn = URL(fullUrl).openConnection() as HttpsURLConnection
      try {
        conn.requestMethod = method
        conn.connectTimeout = timeoutMs.coerceAtMost(8000)
        conn.readTimeout = timeoutMs
        val isNetease = fullUrl.contains("music.163.com", ignoreCase = true) || fullUrl.contains("music.126.net", ignoreCase = true)
        if (isNetease) {
          conn.setRequestProperty("Referer", "https://music.163.com/")
          conn.setRequestProperty("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
          val effectiveCookie = cookieOverride ?: sessionCookie
          if (withCookie && effectiveCookie.isNotEmpty()) {
            conn.setRequestProperty("Cookie", "$effectiveCookie; os=pc; appver=3.1.3.203419")
          } else if (!withCookie && method == "POST") {
            conn.setRequestProperty("Cookie", "os=pc; appver=3.1.3.203419")
          }
        } else {
          conn.setRequestProperty("User-Agent", "youtiaomusic-android/0.2.0")
        }
        if (method == "POST") {
          conn.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
          conn.doOutput = true
          conn.outputStream.use { it.write((formBody ?: "").toByteArray(Charsets.UTF_8)) }
        }
        val code = conn.responseCode
        if (code != 200) throw IllegalStateException("HTTP $code")
        val cookies = conn.headerFields.entries
          .filter { it.key?.equals("Set-Cookie", ignoreCase = true) == true }
          .flatMap { it.value.orEmpty() }
          .joinToString("\n")
        val text = conn.inputStream.bufferedReader().use { it.readText() }
        HttpBox(text, normalizeAuthCookie(cookies))
      } finally {
        conn.disconnect()
      }
    }

  private suspend fun fetchApi(path: String, cookieOverride: String? = null): JSONObject =
    JSONObject(fetchFull("https://music.163.com/api/$path", withCookie = true, cookieOverride = cookieOverride).body)

  fun formatTime(ms: Long): String {
    val safe = ms.coerceAtLeast(0L) / 1000L
    return "%02d:%02d".format(safe / 60L, safe % 60L)
  }

  fun formatPlayCount(count: Long): String = when {
    count >= 100_000_000L -> "%.1f亿".format(count / 100_000_000.0)
    count >= 10_000L -> "${count / 10_000L}万"
    count > 0L -> count.toString()
    else -> ""
  }

  suspend fun matchAudio(key: String): List<Song> = withContext(Dispatchers.IO) {
    val fp = java.net.URLEncoder.encode(key.substringAfter(':'), "UTF-8")
    val url = "https://interface.music.163.com/api/music/audio/match?sessionId=0123456789abcdef" +
      "&algorithmCode=shazam_v2&duration=${key.substringBefore(':')}&rawdata=$fp&times=1&decrypt=1"
    val conn = java.net.URL(url).openConnection() as javax.net.ssl.HttpsURLConnection
    try {
      conn.connectTimeout = 8000
      conn.readTimeout = 12000
      val body = JSONObject(conn.inputStream.bufferedReader().use { it.readText() })
      val rows = body.getJSONObject("data").optJSONArray("result") ?: JSONArray()
      (0 until rows.length()).mapNotNull {
        val row = rows.getJSONObject(it)
        parseSong(row.optJSONObject("song") ?: row)
      }.distinctBy { it.id }
    } finally {
      conn.disconnect()
    }
  }

  private fun parseSong(obj: JSONObject, fallbackCover: String? = null): Song? {
    val id = obj.optLong("id", 0L)
    if (id <= 0L) return null
    val artistsArr = obj.optJSONArray("ar") ?: obj.optJSONArray("artists") ?: JSONArray()
    val artistNames = mutableListOf<String>()
    val credits = mutableListOf<ArtistCredit>()
    var primaryArtistId = 0L
    for (i in 0 until artistsArr.length()) {
      val a = artistsArr.optJSONObject(i) ?: continue
      val name = a.optString("name").trim()
      val aid = a.optLong("id", 0L)
      if (name.isNotEmpty()) {
        artistNames.add(name)
        credits.add(ArtistCredit(id = aid, name = name))
      }
      if (primaryArtistId == 0L) primaryArtistId = aid
    }
    val album = obj.optJSONObject("al") ?: obj.optJSONObject("album")
    val coverRaw = album?.optString("picUrl").takeUnless { it.isNullOrBlank() } ?: fallbackCover
    return Song(
      id = id.toString(),
      title = obj.optString("name").ifBlank { "未知歌曲" },
      artists = artistNames.joinToString(" / ").ifBlank { "未知艺人" },
      primaryArtistId = primaryArtistId,
      album = album?.optString("name").orEmpty(),
      cover = media(coverRaw, 400),
      durationMs = obj.optLong("dt", obj.optLong("duration", 0L)).coerceAtLeast(0L),
      artistCredits = credits,
      explicit = (obj.optLong("mark", 0L) and 1_048_576L) != 0L
    )
  }

  // --- QR, SMS & Cookie Login ---

  suspend fun createQrKey(): String {
    val box = fetchFull(
      "https://music.163.com/api/login/qrcode/unikey?type=3&timestamp=${System.currentTimeMillis()}",
      withCookie = false,
      method = "POST",
      formBody = "type=3"
    )
    return JSONObject(box.body).optString("unikey")
  }

  fun qrLoginUrl(key: String): String = "https://music.163.com/login?codekey=${encode(key)}"

  suspend fun checkQrLogin(key: String): QrCheckResult {
    val body = "type=3&key=${encode(key)}"
    val box = fetchFull(
      "https://music.163.com/api/login/qrcode/client/login?$body&timestamp=${System.currentTimeMillis()}",
      withCookie = false,
      method = "POST",
      formBody = body
    )
    val json = JSONObject(box.body)
    return when (json.optInt("code")) {
      803 -> QrCheckResult("authorized", normalizeAuthCookie("${box.setCookie}\n${json.optString("cookie")}"), json.optString("nickname"))
      802 -> QrCheckResult("scanned", "", json.optString("nickname"))
      800 -> QrCheckResult("expired")
      else -> QrCheckResult("waiting")
    }
  }

  suspend fun sendSmsCaptcha(phone: String): String {
    val clean = phone.filter(Char::isDigit)
    if (clean.length < 7) return "请输入正确的手机号"
    val body = "cellphone=${encode(clean)}&ctcode=86"
    val box = fetchFull(
      "https://music.163.com/api/sms/captcha/sent?$body&timestamp=${System.currentTimeMillis()}",
      withCookie = false,
      method = "POST",
      formBody = body
    )
    val json = JSONObject(box.body)
    return if (json.optInt("code") == 200) "" else json.optString("message").ifBlank { json.optString("msg").ifBlank { "验证码发送失败，可切到网页登录" } }
  }

  suspend fun loginWithSms(phone: String, captcha: String): SmsLoginResult {
    val cleanPhone = phone.filter(Char::isDigit)
    val cleanCode = captcha.trim()
    if (cleanPhone.length < 7 || cleanCode.length < 4) return SmsLoginResult(false, message = "请填写手机号和验证码")
    val body = "phone=${encode(cleanPhone)}&countrycode=86&captcha=${encode(cleanCode)}&remember=true&type=1&https=true"
    val box = fetchFull(
      "https://music.163.com/api/login/cellphone?timestamp=${System.currentTimeMillis()}",
      withCookie = false,
      method = "POST",
      formBody = body
    )
    val json = JSONObject(box.body)
    if (json.optInt("code") == 200) {
      val cookie = normalizeAuthCookie("${box.setCookie}\n${json.optString("cookie")}")
      return if (cookie.isNotEmpty()) SmsLoginResult(true, cookie = cookie)
      else SmsLoginResult(false, message = "未获取到登录凭证，请改用网页登录")
    }
    return SmsLoginResult(false, message = json.optString("message").ifBlank { json.optString("msg").ifBlank { "验证码登录失败，可切到网页登录" } })
  }

  suspend fun loginWithCookie(rawInput: String): CookieLoginResult {
    val normalized = normalizeAuthCookie(rawInput)
    if (normalized.isEmpty()) return CookieLoginResult(false, message = "未识别到有效的 MUSIC_U 凭证")
    val account = runCatching { fetchAccount(cookieOverride = normalized) }.getOrNull()
      ?: return CookieLoginResult(false, message = "Cookie 已失效或无法验证账号")
    setSessionCookie(normalized)
    return CookieLoginResult(true, cookie = normalized, account = account)
  }

  suspend fun fetchAccount(cookieOverride: String? = null): AccountInfo? {
    val effectiveCookie = cookieOverride ?: sessionCookie
    if (effectiveCookie.isEmpty()) return null
    val json = fetchApi("nuser/account/get?timestamp=${System.currentTimeMillis()}", cookieOverride = effectiveCookie)
    val profile = json.optJSONObject("profile") ?: return null
    val id = profile.optLong("userId", 0L)
    if (id <= 0L) return null
    val vip = profile.optInt("vipType", json.optJSONObject("account")?.optInt("vipType", 0) ?: 0) > 0
    return AccountInfo(
      id = id,
      nickname = profile.optString("nickname").ifBlank { "网易云用户" },
      avatar = media(profile.optString("avatarUrl"), 180),
      isVip = vip
    )
  }

  suspend fun fetchDailyRecommendations(): List<Song> {
    if (sessionCookie.isEmpty()) return emptyList()
    val json = fetchApi("v3/discovery/recommend/songs?timestamp=${System.currentTimeMillis()}")
    val arr = json.optJSONObject("data")?.optJSONArray("dailySongs") ?: json.optJSONArray("recommend") ?: return emptyList()
    return (0 until arr.length()).mapNotNull { parseSong(arr.getJSONObject(it)) }
  }

  suspend fun dynamicCover(songId: String): String? {
    val id = songId.toLongOrNull()?.takeIf { it > 0L } ?: return null
    if (sessionCookie.isEmpty()) return null
    return runCatching {
      val box = fetchFull(
        "https://music.163.com/api/songplay/dynamic-cover?timestamp=${System.currentTimeMillis()}",
        withCookie = true,
        method = "POST",
        formBody = "songId=$id"
      )
      val json = JSONObject(box.body)
      fun find(value: Any?, depth: Int): String? {
        if (depth > 3 || value !is JSONObject) return null
        listOf("videoPlayUrl", "url", "videoUrl", "dynamicCover", "dynamicCoverUrl", "mp4", "video").forEach { key ->
          val candidate = value.optString(key).takeIf { it.isNotBlank() }
          media(candidate)?.let { return it }
        }
        listOf("data", "result", "resource", "cover").forEach { key ->
          find(value.opt(key), depth + 1)?.let { return it }
        }
        return null
      }
      find(json, 0)
    }.getOrNull()
  }

  suspend fun fetchUserPlaylists(uid: Long): List<PlaylistSummary> {
    if (sessionCookie.isEmpty() || uid <= 0L) return emptyList()
    val arr = fetchApi("user/playlist?uid=$uid&limit=60&timestamp=${System.currentTimeMillis()}").optJSONArray("playlist")
      ?: return emptyList()
    return (0 until arr.length()).mapNotNull { idx ->
      val p = arr.optJSONObject(idx) ?: return@mapNotNull null
      val pid = p.optLong("id", 0L)
      val name = p.optString("name")
      if (pid <= 0L || name.isBlank()) return@mapNotNull null
      val owner = p.optJSONObject("creator")?.optLong("userId", 0L) ?: p.optLong("userId", 0L)
      val group = when {
        owner == uid && p.optInt("specialType") == 5 -> "liked"
        owner == uid -> "created"
        else -> "saved"
      }
      PlaylistSummary(
        id = pid,
        name = name,
        cover = media(p.optString("coverImgUrl"), 360),
        subtitle = "${p.optInt("trackCount")} 首歌曲",
        playCount = p.optLong("playCount"),
        group = group
      )
    }
  }

  suspend fun fetchLikedIds(uid: Long): Set<String> {
    if (sessionCookie.isEmpty() || uid <= 0L) return emptySet()
    val arr = fetchApi("song/like/get?uid=$uid&timestamp=${System.currentTimeMillis()}").optJSONArray("ids") ?: return emptySet()
    return buildSet {
      for (i in 0 until arr.length()) add(arr.optLong(i).toString())
    }
  }

  suspend fun setCloudLiked(songId: String, liked: Boolean): Boolean {
    if (sessionCookie.isEmpty()) return false
    return runCatching {
      fetchApi("song/like?trackId=$songId&like=$liked&timestamp=${System.currentTimeMillis()}")
      true
    }.getOrDefault(false)
  }

  suspend fun comments(id: String, offset: Int): CommentPage {
    require(id.toLong() > 0 && offset >= 0)
    val json = fetchApi("v1/resource/comments/R_SO_4_$id?limit=20&offset=$offset&timestamp=" + System.currentTimeMillis())
    check(json.optInt("code") == 200)
    val dates = java.text.SimpleDateFormat("yyyy-MM-dd HH:mm", java.util.Locale.CHINA)
    fun rows(key: String): List<SongComment> {
      val list = json.optJSONArray(key) ?: return emptyList()
      return (0 until list.length()).mapNotNull { i ->
        val row = list.optJSONObject(i) ?: return@mapNotNull null
        val cid = row.optLong("commentId", 0)
        val user = row.optJSONObject("user")
        if (cid <= 0 || row.isNull("content") || row.optString("content").isBlank()) return@mapNotNull null
        val parent = row.optJSONArray("beReplied")?.optJSONObject(0)
        val quote = if (parent == null || parent.isNull("content")) null else
          "@" + (parent.optJSONObject("user")?.optString("nickname") ?: "网易云用户") + "　" + parent.optString("content")
        SongComment(cid, user?.optString("nickname") ?: "网易云用户", media(user?.optString("avatarUrl"), 96),
          row.optString("content"), dates.format(java.util.Date(row.optLong("time"))), quote,
          row.optBoolean("liked"), row.optInt("likedCount"))
      }.distinctBy { it.id }
    }
    val count = json.optJSONArray("comments")?.length() ?: 0
    return CommentPage(rows("hotComments"), rows("comments"), json.optInt("total"),
      if (count > 0 && json.optBoolean("more")) offset + count else null)
  }

  private suspend fun writeComment(id: String, path: String, params: String) {
    check(sessionCookie.isNotEmpty() && id.toLong() > 0)
    val csrf = sessionCookie.split(';').map { it.trim() }.firstOrNull { it.startsWith("__csrf=") }?.substringAfter('=').orEmpty()
    val box = fetchFull("https://music.163.com/api/$path", method = "POST",
      formBody = "threadId=R_SO_4_$id&csrf_token=" + encode(csrf) + "&" + params)
    check(JSONObject(box.body).optInt("code") == 200)
  }

  suspend fun postComment(id: String, text: String, reply: Long?) {
    require(text.trim().length in 1..140)
    val action = if (reply == null) "add" else "reply"
    writeComment(id, "resource/comments/$action", "content=" + encode(text.trim()) + (reply?.let { "&commentId=$it" } ?: ""))
  }

  suspend fun likeComment(id: String, cid: Long, liked: Boolean) {
    writeComment(id, if (liked) "v1/comment/like" else "v1/comment/unlike", "commentId=$cid")
  }

  suspend fun createUserPlaylist(name: String, isPrivate: Boolean): PlaylistSummary? {
    if (sessionCookie.isEmpty()) return null
    val clean = name.trim()
    if (clean.isEmpty()) return null
    val body = "name=${encode(clean)}&privacy=${if (isPrivate) "10" else "0"}&type=NORMAL"
    val box = fetchFull(
      "https://music.163.com/api/playlist/create?timestamp=${System.currentTimeMillis()}",
      withCookie = true,
      timeoutMs = 12000,
      method = "POST",
      formBody = body
    )
    val json = JSONObject(box.body)
    if (json.optInt("code", 0) != 200) return null
    val pl = json.optJSONObject("playlist")
    val pid = pl?.optLong("id", 0L)?.takeIf { it > 0L } ?: json.optLong("id", 0L)
    if (pid <= 0L) return null
    return PlaylistSummary(
      id = pid,
      name = pl?.optString("name").orEmpty().ifBlank { clean },
      cover = media(pl?.optString("coverImgUrl"), 360),
      subtitle = "0 首歌曲",
      playCount = 0L,
      group = "created"
    )
  }

  suspend fun deleteUserPlaylist(id: Long): Boolean {
    if (sessionCookie.isEmpty() || id <= 0L) return false
    val box = fetchFull(
      "https://music.163.com/api/playlist/remove?timestamp=${System.currentTimeMillis()}",
      withCookie = true,
      timeoutMs = 12000,
      method = "POST",
      formBody = "ids=${encode("[$id]")}"
    )
    return runCatching { JSONObject(box.body).optInt("code", 0) == 200 }.getOrDefault(false)
  }

  suspend fun editPlaylistTracks(playlistId: Long, songId: String, op: String): Boolean {
    if (sessionCookie.isEmpty() || playlistId <= 0L || songId.isBlank()) return false
    suspend fun runOnce(idsJson: String): Int {
      val box = fetchFull(
        "https://music.163.com/api/playlist/manipulate/tracks?timestamp=${System.currentTimeMillis()}",
        withCookie = true,
        timeoutMs = 12000,
        method = "POST",
        formBody = "op=$op&pid=$playlistId&trackIds=${encode(idsJson)}&imme=true"
      )
      val json = JSONObject(box.body)
      return json.optJSONObject("body")?.optInt("code", 0)?.takeIf { it > 0 } ?: json.optInt("code", 0)
    }
    var code = runCatching { runOnce("[$songId]") }.getOrDefault(0)
    if (code == 512) {
      code = runCatching { runOnce("[$songId,$songId]") }.getOrDefault(0)
    }
    return code == 200 || code == 502
  }

  suspend fun editPlaylistTracksBatch(playlistId: Long, songIds: List<String>, op: String): Boolean {
    if (sessionCookie.isEmpty() || playlistId <= 0L) return false
    val unique = songIds.filter { it.isNotBlank() }.distinct()
    if (unique.isEmpty()) return false
    var anyOk = false
    for (chunk in unique.chunked(100)) {
      if (chunk.size == 1) {
        if (editPlaylistTracks(playlistId, chunk[0], op)) anyOk = true
        continue
      }
      val idsJson = chunk.joinToString(",", prefix = "[", postfix = "]")
      val code = runCatching {
        val box = fetchFull(
          "https://music.163.com/api/playlist/manipulate/tracks?timestamp=${System.currentTimeMillis()}",
          withCookie = true,
          timeoutMs = 15000,
          method = "POST",
          formBody = "op=$op&pid=$playlistId&trackIds=${encode(idsJson)}&imme=true"
        )
        val json = JSONObject(box.body)
        json.optJSONObject("body")?.optInt("code", 0)?.takeIf { it > 0 } ?: json.optInt("code", 0)
      }.getOrDefault(0)
      if (code == 200 || code == 502) anyOk = true
    }
    return anyOk
  }

  suspend fun fetchHeartbeatTracks(seedSongId: String, likedPlaylistId: Long): List<Song> {
    if (sessionCookie.isEmpty() || likedPlaylistId <= 0L || seedSongId.isBlank()) return emptyList()
    val body = "songId=$seedSongId&type=fromPlayOne&playlistId=$likedPlaylistId&startMusicId=$seedSongId&count=1"
    val box = fetchFull(
      "https://music.163.com/api/playmode/intelligence/list?timestamp=${System.currentTimeMillis()}",
      withCookie = true,
      timeoutMs = 12000,
      method = "POST",
      formBody = body
    )
    val arr = JSONObject(box.body).optJSONArray("data") ?: return emptyList()
    val seen = HashSet<String>()
    return (0 until arr.length()).mapNotNull {
      val info = arr.optJSONObject(it)?.optJSONObject("songInfo") ?: return@mapNotNull null
      val song = parseSong(info) ?: return@mapNotNull null
      if (seen.add(song.id)) song else null
    }
  }

  // --- Discovery, Search & Artist ---

  suspend fun fetchRecommendedPlaylists(limit: Int = 12): List<PlaylistSummary> {
    val arr = fetchApi("personalized/playlist?limit=$limit").optJSONArray("result") ?: return emptyList()
    return (0 until arr.length()).mapNotNull { idx ->
      val item = arr.optJSONObject(idx) ?: return@mapNotNull null
      val id = item.optLong("id", 0L)
      val name = item.optString("name")
      if (id <= 0L || name.isBlank()) return@mapNotNull null
      val count = item.optLong("playCount")
      PlaylistSummary(
        id = id,
        name = name,
        cover = media(item.optString("picUrl"), 360),
        subtitle = item.optString("copywriter").ifBlank { "${formatPlayCount(count)} 次播放" },
        playCount = count
      )
    }
  }

  suspend fun fetchTopCharts(limit: Int = 8): List<PlaylistSummary> {
    val arr = fetchApi("toplist").optJSONArray("list") ?: return emptyList()
    return (0 until minOf(arr.length(), limit)).mapNotNull { idx ->
      val item = arr.optJSONObject(idx) ?: return@mapNotNull null
      val id = item.optLong("id", 0L)
      val name = item.optString("name")
      if (id <= 0L || name.isBlank()) return@mapNotNull null
      PlaylistSummary(
        id = id,
        name = name,
        cover = media(item.optString("coverImgUrl"), 360),
        subtitle = item.optString("updateFrequency").ifBlank { "官方榜单" },
        playCount = item.optLong("playCount")
      )
    }
  }

  suspend fun fetchNewSongs(limit: Int = 12): List<Song> {
    val arr = fetchApi("personalized/newsong?limit=$limit").optJSONArray("result") ?: return emptyList()
    return (0 until arr.length()).mapNotNull { idx ->
      val item = arr.optJSONObject(idx) ?: return@mapNotNull null
      val song = item.optJSONObject("song") ?: return@mapNotNull null
      parseSong(song, item.optString("picUrl"))
    }
  }

  private suspend fun fetchSongsByIds(ids: List<Long>): List<Song> {
    val result = mutableListOf<Song>()
    for (chunk in ids.chunked(400)) {
      val jsonList = chunk.joinToString(",", prefix = "[", postfix = "]") { "{\"id\":$it}" }
      val box = runCatching {
        fetchFull(
          "https://music.163.com/api/v3/song/detail",
          withCookie = true,
          timeoutMs = 15000,
          method = "POST",
          formBody = "c=${encode(jsonList)}"
        )
      }.getOrNull() ?: continue
      val arr = runCatching { JSONObject(box.body).optJSONArray("songs") }.getOrNull() ?: continue
      for (i in 0 until arr.length()) {
        arr.optJSONObject(i)?.let { parseSong(it) }?.let { result.add(it) }
      }
    }
    return result
  }

  suspend fun fetchPlaylistDetail(id: Long): PlaylistDetail {
    var body = runCatching { fetchApi("v6/playlist/detail?id=$id&n=100000&s=8").optJSONObject("playlist") }.getOrNull()
    val hasInitial = body != null && ((body.optJSONArray("tracks")?.length() ?: 0) > 0 || (body.optJSONArray("trackIds")?.length() ?: 0) > 0)
    if (!hasInitial) {
      val fallback = fetchApi("playlist/detail?id=$id")
      body = fallback.optJSONObject("result") ?: fallback.optJSONObject("playlist") ?: body
    }
    val arr = body?.optJSONArray("tracks") ?: JSONArray()
    val byId = LinkedHashMap<String, Song>()
    val initialTracks = mutableListOf<Song>()
    for (i in 0 until arr.length()) {
      val song = arr.optJSONObject(i)?.let { parseSong(it) } ?: continue
      initialTracks.add(song)
      byId[song.id] = song
    }
    val rawIds = body?.optJSONArray("trackIds")
    val finalTracks = if (rawIds != null && rawIds.length() > initialTracks.size) {
      val orderedIds = (0 until rawIds.length()).mapNotNull { idx ->
        rawIds.optJSONObject(idx)?.optLong("id", 0L)?.takeIf { it > 0L }
      }
      val missing = orderedIds.filter { !byId.containsKey(it.toString()) }
      if (missing.isNotEmpty()) {
        for (song in fetchSongsByIds(missing)) byId[song.id] = song
      }
      val merged = orderedIds.mapNotNull { byId[it.toString()] }
      if (merged.size > initialTracks.size) merged else initialTracks
    } else {
      initialTracks
    }
    return PlaylistDetail(
      id = body?.optLong("id", id) ?: id,
      name = body?.optString("name").orEmpty().ifBlank { "精选歌单" },
      cover = media(body?.optString("coverImgUrl"), 500),
      description = body?.optString("description").orEmpty().replace(Regex("\\s+"), " ").trim(),
      tracks = finalTracks
    )
  }

  suspend fun searchSongs(query: String): List<Song> {
    val arr = fetchApi("cloudsearch/pc?type=1&limit=30&s=${encode(query)}")
      .optJSONObject("result")?.optJSONArray("songs") ?: return emptyList()
    return (0 until arr.length()).mapNotNull { parseSong(arr.getJSONObject(it)) }
  }

  suspend fun searchArtists(query: String): List<ArtistRef> {
    val arr = fetchApi("cloudsearch/pc?type=100&limit=24&s=${encode(query)}")
      .optJSONObject("result")?.optJSONArray("artists") ?: return emptyList()
    return (0 until arr.length()).mapNotNull { idx ->
      val a = arr.optJSONObject(idx) ?: return@mapNotNull null
      val id = a.optLong("id", 0L)
      val name = a.optString("name")
      if (id <= 0L || name.isBlank()) return@mapNotNull null
      ArtistRef(
        id = id,
        name = name,
        cover = media(a.optString("picUrl").ifBlank { a.optString("img1v1Url") }, 240),
        description = a.optString("briefDesc")
      )
    }
  }

  suspend fun searchPlaylists(query: String): List<PlaylistSummary> {
    val arr = fetchApi("cloudsearch/pc?type=1000&limit=24&s=${encode(query)}")
      .optJSONObject("result")?.optJSONArray("playlists") ?: return emptyList()
    return (0 until arr.length()).mapNotNull { idx ->
      val p = arr.optJSONObject(idx) ?: return@mapNotNull null
      val id = p.optLong("id", 0L)
      val name = p.optString("name")
      if (id <= 0L || name.isBlank()) return@mapNotNull null
      val count = p.optLong("playCount")
      PlaylistSummary(
        id = id,
        name = name,
        cover = media(p.optString("coverImgUrl"), 360),
        subtitle = "${p.optInt("trackCount")} 首 · ${formatPlayCount(count)} 次播放",
        playCount = count
      )
    }
  }

  suspend fun fetchArtistDetail(id: Long): ArtistDetail {
    val profile = runCatching { fetchApi("v1/artist/$id") }.getOrNull()
    val top = runCatching { fetchApi("artist/top/song?id=$id") }.getOrNull()
    val arr = top?.optJSONArray("songs")?.takeIf { it.length() > 0 }
      ?: profile?.optJSONArray("hotSongs") ?: JSONArray()
    val songs = (0 until arr.length()).mapNotNull { parseSong(arr.getJSONObject(it)) }
    val artist = profile?.optJSONObject("artist")
    return ArtistDetail(
      id = artist?.optLong("id", id) ?: id,
      name = artist?.optString("name").orEmpty().ifBlank { "艺人主页" },
      cover = media(artist?.optString("picUrl").orEmpty().ifBlank { artist?.optString("img1v1Url").orEmpty() }, 400),
      description = artist?.optString("briefDesc").orEmpty().replace(Regex("\\s+"), " ").trim(),
      songs = songs
    )
  }

  // --- Stream Resolution ---

  private fun returnedQuality(level: String?, br: Int, fallback: AudioQuality): AudioQuality = when {
    level in listOf("hires", "jyeffect", "sky", "jymaster") -> AudioQuality.HIRES
    level == "lossless" || br >= 700_000 -> AudioQuality.LOSSLESS
    level == "exhigh" || br >= 256_000 -> AudioQuality.EXHIGH
    level == "standard" || br > 0 -> AudioQuality.STANDARD
    else -> fallback
  }

  suspend fun resolveStream(id: String, quality: AudioQuality): StreamResolution? {
    runCatching {
      val v1 = fetchApi("song/enhance/player/url/v1?encodeType=flac&level=${quality.apiLevel}&ids=%5B$id%5D")
      val entry = v1.optJSONArray("data")?.optJSONObject(0)
      val url = media(entry?.optString("url"))
      if (url != null) {
        val trial = entry?.optJSONObject("freeTrialInfo")
        val isTrial = trial != null && trial.optDouble("end", 0.0) > trial.optDouble("start", 0.0)
        return StreamResolution(url, returnedQuality(entry?.optString("level"), entry?.optInt("br", 0) ?: 0, quality), isTrial)
      }
    }
    val bitrates = if (quality == AudioQuality.STANDARD) listOf(128000) else listOf(quality.bitrate, 320000, 128000).distinct()
    for (br in bitrates) {
      runCatching {
        val res = fetchApi("song/enhance/player/url?br=$br&ids=%5B$id%5D")
        val entry = res.optJSONArray("data")?.optJSONObject(0)
        val url = media(entry?.optString("url"))
        if (url != null) {
          val trial = entry?.optJSONObject("freeTrialInfo")
          val isTrial = trial != null && trial.optDouble("end", 0.0) > trial.optDouble("start", 0.0)
          return StreamResolution(url, returnedQuality(entry?.optString("level"), entry?.optInt("br", 0) ?: 0, quality), isTrial)
        }
      }
    }
    return null
  }

  // --- AMLL TTML + NetEase Lyrics ---

  private fun decodeEntities(text: String): String = text
    .replace("&amp;", "&")
    .replace("&lt;", "<")
    .replace("&gt;", ">")
    .replace("&quot;", "\"")
    .replace("&apos;", "'")
    .replace("&#39;", "'")

  internal fun parseTtmlTimestamp(raw: String): Long {
    val clean = raw.trim()
    if (clean.isEmpty()) return 0L
    if (clean.endsWith("ms")) return clean.dropLast(2).toDoubleOrNull()?.roundToInt()?.toLong() ?: 0L
    if (clean.endsWith("s")) return ((clean.dropLast(1).toDoubleOrNull() ?: 0.0) * 1000.0).roundToInt().toLong()
    val parts = clean.split(":")
    return when (parts.size) {
      3 -> (((parts[0].toDoubleOrNull() ?: 0.0) * 3600 + (parts[1].toDoubleOrNull() ?: 0.0) * 60 + (parts[2].toDoubleOrNull() ?: 0.0)) * 1000).toLong()
      2 -> (((parts[0].toDoubleOrNull() ?: 0.0) * 60 + (parts[1].toDoubleOrNull() ?: 0.0)) * 1000).toLong()
      else -> ((clean.toDoubleOrNull() ?: 0.0) * 1000).toLong()
    }
  }

  private fun attrValue(attrs: String, name: String): String {
    val regex = Regex("""(?:^|\s)(?:[\w-]+:)?$name\s*=\s*["']([^"']*)["']""", RegexOption.IGNORE_CASE)
    return regex.find(attrs)?.groupValues?.getOrNull(1).orEmpty()
  }

  private fun stripTags(raw: String): String = decodeEntities(raw.replace(Regex("<[^>]+>"), ""))

  private data class TtmlSpanNode(val attrs: String, val body: String, val trailingSpace: String)
  private data class TtmlSpanContent(
    val words: List<LyricWord>,
    val translation: String,
    val romanization: String,
    val bgSpans: List<TtmlSpanNode>
  )

  private fun extractTopLevelSpans(xml: String): List<TtmlSpanNode> {
    val result = mutableListOf<TtmlSpanNode>()
    val tagRegex = Regex("""<(/?)(?:\w+:)?span\b([^>]*)>""", RegexOption.IGNORE_CASE)
    var depth = 0
    var openAttrs = ""
    var bodyStart = -1
    for (m in tagRegex.findAll(xml)) {
      val isClose = m.groupValues[1] == "/"
      val attrs = m.groupValues[2]
      val isSelfClosing = !isClose && attrs.trimEnd().endsWith("/")
      if (!isClose) {
        if (depth == 0 && !isSelfClosing) {
          openAttrs = attrs
          bodyStart = m.range.last + 1
        }
        if (!isSelfClosing) depth++
      } else if (depth > 0) {
        depth--
        if (depth == 0 && bodyStart >= 0) {
          val body = xml.substring(bodyStart, m.range.first)
          val nextPos = m.range.last + 1
          val trailingSpace = if (nextPos < xml.length && xml[nextPos].isWhitespace()) " " else ""
          result.add(TtmlSpanNode(openAttrs, body, trailingSpace))
          bodyStart = -1
        }
      }
    }
    return result
  }

  private fun parseTtmlSpanContent(inner: String): TtmlSpanContent {
    var translation = ""
    var romanization = ""
    val words = mutableListOf<LyricWord>()
    val bgSpans = mutableListOf<TtmlSpanNode>()
    for (sp in extractTopLevelSpans(inner)) {
      when (attrValue(sp.attrs, "role").lowercase()) {
        "x-translation" -> translation = stripTags(sp.body).trim()
        "x-roman" -> romanization = stripTags(sp.body).trim()
        "x-bg" -> bgSpans.add(sp)
        else -> {
          val wBegin = attrValue(sp.attrs, "begin")
          val rawText = stripTags(sp.body)
          val wText = if (sp.trailingSpace.isNotEmpty() && !rawText.endsWith(" ")) rawText + " " else rawText
          if (wBegin.isNotEmpty() && rawText.trim().isNotEmpty()) {
            val ws = parseTtmlTimestamp(wBegin)
            val wEnd = attrValue(sp.attrs, "end")
            val we = if (wEnd.isNotEmpty()) parseTtmlTimestamp(wEnd) else ws + 300L
            words.add(LyricWord(ws, maxOf(we, ws + 60L), wText))
          }
        }
      }
    }
    return TtmlSpanContent(words, translation, romanization, bgSpans)
  }

  internal fun parseTtmlLyrics(xml: String): List<LyricLine> {
    val lines = mutableListOf<LyricLine>()
    val pRegex = Regex("""<(?:\w+:)?p\b([^>]*)>([\s\S]*?)</(?:\w+:)?p>""", RegexOption.IGNORE_CASE)
    for (pMatch in pRegex.findAll(xml)) {
      val attrs = pMatch.groupValues[1]
      val inner = pMatch.groupValues[2]
      val beginRaw = attrValue(attrs, "begin")
      if (beginRaw.isEmpty()) continue
      val startMs = parseTtmlTimestamp(beginRaw)
      val endRaw = attrValue(attrs, "end")
      val endMs = if (endRaw.isNotEmpty()) parseTtmlTimestamp(endRaw) else startMs + 4000L
      val agentRaw = attrValue(attrs, "agent").lowercase()
      val agent = if (agentRaw == "v2" || agentRaw.endsWith("2")) "v2" else "v1"

      val parsed = parseTtmlSpanContent(inner)
      val lineText = if (parsed.words.isNotEmpty()) {
        parsed.words.joinToString("") { it.text }.trim()
      } else if (parsed.bgSpans.isEmpty()) {
        stripTags(
          inner.replace(
            Regex("""<(?:\w+:)?span\b[^>]*role\s*=\s*["']x-(?:translation|roman|bg)["'][^>]*>[\s\S]*?</(?:\w+:)?span>""", RegexOption.IGNORE_CASE),
            ""
          )
        ).trim()
      } else {
        ""
      }
      if (lineText.isNotEmpty()) {
        val mainEnd = if (parsed.bgSpans.isNotEmpty() && parsed.words.isNotEmpty()) parsed.words.last().endMs else endMs
        lines.add(LyricLine(startMs, maxOf(mainEnd, startMs + 500L), lineText, parsed.translation, parsed.romanization, agent, parsed.words))
      }

      for (bg in parsed.bgSpans) {
        val bgBeginRaw = attrValue(bg.attrs, "begin")
        val bgEndRaw = attrValue(bg.attrs, "end")
        val bgInner = parseTtmlSpanContent(bg.body)
        val bgText = if (bgInner.words.isNotEmpty()) {
          bgInner.words.joinToString("") { it.text }.trim()
        } else {
          stripTags(
            bg.body.replace(
              Regex("""<(?:\w+:)?span\b[^>]*role\s*=\s*["']x-(?:translation|roman)["'][^>]*>[\s\S]*?</(?:\w+:)?span>""", RegexOption.IGNORE_CASE),
              ""
            )
          ).trim()
        }
        if (bgText.isNotEmpty()) {
          val bgStart = if (bgBeginRaw.isNotEmpty()) parseTtmlTimestamp(bgBeginRaw) else bgInner.words.firstOrNull()?.startMs ?: startMs
          val bgEnd = if (bgEndRaw.isNotEmpty()) parseTtmlTimestamp(bgEndRaw) else bgInner.words.lastOrNull()?.endMs ?: endMs
          lines.add(LyricLine(bgStart, maxOf(bgEnd, bgStart + 400L), bgText, bgInner.translation, bgInner.romanization, agent, bgInner.words, isBackground = true))
        }
      }
    }
    return lines.sortedWith(compareBy<LyricLine> { it.timeMs }.thenBy { if (it.isBackground) 1 else 0 })
  }

  internal fun parseTimedLrc(raw: String): List<Pair<Long, String>> {
    val entries = mutableListOf<Pair<Long, String>>()
    val tagRegex = Regex("""\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?]""")
    for (row in raw.lineSequence()) {
      val trimmed = row.trim()
      if (trimmed.isEmpty()) continue
      val matches = tagRegex.findAll(trimmed).toList()
      if (matches.isEmpty()) continue
      val text = trimmed.replace(Regex("""\[[^\]]*]"""), "").trim()
      if (text.isEmpty()) continue
      for (m in matches) {
        val min = m.groupValues[1].toLong()
        val sec = m.groupValues[2].toLong()
        val frac = m.groupValues[3]
        val ms = when (frac.length) {
          0 -> 0L
          1 -> frac.toLong() * 100L
          2 -> frac.toLong() * 10L
          else -> frac.take(3).toLong()
        }
        entries.add(min * 60_000L + sec * 1000L + ms to text)
      }
    }
    return entries.sortedBy { it.first }
  }

  internal fun alignExtra(lines: List<LyricLine>, extras: List<Pair<Long, String>>, isTranslation: Boolean): List<LyricLine> {
    if (extras.isEmpty()) return lines
    var cursor = 0
    return lines.map { line ->
      while (cursor < extras.size && extras[cursor].first < line.timeMs - 180L) cursor++
      if (cursor < extras.size && abs(extras[cursor].first - line.timeMs) <= 180L) {
        val matched = extras[cursor++].second
        if (isTranslation && line.translation.isEmpty()) line.copy(translation = matched)
        else if (!isTranslation && line.romanization.isEmpty()) line.copy(romanization = matched)
        else line
      } else line
    }
  }

  fun activeLyricIndex(lines: List<LyricLine>, elapsedMs: Long): Int {
    if (lines.isEmpty()) return -1
    var low = 0
    var high = lines.lastIndex
    var result = -1
    while (low <= high) {
      val mid = (low + high) ushr 1
      if (lines[mid].timeMs <= elapsedMs + 180L) {
        result = mid
        low = mid + 1
      } else {
        high = mid - 1
      }
    }
    return result
  }

  private fun normalizeKey(text: String): String =
    text.lowercase().replace(Regex("""[（(【\[][^）)\]】]*[）)\]】]"""), " ")
      .replace(Regex("""[\s\-_/·.,!?'":;~`]+"""), "")

  private fun cleanTitle(text: String): String =
    text.replace(Regex("""[（(【\[][^）)\]】]*[）)\]】]"""), " ").replace(Regex("""\s+"""), " ").trim()

  private suspend fun fetchAmllByFilename(filename: String): List<LyricLine> {
    if (filename.isBlank()) return emptyList()
    runCatching {
      val box = fetchFull("https://api.amll.dev/v1/lyrics/get?filename=${encode(filename)}", false, 6000)
      val xml = if (box.body.contains("<tt")) box.body
      else JSONObject(box.body).optJSONObject("data")?.optString("lyrics").orEmpty()
      if (xml.contains("<tt")) {
        val parsed = parseTtmlLyrics(xml)
        if (parsed.isNotEmpty()) return parsed
      }
    }
    runCatching {
      val box = fetchFull("https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/raw-lyrics/${encode(filename)}", false, 5000)
      if (box.body.contains("<tt")) {
        val parsed = parseTtmlLyrics(box.body)
        if (parsed.isNotEmpty()) return parsed
      }
    }
    return emptyList()
  }

  private suspend fun fetchAmllTtml(id: String, title: String = "", artists: String = ""): List<LyricLine> {
    runCatching {
      val box = fetchFull("https://api.amll.dev/v1/lyrics/get?ncmMusicId=$id", false, 5500)
      val xml = if (box.body.contains("<tt")) box.body
      else JSONObject(box.body).optJSONObject("data")?.optString("lyrics").orEmpty()
      if (xml.contains("<tt")) {
        val parsed = parseTtmlLyrics(xml)
        if (parsed.isNotEmpty()) return parsed
      }
    }
    runCatching {
      val box = fetchFull("https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/ncm-lyrics/$id.ttml", false, 5000)
      if (box.body.contains("<tt")) {
        val parsed = parseTtmlLyrics(box.body)
        if (parsed.isNotEmpty()) return parsed
      }
    }
    val cleaned = cleanTitle(title)
    if (cleaned.isNotEmpty()) {
      runCatching {
        val box = fetchFull("https://api.amll.dev/v1/lyrics/search?musicName=${encode(cleaned)}&pageSize=30&page=1", false, 6000)
        val root = JSONObject(box.body)
        val items = root.optJSONObject("data")?.optJSONArray("items")
          ?: root.optJSONArray("items")
          ?: root.optJSONArray("data")
        if (items != null) {
          val targetTitle = normalizeKey(title)
          val targetArtists = artists.split(Regex("""[/、,&]""")).map { normalizeKey(it) }.filter { it.isNotEmpty() }
          var bestFile = ""
          var bestScore = -1
          for (i in 0 until items.length()) {
            val item = items.optJSONObject(i) ?: continue
            val fn = item.optString("filename")
            if (fn.isBlank()) continue
            var score = 0
            val ncmIds = item.optJSONArray("ncmMusicIds")
            if (ncmIds != null) {
              for (j in 0 until ncmIds.length()) {
                if (ncmIds.optString(j) == id) score += 100
              }
            }
            val names = item.optJSONArray("musicNames")
            var titleMatched = false
            if (names != null) {
              for (j in 0 until names.length()) {
                val nk = normalizeKey(names.optString(j))
                if (nk == targetTitle && targetTitle.isNotEmpty()) {
                  score += 20; titleMatched = true; break
                } else if (nk.isNotEmpty() && targetTitle.isNotEmpty() && (nk.contains(targetTitle) || targetTitle.contains(nk))) {
                  score += 8; titleMatched = true
                }
              }
            }
            if (!titleMatched && score < 100) continue
            val arts = item.optJSONArray("artistNames")
            if (arts != null && targetArtists.isNotEmpty()) {
              outer@ for (j in 0 until arts.length()) {
                val ak = normalizeKey(arts.optString(j))
                for (ta in targetArtists) {
                  if (ak.isNotEmpty() && (ak.contains(ta) || ta.contains(ak))) {
                    score += 15; break@outer
                  }
                }
              }
            }
            if (score > bestScore) {
              bestScore = score
              bestFile = fn
            }
          }
          if (bestFile.isNotEmpty() && bestScore >= 15) {
            val found = fetchAmllByFilename(bestFile)
            if (found.isNotEmpty()) return found
          }
        }
      }
    }
    return emptyList()
  }

  suspend fun fetchLyrics(
    id: String,
    sourcePref: LyricSourcePref = LyricSourcePref.AUTO,
    title: String = "",
    artists: String = ""
  ): ParsedLyrics {
    val netease = runCatching { fetchApi("song/lyric?lv=-1&tv=-1&rv=-1&id=$id") }.getOrNull()
    val trans = parseTimedLrc(netease?.optJSONObject("tlyric")?.optString("lyric").orEmpty())
    val roman = parseTimedLrc(netease?.optJSONObject("romalrc")?.optString("lyric").orEmpty())

    if (sourcePref == LyricSourcePref.AUTO) {
      val amll = fetchAmllTtml(id, title, artists)
      if (amll.isNotEmpty()) {
        val enriched = alignExtra(alignExtra(amll, trans, true), roman, false)
        return ParsedLyrics(enriched, "", synced = true, source = "amll")
      }
    }

    val rawMain = netease?.optJSONObject("lrc")?.optString("lyric").orEmpty()
    val timed = parseTimedLrc(rawMain)
    if (timed.isNotEmpty()) {
      val base = timed.mapIndexed { idx, (time, text) ->
        val nextTime = timed.getOrNull(idx + 1)?.first ?: (time + 5000L)
        LyricLine(time, maxOf(nextTime, time + 500L), text)
      }
      val enriched = alignExtra(alignExtra(base, trans, true), roman, false)
      return ParsedLyrics(enriched, "", synced = true, source = "netease")
    }

    val plain = rawMain.replace(Regex("""\[[^\]]*]"""), "").trim()
    return ParsedLyrics(emptyList(), plain.ifBlank { "暂无歌词" }, synced = false, source = "netease")
  }
}
