package com.youtiaomusic.app

import android.net.Uri
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject

data class Song(val id: String, val title: String, val artists: String, val cover: String?)

object Catalog {
  private fun media(raw: String): String? {
    val uri = Uri.parse(raw)
    val host = uri.host ?: return null
    if (uri.scheme !in listOf("http", "https") || uri.userInfo != null || uri.port != -1) return null
    if (listOf("music.126.net", "music.163.com").none { host == it || host.endsWith(".$it") }) return null
    return uri.buildUpon().scheme("https").build().toString()
  }

  private suspend fun fetch(path: String) = withContext(Dispatchers.IO) {
    val request = URL("https://music.163.com/api/$path").openConnection() as HttpsURLConnection
    try {
      request.connectTimeout = 8000
      request.readTimeout = 12000
      request.setRequestProperty("Referer", "https://music.163.com/")
      request.inputStream.bufferedReader().use { JSONObject(it.readText()) }
    } finally {
      request.disconnect()
    }
  }

  suspend fun search(query: String): List<Song> {
    val songs = fetch("cloudsearch/pc?type=1&limit=30&s=${Uri.encode(query)}")
      .getJSONObject("result").optJSONArray("songs") ?: return emptyList()
    return List(songs.length()) { i ->
      val song = songs.getJSONObject(i)
      val artists = song.getJSONArray("ar")
      Song(song.getString("id"), song.getString("name"),
        (0 until artists.length()).joinToString("、") { artists.getJSONObject(it).getString("name") },
        media(song.getJSONObject("al").optString("picUrl")))
    }
  }

  suspend fun urls(ids: List<String>): Map<String, String> {
    require(ids.all { it.matches(Regex("[1-9][0-9]{0,19}")) })
    val query = Uri.encode(ids.joinToString(",", "[", "]"))
    val data = fetch("song/enhance/player/url?br=128000&ids=$query").getJSONArray("data")
    return buildMap {
      for (i in 0 until data.length()) {
        val entry = data.getJSONObject(i)
        media(entry.optString("url"))?.let { put(entry.getString("id"), it) }
      }
    }
  }

  suspend fun lyrics(id: String): String = fetch("song/lyric?id=$id&lv=-1&tv=-1")
    .optJSONObject("lrc")?.optString("lyric").orEmpty().replace(Regex("""\[[^\]]*\]"""), "").trim()
}
