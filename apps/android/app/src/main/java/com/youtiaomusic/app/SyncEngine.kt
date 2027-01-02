package com.youtiaomusic.app

import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.net.URI
import java.net.URLDecoder
import java.net.URLEncoder
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.roundToLong
import org.json.JSONArray
import org.json.JSONObject

const val SYNC_DEFAULT_PORT = 41826
const val SYNC_DISCOVERY_PORT = 41825
const val SYNC_MAGIC = "youtiao-sync-v1"
private const val WS_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
private const val MAX_WS_FRAME = 2 * 1024 * 1024

data class SyncTrackDto(
  val id: String,
  val title: String,
  val artists: String,
  val album: String,
  val cover: String?,
  val durationMs: Long,
  val explicit: Boolean = false
)

data class SyncLikeEventDto(
  val trackId: String,
  val liked: Boolean,
  val seq: Int
)

data class SyncRoomStateDto(
  val revision: Int,
  val hostId: String,
  val hostName: String,
  val playing: Boolean,
  val track: SyncTrackDto?,
  val queue: List<SyncTrackDto>,
  val currentIndex: Int,
  val positionMs: Long,
  val positionAtMs: Long,
  val playMode: PlayMode,
  val heartbeat: Boolean = false,
  val fmActive: Boolean = false,
  val fmChannelId: String? = null,
  val quality: AudioQuality? = null,
  val liked: Boolean? = null,
  val likeSync: SyncLikeEventDto? = null,
  val volume: Float
)

data class SyncPeerDto(
  val id: String,
  val name: String,
  val platform: String,
  val listenTogether: Boolean,
  val rttMs: Long,
  val hostUrl: String = "",
  val quickToken: String = ""
)

data class SyncDiscoveredHostDto(
  val hostId: String,
  val hostName: String,
  val platform: String,
  val address: String,
  val port: Int,
  val wsUrl: String,
  val quickToken: String,
  val trackTitle: String,
  val playing: Boolean,
  val lastSeenMs: Long
)

data class SyncCommandDto(
  val action: String,
  val positionMs: Long? = null,
  val index: Int? = null,
  val mode: PlayMode? = null,
  val heartbeat: Boolean? = null,
  val fmActive: Boolean? = null,
  val fmChannelId: String? = null,
  val quality: AudioQuality? = null,
  val volume: Float? = null,
  val trackId: String? = null,
  val liked: Boolean? = null,
  val syncedToCloud: Boolean? = null,
  val hostUrl: String? = null,
  val quickToken: String? = null,
  val hostName: String? = null,
  val track: SyncTrackDto? = null,
  val tracks: List<SyncTrackDto>? = null
)

data class SyncParsedTarget(val wsUrl: String, val token: String)

data class SyncHostStartInfo(
  val hostName: String,
  val hostUrl: String,
  val roomCode: String,
  val shareLink: String,
  val port: Int
)

object SyncProtocol {
  private val rng = SecureRandom()

  fun normalizeCode(raw: String): String =
    raw.filter { it.isLetterOrDigit() }.take(16)

  fun generateCode(): String =
    (100000 + rng.nextInt(900000)).toString()

