package com.youtiaomusic.app

import java.io.ByteArrayOutputStream
import java.net.URL
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.util.Calendar
import java.util.TimeZone
import javax.net.ssl.HttpsURLConnection
import org.json.JSONObject

object AudioTagger {
  data class TagMeta(
    val title: String,
    val artist: String,
    val album: String,
    val coverUrl: String?,
    val explicit: Boolean = false,
    val trackNumber: Int = 0,
    val discNumber: Int = 0,
    val year: Int = 0,
    val genres: List<String> = emptyList()
  )

  private data class ExtraTags(
    val trackNumber: Int = 0,
    val discNumber: Int = 0,
    val year: Int = 0,
    val genres: List<String> = emptyList()
  )

  private fun parsePositiveInt(raw: Any?): Int = when (raw) {
    is Number -> raw.toInt().takeIf { it in 1..65_535 } ?: 0
    is String -> Regex("^\\s*0*([1-9]\\d{0,4})(?:\\s*/\\s*\\d+)?\\s*$").matchEntire(raw)
      ?.groupValues?.getOrNull(1)?.toIntOrNull()?.takeIf { it in 1..65_535 } ?: 0
    else -> 0
  }

  private fun yearFromPublishTime(ms: Long): Int {
    if (ms <= 0L) return 0
    val cal = Calendar.getInstance(TimeZone.getTimeZone("GMT+08:00"))
    cal.timeInMillis = ms
    val y = cal.get(Calendar.YEAR)
    return if (y in 1900..2100) y else 0
  }

  private fun fetchJson(url: String, postBody: String? = null): JSONObject? = runCatching {
    val conn = URL(url).openConnection() as HttpsURLConnection
    try {
      conn.connectTimeout = 4000
      conn.readTimeout = 4500
      conn.setRequestProperty("Referer", "https://music.163.com/")
      conn.setRequestProperty("User-Agent", "Mozilla/5.0")
      if (postBody != null) {
        conn.requestMethod = "POST"
        conn.doOutput = true
        conn.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
        conn.outputStream.use { it.write(postBody.toByteArray(StandardCharsets.UTF_8)) }
      }
      if (conn.responseCode != 200) return@runCatching null
      val text = conn.inputStream.bufferedReader(StandardCharsets.UTF_8).use { it.readText() }
      JSONObject(text)
    } finally {
      conn.disconnect()
    }
  }.getOrNull()

  private fun fetchExtraTags(songId: Long): ExtraTags {
    if (songId <= 0L) return ExtraTags()
    var trackNo = 0
    var discNo = 0
    var publishTime = 0L
    var albumId = 0L
    val genres = LinkedHashSet<String>()

    val detail = fetchJson(
      "https://music.163.com/api/v3/song/detail",
      "c=" + URLEncoder.encode("[{\"id\":$songId}]", "UTF-8")
    )
    val songObj = detail?.optJSONArray("songs")?.optJSONObject(0)
    if (songObj != null) {
      trackNo = parsePositiveInt(songObj.opt("no"))
      discNo = parsePositiveInt(songObj.opt("cd"))
      publishTime = songObj.optLong("publishTime", 0L)
      albumId = songObj.optJSONObject("al")?.optLong("id", 0L) ?: 0L
    }

    val wiki = fetchJson("https://music.163.com/api/song/play/about/block/page?songId=$songId")
    val blocks = wiki?.optJSONObject("data")?.optJSONArray("blocks")
    if (blocks != null) {
      for (i in 0 until blocks.length()) {
        val blk = blocks.optJSONObject(i) ?: continue
        val code = blk.optString("code", "")
        if (code.isNotEmpty() && code != "SONG_PLAY_ABOUT_SONG_BASIC") continue
        val creatives = blk.optJSONArray("creatives") ?: continue
        for (j in 0 until creatives.length()) {
          val cr = creatives.optJSONObject(j) ?: continue
          if (cr.optString("creativeType", "") != "songTag") continue
          val resources = cr.optJSONArray("resources")
          if (resources != null) {
            for (k in 0 until resources.length()) {
              val title = resources.optJSONObject(k)?.optJSONObject("uiElement")
                ?.optJSONObject("mainTitle")?.optString("title", "")?.trim().orEmpty()
              if (title.isNotEmpty()) genres.add(title)
            }
          }
          val links = cr.optJSONObject("uiElement")?.optJSONArray("textLinks")
          if (links != null) {
            for (k in 0 until links.length()) {
              val text = links.optJSONObject(k)?.optString("text", "")?.trim().orEmpty()
              if (text.isNotEmpty()) genres.add(text)
            }
          }
        }
      }
    }

    if ((publishTime <= 0L || genres.isEmpty()) && albumId > 0L) {
      val albumObj = fetchJson("https://music.163.com/api/v1/album/$albumId")?.optJSONObject("album")
      if (albumObj != null) {
        if (publishTime <= 0L) publishTime = albumObj.optLong("publishTime", 0L)
        if (genres.isEmpty()) {
          albumObj.optString("tags", "").split(Regex("[,，/、;；]+")).forEach { part ->
            val clean = part.trim()
            if (clean.isNotEmpty()) genres.add(clean)
          }
        }
      }
    }
    return ExtraTags(trackNo, discNo, yearFromPublishTime(publishTime), genres.toList())
  }