  fun isPrivateLanHost(hostname: String): Boolean {
    val clean = hostname.trim().lowercase().removePrefix("[").removeSuffix("]")
    if (clean.isEmpty()) return false
    if (clean == "localhost" || clean == "::1") return true
    val parts = clean.split('.')
    if (parts.size != 4) return false
    val nums = parts.map { part -> part.toIntOrNull()?.takeIf { it.toString() == part } ?: return false }
    if (nums.any { it !in 0..255 }) return false
    val a = nums[0]
    val b = nums[1]
    return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && b in 16..31)
  }

  private fun lanOrigin(rawUrl: String): String? {
    val uri = runCatching { URI(rawUrl.trim()) }.getOrNull() ?: return null
    if (!uri.scheme.equals("ws", ignoreCase = true) || uri.userInfo != null) return null
    if (uri.rawQuery != null || uri.rawFragment != null || uri.rawPath !in listOf("", "/", "/sync")) return null
    val host = uri.host?.lowercase() ?: return null
    if (!isPrivateLanHost(host)) return null
    val port = if (uri.port == -1) 80 else uri.port
    if (port !in 1..65535) return null
    return "ws://$host:$port"
  }

  fun isAllowedRedirectUrl(rawUrl: String, expectedPeerHostUrl: String = ""): Boolean {
    val origin = lanOrigin(rawUrl) ?: return false
    return expectedPeerHostUrl.isBlank() || lanOrigin(expectedPeerHostUrl) == origin
  }

  fun playModeWire(mode: PlayMode): String = when (mode) {
    PlayMode.SEQUENTIAL -> "sequential"
    PlayMode.LOOP -> "loop"
    PlayMode.REPEAT -> "repeat"
    PlayMode.SHUFFLE -> "shuffle"
  }

  fun parsePlayMode(raw: String?): PlayMode = when (raw) {
    "sequential" -> PlayMode.SEQUENTIAL
    "repeat" -> PlayMode.REPEAT
    "shuffle" -> PlayMode.SHUFFLE
    else -> PlayMode.LOOP
  }

  fun formatShareLink(wsUrl: String, token: String, hostName: String): String {
    val sb = StringBuilder("youtiaosync://join?url=")
    sb.append(URLEncoder.encode(wsUrl, "UTF-8"))
    val clean = normalizeCode(token)
    if (clean.isNotEmpty()) {
      sb.append("&token=").append(URLEncoder.encode(clean, "UTF-8"))
    }
    if (hostName.isNotEmpty()) {
      sb.append("&name=").append(URLEncoder.encode(hostName, "UTF-8"))
    }
    return sb.toString()
  }

  fun parseTarget(rawInput: String, fallbackToken: String = ""): SyncParsedTarget? {
    val trimmed = rawInput.trim()
    if (trimmed.isEmpty()) return null
    var token = normalizeCode(fallbackToken)
    var target = trimmed

    if (trimmed.lowercase().startsWith("youtiaosync://")) {
      val qIdx = trimmed.indexOf('?')
      if (qIdx < 0) return null
      var foundUrl = ""
      trimmed.substring(qIdx + 1).split('&').forEach { part ->
        val eq = part.indexOf('=')
        if (eq > 0) {
          val k = runCatching { URLDecoder.decode(part.substring(0, eq), "UTF-8") }.getOrDefault("")
          val v = runCatching { URLDecoder.decode(part.substring(eq + 1), "UTF-8") }.getOrDefault("")
          if (k == "url") foundUrl = v.trim()
          else if (k == "token" && v.isNotBlank()) token = normalizeCode(v)
        }
      }
      if (foundUrl.isEmpty()) return null
      target = foundUrl
    }

    target = when {
      target.startsWith("http://", ignoreCase = true) -> "ws://" + target.substring(7)
      target.startsWith("ws://", ignoreCase = true) -> target
      target.contains("://") -> return null
      else -> {
        val slash = target.indexOf('/')
        val hostPart = if (slash >= 0) target.substring(0, slash) else target
        val pathPart = if (slash >= 0) target.substring(slash) else "/sync"
        val hasPort = hostPart.contains(':')
        "ws://$hostPart${if (hasPort) "" else ":$SYNC_DEFAULT_PORT"}$pathPart"
      }
    }

    val qPos = target.indexOf('?')
    if (qPos >= 0) {
      val base = target.substring(0, qPos)
      target.substring(qPos + 1).split('&').forEach { part ->
        val eq = part.indexOf('=')
        val k = if (eq >= 0) part.substring(0, eq) else part
        val v = if (eq >= 0) runCatching { URLDecoder.decode(part.substring(eq + 1), "UTF-8") }.getOrDefault("") else ""
        if ((k == "token" || k == "room") && v.isNotBlank() && token.isEmpty()) {
          token = normalizeCode(v)
        }
      }
      target = base
    }
    val origin = lanOrigin(target) ?: return null
    return SyncParsedTarget("$origin/sync", token)
  }

  fun buildConnectUrl(baseWsUrl: String, token: String): String {
    val clean = normalizeCode(token)
    return if (clean.isEmpty()) baseWsUrl else "$baseWsUrl?token=" + URLEncoder.encode(clean, "UTF-8")
  }

  fun syncQueueStart(currentIndex: Int): Int = (currentIndex - 15).coerceAtLeast(0)

  fun syncQueueIndex(queue: List<Song>, currentIndex: Int, relativeIndex: Int, trackId: String? = null): Int {
    if (relativeIndex !in 0 until 80) return -1
    val target = syncQueueStart(currentIndex) + relativeIndex
    if (target !in queue.indices) return -1
    if (!trackId.isNullOrEmpty() && queue[target].id != trackId) return -1
    return target
  }

  fun syncSelection(
    tracks: List<SyncTrackDto>,
    index: Int = 0,
    current: SyncTrackDto? = null,
    maxCount: Int = 60
  ): Pair<List<SyncTrackDto>, Int> {
    var selected = index
    if (current != null && tracks.getOrNull(selected)?.id != current.id) {
      selected = tracks.indexOfFirst { it.id == current.id }
      if (selected < 0) return listOf(current) to 0
    }
    if (tracks.isEmpty()) return emptyList<SyncTrackDto>() to 0
    if (selected !in tracks.indices) selected = 0
    val start = if (selected < maxCount) 0 else minOf(syncQueueStart(selected), tracks.size - maxCount)
    return tracks.subList(start, minOf(tracks.size, start + maxCount)) to (selected - start)
  }

  fun estimatePositionMs(state: SyncRoomStateDto, nowMs: Long, clockOffsetMs: Long): Long {
    var pos = state.positionMs
    if (state.playing && state.positionAtMs > 0L) {
      val elapsed = (nowMs + clockOffsetMs - state.positionAtMs).coerceAtLeast(0L)
      pos += elapsed
    }
    val dur = state.track?.durationMs ?: 0L
    return if (dur > 0L) pos.coerceIn(0L, dur) else pos.coerceAtLeast(0L)
  }

  fun songToSync(song: Song, fallbackDurationMs: Long = 0L): SyncTrackDto = SyncTrackDto(
    id = song.id,
    title = song.title,
    artists = song.artists,
    album = song.album,
    cover = song.cover,
    durationMs = if (song.durationMs > 0L) song.durationMs else fallbackDurationMs,
    explicit = song.explicit
  )

  fun syncToSong(track: SyncTrackDto): Song = Song(
    id = track.id,
    title = track.title,
    artists = track.artists,
    primaryArtistId = 0L,
    album = track.album,
    cover = track.cover?.takeIf { it.isNotBlank() },
    durationMs = track.durationMs,
    explicit = track.explicit
  )

  fun trackToJson(t: SyncTrackDto): JSONObject = JSONObject().apply {
    put("id", t.id)
    put("title", t.title)
    put("artists", t.artists)
    put("album", t.album)
    put("cover", t.cover ?: JSONObject.NULL)
    put("durationMs", t.durationMs)
    put("explicit", t.explicit)
  }

  fun parseTrack(obj: JSONObject?): SyncTrackDto? {
    if (obj == null) return null
    val id = obj.optString("id", "")
    val title = obj.optString("title", "")
    if (id.isEmpty() && title.isEmpty()) return null
    val cover = if (obj.isNull("cover")) null else obj.optString("cover", "").ifBlank { null }
    return SyncTrackDto(
      id = id,
      title = title,
      artists = obj.optString("artists", ""),
      album = obj.optString("album", ""),
      cover = cover,
      durationMs = obj.optLong("durationMs", 0L),
      explicit = obj.optBoolean("explicit", false)
    )
  }

  fun stateToJson(s: SyncRoomStateDto): JSONObject = JSONObject().apply {
    put("revision", s.revision)
    put("hostId", s.hostId)
    put("hostName", s.hostName)
    put("playing", s.playing)
    put("track", s.track?.let { trackToJson(it) } ?: JSONObject.NULL)
    put("queue", JSONArray().apply { s.queue.forEach { put(trackToJson(it)) } })
    put("currentIndex", s.currentIndex)
    put("positionMs", s.positionMs)
    put("positionAtMs", s.positionAtMs)
    put("playMode", playModeWire(s.playMode))
    put("heartbeat", s.heartbeat)
    put("fmActive", s.fmActive)
    s.fmChannelId?.let { put("fmChannelId", it) }
    s.quality?.let { put("quality", it.apiLevel) }
    s.liked?.let { put("liked", it) }
    s.likeSync?.let { ls ->
      put("likeSync", JSONObject().apply {
        put("trackId", ls.trackId)
        put("liked", ls.liked)
        put("seq", ls.seq)
      })
    }
    put("volume", s.volume.toDouble())
  }

  fun parseState(obj: JSONObject?): SyncRoomStateDto? {
    if (obj == null) return null
    val queue = mutableListOf<SyncTrackDto>()
    val arr = obj.optJSONArray("queue")
    if (arr != null) {
      for (i in 0 until arr.length()) {
        parseTrack(arr.optJSONObject(i))?.let { queue.add(it) }
      }
    }
    return SyncRoomStateDto(
      revision = obj.optInt("revision", 0),
      hostId = obj.optString("hostId", ""),
      hostName = obj.optString("hostName", ""),
      playing = obj.optBoolean("playing", false),
      track = parseTrack(obj.optJSONObject("track")),
      queue = queue,
      currentIndex = obj.optInt("currentIndex", -1),
      positionMs = obj.optLong("positionMs", 0L),
      positionAtMs = obj.optLong("positionAtMs", 0L),
      playMode = parsePlayMode(obj.optString("playMode", "loop")),
      heartbeat = obj.optBoolean("heartbeat", false),
      fmActive = obj.optBoolean("fmActive", false),
      fmChannelId = obj.optString("fmChannelId", "").ifBlank { null },
      quality = if (obj.has("quality") && !obj.isNull("quality")) AudioQuality.fromKey(obj.optString("quality")) else null,
      liked = if (obj.has("liked") && !obj.isNull("liked")) obj.optBoolean("liked") else null,
      likeSync = obj.optJSONObject("likeSync")?.let { ls ->
        val tid = ls.optString("trackId", "")
        val seq = ls.optInt("seq", 0)
        if (tid.isNotEmpty() && seq > 0 && ls.has("liked")) {
          SyncLikeEventDto(trackId = tid, liked = ls.optBoolean("liked"), seq = seq)
        } else null
      },
      volume = obj.optDouble("volume", 1.0).toFloat()
    )
  }

  fun peersToJson(peers: List<SyncPeerDto>): JSONArray = JSONArray().apply {
    peers.forEach { p ->
      put(JSONObject().apply {
        put("id", p.id)
        put("name", p.name)
        put("platform", p.platform)
        put("listenTogether", p.listenTogether)
        put("rttMs", p.rttMs)
        if (p.hostUrl.isNotEmpty()) put("hostUrl", p.hostUrl)
        if (p.quickToken.isNotEmpty()) put("quickToken", p.quickToken)
      })
    }
  }

  fun parsePeers(arr: JSONArray?): List<SyncPeerDto> {
    if (arr == null) return emptyList()
    val out = mutableListOf<SyncPeerDto>()
    for (i in 0 until arr.length()) {
      val o = arr.optJSONObject(i) ?: continue
      out.add(
        SyncPeerDto(
          id = o.optString("id", ""),
          name = o.optString("name", "设备"),
          platform = o.optString("platform", "desktop"),
          listenTogether = o.optBoolean("listenTogether", false),
          rttMs = o.optLong("rttMs", 0L),
          hostUrl = o.optString("hostUrl", ""),
          quickToken = normalizeCode(o.optString("quickToken", ""))
        )
      )
    }
    return out
  }

  fun commandToJson(cmd: SyncCommandDto): JSONObject = JSONObject().apply {
    put("type", "cmd")
    put("action", cmd.action)
    cmd.positionMs?.let { put("positionMs", it) }
    cmd.index?.let { put("index", it) }
    cmd.mode?.let { put("mode", playModeWire(it)) }
    cmd.heartbeat?.let { put("heartbeat", it) }
    cmd.fmActive?.let { put("fmActive", it) }
    cmd.fmChannelId?.let { put("fmChannelId", it) }
    cmd.quality?.let { put("quality", it.apiLevel) }
    cmd.volume?.let { put("volume", it.toDouble()) }
    cmd.trackId?.let { put("trackId", it) }
    cmd.liked?.let { put("liked", it) }
    cmd.syncedToCloud?.let { put("syncedToCloud", it) }
    cmd.hostUrl?.let { put("hostUrl", it) }
    cmd.quickToken?.let { put("quickToken", it) }
    cmd.hostName?.let { put("hostName", it) }
    cmd.track?.let { put("track", trackToJson(it)) }
    cmd.tracks?.let { list -> put("tracks", JSONArray().apply { list.forEach { put(trackToJson(it)) } }) }
  }

  fun parseCommand(obj: JSONObject): SyncCommandDto? {
    val action = obj.optString("action", "")
    if (action.isEmpty()) return null
    val tracksArr = obj.optJSONArray("tracks")
    val tracks = if (tracksArr != null) {
      val list = mutableListOf<SyncTrackDto>()
      for (i in 0 until tracksArr.length()) {
        parseTrack(tracksArr.optJSONObject(i))?.let { list.add(it) }
      }
      list.takeIf { it.isNotEmpty() }
    } else null
    return SyncCommandDto(
      action = action,
      positionMs = if (obj.has("positionMs")) obj.optLong("positionMs") else null,
      index = if (obj.has("index")) obj.optInt("index") else null,
      mode = if (obj.has("mode")) parsePlayMode(obj.optString("mode")) else null,
      heartbeat = if (obj.has("heartbeat")) obj.optBoolean("heartbeat") else null,
      fmActive = if (obj.has("fmActive")) obj.optBoolean("fmActive") else null,
      fmChannelId = obj.optString("fmChannelId", "").ifBlank { null },
      quality = if (obj.has("quality") && !obj.isNull("quality")) AudioQuality.fromKey(obj.optString("quality")) else null,
      volume = if (obj.has("volume")) obj.optDouble("volume", 1.0).toFloat() else null,
      trackId = obj.optString("trackId", "").ifBlank { null },
      liked = if (obj.has("liked") && !obj.isNull("liked")) obj.optBoolean("liked") else null,
      syncedToCloud = if (obj.has("syncedToCloud") && !obj.isNull("syncedToCloud")) obj.optBoolean("syncedToCloud") else null,
      hostUrl = obj.optString("hostUrl", "").ifBlank { null },
      quickToken = obj.optString("quickToken", "").ifBlank { null },
      hostName = obj.optString("hostName", "").ifBlank { null },
      track = parseTrack(obj.optJSONObject("track")),
      tracks = tracks
    )
  }

  fun pickLanNetwork(): Pair<String, List<String>> {
    var bestIp = "127.0.0.1"
    var bestScore = -100
    val broadcasts = linkedSetOf("255.255.255.255")
    runCatching {
      val ifaces = NetworkInterface.getNetworkInterfaces()
      while (ifaces != null && ifaces.hasMoreElements()) {
        val nif = ifaces.nextElement()
        if (!nif.isUp || nif.isLoopback) continue
        val name = nif.name.lowercase()
        val virtualPenalty = if (name.contains("tun") || name.contains("rmnet") || name.contains("ccmni")) -25 else 0
        for (ia in nif.interfaceAddresses) {
          val addr = ia.address
          if (addr is Inet4Address && !addr.isLoopbackAddress) {
            val ip = addr.hostAddress ?: continue
            if (!isPrivateLanHost(ip)) continue
            var score = virtualPenalty
            if (ip.startsWith("192.168.")) score += 30
            else if (ip.startsWith("10.")) score += 20
            else if (ip.startsWith("172.")) score += 15
            if (name.startsWith("wlan") || name.startsWith("eth")) score += 10
            if (score > bestScore) {
              bestScore = score
              bestIp = ip
            }
            ia.broadcast?.hostAddress?.let { broadcasts.add(it) }
          }
        }
      }
    }
    return bestIp to broadcasts.toList()
  }

  fun wsAcceptKey(secKey: String): String {
    val digest = MessageDigest.getInstance("SHA-1").digest((secKey.trim() + WS_GUID).toByteArray(Charsets.UTF_8))
    return Base64.getEncoder().encodeToString(digest)
  }

  fun writeWsFrame(out: OutputStream, opcode: Int, payload: ByteArray, mask: Boolean) {
    val len = payload.size
    val buf = ByteArrayOutputStream(len + 14)
    buf.write(0x80 or (opcode and 0x0f))
    val maskBit = if (mask) 0x80 else 0
    when {
      len < 126 -> buf.write(maskBit or len)
      len < 65536 -> {
        buf.write(maskBit or 126)
        buf.write((len ushr 8) and 0xff)
        buf.write(len and 0xff)
      }
      else -> {
        buf.write(maskBit or 127)
        for (s in 56 downTo 0 step 8) buf.write(((len.toLong() ushr s) and 0xffL).toInt())
      }
    }
    if (mask) {
      val key = ByteArray(4).also { rng.nextBytes(it) }
      buf.write(key)
      val masked = ByteArray(len)
      for (i in 0 until len) masked[i] = (payload[i].toInt() xor key[i and 3].toInt()).toByte()
      buf.write(masked)
    } else {
      buf.write(payload)
    }
    synchronized(out) {
      out.write(buf.toByteArray())
      out.flush()
    }
  }

  fun readExact(input: InputStream, n: Int): ByteArray? {
    val data = ByteArray(n)
    var read = 0
    while (read < n) {
      val r = input.read(data, read, n - read)
      if (r < 0) return null
      read += r
    }
    return data
  }

  fun readWsFrame(input: InputStream): Pair<Int, ByteArray>? {
    val h0 = input.read()
    if (h0 < 0) return null
    val h1 = input.read()
    if (h1 < 0) return null
    val opcode = h0 and 0x0f
    val masked = (h1 and 0x80) != 0
    var len = (h1 and 0x7f).toLong()
    if (len == 126L) {
      val ext = readExact(input, 2) ?: return null
      len = (((ext[0].toInt() and 0xff) shl 8) or (ext[1].toInt() and 0xff)).toLong()
    } else if (len == 127L) {
      val ext = readExact(input, 8) ?: return null
      len = 0L
      for (i in 0 until 8) len = (len shl 8) or (ext[i].toLong() and 0xffL)
    }
    if (len < 0L || len > MAX_WS_FRAME) return null
    val maskKey = if (masked) (readExact(input, 4) ?: return null) else null
    val payload = readExact(input, len.toInt()) ?: return null
    if (maskKey != null) {
      for (i in payload.indices) {
        payload[i] = (payload[i].toInt() xor maskKey[i and 3].toInt()).toByte()
      }
    }
    return opcode to payload
  }

  fun readHttpHeaders(input: InputStream): String? {
    val out = ByteArrayOutputStream()
    var prev3 = 0
    var prev2 = 0
    var prev1 = 0
    while (out.size() < 16384) {
      val b = input.read()
      if (b < 0) return null
      out.write(b)
      if (prev3 == '\r'.code && prev2 == '\n'.code && prev1 == '\r'.code && b == '\n'.code) {
        return out.toString("UTF-8")
      }
      prev3 = prev2
      prev2 = prev1
      prev1 = b
    }
    return null
  }
}

class AndroidSyncHost(
  private val onPeersChanged: (List<SyncPeerDto>) -> Unit,
  private val onCommand: (SyncCommandDto, SyncPeerDto) -> Unit
) {
  val hostId: String = "andhost-" + (System.currentTimeMillis() % 1_000_000L)
  private val running = AtomicBoolean(false)
  private val ioPool = Executors.newCachedThreadPool()
  private val scheduler: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor()
  private val clients = ConcurrentHashMap<String, ClientConn>()
  private var serverSocket: ServerSocket? = null
  private var beaconSocket: DatagramSocket? = null
  private var beaconTask: ScheduledFuture<*>? = null
  @Volatile private var hostName = "Android 手机"
  @Volatile private var roomCode = SyncProtocol.generateCode()
  @Volatile private var allowLanQuick = false
  @Volatile private var lanIp = "127.0.0.1"
  @Volatile private var lanBroadcasts: List<String> = listOf("255.255.255.255")
  @Volatile private var boundPort = SYNC_DEFAULT_PORT
  @Volatile private var latestState: SyncRoomStateDto? = null

  private class ClientConn(val id: String, val socket: Socket, val out: OutputStream, @Volatile var peer: SyncPeerDto)

  fun isRunning(): Boolean = running.get()

  fun start(
    name: String,
    codeInput: String,
    allowLanQuickJoin: Boolean,
    preferredPort: Int = SYNC_DEFAULT_PORT
  ): SyncHostStartInfo {
    stop()
    hostName = name.ifBlank { "Android 手机" }.take(32)
    roomCode = SyncProtocol.normalizeCode(codeInput).ifEmpty { SyncProtocol.generateCode() }
    allowLanQuick = allowLanQuickJoin

    val srv = runCatching {
      ServerSocket().apply {
        reuseAddress = true
        bind(InetSocketAddress("0.0.0.0", preferredPort))
      }
    }.getOrElse {
      ServerSocket().apply {
        reuseAddress = true
        bind(InetSocketAddress("0.0.0.0", 0))
      }
    }
    serverSocket = srv
    boundPort = srv.localPort
    val (ip, broadcasts) = SyncProtocol.pickLanNetwork()
    lanIp = ip
    lanBroadcasts = broadcasts
    running.set(true)

    ioPool.execute { acceptLoop(srv) }
    startBeacon()

    val hostUrl = "ws://$ip:$boundPort/sync"
    val shareLink = SyncProtocol.formatShareLink(hostUrl, roomCode, hostName)
    return SyncHostStartInfo(hostName, hostUrl, roomCode, shareLink, boundPort)
  }

  private fun acceptLoop(srv: ServerSocket) {
    while (running.get() && !srv.isClosed) {
      val sock = runCatching { srv.accept() }.getOrNull() ?: break
      if (!SyncProtocol.isPrivateLanHost(sock.inetAddress.hostAddress.orEmpty())) {
        sock.close()
        continue
      }
      ioPool.execute { handleSocket(sock) }
    }
  }

  private fun handleSocket(sock: Socket) {
    val cid = "c-" + System.nanoTime().toString().takeLast(6)
    try {
      sock.tcpNoDelay = true
      val input = BufferedInputStream(sock.getInputStream())
      val out = sock.getOutputStream()
      val headerText = SyncProtocol.readHttpHeaders(input) ?: return
      val lines = headerText.split("\r\n")
      val reqUrl = lines.firstOrNull()?.split(' ')?.getOrNull(1) ?: "/"
      var wsKey = ""
      for (i in 1 until lines.size) {
        val idx = lines[i].indexOf(':')
        if (idx > 0 && lines[i].substring(0, idx).trim().equals("sec-websocket-key", ignoreCase = true)) {
          wsKey = lines[i].substring(idx + 1).trim()
          break
        }
      }
      if (wsKey.isEmpty()) {
        val body = JSONObject().put("service", "youtiaomusic-sync").put("hostName", hostName).toString()
        val resp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: ${body.toByteArray().size}\r\nConnection: close\r\n\r\n$body"
        out.write(resp.toByteArray(Charsets.UTF_8))
        out.flush()
        return
      }
      var reqToken = ""
      val qPos = reqUrl.indexOf('?')
      if (qPos >= 0) {
        reqUrl.substring(qPos + 1).split('&').forEach { part ->
          val eq = part.indexOf('=')
          if (eq > 0) {
            val k = part.substring(0, eq)
            if (k == "token" || k == "room") {
              reqToken = SyncProtocol.normalizeCode(runCatching { URLDecoder.decode(part.substring(eq + 1), "UTF-8") }.getOrDefault(""))
            }
          }
        }
      }
      if (roomCode.isNotEmpty() && reqToken != roomCode) {
        out.write("HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n".toByteArray(Charsets.UTF_8))
        out.flush()
        return
      }
      val accept = SyncProtocol.wsAcceptKey(wsKey)
      val handshake = "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: $accept\r\n\r\n"
      out.write(handshake.toByteArray(Charsets.UTF_8))
      out.flush()

      val conn = ClientConn(cid, sock, out, SyncPeerDto(cid, "新设备", "desktop", false, 0L))
      clients[cid] = conn
      sendWelcome(conn)
      notifyPeers()

      while (running.get() && !sock.isClosed) {
        val frame = SyncProtocol.readWsFrame(input) ?: break
        when (frame.first) {
          0x8 -> {
            runCatching { SyncProtocol.writeWsFrame(out, 0x8, byteArrayOf(0x03, 0xe8.toByte()), false) }
            break
          }
          0x9 -> runCatching { SyncProtocol.writeWsFrame(out, 0xA, frame.second, false) }
          0x1 -> handleClientText(conn, String(frame.second, Charsets.UTF_8))
        }
      }
    } catch (_: Throwable) {
    } finally {
      if (clients.remove(cid) != null) {
        notifyPeers()
        broadcastPeers()
      }
      runCatching { sock.close() }
    }
  }

  private fun sendText(conn: ClientConn, text: String) {
    runCatching { SyncProtocol.writeWsFrame(conn.out, 0x1, text.toByteArray(Charsets.UTF_8), false) }
  }

  private fun allPeers(): List<SyncPeerDto> = clients.values.map { it.peer }

  private fun notifyPeers() {
    onPeersChanged(allPeers())
  }

  private fun sendWelcome(conn: ClientConn) {
    val obj = JSONObject().apply {
      put("type", "welcome")
      put("hostId", hostId)
      put("hostName", hostName)
      put("serverNowMs", System.currentTimeMillis())
      put("peers", SyncProtocol.peersToJson(allPeers()))
      latestState?.let { put("state", SyncProtocol.stateToJson(it)) }
    }
    sendText(conn, obj.toString())
  }

  private fun broadcastPeers() {
    val text = JSONObject().put("type", "peers").put("peers", SyncProtocol.peersToJson(allPeers())).toString()
    clients.values.forEach { sendText(it, text) }
  }

  private fun handleClientText(conn: ClientConn, raw: String) {
    val msg = runCatching { JSONObject(raw) }.getOrNull() ?: return
    when (msg.optString("type", "")) {
      "hello" -> {
        conn.peer = SyncPeerDto(
          id = msg.optString("clientId", conn.id).ifBlank { conn.id }.take(24),
          name = msg.optString("name", "远端设备").ifBlank { "远端设备" }.take(32),
          platform = msg.optString("platform", "desktop").ifBlank { "desktop" },
          listenTogether = msg.optBoolean("listenTogether", false),
          rttMs = conn.peer.rttMs,
          hostUrl = msg.optString("hostUrl", ""),
          quickToken = SyncProtocol.normalizeCode(msg.optString("quickToken", ""))
        )
        sendWelcome(conn)
        notifyPeers()
        broadcastPeers()
      }
      "listenMode" -> {
        conn.peer = conn.peer.copy(listenTogether = msg.optBoolean("listenTogether", false))
        notifyPeers()
        broadcastPeers()
      }
      "ping" -> {
        val sent = msg.optLong("clientSentMs", System.currentTimeMillis())
        val pong = JSONObject().put("type", "pong").put("clientSentMs", sent).put("serverNowMs", System.currentTimeMillis()).toString()
        sendText(conn, pong)
      }
      "cmd" -> {
        val parsed = SyncProtocol.parseCommand(msg)
        if (parsed != null) {
          if (parsed.action == "followHost") {
            val nextUrl = parsed.hostUrl.orEmpty()
            if (!SyncProtocol.isAllowedRedirectUrl(nextUrl, conn.peer.hostUrl)) {
              return
            }
            val redir = JSONObject()
              .put("type", "redirect")
              .put("hostUrl", nextUrl)
              .put("quickToken", SyncProtocol.normalizeCode(parsed.quickToken ?: ""))
              .put("hostName", (parsed.hostName ?: "").take(32))
              .toString()
            clients.values.filter { it.id != conn.id }.forEach { sendText(it, redir) }
          }
          onCommand(parsed, conn.peer)
        }
      }
    }
  }

  private fun startBeacon() {
    runCatching {
      val udp = DatagramSocket().apply { broadcast = true }
      beaconSocket = udp
      beaconTask = scheduler.scheduleAtFixedRate({ sendBeaconNow() }, 0L, 1800L, TimeUnit.MILLISECONDS)
    }
  }

  fun sendBeaconNow() {
    val udp = beaconSocket ?: return
    if (!running.get() || udp.isClosed) return
    val state = latestState
    val payload = JSONObject().apply {
      put("magic", SYNC_MAGIC)
      put("hostId", hostId)
      put("hostName", hostName)
      put("platform", "android")
      put("ip", lanIp)
      put("port", boundPort)
      put("quickToken", if (allowLanQuick) roomCode else "")
      put("trackTitle", state?.track?.title ?: "")
      put("playing", state?.playing ?: false)
    }.toString().toByteArray(Charsets.UTF_8)
    for (target in lanBroadcasts) {
      runCatching {
        val addr = InetAddress.getByName(target)
        udp.send(DatagramPacket(payload, payload.size, addr, SYNC_DISCOVERY_PORT))
      }
    }
  }

  fun publishState(state: SyncRoomStateDto) {
    val stamped = state.copy(hostId = hostId, hostName = hostName, positionAtMs = if (state.positionAtMs > 0L) state.positionAtMs else System.currentTimeMillis())
    latestState = stamped
    if (!running.get()) return
    val text = JSONObject().put("type", "state").put("serverNowMs", System.currentTimeMillis()).put("state", SyncProtocol.stateToJson(stamped)).toString()
    clients.values.forEach { sendText(it, text) }
  }

  fun stop() {
    running.set(false)
    beaconTask?.cancel(true)
    beaconTask = null
    runCatching { beaconSocket?.close() }
    beaconSocket = null
    clients.values.forEach { runCatching { it.socket.close() } }
    clients.clear()
    runCatching { serverSocket?.close() }
    serverSocket = null
  }

  fun dispose() {
    stop()
    scheduler.shutdownNow()
    ioPool.shutdownNow()
  }
}