  fun fetchCoverBytes(rawCoverUrl: String?): ByteArray? {
    val sized = Catalog.media(rawCoverUrl, 600) ?: return null
    return runCatching {
      val conn = URL(sized).openConnection() as HttpsURLConnection
      try {
        conn.connectTimeout = 5000
        conn.readTimeout = 7000
        conn.setRequestProperty("Referer", "https://music.163.com/")
        if (conn.responseCode != 200) return@runCatching null
        val bytes = conn.inputStream.use { it.readBytes() }
        if (bytes.size in 129..8_000_000 && (detectMime(bytes) == "image/png" ||
            (bytes[0] == 0xff.toByte() && bytes[1] == 0xd8.toByte() && bytes[2] == 0xff.toByte()))) bytes else null
      } finally {
        conn.disconnect()
      }
    }.getOrNull()
  }

  // Metadata precedes the audio frames. Keep memory bounded for lossless albums.
  fun copyTagged(input: java.io.InputStream, out: java.io.OutputStream, ext: String, song: Song) {
    if (ext == "mp3" || ext == "flac") {
      val prefix = ByteArray(2 * 1024 * 1024)
      var n = 0
      while (n < prefix.size) {
        val count = input.read(prefix, n, prefix.size - n)
        if (count <= 0) break
        n += count
      }
      val extra = fetchExtraTags(song.id.toLongOrNull() ?: 0L)
      out.write(embed(if (n == prefix.size) prefix else prefix.copyOf(n), ext,
        TagMeta(song.title, song.artists, song.album, song.cover, song.explicit,
          extra.trackNumber, extra.discNumber, extra.year, extra.genres)))
    }
    input.copyTo(out)
  }

  fun embed(raw: ByteArray, ext: String, meta: TagMeta): ByteArray {
    val lower = ext.lowercase()
    if (lower != "mp3" && lower != "flac") return raw
    val cover = fetchCoverBytes(meta.coverUrl)
    return runCatching {
      if (lower == "flac") embedFlac(raw, meta, cover) else embedMp3(raw, meta, cover)
    }.getOrDefault(raw)
  }

  private fun detectMime(img: ByteArray): String =
    if (img.size >= 4 && img[0] == 0x89.toByte() && img[1] == 0x50.toByte() && img[2] == 0x4E.toByte() && img[3] == 0x47.toByte()) {
      "image/png"
    } else {
      "image/jpeg"
    }

  private fun uint32BE(v: Int): ByteArray = byteArrayOf(
    ((v ushr 24) and 0xFF).toByte(),
    ((v ushr 16) and 0xFF).toByte(),
    ((v ushr 8) and 0xFF).toByte(),
    (v and 0xFF).toByte()
  )

  private fun uint32LE(v: Int): ByteArray = byteArrayOf(
    (v and 0xFF).toByte(),
    ((v ushr 8) and 0xFF).toByte(),
    ((v ushr 16) and 0xFF).toByte(),
    ((v ushr 24) and 0xFF).toByte()
  )

  private fun syncSafe32(v: Int): ByteArray = byteArrayOf(
    ((v ushr 21) and 0x7F).toByte(),
    ((v ushr 14) and 0x7F).toByte(),
    ((v ushr 7) and 0x7F).toByte(),
    (v and 0x7F).toByte()
  )