interface AndroidSyncClientListener {
  fun onConnected(hostName: String)
  fun onDisconnected(reason: String, reconnecting: Boolean)
  fun onState(state: SyncRoomStateDto, clockOffsetMs: Long)
  fun onMetrics(clockOffsetMs: Long, rttMs: Long)
  fun onRedirect(hostUrl: String, quickToken: String, hostName: String) {}
}

class AndroidSyncClient {
  private val clientId = "and-" + (System.currentTimeMillis() % 1_000_000L)
  private val ioPool = Executors.newCachedThreadPool()
  private val scheduler: ScheduledExecutorService = Executors.newSingleThreadScheduledExecutor()
  private val discovered = ConcurrentHashMap<String, SyncDiscoveredHostDto>()
  private var discoverySocket: DatagramSocket? = null
  private var pruneTask: ScheduledFuture<*>? = null
  private var onDiscoveryChange: ((List<SyncDiscoveredHostDto>) -> Unit)? = null
  @Volatile private var selfHostId = ""
  @Volatile private var selfHostUrl = ""
  @Volatile private var selfQuickToken = ""
  @Volatile private var onProbe: (() -> Unit)? = null

  private val intentionalClose = AtomicBoolean(true)
  private val connected = AtomicBoolean(false)
  @Volatile private var activeSocket: Socket? = null
  @Volatile private var activeOut: OutputStream? = null
  private var pingTask: ScheduledFuture<*>? = null
  private var reconnectTask: ScheduledFuture<*>? = null
  private var reconnectAttempt = 0
  private var activeUrl = ""
  private var activeToken = ""
  private var activeName = "Android 手机"
  @Volatile private var listenTogether = false
  @Volatile private var pendingInitCmd: SyncCommandDto? = null
  private var listener: AndroidSyncClientListener? = null
  @Volatile private var hasClockSample = false
  @Volatile private var clockOffsetMs = 0L
  @Volatile private var rttMs = 0L