  private fun id3TextFrame(id: String, text: String): ByteArray {
    val utf16 = text.toByteArray(StandardCharsets.UTF_16LE)
    val payload = ByteArrayOutputStream(3 + utf16.size).apply {
      write(0x01)
      write(0xFF)
      write(0xFE)
      write(utf16)
    }.toByteArray()
    return ByteArrayOutputStream(10 + payload.size).apply {
      write(id.toByteArray(StandardCharsets.US_ASCII))
      write(uint32BE(payload.size))
      write(0)
      write(0)
      write(payload)
    }.toByteArray()
  }

  private fun id3UserTextFrame(description: String, value: String): ByteArray {
    val desc = description.toByteArray(StandardCharsets.UTF_16LE)
    val text = value.toByteArray(StandardCharsets.UTF_16LE)
    val payload = ByteArrayOutputStream(5 + desc.size + text.size).apply {
      write(0x01)
      write(0xFF); write(0xFE); write(desc)
      write(0); write(0)
      write(text)
    }.toByteArray()
    return ByteArrayOutputStream(10 + payload.size).apply {
      write("TXXX".toByteArray(StandardCharsets.US_ASCII))
      write(uint32BE(payload.size))
      write(0); write(0)
      write(payload)
    }.toByteArray()
  }

  private fun id3ApicFrame(img: ByteArray): ByteArray {
    val mime = detectMime(img).toByteArray(StandardCharsets.US_ASCII)
    val payload = ByteArrayOutputStream(4 + mime.size + img.size).apply {
      write(0x00)
      write(mime)
      write(0x00)
      write(0x03)
      write(0x00)
      write(img)
    }.toByteArray()
    return ByteArrayOutputStream(10 + payload.size).apply {
      write("APIC".toByteArray(StandardCharsets.US_ASCII))
      write(uint32BE(payload.size))
      write(0)
      write(0)
      write(payload)
    }.toByteArray()
  }

  private fun embedMp3(raw: ByteArray, meta: TagMeta, cover: ByteArray?): ByteArray {
    var audioStart = 0
    if (raw.size >= 10 && raw[0] == 0x49.toByte() && raw[1] == 0x44.toByte() && raw[2] == 0x33.toByte()) {
      val existingSize =
        ((raw[6].toInt() and 0x7F) shl 21) or
          ((raw[7].toInt() and 0x7F) shl 14) or
          ((raw[8].toInt() and 0x7F) shl 7) or
          (raw[9].toInt() and 0x7F)
      val hasFooter = (raw[5].toInt() and 0x10) != 0
      val end = 10 + existingSize + if (hasFooter) 10 else 0
      if (end !in 10 until raw.size) return raw
      if (cover == null && String(raw, 10, end - 10, StandardCharsets.ISO_8859_1).contains("APIC")) return raw
      audioStart = end
    }

    if (audioStart + 2 > raw.size || raw[audioStart] != 0xff.toByte() ||
      (raw[audioStart + 1].toInt() and 0xe0) != 0xe0) return raw
    val frames = ByteArrayOutputStream()
    if (meta.title.isNotEmpty()) frames.write(id3TextFrame("TIT2", meta.title))
    if (meta.artist.isNotEmpty()) {
      frames.write(id3TextFrame("TPE1", meta.artist))
      frames.write(id3TextFrame("TPE2", meta.artist))
    }
    if (meta.album.isNotEmpty()) frames.write(id3TextFrame("TALB", meta.album))
    if (meta.trackNumber > 0) frames.write(id3TextFrame("TRCK", meta.trackNumber.toString()))
    if (meta.discNumber > 0) frames.write(id3TextFrame("TPOS", meta.discNumber.toString()))
    if (meta.year > 0) frames.write(id3TextFrame("TYER", meta.year.toString()))
    val cleanGenres = meta.genres.map { it.trim() }.filter { it.isNotEmpty() }.distinct()
    if (cleanGenres.isNotEmpty()) frames.write(id3TextFrame("TCON", cleanGenres.joinToString(" / ")))
    if (meta.explicit) frames.write(id3UserTextFrame("ITUNESADVISORY", "1"))
    if (cover != null && cover.isNotEmpty()) frames.write(id3ApicFrame(cover))
    val frameBytes = frames.toByteArray()
    if (frameBytes.isEmpty()) return raw

    return ByteArrayOutputStream(10 + frameBytes.size + (raw.size - audioStart)).apply {
      write("ID3".toByteArray(StandardCharsets.US_ASCII))
      write(byteArrayOf(0x03, 0x00, 0x00))
      write(syncSafe32(frameBytes.size))
      write(frameBytes)
      write(raw, audioStart, raw.size - audioStart)
    }.toByteArray()
  }