  fun setSelfHost(hostId: String, probeResponder: (() -> Unit)?) {
    selfHostId = hostId
    onProbe = probeResponder
  }

  fun setSelfAdvertise(hostUrl: String, quickToken: String) {
    selfHostUrl = hostUrl
    selfQuickToken = quickToken
  }

  fun startDiscovery(onChange: (List<SyncDiscoveredHostDto>) -> Unit) {
    onDiscoveryChange = onChange
    if (discoverySocket != null && discoverySocket?.isClosed == false) {
      sendProbe()
      onChange(sortedDiscovered())
      return
    }
    ioPool.execute {
      runCatching {
        val sock = DatagramSocket(null).apply {
          reuseAddress = true
          broadcast = true
          bind(InetSocketAddress("0.0.0.0", SYNC_DISCOVERY_PORT))
        }
        discoverySocket = sock
        pruneTask = scheduler.scheduleAtFixedRate({
          val now = System.currentTimeMillis()
          var changed = false
          discovered.entries.removeIf { (_, h) ->
            val expired = now - h.lastSeenMs > 9000L
            if (expired) changed = true
            expired
          }
          if (changed) onDiscoveryChange?.invoke(sortedDiscovered())
        }, 3L, 3L, TimeUnit.SECONDS)
        sendProbe()
        val buf = ByteArray(8192)
        while (!sock.isClosed) {
          val pkt = DatagramPacket(buf, buf.size)
          sock.receive(pkt)
          if (!SyncProtocol.isPrivateLanHost(pkt.address.hostAddress.orEmpty())) continue
          val text = String(pkt.data, pkt.offset, pkt.length, Charsets.UTF_8)
          val obj = runCatching { JSONObject(text) }.getOrNull() ?: continue
          if (obj.optString("magic", "") != SYNC_MAGIC) continue
          if (obj.optString("kind", "") == "probe") {
            if (obj.optString("senderId", "") != clientId) onProbe?.invoke()
            continue
          }
          val hostId = obj.optString("hostId", "")
          if (hostId.isEmpty() || (selfHostId.isNotEmpty() && hostId == selfHostId)) continue
          val ip = obj.optString("ip", "").takeIf { it.isNotBlank() && it != "127.0.0.1" } ?: pkt.address.hostAddress ?: continue
          if (!SyncProtocol.isPrivateLanHost(ip)) continue
          val port = obj.optInt("port", SYNC_DEFAULT_PORT).takeIf { it in 1..65535 } ?: SYNC_DEFAULT_PORT
          val host = SyncDiscoveredHostDto(
            hostId = hostId,
            hostName = obj.optString("hostName", ip).ifBlank { ip },
            platform = obj.optString("platform", "desktop").ifBlank { "desktop" },
            address = ip,
            port = port,
            wsUrl = "ws://$ip:$port/sync",
            quickToken = SyncProtocol.normalizeCode(obj.optString("quickToken", "")),
            trackTitle = obj.optString("trackTitle", ""),
            playing = obj.optBoolean("playing", false),
            lastSeenMs = System.currentTimeMillis()
          )
          discovered[hostId] = host
          onDiscoveryChange?.invoke(sortedDiscovered())
        }
      }
    }
  }

  fun sendProbe() {
    ioPool.execute {
      val sock = discoverySocket ?: return@execute
      if (sock.isClosed) return@execute
      val data = JSONObject().put("magic", SYNC_MAGIC).put("kind", "probe").put("senderId", clientId).toString().toByteArray(Charsets.UTF_8)
      val (_, broadcasts) = SyncProtocol.pickLanNetwork()
      for (b in broadcasts) {
        runCatching { sock.send(DatagramPacket(data, data.size, InetAddress.getByName(b), SYNC_DISCOVERY_PORT)) }
      }
    }
  }

  private fun sortedDiscovered(): List<SyncDiscoveredHostDto> =
    discovered.values.sortedByDescending { it.lastSeenMs }

  fun stopDiscovery() {
    pruneTask?.cancel(true)
    pruneTask = null
    runCatching { discoverySocket?.close() }
    discoverySocket = null
  }

  fun connect(
    rawTarget: String,
    token: String,
    clientName: String,
    listen: Boolean,
    cb: AndroidSyncClientListener,
    initialCmd: SyncCommandDto? = null
  ): Boolean {
    val parsed = SyncProtocol.parseTarget(rawTarget, token) ?: return false
    disconnect()
    activeUrl = parsed.wsUrl
    activeToken = parsed.token
    activeName = clientName.ifBlank { "Android 手机" }
    listenTogether = listen
    listener = cb
    pendingInitCmd = initialCmd
    intentionalClose.set(false)
    reconnectAttempt = 0
    hasClockSample = false
    clockOffsetMs = 0L
    rttMs = 0L
    ioPool.execute { openSocket() }
    return true
  }