  private fun flacVorbisComment(meta: TagMeta): ByteArray {
    val vendor = "YoutiaoMusic".toByteArray(StandardCharsets.UTF_8)
    val comments = mutableListOf<ByteArray>()
    if (meta.title.isNotEmpty()) comments += "TITLE=${meta.title}".toByteArray(StandardCharsets.UTF_8)
    if (meta.artist.isNotEmpty()) {
      comments += "ARTIST=${meta.artist}".toByteArray(StandardCharsets.UTF_8)
      comments += "ALBUMARTIST=${meta.artist}".toByteArray(StandardCharsets.UTF_8)
    }
    if (meta.album.isNotEmpty()) comments += "ALBUM=${meta.album}".toByteArray(StandardCharsets.UTF_8)
    if (meta.trackNumber > 0) comments += "TRACKNUMBER=${meta.trackNumber}".toByteArray(StandardCharsets.UTF_8)
    if (meta.discNumber > 0) comments += "DISCNUMBER=${meta.discNumber}".toByteArray(StandardCharsets.UTF_8)
    if (meta.year > 0) comments += "DATE=${meta.year}".toByteArray(StandardCharsets.UTF_8)
    meta.genres.map { it.trim() }.filter { it.isNotEmpty() }.distinct().forEach { genre ->
      comments += "GENRE=$genre".toByteArray(StandardCharsets.UTF_8)
    }
    if (meta.explicit) comments += "ITUNESADVISORY=1".toByteArray(StandardCharsets.UTF_8)
    return ByteArrayOutputStream().apply {
      write(uint32LE(vendor.size))
      write(vendor)
      write(uint32LE(comments.size))
      comments.forEach {
        write(uint32LE(it.size))
        write(it)
      }
    }.toByteArray()
  }

  private fun flacPicture(img: ByteArray): ByteArray {
    val mime = detectMime(img).toByteArray(StandardCharsets.US_ASCII)
    return ByteArrayOutputStream(32 + mime.size + img.size).apply {
      write(uint32BE(3))
      write(uint32BE(mime.size))
      write(mime)
      write(uint32BE(0))
      write(uint32BE(0))
      write(uint32BE(0))
      write(uint32BE(0))
      write(uint32BE(0))
      write(uint32BE(img.size))
      write(img)
    }.toByteArray()
  }

  private fun embedFlac(raw: ByteArray, meta: TagMeta, cover: ByteArray?): ByteArray {
    if (raw.size < 8 || raw[0] != 0x66.toByte() || raw[1] != 0x4C.toByte() || raw[2] != 0x61.toByte() || raw[3] != 0x43.toByte()) {
      return raw
    }
    val kept = mutableListOf<Pair<Int, ByteArray>>()
    var pos = 4
    var isLast = false
    while (!isLast && pos + 4 <= raw.size) {
      val b0 = raw[pos].toInt() and 0xFF
      isLast = (b0 and 0x80) != 0
      val type = b0 and 0x7F
      val len = ((raw[pos + 1].toInt() and 0xFF) shl 16) or
        ((raw[pos + 2].toInt() and 0xFF) shl 8) or
        (raw[pos + 3].toInt() and 0xFF)
      val dataStart = pos + 4
      val dataEnd = dataStart + len
      if (dataEnd > raw.size) return raw
      if (type != 4 && (type != 6 || cover == null)) {
        kept += type to raw.copyOfRange(dataStart, dataEnd)
      }
      pos = dataEnd
    }

    if (!isLast || kept.firstOrNull()?.first != 0 || kept.first().second.size != 34) return raw
    kept += 4 to flacVorbisComment(meta)
    if (cover != null && cover.isNotEmpty() && cover.size < 15_000_000) {
      kept += 6 to flacPicture(cover)
    }

    return ByteArrayOutputStream(raw.size + (cover?.size ?: 0) + 512).apply {
      write("fLaC".toByteArray(StandardCharsets.US_ASCII))
      kept.forEachIndexed { idx, (type, data) ->
        val lastFlag = if (idx == kept.lastIndex) 0x80 else 0x00
        write(lastFlag or (type and 0x7F))
        write((data.size ushr 16) and 0xFF)
        write((data.size ushr 8) and 0xFF)
        write(data.size and 0xFF)
        write(data)
      }
      write(raw, pos, raw.size - pos)
    }.toByteArray()
  }
}