  private fun openSocket() {
    if (intentionalClose.get() || activeUrl.isEmpty()) return
    val fullUrl = SyncProtocol.buildConnectUrl(activeUrl, activeToken)
    var sock: Socket? = null
    try {
      val uri = URI(fullUrl)
      val host = uri.host ?: throw IllegalArgumentException("Missing host")
      val port = if (uri.port > 0) uri.port else 80
      val path = (uri.rawPath?.ifEmpty { "/" } ?: "/") + (uri.rawQuery?.let { "?$it" } ?: "")

      sock = Socket().apply { connect(InetSocketAddress(host, port), 6000) }
      sock.tcpNoDelay = true
      activeSocket = sock
      val input = BufferedInputStream(sock.getInputStream())
      val out = sock.getOutputStream()
      activeOut = out

      val keyBytes = ByteArray(16).also { SecureRandom().nextBytes(it) }
      val secKey = Base64.getEncoder().encodeToString(keyBytes)
      val req = buildString {
        append("GET ").append(path).append(" HTTP/1.1\r\n")
        append("Host: ").append(host).append(':').append(port).append("\r\n")
        append("Upgrade: websocket\r\n")
        append("Connection: Upgrade\r\n")
        append("Sec-WebSocket-Key: ").append(secKey).append("\r\n")
        append("Sec-WebSocket-Version: 13\r\n\r\n")
      }
      out.write(req.toByteArray(Charsets.UTF_8))
      out.flush()

      val resp = SyncProtocol.readHttpHeaders(input) ?: throw IllegalStateException("EOF during handshake")
      val statusLine = resp.lineSequence().firstOrNull() ?: ""
      if (statusLine.contains(" 401 ")) {
        intentionalClose.set(true)
        listener?.onDisconnected("配对码错误，请核对后重试", false)
        return
      }
      if (!statusLine.contains(" 101 ")) {
        throw IllegalStateException("Handshake failed: $statusLine")
      }

      connected.set(true)
      reconnectAttempt = 0
      sendRaw(JSONObject().apply {
        put("type", "hello")
        put("clientId", clientId)
        put("name", activeName)
        put("platform", "android")
        put("listenTogether", listenTogether)
        if (selfHostUrl.isNotEmpty()) put("hostUrl", selfHostUrl)
        if (selfQuickToken.isNotEmpty()) put("quickToken", selfQuickToken)
      }.toString())
      sendRaw(JSONObject().put("type", "ping").put("clientSentMs", System.currentTimeMillis()).toString())
      pendingInitCmd?.let { cmd ->
        pendingInitCmd = null
        sendCommand(cmd)
      }
      pingTask?.cancel(false)
      pingTask = scheduler.scheduleAtFixedRate({
        if (connected.get()) {
          sendRaw(JSONObject().put("type", "ping").put("clientSentMs", System.currentTimeMillis()).toString())
        }
      }, 4L, 4L, TimeUnit.SECONDS)
      listener?.onConnected("")

      var cleanClose = false
      while (!intentionalClose.get() && !sock.isClosed) {
        val frame = SyncProtocol.readWsFrame(input) ?: break
        when (frame.first) {
          0x8 -> {
            cleanClose = true
            break
          }
          0x9 -> runCatching { SyncProtocol.writeWsFrame(out, 0xA, frame.second, true) }
          0x1 -> handleMessage(String(frame.second, Charsets.UTF_8))
        }
      }
      if (cleanClose && !intentionalClose.get()) {
        intentionalClose.set(true)
        activeUrl = ""
        listener?.onDisconnected("协同连接已断开，已自动切回本机并暂停播放", false)
      }
    } catch (_: Throwable) {
    } finally {
      connected.set(false)
      pingTask?.cancel(false)
      pingTask = null
      if (activeSocket === sock) {
        activeSocket = null
        activeOut = null
      }
      runCatching { sock?.close() }
      if (!intentionalClose.get()) {
        scheduleReconnect("连接中断，正在自动重连…")
      }
    }
  }

  private fun scheduleReconnect(reason: String) {
    reconnectAttempt++
    if (reconnectAttempt > 2) {
      intentionalClose.set(true)
      activeUrl = ""
      listener?.onDisconnected("协同连接已断开，已自动切回本机并暂停播放", false)
      return
    }
    listener?.onDisconnected(reason, true)
    val delayMs = 800L * reconnectAttempt
    reconnectTask?.cancel(false)
    reconnectTask = scheduler.schedule({
      if (!intentionalClose.get()) ioPool.execute { openSocket() }
    }, delayMs, TimeUnit.MILLISECONDS)
  }

  private fun handleMessage(raw: String) {
    val msg = runCatching { JSONObject(raw) }.getOrNull() ?: return
    when (msg.optString("type", "")) {
      "welcome" -> {
        val hostName = msg.optString("hostName", "")
        val serverNow = msg.optLong("serverNowMs", 0L)
        if (!hasClockSample && serverNow > 0L) {
          clockOffsetMs = serverNow - System.currentTimeMillis()
        }
        if (hostName.isNotEmpty()) listener?.onConnected(hostName)
        SyncProtocol.parseState(msg.optJSONObject("state"))?.let { listener?.onState(it, clockOffsetMs) }
      }
      "state" -> {
        SyncProtocol.parseState(msg.optJSONObject("state"))?.let { listener?.onState(it, clockOffsetMs) }
      }
      "redirect" -> {
        val nextUrl = msg.optString("hostUrl", "")
        if (nextUrl.isNotEmpty() && SyncProtocol.isAllowedRedirectUrl(nextUrl)) {
          listener?.onRedirect(
            nextUrl,
            SyncProtocol.normalizeCode(msg.optString("quickToken", "")),
            msg.optString("hostName", "")
          )
        }
      }
      "pong" -> {
        val sent = msg.optLong("clientSentMs", 0L)
        val serverNow = msg.optLong("serverNowMs", 0L)
        if (sent > 0L && serverNow > 0L) {
          val recv = System.currentTimeMillis()
          val rtt = (recv - sent).coerceAtLeast(0L)
          val sampleOffset = serverNow + rtt / 2L - recv
          if (!hasClockSample) {
            clockOffsetMs = sampleOffset
            rttMs = rtt
            hasClockSample = true
          } else {
            clockOffsetMs = (clockOffsetMs * 0.7 + sampleOffset * 0.3).roundToLong()
            rttMs = (rttMs * 0.7 + rtt * 0.3).roundToLong()
          }
          listener?.onMetrics(clockOffsetMs, rttMs)
        }
      }
    }
  }

  private fun sendRaw(text: String): Boolean {
    val out = activeOut ?: return false
    if (!connected.get()) return false
    ioPool.execute {
      runCatching { SyncProtocol.writeWsFrame(out, 0x1, text.toByteArray(Charsets.UTF_8), true) }
    }
    return true
  }

  fun sendCommand(cmd: SyncCommandDto): Boolean = sendRaw(SyncProtocol.commandToJson(cmd).toString())

  fun setListenTogether(enabled: Boolean) {
    listenTogether = enabled
    sendRaw(JSONObject().put("type", "listenMode").put("listenTogether", enabled).toString())
  }

  fun disconnect() {
    intentionalClose.set(true)
    connected.set(false)
    pendingInitCmd = null
    pingTask?.cancel(false)
    pingTask = null
    reconnectTask?.cancel(false)
    reconnectTask = null
    val old = activeSocket
    activeSocket = null
    activeOut = null
    ioPool.execute { runCatching { old?.close() } }
  }

  fun dispose() {
    disconnect()
    stopDiscovery()
    scheduler.shutdownNow()
    ioPool.shutdownNow()
  }
}
