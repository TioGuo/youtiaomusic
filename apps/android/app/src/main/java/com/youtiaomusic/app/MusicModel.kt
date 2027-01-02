package com.youtiaomusic.app

import android.app.Application
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.net.Uri
import android.os.Build
import android.webkit.CookieManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import java.io.File
import kotlin.math.PI
import kotlin.math.sin
import kotlinx.coroutines.*

class MusicModel(app: Application) : AndroidViewModel(app), Player.Listener {
  private val store = LocalStore(app)
  private val connection = MediaController.Builder(
    app,
    SessionToken(app, ComponentName(app, PlaybackService::class.java))
  ).buildAsync()

  var controller by mutableStateOf<MediaController?>(null)
  var activeTab by mutableIntStateOf(0)
  var homeFilter by mutableIntStateOf(0)
  var librarySegment by mutableIntStateOf(0)
  var searchKind by mutableStateOf(SearchKind.TRACKS)

  // Account & Multi-method Login
  var account by mutableStateOf<AccountInfo?>(null)
  var qrOpen by mutableStateOf(false)
  var loginTab by mutableIntStateOf(0)
  var qrUrl by mutableStateOf("")
  var qrStatus by mutableStateOf("正在生成登录二维码…")
  var qrExpired by mutableStateOf(false)
  var phoneInput by mutableStateOf("")
  var captchaInput by mutableStateOf("")
  var smsCooldown by mutableIntStateOf(0)
  var cookieInput by mutableStateOf("")
  var loginBusy by mutableStateOf(false)
  var loginError by mutableStateOf("")
  var settingsOpen by mutableStateOf(false)
  var dailySongs by mutableStateOf<List<Song>>(emptyList())
  var userPlaylists by mutableStateOf<List<PlaylistSummary>>(emptyList())
  var heartbeatActive by mutableStateOf(false)

  // Discovery, Playlist & Artist
  var homeLoading by mutableStateOf(true)
  var homeError by mutableStateOf("")
  var recommendedPlaylists by mutableStateOf<List<PlaylistSummary>>(emptyList())
  var topCharts by mutableStateOf<List<PlaylistSummary>>(emptyList())
  var newSongs by mutableStateOf<List<Song>>(emptyList())
  var activePlaylist by mutableStateOf<PlaylistDetail?>(null)
  var playlistFilter by mutableStateOf("")
  var playlistSelectMode by mutableStateOf(false)
  var selectedTrackIds by mutableStateOf<Set<String>>(emptySet())
  var playlistLoading by mutableStateOf(false)
  var activeArtist by mutableStateOf<ArtistDetail?>(null)
  var artistLoading by mutableStateOf(false)

  // Search
  var query by mutableStateOf("")
  var songResults by mutableStateOf<List<Song>>(emptyList())
  var artistResults by mutableStateOf<List<ArtistRef>>(emptyList())
  var playlistResults by mutableStateOf<List<PlaylistSummary>>(emptyList())
  var searching by mutableStateOf(false)
  var searchMessage by mutableStateOf("")
  var recentQueries by mutableStateOf(listOf("周杰伦", "陈奕迅", "林俊杰", "Taylor Swift"))

  // Playback & Queue
  var queue by mutableStateOf<List<Song>>(emptyList())
  var currentIndex by mutableIntStateOf(-1)
  var currentSong by mutableStateOf<Song?>(null)
  var dynamicCoverUrls by mutableStateOf<Map<String, String>>(emptyMap())
  var playing by mutableStateOf(false)
  var elapsedMs by mutableLongStateOf(0L)
  var durationMs by mutableLongStateOf(1L)
  var playMode by mutableStateOf(PlayMode.LOOP)
  var playQuality by mutableStateOf(AudioQuality.EXHIGH)
  var actualQuality by mutableStateOf(AudioQuality.EXHIGH)
  var isTrialStream by mutableStateOf(false)
  var isLocalPlayback by mutableStateOf(false)
  var downloadQuality by mutableStateOf(AudioQuality.LOSSLESS)
  var downloadingIds by mutableStateOf<Set<String>>(emptySet())
  var banner by mutableStateOf("")

  fun loadDynamicCover(song: Song) {
    if (song.id in dynamicCoverUrls) return
    viewModelScope.launch {
      val url = Catalog.dynamicCover(song.id)
      if (!url.isNullOrBlank()) dynamicCoverUrls = dynamicCoverUrls + (song.id to url)
    }
  }

  fun dynamicCoverUrl(song: Song): String? = dynamicCoverUrls[song.id]?.takeIf { it.isNotBlank() }

  // Lyrics & Theme
  var expanded by mutableStateOf(false)
  var lyricsMode by mutableStateOf(false)
  var queueSheetOpen by mutableStateOf(false)
  var qualitySheetOpen by mutableStateOf(false)
  var lyricCacheBytes by mutableLongStateOf(0L)
  var lyricSourcePref by mutableStateOf(LyricSourcePref.AUTO)
  var activeLyricSource by mutableStateOf("netease")
  var showTranslation by mutableStateOf(true)
  var showRomanization by mutableStateOf(false)
  var lyricLines by mutableStateOf<List<LyricLine>>(emptyList())
  var plainLyric by mutableStateOf("")
  var lyricsSynced by mutableStateOf(false)
  var lyricsLoading by mutableStateOf(false)
  var palette by mutableStateOf(CoverThemeExtractor.defaultPalette)

  // Library & Persistence
  var recentTracks by mutableStateOf<List<Song>>(emptyList())
  var likedIds by mutableStateOf<Set<String>>(emptySet())
  var likedSongs by mutableStateOf<List<Song>>(emptyList())
  var downloads by mutableStateOf<List<DownloadedItem>>(emptyList())
  var createPlaylistOpen by mutableStateOf(false)
  var playlistPickerSong by mutableStateOf<Song?>(null)
  var playlistPickerBatch by mutableStateOf<List<Song>>(emptyList())
  var playlistActionBusy by mutableStateOf(false)

  // Sleep timer, fade, speed & theme
  var sleepMode by mutableStateOf("off")
  var sleepRemainingSec by mutableIntStateOf(0)
  var autoMix by mutableStateOf(store.autoMix)
    private set
  var autoSmartOrder by mutableStateOf(store.autoSmartOrder)
    private set
  private val mixFeatures = store.loadMixFeatures()
  var mixing by mutableStateOf(false)
    private set
  private var sourceUri: Uri? = null
  private var deck: MixDeck? = null
  private var mixTask: Job? = null
  val fadeWindow get() = if (autoMix && fadeSeconds == 0) 4 else fadeSeconds

  fun enableAutoMix(enabled: Boolean) {
    cancelMix()
    store.autoMix = enabled
    autoMix = enabled
  }

  fun enableAutoSmartOrder(enabled: Boolean) {
    store.autoSmartOrder = enabled
    autoSmartOrder = enabled
    if (!enabled) {
      showBanner("已关闭自动顺滑排歌")
      return
    }
    val count = applyAutoSmartOrder(preserveImmediateNext = mixing)
    showBanner(if (count >= 2) "已开启自动顺滑 · 已优化 $count 首" else "已开启自动顺滑 · 听歌积累节拍后自动重排")
  }

  private fun recordTrackMixFeatures(outId: String, inId: String, plan: MobileMixPlan) {
    var updated = false
    fun saveOne(id: String, bpm: Float, keyLabel: String) {
      if (id.isEmpty() || !bpm.isFinite() || bpm <= 0f) return
      val parsed = parseCamelotLabel(keyLabel)
      mixFeatures.remove(id)
      mixFeatures[id] = TrackMixFeature(
        bpm = (bpm * 10f).toInt() / 10f,
        camelotNumber = parsed?.first ?: 0,
        camelotMode = parsed?.second ?: 'B'
      )
      updated = true
    }
    saveOne(outId, plan.bpmOut, plan.outKey)
    saveOne(inId, plan.bpmIn, plan.inKey)
    if (updated) {
      store.saveMixFeatures(mixFeatures)
      if (autoSmartOrder) applyAutoSmartOrder(preserveImmediateNext = true)
    }
  }

  private fun applyAutoSmartOrder(preserveImmediateNext: Boolean): Int {
    if (heartbeatActive || playMode == PlayMode.REPEAT || isSyncClientActive() || currentIndex !in queue.indices) {
      return 0
    }
    val res = smartReorderAndroidQueue(queue, currentIndex, mixFeatures, preserveImmediateNext)
    if (res.changed) {
      queue = res.tracks
      persistQueueState()
      publishSyncHostState()
    }
    return res.knownCount
  }

  private fun cancelMix(restoreVolume: Boolean = true) {
    val hadMix = mixTask != null || deck != null || mixing
    mixTask?.cancel()
    mixTask = null
    deck?.releaseBridge()
    deck?.player?.release()
    deck = null
    mixing = false
    if (restoreVolume && hadMix) {
      controller?.volume = 1f
    }
  }

  private fun tickMix(ctrl: MediaController): Boolean {
    val bridgeRunning = deck?.bridgeActive == true
    if (!autoMix || (!playing && !bridgeRunning) || isTrialStream || sleepMode == "track" ||
      playMode == PlayMode.REPEAT || queue.size < 2 || durationMs < 30000 || playJob?.isActive == true) {
      if (mixTask != null) cancelMix()
      return false
    }
    val left = durationMs - elapsedMs
    if (left > 34000L) {
      if (deck != null) cancelMix()
      return false
    }
    val window = fadeWindow * 1000L
    val source = sourceUri ?: return false
    if (mixTask == null && left > window + 500) {
      val index = nextIndex(1, true)
      val song = queue.getOrNull(index) ?: return false
      if (song.durationMs in 1L..29999L) return false
      mixTask = viewModelScope.launch {
        val local = findDownload(song.id)?.takeIf { File(it.filePath).exists() }
        val stream = if (local == null) runCatching { Catalog.resolveStream(song.id, playQuality) }.getOrNull() else null
        ensureActive()
        val (uri, quality) = when {
          local != null -> Uri.fromFile(File(local.filePath)) to local.quality
          stream != null && !stream.isTrial -> Uri.parse(stream.url) to stream.quality
          else -> return@launch
        }
        val app = getApplication<Application>()
        val next = MixDeck(index, song, uri, quality, app)
        deck = next
        val outDurSec = (durationMs / 1000.0).coerceAtLeast(30.0)
        val inDurSec = if (song.durationMs > 0L) (song.durationMs / 1000.0).coerceAtLeast(30.0) else 180.0
        val planned = planMobileMix(app, source, outDurSec, uri, inDurSec, fadeWindow)
        ensureActive()
        if (planned != null && next.windowMs == 0L) {
          next.plan = planned
          currentSong?.id?.let { outId -> recordTrackMixFeatures(outId, song.id, planned) }
          next.rate = computeBridgeRate(planned.outPlaybackRate, 0f)
          if (planned.inStartMs > 250L && !next.inSeekApplied) {
            next.inSeekApplied = true
            next.player.seekTo(planned.inStartMs)
          }
          val wavBytes = planned.bridgeWavBytes
          if (wavBytes != null && wavBytes.size > 44 && next.windowMs == 0L) {
            val file = withContext(Dispatchers.IO) {
              runCatching {
                File(app.cacheDir, "mix_4stem_${System.nanoTime()}.wav").apply { writeBytes(wavBytes) }
              }.getOrNull()
            }
            ensureActive()
            if (file != null && deck === next && next.windowMs == 0L) {
              next.attachBridgeFile(app, file)
            } else {
              file?.delete()
            }
          }
          return@launch
        }
        val a = beatGrid(app, source) ?: return@launch
        ensureActive()
        val b = beatGrid(app, uri) ?: return@launch
        ensureActive()
        val ratio = b[0].toFloat() / a[0]
        if (ratio in 0.94f..1.06f && next.windowMs == 0L) {
          next.rate = ratio
          next.shiftMs = (durationMs - window - a[1] + (b[1] / ratio).toLong()) % a[0]
        }
      }
    }
    val next = deck ?: return false
    val p = next.player
    if (queue.getOrNull(next.index)?.id != next.song.id || p.playerError != null || (next.windowMs > 0 && !p.playWhenReady)) {
      cancelMix()
      return false
    }
    val plan = next.plan
    if (plan != null && plan.inStartMs > 250L && !next.inSeekApplied && p.playbackState == Player.STATE_READY) {
      next.inSeekApplied = true
      p.seekTo(plan.inStartMs)
    }
    val shouldStart = if (plan != null) (elapsedMs >= plan.outStartMs || left <= window) else (left <= window + next.shiftMs)
    if (next.windowMs == 0L) {
      if (!shouldStart || p.playbackState != Player.STATE_READY || left < 700L) return false
      val bp = next.bridgePlayer
      val hasBridge = bp != null && bp.playbackState == Player.STATE_READY
      next.windowMs = if (plan != null) (if (hasBridge) minOf(plan.durationMs, 14000L) else minOf(plan.durationMs, left)) else left
      next.startAtOutMs = elapsedMs
      if (hasBridge && bp != null) {
        next.bridgeActive = true
        next.lastAppliedRate = 1f
        p.setPlaybackSpeed(playbackSpeed)
        p.volume = 0f
        bp.setPlaybackSpeed(playbackSpeed)
        bp.volume = 1f
        ctrl.volume = 0f
        bp.play()
        p.play()
      } else {
        val initRate = if (plan != null) computeBridgeRate(plan.outPlaybackRate, 0f) else next.rate
        next.lastAppliedRate = initRate
        p.setPlaybackSpeed(playbackSpeed * initRate)
        p.play()
      }
    }
    if (next.bridgeActive) {
      val bp = next.bridgePlayer
      val bpPos = bp?.currentPosition ?: 0L
      val elapsedMix = if (bpPos > 0L) bpPos else (elapsedMs - next.startAtOutMs).coerceAtLeast(0L)
      val progress = (elapsedMix.toDouble() / next.windowMs.coerceAtLeast(1L)).coerceIn(0.0, 1.0)
      mixing = (bp?.isPlaying == true || p.isPlaying) && progress > 0.0
      ctrl.volume = 0f
      if (progress < 0.94) {
        bp?.volume = 1f
        p.volume = 0f
      } else {
        val u = ((progress - 0.94) / 0.06).toFloat().coerceIn(0f, 1f)
        bp?.volume = 1f - u
        p.volume = u
      }
      if ((progress >= 0.995 || bp?.playbackState == Player.STATE_ENDED) && mixing) {
        p.volume = 1f
        promoteMix()
      }
      return true
    }
    val progress = if (plan != null) {
      ((elapsedMs - next.startAtOutMs).toDouble() / next.windowMs.coerceAtLeast(1L)).coerceIn(0.0, 1.0)
    } else {
      (1.0 - left.toDouble() / next.windowMs.coerceAtLeast(1L)).coerceIn(0.0, 1.0)
    }
    val phase = progress * PI / 2
    mixing = p.isPlaying && progress > 0.0
    if (plan != null && kotlin.math.abs(plan.outPlaybackRate - 1f) > 0.004f) {
      val targetRate = computeBridgeRate(plan.outPlaybackRate, progress.toFloat())
      if (kotlin.math.abs(targetRate - next.lastAppliedRate) >= 0.008f) {
        next.lastAppliedRate = targetRate
        p.setPlaybackSpeed(playbackSpeed * targetRate)
      }
    }
    val (outGain, inGain) = computeMixGains(plan?.loudnessRatio ?: 1f, progress.toFloat())
    ctrl.volume = (outGain * kotlin.math.cos(phase)).toFloat().coerceIn(0f, 1f)
    p.volume = (inGain * sin(phase)).toFloat().coerceIn(0f, 1f)
    if ((progress >= 0.985 || left <= 120L) && mixing) promoteMix()
    return true
  }

  private fun promoteMix(): Boolean {
    val next = deck ?: return false
    if (!mixing || !next.player.isPlaying || queue.getOrNull(next.index)?.id != next.song.id) return false
    val service = PlaybackService.current ?: return false
    next.releaseBridge()
    deck = null
    mixing = false
    mixTask?.cancel()
    mixTask = null
    next.player.volume = 1f
    next.player.setPlaybackSpeed(playbackSpeed)
    if (!service.promote(next.player)) {
      next.player.release()
      return false
    }
    sourceUri = next.uri
    playAt(next.index, next.player.currentPosition, next.quality)
    return true
  }

  var fadeSeconds by mutableIntStateOf(2)
  var playbackSpeed by mutableFloatStateOf(1f)
  var themeMode by mutableStateOf("system")

  // Multi-device Sync (Spotify-Connect style)
  var syncOpen by mutableStateOf(false)
  var syncRole by mutableStateOf("off")
  var syncLocalHostReady by mutableStateOf(false)
  var syncConnected by mutableStateOf(false)
  var syncConnecting by mutableStateOf(false)
  var syncHostName by mutableStateOf("")
  var syncActiveRemoteUrl by mutableStateOf("")
  var syncHostUrl by mutableStateOf("")
  var syncHostRoomCode by mutableStateOf(SyncProtocol.generateCode())
  var syncHostShareLink by mutableStateOf("")
  var syncHostAllowLanQuick by mutableStateOf(false)
  var syncPeers by mutableStateOf<List<SyncPeerDto>>(emptyList())
  var syncDiscovered by mutableStateOf<List<SyncDiscoveredHostDto>>(emptyList())
  var syncTargetInput by mutableStateOf("")
  var syncCodeInput by mutableStateOf("")
  var syncListenTogether by mutableStateOf(false)
  var syncRttMs by mutableLongStateOf(0L)
  var syncError by mutableStateOf("")
  var syncRemoteState by mutableStateOf<SyncRoomStateDto?>(null)

  private var syncHostRevision = 0
  private var syncClockOffsetMs = 0L
  private var syncApplyingRemote = false
  private var syncDriftTicks = 0
  private var syncHostLikeSeq = 0
  private var syncHostLastLikeEvent: SyncLikeEventDto? = null
  private var syncRemoteLikeSeq = 0
  private var syncRemoteHostId = ""
  private var syncPrevRemoteLikedId = ""
  private var syncPrevRemoteLikedVal: Boolean? = null
  private val syncLocalLikeGuard = mutableMapOf<String, Long>()
  private var syncHostHeartbeatJob: Job? = null
  private val syncClient = AndroidSyncClient()
  private val syncHost = AndroidSyncHost(
    onPeersChanged = { peers -> viewModelScope.launch { syncPeers = peers } },
    onCommand = { cmd, peer -> viewModelScope.launch { handleSyncHostCommand(cmd, peer) } }
  )

  private var playJob: Job? = null
  private var lyricJob: Job? = null
  private var themeJob: Job? = null
  private var searchJob: Job? = null
  private var qrJob: Job? = null
  private var bannerJob: Job? = null
  private var sleepJob: Job? = null
  private var fadeJob: Job? = null
  private var consecutiveFailures = 0

  init {
    val prefs = store.load()
    playQuality = prefs.playQuality
    actualQuality = prefs.playQuality
    downloadQuality = prefs.downloadQuality
    lyricSourcePref = LyricSourcePref.AUTO
    showTranslation = prefs.showTranslation
    showRomanization = prefs.showRomanization
    fadeSeconds = prefs.fadeSeconds
    themeMode = prefs.themeMode
    syncHostAllowLanQuick = prefs.syncAllowLanQuick
    recentTracks = prefs.recentTracks
    likedSongs = prefs.localLikedSongs
    likedIds = prefs.localLikedSongs.map { it.id }.toSet()
    downloads = prefs.downloads
    if (prefs.lastQueue.isNotEmpty() && prefs.lastQueueIndex in prefs.lastQueue.indices) {
      queue = prefs.lastQueue
      currentIndex = prefs.lastQueueIndex
      val restored = prefs.lastQueue[prefs.lastQueueIndex]
      currentSong = restored
      durationMs = restored.durationMs.coerceAtLeast(1L)
      loadLyricsFor(restored)
      themeJob = viewModelScope.launch { palette = CoverThemeExtractor.extract(restored.cover) }
    }
    lyricCacheBytes = store.lyricCacheBytes()
    if (prefs.cookie.isNotEmpty()) {
      Catalog.setSessionCookie(prefs.cookie)
      viewModelScope.launch { restoreAccount() }
    }

    connection.addListener({
      if (!connection.isCancelled) {
        runCatching { connection.get() }.onSuccess { ctrl ->
          controller = ctrl
          ctrl.addListener(this)
          playing = ctrl.isPlaying
        }
      }
    }, app.mainExecutor)

    loadHome()
    syncClient.setSelfHost(syncHost.hostId) { syncHost.sendBeaconNow() }
    syncClient.startDiscovery { hosts -> viewModelScope.launch { syncDiscovered = hosts } }
    startSyncHost(silent = true)

    viewModelScope.launch {
      while (true) {
        if (syncRole == "client" && syncConnected) {
          val state = syncRemoteState
          if (state != null) {
            val liveMs = SyncProtocol.estimatePositionMs(state, System.currentTimeMillis(), syncClockOffsetMs)
            if (!syncListenTogether) {
              elapsedMs = liveMs
            } else {
              val ctrl = controller
              if (ctrl != null && currentSong != null) {
                playing = ctrl.isPlaying
                elapsedMs = ctrl.currentPosition.coerceAtLeast(0L)
                if (ctrl.duration > 0L) durationMs = ctrl.duration
                syncDriftTicks++
                if (syncDriftTicks % 8 == 0 && state.playing && ctrl.isPlaying) {
                  val diff = liveMs - elapsedMs
                  val absDiff = kotlin.math.abs(diff)
                  if (absDiff > 650L) ctrl.seekTo(liveMs)
                  else if (absDiff > 200L) ctrl.setPlaybackSpeed(playbackSpeed * if (diff > 0) 1.04f else 0.96f)
                  else ctrl.setPlaybackSpeed(playbackSpeed)
                }
              }
            }
          }
        } else {
          val ctrl = controller
          if (ctrl != null && currentSong != null) {
            playing = ctrl.isPlaying
            elapsedMs = ctrl.currentPosition.coerceAtLeast(0L)
            if (ctrl.duration > 0L) durationMs = ctrl.duration
            if (!tickMix(ctrl) && fadeWindow > 0 && playing && fadeJob?.isActive != true && durationMs > fadeWindow * 2000L) {
              val remaining = durationMs - elapsedMs
              val windowMs = fadeWindow * 1000L
              if (remaining in 1L..windowMs) {
                ctrl.volume = (remaining.toFloat() / windowMs).coerceIn(0.04f, 1f)
              }
            }
          }
        }
        delay(if (deck != null || playing && lyricsSynced && (expanded || lyricsMode)) 16L else 200L)
      }
    }
  }

  override fun onCleared() {
    syncHostHeartbeatJob?.cancel()
    syncClient.dispose()
    syncHost.dispose()
    cancelMix()
    controller?.removeListener(this)
    MediaController.releaseFuture(connection)
  }

  override fun onPlaybackStateChanged(playbackState: Int) {
    if (playbackState == Player.STATE_ENDED) {
      if (sleepMode != "track" && promoteMix()) return
      cancelMix()
      if (sleepMode == "track") {
        sleepMode = "off"
        sleepRemainingSec = 0
        controller?.pause()
        showBanner("已播完本首，定时暂停生效")
        return
      }
      if (playMode == PlayMode.REPEAT && !heartbeatActive) {
        controller?.seekTo(0L)
        controller?.play()
      } else {
        val next = nextIndex(1, automatic = true)
        if (next >= 0) playAt(next)
      }
    }
  }

  override fun onIsPlayingChanged(isPlaying: Boolean) {
    if (!isPlaying && controller?.playbackState != Player.STATE_ENDED && deck != null) cancelMix()
    if (!isSyncClientActive() || syncListenTogether) {
      playing = isPlaying
    }
    if (isPlaying) consecutiveFailures = 0
    publishSyncHostState()
  }

  override fun onPlayerError(error: PlaybackException) {
    if (queue.size > 1 && consecutiveFailures < 3) {
      consecutiveFailures++
      val title = currentSong?.title ?: "当前歌曲"
      showBanner("《$title》暂不可播，已自动跳过")
      viewModelScope.launch {
        delay(650L)
        val next = nextIndex(1, automatic = true)
        if (next >= 0 && next != currentIndex) playAt(next)
      }
    } else {
      consecutiveFailures = 0
      showBanner("播放失败，试试切歌或切换音质")
    }
  }

  fun showBanner(text: String) {
    banner = text
    bannerJob?.cancel()
    bannerJob = viewModelScope.launch {
      delay(2400L)
      banner = ""
    }
  }

  fun loadHome() {
    viewModelScope.launch {
      homeLoading = true
      homeError = ""
      val playlists = async { runCatching { Catalog.fetchRecommendedPlaylists(12) }.getOrDefault(emptyList()) }
      val charts = async { runCatching { Catalog.fetchTopCharts(8) }.getOrDefault(emptyList()) }
      val fresh = async { runCatching { Catalog.fetchNewSongs(12) }.getOrDefault(emptyList()) }
      recommendedPlaylists = playlists.await()
      topCharts = charts.await()
      newSongs = fresh.await()
      if (recommendedPlaylists.isEmpty() && topCharts.isEmpty() && newSongs.isEmpty()) {
        homeError = "无法连接推荐内容，请检查网络后重试"
      }
      homeLoading = false
    }
  }

  private suspend fun restoreAccount() {
    val info = runCatching { Catalog.fetchAccount() }.getOrNull()
    account = info
    if (info != null) {
      dailySongs = runCatching { Catalog.fetchDailyRecommendations() }.getOrDefault(emptyList())
      userPlaylists = runCatching { Catalog.fetchUserPlaylists(info.id) }.getOrDefault(emptyList())
      val cloudLikes = runCatching { Catalog.fetchLikedIds(info.id) }.getOrDefault(emptySet())
      if (cloudLikes.isNotEmpty()) likedIds = likedIds + cloudLikes
    }
  }

  fun openQrLogin(initialTab: Int = 0) {
    settingsOpen = false
    qrOpen = true
    loginTab = initialTab
    loginError = ""
    loginBusy = false
    if (initialTab == 2) startQrFlow() else qrJob?.cancel()
  }

  fun switchLoginTab(tab: Int) {
    loginTab = tab
    loginError = ""
    if (tab == 2) startQrFlow() else qrJob?.cancel()
  }

  fun startQrFlow() {
    qrExpired = false
    qrUrl = ""
    qrStatus = "正在生成登录二维码…"
    qrJob?.cancel()
    qrJob = viewModelScope.launch {
      val key = runCatching { Catalog.createQrKey() }.getOrDefault("")
      if (key.isEmpty()) {
        qrStatus = "生成二维码失败，请重试"
        qrExpired = true
        return@launch
      }
      qrUrl = Catalog.qrLoginUrl(key)
      qrStatus = "请用网易云音乐 App 扫码确认登录"
      while (isActive && qrOpen && loginTab == 2) {
        delay(2200L)
        val res = runCatching { Catalog.checkQrLogin(key) }.getOrNull() ?: continue
        when (res.status) {
          "scanned" -> qrStatus = if (res.nickname.isNotEmpty()) "已扫码（${res.nickname}），请在手机确认" else "已扫码，请在手机确认"
          "expired" -> {
            qrStatus = "二维码已过期，点下方刷新"
            qrExpired = true
            break
          }
          "authorized" -> {
            completeLoginWithCookie(res.cookie)
            break
          }
        }
      }
    }
  }

  private suspend fun completeLoginWithCookie(cookie: String) {
    if (cookie.isEmpty()) {
      loginError = "未获取到登录凭证（MUSIC_U），请改用网页或 Cookie 登录"
      return
    }
    val res = runCatching { Catalog.loginWithCookie(cookie) }
      .getOrElse { CookieLoginResult(false, message = "账号状态校验未通过，请重试") }
    val validated = res.account
    if (res.ok && validated != null) {
      store.saveCookie(res.cookie)
      account = validated
      restoreAccount()
      closeQrLogin()
      showBanner("欢迎回来，${validated.nickname}")
    } else {
      loginError = res.message.ifBlank { "账号状态校验未通过，请重试" }
    }
  }

  fun requestSmsCode() {
    if (smsCooldown > 0 || loginBusy) return
    loginError = ""
    loginBusy = true
    viewModelScope.launch {
      val err = runCatching { Catalog.sendSmsCaptcha(phoneInput) }.getOrElse { "发送失败，请检查网络" }
      loginBusy = false
      if (err.isNotEmpty()) {
        loginError = err
      } else {
        showBanner("验证码已发送，请查收短信")
        smsCooldown = 60
        while (smsCooldown > 0) {
          delay(1000L)
          smsCooldown--
        }
      }
    }
  }

  fun submitSmsLogin() {
    if (loginBusy) return
    loginError = ""
    loginBusy = true
    viewModelScope.launch {
      val res = runCatching { Catalog.loginWithSms(phoneInput, captchaInput) }
        .getOrElse { SmsLoginResult(false, message = "登录请求失败，请检查网络") }
      loginBusy = false
      if (res.ok && res.cookie.isNotEmpty()) {
        completeLoginWithCookie(res.cookie)
      } else {
        loginError = res.message
      }
    }
  }

  fun submitCookieLogin() {
    if (loginBusy) return
    loginError = ""
    loginBusy = true
    viewModelScope.launch {
      val res = runCatching { Catalog.loginWithCookie(cookieInput) }
        .getOrElse { CookieLoginResult(false, message = "Cookie 验证失败") }
      loginBusy = false
      if (res.ok && res.account != null) {
        store.saveCookie(res.cookie)
        account = res.account
        restoreAccount()
        closeQrLogin()
        showBanner("欢迎回来，${res.account.nickname}")
      } else {
        loginError = res.message
      }
    }
  }

  fun syncWebViewCookies(manual: Boolean) {
    val cm = CookieManager.getInstance()
    val raw = listOf("https://music.163.com", "https://y.music.163.com")
      .mapNotNull { cm.getCookie(it) }
      .joinToString(";")
    val cookie = Catalog.normalizeAuthCookie(raw)
    if (cookie.isNotEmpty()) {
      viewModelScope.launch { completeLoginWithCookie(cookie) }
    } else if (manual) {
      loginError = "暂未检测到登录状态，请先在网页中完成登录"
    }
  }

  fun closeQrLogin() {
    qrJob?.cancel()
    qrOpen = false
    loginError = ""
  }

  fun logout() {
    Catalog.setSessionCookie("")
    store.saveCookie("")
    runCatching {
      val cm = CookieManager.getInstance()
      cm.removeAllCookies(null)
      cm.flush()
    }
    account = null
    dailySongs = emptyList()
    userPlaylists = emptyList()
    heartbeatActive = false
    settingsOpen = false
    showBanner("已退出登录")
  }

  fun startHeartbeat() {
    if (isSyncClientActive()) {
      val next = !heartbeatActive
      syncClient.sendCommand(SyncCommandDto("setHeartbeat", heartbeat = next))
      showBanner(if (next) "已请求主设备开启心动模式" else "已请求主设备退出心动模式")
      return
    }
    val acc = account
    if (acc == null) {
      showBanner("请先登录以使用心动模式")
      openQrLogin()
      return
    }
    showBanner("正在开启心动模式…")
    viewModelScope.launch {
      if (userPlaylists.isEmpty()) {
        userPlaylists = runCatching { Catalog.fetchUserPlaylists(acc.id) }.getOrDefault(emptyList())
      }
      val likedPid = userPlaylists.firstOrNull { it.group == "liked" }?.id ?: 0L
      if (likedIds.isEmpty()) {
        val fresh = runCatching { Catalog.fetchLikedIds(acc.id) }.getOrDefault(emptySet())
        if (fresh.isNotEmpty()) likedIds = fresh
      }
      val cur = currentSong
      val seedId = if (cur != null && cur.id in likedIds) cur.id else likedIds.randomOrNull().orEmpty()
      if (likedPid <= 0L || seedId.isEmpty()) {
        showBanner("请先红心收藏至少一首歌曲")
        return@launch
      }
      var tracks = runCatching { Catalog.fetchHeartbeatTracks(seedId, likedPid) }.getOrDefault(emptyList())
      if (tracks.isEmpty()) {
        val likedDetail = runCatching { Catalog.fetchPlaylistDetail(likedPid) }.getOrNull()
        val seen = HashSet<String>()
        tracks = ((likedDetail?.tracks ?: emptyList()) + dailySongs).filter { seen.add(it.id) }
      }
      if (tracks.isEmpty()) {
        showBanner("暂时无法获取心动推荐列表")
      } else {
        heartbeatActive = true
        playMode = PlayMode.LOOP
        playFromList(tracks, 0, shuffleStart = false, keepHeartbeat = true)
        publishSyncHostState()
        showBanner("心动模式已开启 · ${tracks.size} 首")
      }
    }
  }

  fun isActiveCreatedPlaylist(): Boolean {
    val pid = activePlaylist?.id ?: return false
    return account != null && userPlaylists.any { it.id == pid && it.group == "created" }
  }

  fun openPlaylistPicker(song: Song) {
    if (account == null) {
      showBanner("登录后可将歌曲加入歌单")
      openQrLogin()
      return
    }
    playlistPickerSong = song
  }

  fun submitCreatePlaylist(name: String, isPrivate: Boolean) {
    val clean = name.trim()
    if (clean.isEmpty() || playlistActionBusy) return
    playlistActionBusy = true
    viewModelScope.launch {
      try {
        val created = runCatching { Catalog.createUserPlaylist(clean, isPrivate) }.getOrNull()
        if (created == null) {
          showBanner("创建歌单失败")
        } else {
          createPlaylistOpen = false
          val acc = account
          val refreshed = if (acc != null) runCatching { Catalog.fetchUserPlaylists(acc.id) }.getOrDefault(emptyList()) else emptyList()
          userPlaylists = if (refreshed.isNotEmpty()) refreshed else listOf(created) + userPlaylists
          showBanner("已创建歌单「${created.name}」")
        }
      } finally {
        playlistActionBusy = false
      }
    }
  }

  fun deleteActivePlaylist() {
    val target = activePlaylist ?: return
    if (!isActiveCreatedPlaylist() || playlistActionBusy) return
    playlistActionBusy = true
    viewModelScope.launch {
      try {
        val ok = runCatching { Catalog.deleteUserPlaylist(target.id) }.getOrDefault(false)
        if (!ok) {
          showBanner("删除歌单失败")
        } else {
          userPlaylists = userPlaylists.filterNot { it.id == target.id }
          activePlaylist = null
          showBanner("已删除歌单「${target.name}」")
        }
      } finally {
        playlistActionBusy = false
      }
    }
  }

  fun addSongToPlaylist(playlist: PlaylistSummary, song: Song) {
    if (playlistActionBusy) return
    playlistActionBusy = true
    viewModelScope.launch {
      try {
        val ok = runCatching { Catalog.editPlaylistTracks(playlist.id, song.id, "add") }.getOrDefault(false)
        if (!ok) {
          showBanner("添加失败，歌曲可能已在歌单中")
        } else {
          playlistPickerSong = null
          showBanner("已添加到「${playlist.name}」")
          account?.let { acc ->
            val refreshed = runCatching { Catalog.fetchUserPlaylists(acc.id) }.getOrDefault(emptyList())
            if (refreshed.isNotEmpty()) userPlaylists = refreshed
          }
        }
      } finally {
        playlistActionBusy = false
      }
    }
  }

  fun removeSongFromActivePlaylist(song: Song) {
    val active = activePlaylist ?: return
    if (playlistActionBusy) return
    if (active.id == -103L) {
      findDownload(song.id)?.let { deleteDownload(it) }
      val remaining = active.tracks.filterNot { it.id == song.id }
      activePlaylist = active.copy(cover = remaining.firstOrNull()?.cover ?: active.cover, tracks = remaining)
      return
    }
    if (!isActiveCreatedPlaylist()) return
    playlistActionBusy = true
    viewModelScope.launch {
      try {
        val ok = runCatching { Catalog.editPlaylistTracks(active.id, song.id, "del") }.getOrDefault(false)
        if (!ok) {
          showBanner("移出歌曲失败")
        } else {
          val remaining = active.tracks.filterNot { it.id == song.id }
          activePlaylist = active.copy(description = "${remaining.size} 首歌曲", tracks = remaining)
          showBanner("已从「${active.name}」移出")
          account?.let { acc ->
            val refreshed = runCatching { Catalog.fetchUserPlaylists(acc.id) }.getOrDefault(emptyList())
            if (refreshed.isNotEmpty()) userPlaylists = refreshed
          }
        }
      } finally {
        playlistActionBusy = false
      }
    }
  }

  fun openPlaylist(summary: PlaylistSummary) {
    activeArtist = null
    playlistFilter = ""
    playlistSelectMode = false
    selectedTrackIds = emptySet()
    playlistLoading = true
    activePlaylist = PlaylistDetail(summary.id, summary.name, summary.cover, summary.subtitle, emptyList())
    viewModelScope.launch {
      val detail = runCatching { Catalog.fetchPlaylistDetail(summary.id) }.getOrNull()
      if (detail != null) activePlaylist = detail
      playlistLoading = false
    }
  }

  fun openVirtualPlaylist(id: Long, name: String, description: String, tracks: List<Song>) {
    activeArtist = null
    playlistFilter = ""
    playlistSelectMode = false
    selectedTrackIds = emptySet()
    playlistLoading = false
    activePlaylist = PlaylistDetail(id, name, tracks.firstOrNull()?.cover, description, tracks)
  }

  fun filteredActivePlaylistTracks(): List<Song> {
    val all = activePlaylist?.tracks ?: return emptyList()
    val q = playlistFilter.trim().lowercase()
    if (q.isEmpty()) return all
    return all.filter {
      it.title.lowercase().contains(q) || it.artists.lowercase().contains(q) || it.album.lowercase().contains(q)
    }
  }

  fun exitPlaylistSelectMode() {
    playlistSelectMode = false
    selectedTrackIds = emptySet()
  }

  fun toggleTrackSelection(id: String) {
    selectedTrackIds = if (id in selectedTrackIds) selectedTrackIds - id else selectedTrackIds + id
  }

  fun toggleSelectAllFiltered() {
    val visible = filteredActivePlaylistTracks()
    if (visible.isEmpty()) return
    selectedTrackIds = if (visible.all { it.id in selectedTrackIds }) emptySet() else visible.map { it.id }.toSet()
  }

  private fun selectedSongs(): List<Song> =
    (activePlaylist?.tracks ?: emptyList()).filter { it.id in selectedTrackIds }

  fun batchEnqueueSelected() {
    val picked = selectedSongs()
    if (picked.isEmpty()) { showBanner("请先选择至少一首歌曲"); return }
    if (queue.isEmpty()) {
      playFromList(picked, 0)
    } else {
      val insertAt = (currentIndex + 1).coerceIn(0, queue.size)
      queue = queue.toMutableList().apply { addAll(insertAt, picked) }
      persistQueueState()
    }
    exitPlaylistSelectMode()
    showBanner("已将 ${picked.size} 首加入下一首播放")
  }

  fun openBatchPlaylistPicker() {
    val picked = selectedSongs()
    if (picked.isEmpty()) { showBanner("请先选择至少一首歌曲"); return }
    if (account == null) {
      showBanner("登录后可将歌曲加入歌单")
      openQrLogin()
      return
    }
    playlistPickerSong = null
    playlistPickerBatch = picked
  }

  fun addBatchToPlaylist(playlist: PlaylistSummary, songs: List<Song>) {
    if (playlistActionBusy || songs.isEmpty()) return
    playlistActionBusy = true
    viewModelScope.launch {
      try {
        val ok = runCatching { Catalog.editPlaylistTracksBatch(playlist.id, songs.map { it.id }, "add") }.getOrDefault(false)
        if (!ok) {
          showBanner("批量添加失败")
        } else {
          playlistPickerBatch = emptyList()
          exitPlaylistSelectMode()
          showBanner("已添加 ${songs.size} 首到「${playlist.name}」")
          account?.let { acc ->
            val refreshed = runCatching { Catalog.fetchUserPlaylists(acc.id) }.getOrDefault(emptyList())
            if (refreshed.isNotEmpty()) userPlaylists = refreshed
          }
        }
      } finally {
        playlistActionBusy = false
      }
    }
  }

  fun batchDownloadSelected() {
    val picked = selectedSongs()
    if (picked.isEmpty()) { showBanner("请先选择至少一首歌曲"); return }
    exitPlaylistSelectMode()
    var queued = 0
    picked.forEach { song ->
      if (findDownload(song.id) == null && song.id !in downloadingIds) {
        queued++
        downloadSong(song)
      }
    }
    showBanner(if (queued > 0) "开始批量下载 $queued 首歌曲…" else "所选歌曲均已离线下载")
  }

  fun batchRemoveSelected() {
    val active = activePlaylist ?: return
    val picked = selectedSongs()
    if (picked.isEmpty() || playlistActionBusy) return
    if (active.id == -103L) {
      picked.forEach { song -> findDownload(song.id)?.let { deleteDownload(it) } }
      val removeIds = picked.map { it.id }.toSet()
      val remaining = active.tracks.filterNot { it.id in removeIds }
      activePlaylist = active.copy(cover = remaining.firstOrNull()?.cover ?: active.cover, tracks = remaining)
      exitPlaylistSelectMode()
      showBanner("已删除 ${picked.size} 首离线下载")
      return
    }
    if (!isActiveCreatedPlaylist()) return
    playlistActionBusy = true
    viewModelScope.launch {
      try {
        val ids = picked.map { it.id }
        val ok = runCatching { Catalog.editPlaylistTracksBatch(active.id, ids, "del") }.getOrDefault(false)
        if (!ok) {
          showBanner("批量移出失败")
        } else {
          val idSet = ids.toSet()
          val remaining = active.tracks.filterNot { it.id in idSet }
          activePlaylist = active.copy(description = "${remaining.size} 首歌曲", tracks = remaining)
          exitPlaylistSelectMode()
          showBanner("已移出 ${ids.size} 首歌曲")
          account?.let { acc ->
            val refreshed = runCatching { Catalog.fetchUserPlaylists(acc.id) }.getOrDefault(emptyList())
            if (refreshed.isNotEmpty()) userPlaylists = refreshed
          }
        }
      } finally {
        playlistActionBusy = false
      }
    }
  }

  private fun persistQueueState() {
    val capped: List<Song>
    val savedIdx: Int
    if (queue.size <= 100) {
      capped = queue
      savedIdx = currentIndex
    } else {
      val start = (currentIndex - 20).coerceIn(0, queue.size - 100)
      capped = queue.subList(start, start + 100)
      savedIdx = (currentIndex - start).coerceIn(0, capped.lastIndex)
    }
    store.saveLastQueue(capped, savedIdx)
  }

  fun clearUpcomingQueue() {
    if (queue.size <= 1) return
    val cur = queue.getOrNull(currentIndex) ?: return
    queue = listOf(cur)
    currentIndex = 0
    persistQueueState()
    showBanner("已清空待播队列")
  }

  fun exportDownloadedSong(song: Song) {
    val item = findDownload(song.id) ?: run { showBanner("未找到本地音频文件"); return }
    viewModelScope.launch(Dispatchers.IO) {
      val ok = store.exportDownloadToMusic(item, "${song.artists} - ${song.title}")
      withContext(Dispatchers.Main) {
        showBanner(if (ok) "已导出到系统 Music/YoutiaoMusic 目录" else "导出失败")
      }
    }
  }

  fun updateFadeSeconds(sec: Int) {
    if (autoMix && sec == 0) return
    cancelMix()
    fadeSeconds = sec
    store.saveFadeSeconds(sec)
    showBanner(if (sec > 0) "平滑淡入淡出：$sec 秒" else "已关闭淡入淡出")
  }

  fun updatePlaybackSpeed(rate: Float) {
    cancelMix()
    playbackSpeed = rate
    controller?.setPlaybackSpeed(rate)
    showBanner("播放倍速：${rate}x")
  }

  fun updateThemeMode(mode: String) {
    themeMode = mode
    store.saveThemeMode(mode)
    val label = when (mode) {
      "light" -> "浅色模式"
      "dark" -> "深色模式"
      else -> "跟随系统"
    }
    showBanner("外观主题：$label")
  }

  private fun rampVolumeIn(ctrl: MediaController) {
    fadeJob?.cancel()
    if (fadeWindow <= 0) {
      ctrl.volume = 1f
      return
    }
    val totalMs = (fadeWindow * 400L).coerceAtMost(1400L)
    ctrl.volume = 0.06f
    fadeJob = viewModelScope.launch {
      val start = System.currentTimeMillis()
      while (isActive && ctrl.playWhenReady) {
        val ratio = ((System.currentTimeMillis() - start).toFloat() / totalMs).coerceIn(0f, 1f)
        ctrl.volume = 0.06f + 0.94f * ratio
        if (ratio >= 1f) break
        delay(50L)
      }
    }
  }

  fun setSleepTimer(mode: String) {
    sleepJob?.cancel()
    sleepMode = mode
    if (mode == "off") {
      sleepRemainingSec = 0
      showBanner("已关闭定时停止")
      return
    }
    if (mode == "track") {
      sleepRemainingSec = 0
      showBanner("将在播完当前曲目后暂停")
      return
    }
    val mins = mode.toIntOrNull() ?: return
    sleepRemainingSec = mins * 60
    showBanner("已设定时关闭：$mins 分钟")
    sleepJob = viewModelScope.launch {
      while (sleepRemainingSec > 0) {
        delay(1000L)
        sleepRemainingSec--
      }
      sleepMode = "off"
      controller?.pause()
      showBanner("定时关闭已生效，祝好梦")
    }
  }

  fun sleepTimerBadge(): String = when {
    sleepMode == "track" -> "播完本首"
    sleepMode != "off" && sleepRemainingSec > 0 -> "%d:%02d".format(sleepRemainingSec / 60, sleepRemainingSec % 60)
    else -> ""
  }

  fun openDailyPlaylist() {
    if (dailySongs.isEmpty()) {
      showBanner("暂无每日推荐")
      return
    }
    openVirtualPlaylist(-100L, "每日歌曲推荐", "根据你的音乐口味每日更新", dailySongs)
  }

  fun openArtist(id: Long, fallbackName: String = "艺人主页", fallbackCover: String? = null) {
    if (id <= 0L) {
      val cleanName = fallbackName.trim()
      if (cleanName.isEmpty() || cleanName == "艺人主页" || cleanName == "未知艺人") return
      viewModelScope.launch {
        val match = runCatching { Catalog.searchArtists(cleanName).firstOrNull() }.getOrNull()
        if (match != null && match.id > 0L) {
          openArtist(match.id, match.name, match.cover ?: fallbackCover)
        } else {
          showBanner("暂未找到该歌手主页")
        }
      }
      return
    }
    activePlaylist = null
    artistLoading = true
    activeArtist = ArtistDetail(id, fallbackName, fallbackCover, "", emptyList())
    viewModelScope.launch {
      val detail = runCatching { Catalog.fetchArtistDetail(id) }.getOrNull()
      if (detail != null) activeArtist = detail
      artistLoading = false
    }
  }

  fun clearSearch() {
    searchJob?.cancel()
    query = ""
    searching = false
    searchMessage = ""
    songResults = emptyList()
    artistResults = emptyList()
    playlistResults = emptyList()
  }

  fun totalDownloadBytes(): Long = downloads.sumOf { it.sizeBytes }

  fun clearLyricCache() {
    store.clearLyricCache()
    lyricCacheBytes = store.lyricCacheBytes()
    showBanner("已清理歌词缓存")
  }

  fun showMatches(songs: List<Song>) {
    clearSearch()
    searchKind = SearchKind.TRACKS
    query = "听歌识曲"
    songResults = songs
  }

  fun runSearch(keyword: String? = null) {
    val term = (keyword ?: query).trim()
    if (term.isEmpty()) return
    query = term
    recentQueries = (listOf(term) + recentQueries.filter { it != term }).take(8)
    searchJob?.cancel()
    searchJob = viewModelScope.launch {
      searching = true
      searchMessage = ""
      when (searchKind) {
        SearchKind.TRACKS -> {
          val res = runCatching { Catalog.searchSongs(term) }.getOrNull()
          songResults = res.orEmpty()
          searchMessage = when {
            res == null -> "搜索失败，请检查网络"
            res.isEmpty() -> "没有找到相关歌曲"
            else -> ""
          }
        }
        SearchKind.ARTISTS -> {
          val res = runCatching { Catalog.searchArtists(term) }.getOrNull()
          artistResults = res.orEmpty()
          searchMessage = when {
            res == null -> "搜索失败，请检查网络"
            res.isEmpty() -> "没有找到相关艺人"
            else -> ""
          }
        }
        SearchKind.PLAYLISTS -> {
          val res = runCatching { Catalog.searchPlaylists(term) }.getOrNull()
          playlistResults = res.orEmpty()
          searchMessage = when {
            res == null -> "搜索失败，请检查网络"
            res.isEmpty() -> "没有找到相关歌单"
            else -> ""
          }
        }
      }
      searching = false
    }
  }

  fun isLiked(id: String): Boolean = id in likedIds

  private fun applyLikeLocally(songId: String, willLike: Boolean, songHint: Song? = null) {
    if (songId.isEmpty() || isLiked(songId) == willLike) return
    if (willLike) {
      likedIds = likedIds + songId
      if (songHint != null) {
        likedSongs = listOf(songHint) + likedSongs.filter { it.id != songId }
      }
    } else {
      likedIds = likedIds - songId
      likedSongs = likedSongs.filter { it.id != songId }
    }
    store.saveLocalLiked(likedSongs)
  }

  fun toggleLike(song: Song) {
    val willLike = !isLiked(song.id)
    if (willLike) {
      likedIds = likedIds + song.id
      likedSongs = listOf(song) + likedSongs.filter { it.id != song.id }
      showBanner(if (account != null) "已同步红心到云端" else "已加入本机红心")
    } else {
      likedIds = likedIds - song.id
      likedSongs = likedSongs.filter { it.id != song.id }
      showBanner("已取消喜欢")
    }
    store.saveLocalLiked(likedSongs)
    val syncedCloud = account != null
    if (account != null) {
      viewModelScope.launch { Catalog.setCloudLiked(song.id, willLike) }
    }
    syncLocalLikeGuard[song.id] = System.currentTimeMillis()
    if (isSyncClientActive()) {
      syncClient.sendCommand(
        SyncCommandDto(
          "setLike",
          trackId = song.id,
          liked = willLike,
          syncedToCloud = syncedCloud,
          track = SyncProtocol.songToSync(song)
        )
      )
    } else if (syncRole == "host" && syncHost.isRunning()) {
      syncHostLastLikeEvent = SyncLikeEventDto(song.id, willLike, ++syncHostLikeSeq)
      publishSyncHostState()
    }
  }

  fun findDownload(songId: String): DownloadedItem? = downloads.firstOrNull { it.song.id == songId }

  fun downloadSong(song: Song) {
    if (findDownload(song.id) != null) {
      showBanner("该歌曲已离线下载")
      return
    }
    if (song.id in downloadingIds) return
    downloadingIds = downloadingIds + song.id
    showBanner("开始下载（${downloadQuality.label}）…")
    viewModelScope.launch {
      try {
        val stream = Catalog.resolveStream(song.id, downloadQuality)
        if (stream == null || stream.isTrial) {
          showBanner(if (stream?.isTrial == true) "当前账号无法下载完整音源（仅试听）" else "暂无可下载音源")
          return@launch
        }
        val item = store.downloadTrack(song, stream.url, stream.quality)
        downloads = listOf(item) + downloads.filter { it.song.id != song.id }
        store.saveDownloads(downloads)
        showBanner("下载完成 · ${item.quality.label}")
      } catch (_: Throwable) {
        showBanner("下载失败，请检查网络")
      } finally {
        downloadingIds = downloadingIds - song.id
      }
    }
  }

  fun deleteDownload(item: DownloadedItem) {
    store.deleteDownloadFile(item.filePath)
    downloads = downloads.filter { it.song.id != item.song.id }
    store.saveDownloads(downloads)
    showBanner("已删除本地下载")
  }

  // --- Multi-Device Sync (Spotify-Connect style) ---

  fun isSyncClientActive(): Boolean = syncRole == "client" && syncConnected && !syncApplyingRemote

  fun openSyncSheet() {
    syncOpen = true
    syncError = ""
    syncClient.startDiscovery { hosts -> viewModelScope.launch { syncDiscovered = hosts } }
  }

  fun refreshSyncDiscovery() {
    syncClient.sendProbe()
  }

  fun copySyncShareLink() {
    if (syncHostShareLink.isEmpty()) return
    runCatching {
      val cm = getApplication<Application>().getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
      cm.setPrimaryClip(ClipData.newPlainText("youtiao-sync", syncHostShareLink))
      showBanner("已复制配对口令")
    }
  }

  fun publishSyncHostState(overridePosMs: Long? = null) {
    if (!syncHost.isRunning() || syncRole == "client") return
    val curIdx = currentIndex
    val windowStart = SyncProtocol.syncQueueStart(curIdx)
    val slice = queue.drop(windowStart).take(80).mapIndexed { i, s ->
      val fallback = if (windowStart + i == curIdx && durationMs > 1L) durationMs else 0L
      SyncProtocol.songToSync(s, fallback)
    }
    val mappedIdx = if (curIdx >= 0) (curIdx - windowStart).coerceAtLeast(0) else -1
    val curTrack = currentSong?.let { SyncProtocol.songToSync(it, if (durationMs > 1L) durationMs else 0L) }
    val posMs = overridePosMs ?: controller?.currentPosition?.coerceAtLeast(0L) ?: elapsedMs
    val snapshot = SyncRoomStateDto(
      revision = ++syncHostRevision,
      hostId = syncHost.hostId,
      hostName = syncHostName.ifBlank { Build.MODEL ?: "Android 手机" },
      playing = playing,
      track = curTrack,
      queue = slice,
      currentIndex = mappedIdx,
      positionMs = posMs.coerceAtLeast(0L),
      positionAtMs = System.currentTimeMillis(),
      playMode = playMode,
      heartbeat = heartbeatActive,
      quality = actualQuality,
      liked = if (currentSong != null && account != null) isLiked(currentSong!!.id) else null,
      likeSync = syncHostLastLikeEvent,
      volume = controller?.volume ?: 1f
    )
    syncHost.publishState(snapshot)
  }

  private fun handleSyncHostCommand(cmd: SyncCommandDto, peer: SyncPeerDto) {
    if (!syncHost.isRunning()) return
    if (syncRole == "client" && (cmd.action == "becomeHost" || cmd.action == "playTracks" || cmd.action == "play" || cmd.action == "playIndex")) {
      disconnectSyncClientOnly(silent = true)
    }
    when (cmd.action) {
      "play" -> if (!playing) togglePlay()
      "pause" -> if (playing) togglePlay()
      "toggle" -> togglePlay()
      "next" -> stepTrack(1)
      "prev" -> stepTrack(-1)
      "seek" -> cmd.positionMs?.let { pos ->
        seekTo(pos)
        publishSyncHostState(pos)
      }
      "playIndex" -> cmd.index?.let { idx ->
        val target = SyncProtocol.syncQueueIndex(queue, currentIndex, idx, cmd.trackId)
        if (target >= 0) playAt(target)
      }
      "playTracks" -> {
        val list = cmd.tracks?.map { SyncProtocol.syncToSong(it) }.orEmpty()
        if (list.isNotEmpty()) {
          val idx = (cmd.index ?: 0).coerceIn(0, list.lastIndex)
          val resumeMs = (cmd.positionMs ?: 0L).coerceAtLeast(0L)
          heartbeatActive = false
          cmd.mode?.let { playMode = it }
          queue = list
          playAt(idx, resumeMs = resumeMs)
          showBanner("已切换至本机播放 · 来自 ${peer.name}")
        }
      }
      "enqueue" -> cmd.track?.let { enqueueNext(SyncProtocol.syncToSong(it)) }
      "setMode" -> cmd.mode?.let { m ->
        heartbeatActive = false
        cancelMix()
        playMode = m
        publishSyncHostState()
      }
      "setQuality" -> cmd.quality?.let { q -> updatePlayQuality(q) }
      "setHeartbeat" -> {
        if (cmd.heartbeat == true) startHeartbeat()
        else {
          heartbeatActive = false
          publishSyncHostState()
        }
      }
      "setVolume" -> cmd.volume?.let { v -> controller?.volume = v.coerceIn(0f, 1f) }
      "setLike" -> {
        val tid = cmd.trackId ?: cmd.track?.id ?: currentSong?.id.orEmpty()
        val liked = cmd.liked
        if (tid.isNotEmpty() && liked != null) {
          val hint = cmd.track?.let { SyncProtocol.syncToSong(it) } ?: currentSong?.takeIf { it.id == tid }
          applyLikeLocally(tid, liked, hint)
          if (cmd.syncedToCloud != true && account != null) {
            viewModelScope.launch { Catalog.setCloudLiked(tid, liked) }
          }
          syncHostLastLikeEvent = SyncLikeEventDto(tid, liked, ++syncHostLikeSeq)
          publishSyncHostState()
        }
      }
      "becomeHost" -> {
        publishSyncHostState()
        showBanner("已切换为本机主设备")
      }
      "followHost" -> {
        val nextUrl = cmd.hostUrl.orEmpty()
        if (nextUrl.isNotEmpty() && nextUrl != syncHostUrl) {
          controller?.pause()
          syncTargetInput = nextUrl
          syncCodeInput = cmd.quickToken.orEmpty()
          if (!cmd.hostName.isNullOrBlank()) syncHostName = cmd.hostName
          connectSync()
        }
      }
    }
  }

  fun setSyncAllowLanQuick(enabled: Boolean) {
    syncHostAllowLanQuick = enabled
    store.saveSyncAllowLanQuick(enabled)
    if (syncLocalHostReady) startSyncHost(true)
  }

  fun startSyncHost(silent: Boolean = false) {
    syncError = ""
    val label = account?.nickname?.let { "${it}的手机" } ?: (Build.MODEL ?: "Android 手机")
    viewModelScope.launch(Dispatchers.IO) {
      val info = runCatching {
        syncHost.start(label, syncHostRoomCode, syncHostAllowLanQuick)
      }.getOrNull()
      withContext(Dispatchers.Main) {
        if (info == null) {
          syncLocalHostReady = false
          if (!silent) syncError = "开启本机发现失败，请确认已连接 Wi-Fi"
          return@withContext
        }
        syncLocalHostReady = true
        if (syncRole != "client") {
          syncRole = "host"
          syncConnected = true
          syncConnecting = false
          syncHostName = info.hostName
        }
        syncHostUrl = info.hostUrl
        syncHostRoomCode = info.roomCode
        syncHostShareLink = info.shareLink
        syncClient.setSelfAdvertise(info.hostUrl, if (syncHostAllowLanQuick) info.roomCode else "")
        syncPeers = emptyList()
        syncHostHeartbeatJob?.cancel()
        syncHostHeartbeatJob = viewModelScope.launch {
          while (syncHost.isRunning()) {
            publishSyncHostState()
            delay(1500L)
          }
        }
        if (!silent) showBanner("已开启附近设备发现")
      }
    }
  }

  fun stopSyncHost(silent: Boolean = false) {
    syncHostHeartbeatJob?.cancel()
    syncHostHeartbeatJob = null
    syncHost.stop()
    syncLocalHostReady = false
    syncClient.setSelfAdvertise("", "")
    syncPeers = emptyList()
    if (syncRole == "host") {
      syncRole = "off"
      syncConnected = false
    }
    if (!silent) showBanner("已关闭附近设备发现")
  }

  fun disconnectSyncClientOnly(silent: Boolean = false) {
    val wasListening = syncListenTogether
    syncClient.disconnect()
    syncRole = if (syncHost.isRunning()) "host" else "off"
    syncConnected = syncHost.isRunning()
    syncConnecting = false
    syncListenTogether = false
    syncRemoteState = null
    syncActiveRemoteUrl = ""
    syncRemoteLikeSeq = 0
    syncRemoteHostId = ""
    syncPrevRemoteLikedId = ""
    syncPrevRemoteLikedVal = null
    if (wasListening) controller?.pause()
    if (!silent) showBanner("已断开远端设备连接")
  }

  fun switchToDevice(host: SyncDiscoveredHostDto) {
    if (syncRole == "client" && syncActiveRemoteUrl == host.wsUrl) {
      syncOpen = false
      return
    }
    syncTargetInput = host.wsUrl
    syncHostName = host.hostName
    if (host.quickToken.isEmpty()) {
      syncCodeInput = ""
      showBanner("已填入 ${host.hostName}，请在下方输入 6 位配对码")
      return
    }
    var initCmd: SyncCommandDto? = null
    val remote = syncRemoteState
    if (syncRole == "client" && syncConnected && remote?.track != null && remote.playing) {
      val liveMs = SyncProtocol.estimatePositionMs(remote, System.currentTimeMillis(), syncClockOffsetMs)
      val (list, idx) = SyncProtocol.syncSelection(remote.queue, remote.currentIndex, remote.track, maxCount = 60)
      initCmd = SyncCommandDto("playTracks", positionMs = liveMs, index = idx, mode = remote.playMode, tracks = list)
      syncClient.sendCommand(SyncCommandDto("pause"))
    } else if (!isSyncClientActive() && currentSong != null && playing) {
      val curIdx = currentIndex
      val start = SyncProtocol.syncQueueStart(curIdx)
      val slice = queue.drop(start).take(60).mapIndexed { i, s ->
        val fallback = if (start + i == curIdx && durationMs > 1L) durationMs else 0L
        SyncProtocol.songToSync(s, fallback)
      }.ifEmpty { listOf(SyncProtocol.songToSync(currentSong!!, durationMs)) }
      val mappedIdx = if (curIdx >= 0) (curIdx - start).coerceIn(0, slice.lastIndex) else 0
      val curPosMs = controller?.currentPosition?.coerceAtLeast(0L) ?: elapsedMs
      initCmd = SyncCommandDto("playTracks", positionMs = curPosMs, index = mappedIdx, mode = playMode, tracks = slice)
      controller?.pause()
    }
    syncCodeInput = host.quickToken
    syncOpen = false
    connectSync(initCmd ?: SyncCommandDto("becomeHost"))
  }

  fun connectSync(initialCmd: SyncCommandDto? = null) {
    val raw = syncTargetInput.trim()
    if (raw.isEmpty()) {
      syncError = "请输入局域网地址或粘贴配对口令"
      return
    }
    syncError = ""
    syncRole = "client"
    syncConnecting = true
    syncActiveRemoteUrl = raw
    val label = account?.nickname?.let { "${it}的 Android" } ?: (Build.MODEL ?: "Android 手机")
    val ok = syncClient.connect(raw, syncCodeInput, label, syncListenTogether, object : AndroidSyncClientListener {
      override fun onConnected(hostName: String) {
        viewModelScope.launch {
          syncRole = "client"
          syncConnected = true
          syncConnecting = false
          heartbeatActive = false
          if (hostName.isNotEmpty()) syncHostName = hostName
          syncError = ""
          if (!syncListenTogether) controller?.pause()
          showBanner("已切换至 ${syncHostName.ifBlank { "主设备" }} 播放")
        }
      }

      override fun onDisconnected(reason: String, reconnecting: Boolean) {
        viewModelScope.launch {
          controller?.pause()
          syncConnected = if (reconnecting) false else syncHost.isRunning()
          syncConnecting = reconnecting
          syncError = reason
          if (!reconnecting) {
            syncRole = if (syncHost.isRunning()) "host" else "off"
            syncListenTogether = false
            syncRemoteState = null
            syncActiveRemoteUrl = ""
            showBanner(reason.ifBlank { "协同连接已断开，已自动切回本机并暂停播放" })
          }
        }
      }

      override fun onState(state: SyncRoomStateDto, clockOffsetMs: Long) {
        viewModelScope.launch { applyRemoteSyncState(state, clockOffsetMs) }
      }

      override fun onMetrics(clockOffsetMs: Long, rttMs: Long) {
        viewModelScope.launch {
          syncClockOffsetMs = clockOffsetMs
          syncRttMs = rttMs
        }
      }

      override fun onRedirect(hostUrl: String, quickToken: String, hostName: String) {
        viewModelScope.launch {
          if (hostUrl.isNotEmpty() && hostUrl != syncHostUrl) {
            syncTargetInput = hostUrl
            syncCodeInput = quickToken
            if (hostName.isNotBlank()) syncHostName = hostName
            connectSync()
          }
        }
      }
    }, initialCmd)
    if (!ok) {
      syncRole = if (syncHost.isRunning()) "host" else "off"
      syncActiveRemoteUrl = ""
      syncConnecting = false
      syncError = "仅支持局域网直连，请检查地址或配对口令"
    }
  }

  private fun applyRemoteSyncState(state: SyncRoomStateDto, offsetMs: Long) {
    syncRemoteState = state
    syncClockOffsetMs = offsetMs
    heartbeatActive = state.heartbeat
    if (state.hostName.isNotEmpty()) syncHostName = state.hostName
    playMode = state.playMode
    state.quality?.let { q ->
      actualQuality = q
      if (!syncListenTogether) playQuality = q
    }
    if (state.hostId.isNotEmpty() && state.hostId != syncRemoteHostId) {
      syncRemoteHostId = state.hostId
      syncRemoteLikeSeq = 0
      syncPrevRemoteLikedId = ""
      syncPrevRemoteLikedVal = null
    }
    val nowMs = System.currentTimeMillis()
    val ls = state.likeSync
    if (ls != null && ls.seq > syncRemoteLikeSeq && ls.trackId.isNotEmpty()) {
      syncRemoteLikeSeq = ls.seq
      val guardAt = syncLocalLikeGuard[ls.trackId] ?: 0L
      if (nowMs - guardAt > 1500L) {
        val hint = state.track?.takeIf { it.id == ls.trackId }?.let { SyncProtocol.syncToSong(it) }
        applyLikeLocally(ls.trackId, ls.liked, hint)
      }
    }
    if (state.track != null && state.liked != null) {
      val tid = state.track.id
      val changed = tid != syncPrevRemoteLikedId || state.liked != syncPrevRemoteLikedVal
      syncPrevRemoteLikedId = tid
      syncPrevRemoteLikedVal = state.liked
      if (changed) {
        val guardAt = syncLocalLikeGuard[tid] ?: 0L
        if (nowMs - guardAt > 1500L) {
          applyLikeLocally(tid, state.liked, SyncProtocol.syncToSong(state.track))
        }
      }
    }
    val track = state.track ?: return
    val mappedQueue = state.queue.map { SyncProtocol.syncToSong(it) }.ifEmpty { listOf(SyncProtocol.syncToSong(track)) }
    val targetSong = SyncProtocol.syncToSong(track)
    val targetIdx = state.currentIndex.coerceIn(0, mappedQueue.lastIndex)
    val liveMs = SyncProtocol.estimatePositionMs(state, System.currentTimeMillis(), offsetMs)
    val prevId = currentSong?.id

    syncApplyingRemote = true
    try {
      queue = mappedQueue
      currentIndex = targetIdx
      if (!syncListenTogether) {
        if (controller?.isPlaying == true) controller?.pause()
        currentSong = targetSong
        playing = state.playing
        durationMs = targetSong.durationMs.coerceAtLeast(1L)
        elapsedMs = liveMs
        if (prevId != targetSong.id) {
          loadLyricsFor(targetSong)
          themeJob?.cancel()
          themeJob = viewModelScope.launch { palette = CoverThemeExtractor.extract(targetSong.cover) }
        }
      } else {
        if (prevId != targetSong.id) {
          playAt(targetIdx, resumeMs = liveMs)
        } else {
          val ctrl = controller
          if (ctrl != null) {
            if (state.playing && !ctrl.isPlaying) ctrl.play()
            else if (!state.playing && ctrl.isPlaying) ctrl.pause()
            if (kotlin.math.abs(liveMs - ctrl.currentPosition) > 650L) ctrl.seekTo(liveMs)
          }
        }
      }
    } finally {
      syncApplyingRemote = false
    }
  }

  fun toggleSyncListenTogether(enabled: Boolean) {
    syncListenTogether = enabled
    if (syncRole != "client" || !syncConnected) return
    syncClient.setListenTogether(enabled)
    if (enabled && syncRemoteState?.track != null) {
      val liveMs = SyncProtocol.estimatePositionMs(syncRemoteState!!, System.currentTimeMillis(), syncClockOffsetMs)
      val idx = currentIndex.coerceIn(0, (queue.size - 1).coerceAtLeast(0))
      if (queue.isNotEmpty()) playAt(idx, resumeMs = liveMs)
      showBanner("已开启本机同步出声（一起听）")
    } else if (!enabled) {
      controller?.pause()
      showBanner("已切换为纯遥控模式")
    }
  }

  fun handoffSyncToLocal(pauseHost: Boolean) {
    val state = syncRemoteState
    val offset = syncClockOffsetMs
    val wasListening = syncListenTogether
    if (pauseHost && syncRole == "client" && syncConnected) {
      if (syncLocalHostReady && syncHostUrl.isNotEmpty()) {
        syncClient.sendCommand(
          SyncCommandDto(
            "followHost",
            hostUrl = syncHostUrl,
            quickToken = if (syncHostAllowLanQuick) syncHostRoomCode else "",
            hostName = Build.MODEL ?: "Android 手机"
          )
        )
      } else {
        syncClient.sendCommand(SyncCommandDto("pause"))
      }
    }
    disconnectSyncClientOnly(silent = true)
    heartbeatActive = false
    syncOpen = false
    if (state?.track != null) {
      val targetMs = SyncProtocol.estimatePositionMs(state, System.currentTimeMillis(), offset)
      val list = state.queue.map { SyncProtocol.syncToSong(it) }.ifEmpty { listOf(SyncProtocol.syncToSong(state.track)) }
      val idx = state.currentIndex.coerceIn(0, list.lastIndex)
      queue = list
      if (wasListening && currentSong?.id == list[idx].id && controller?.currentMediaItem != null) {
        controller?.setPlaybackSpeed(playbackSpeed)
        seekTo(targetMs)
        if (controller?.isPlaying != true) controller?.play()
      } else {
        playAt(idx, resumeMs = targetMs)
      }
      showBanner(if (pauseHost) "已切换回本机播放" else "已退出协同，本机独立续播")
    } else {
      showBanner("已切换回本机播放")
    }
  }

  fun playFromQueue(index: Int) {
    if (isSyncClientActive()) {
      val selected = queue.getOrNull(index) ?: return
      syncClient.sendCommand(SyncCommandDto("playIndex", index = index, trackId = selected.id))
    } else {
      playFromList(queue, index, shuffleStart = false)
    }
  }

  fun enqueueNext(song: Song) {
    if (isSyncClientActive()) {
      syncClient.sendCommand(SyncCommandDto("enqueue", track = SyncProtocol.songToSync(song)))
      showBanner("已添加到主设备待播队列")
      return
    }
    if (queue.isEmpty()) {
      playFromList(listOf(song), 0)
      return
    }
    val insertAt = (currentIndex + 1).coerceIn(0, queue.size)
    queue = queue.toMutableList().apply { add(insertAt, song) }
    persistQueueState()
    publishSyncHostState()
    showBanner("已加入下一首：${song.title}")
  }

  fun removeQueueAt(index: Int) {
    if (index !in queue.indices || index == currentIndex) return
    queue = queue.filterIndexed { i, _ -> i != index }
    if (index < currentIndex) currentIndex--
    persistQueueState()
    publishSyncHostState()
  }

  fun cyclePlayMode() {
    cancelMix()
    if (heartbeatActive) {
      showBanner("心动模式下锁定列表循环")
      return
    }
    val values = PlayMode.entries
    playMode = values[(values.indexOf(playMode) + 1) % values.size]
    showBanner("播放方式：${playMode.label}")
    if (autoSmartOrder && playMode != PlayMode.REPEAT && !isSyncClientActive()) {
      applyAutoSmartOrder(preserveImmediateNext = autoMix)
    }
    if (isSyncClientActive()) {
      syncClient.sendCommand(SyncCommandDto("setMode", mode = playMode))
    } else {
      publishSyncHostState()
    }
  }

  fun updatePlayQuality(quality: AudioQuality) {
    if (isSyncClientActive()) {
      playQuality = quality
      actualQuality = quality
      syncClient.sendCommand(SyncCommandDto("setQuality", quality = quality))
      showBanner("已切换主设备音质：${quality.label}")
      return
    }
    playQuality = quality
    store.savePlayQuality(quality)
    showBanner("默认播放音质：${quality.label}")
    if (currentSong != null && !isLocalPlayback && currentIndex >= 0) {
      playAt(currentIndex, resumeMs = elapsedMs)
    } else {
      publishSyncHostState()
    }
  }

  fun updateDownloadQuality(quality: AudioQuality) {
    downloadQuality = quality
    store.saveDownloadQuality(quality)
    showBanner("默认下载音质：${quality.label}")
  }

  fun setLyricSource(pref: LyricSourcePref) {
    lyricSourcePref = pref
    store.saveLyricSource(pref)
    showBanner(if (pref == LyricSourcePref.AUTO) "歌词来源：自动 · AMLL 优先" else "歌词来源：仅网易云")
    currentSong?.let { loadLyricsFor(it, forceRefresh = true) }
  }

  fun toggleTranslation() {
    showTranslation = !showTranslation
    store.saveShowTranslation(showTranslation)
  }

  fun toggleRomanization() {
    showRomanization = !showRomanization
    store.saveShowRomanization(showRomanization)
  }

  fun playFromList(songs: List<Song>, startIndex: Int, shuffleStart: Boolean = false, keepHeartbeat: Boolean = false) {
    if (songs.isEmpty()) return
    if (isSyncClientActive()) {
      val picked = if (shuffleStart) songs.indices.random() else startIndex.coerceIn(0, songs.lastIndex)
      val (slice, idx) = SyncProtocol.syncSelection(songs.map { SyncProtocol.songToSync(it) }, picked, maxCount = 40)
      syncClient.sendCommand(SyncCommandDto("playTracks", index = idx, tracks = slice))
      return
    }
    if (!keepHeartbeat) heartbeatActive = false
    queue = songs.toList()
    if (shuffleStart) {
      if (!keepHeartbeat) playMode = PlayMode.SHUFFLE
      playAt(queue.indices.random())
    } else {
      playAt(startIndex.coerceIn(0, queue.lastIndex))
    }
  }

  private fun nextIndex(step: Int, automatic: Boolean = false): Int {
    if (queue.isEmpty()) return -1
    if (queue.size == 1) return if (automatic && playMode == PlayMode.SEQUENTIAL) -1 else 0
    if (playMode == PlayMode.SHUFFLE && !heartbeatActive && !autoSmartOrder) {
      val pick = queue.indices.random()
      return if (pick == currentIndex) (pick + 1) % queue.size else pick
    }
    if (automatic && playMode == PlayMode.SEQUENTIAL && !heartbeatActive) {
      val next = currentIndex + step
      return if (next in queue.indices) next else -1
    }
    return (currentIndex + step + queue.size) % queue.size
  }

  fun stepTrack(delta: Int) {
    if (isSyncClientActive()) {
      syncClient.sendCommand(SyncCommandDto(if (delta >= 0) "next" else "prev"))
      return
    }
    val target = nextIndex(delta, automatic = false)
    if (target >= 0) playAt(target)
  }

  private fun loadLyricsFor(song: Song, forceRefresh: Boolean = false) {
    lyricJob?.cancel()
    if (!forceRefresh) {
      val cached = store.readCachedLyrics(song.id, lyricSourcePref)
      if (cached != null) {
        lyricLines = cached.lines
        plainLyric = cached.plain
        lyricsSynced = cached.synced
        activeLyricSource = cached.source
        lyricsLoading = false
        return
      }
    }
    lyricsLoading = true
    lyricJob = viewModelScope.launch {
      val parsed = runCatching { Catalog.fetchLyrics(song.id, lyricSourcePref, song.title, song.artists) }
        .getOrDefault(ParsedLyrics(emptyList(), "暂无歌词", false, "netease"))
      ensureActive()
      lyricLines = parsed.lines
      plainLyric = parsed.plain
      lyricsSynced = parsed.synced
      activeLyricSource = parsed.source
      lyricsLoading = false
      store.writeCachedLyrics(song.id, lyricSourcePref, parsed)
      lyricCacheBytes = store.lyricCacheBytes()
    }
  }

  fun playAt(index: Int, resumeMs: Long = 0L, promoted: AudioQuality? = null) {
    if (promoted == null) {
      cancelMix(restoreVolume = false)
      sourceUri = null
    }
    val song = queue.getOrNull(index) ?: return
    currentIndex = index
    currentSong = song
    if (autoSmartOrder) applyAutoSmartOrder(preserveImmediateNext = false)
    elapsedMs = resumeMs
    durationMs = song.durationMs.coerceAtLeast(1L)
    isTrialStream = false
    isLocalPlayback = false
    recentTracks = (listOf(song) + recentTracks.filter { it.id != song.id }).take(100)
    store.saveRecent(recentTracks)
    persistQueueState()

    loadLyricsFor(song)
    themeJob?.cancel()
    themeJob = viewModelScope.launch {
      palette = CoverThemeExtractor.extract(song.cover)
    }
    publishSyncHostState(resumeMs)

    playJob?.cancel()
    if (promoted != null) {
      actualQuality = promoted
      isLocalPlayback = sourceUri?.scheme == "file"
      return
    }
    playJob = viewModelScope.launch {
      val ctrl = controller
      if (ctrl == null) {
        showBanner("播放服务尚未就绪")
        return@launch
      }
      val offline = findDownload(song.id)?.takeIf { File(it.filePath).exists() }
      val uri: Uri
      if (offline != null) {
        uri = Uri.fromFile(File(offline.filePath))
        actualQuality = offline.quality
        isLocalPlayback = true
      } else {
        val resolved = runCatching { Catalog.resolveStream(song.id, playQuality) }.getOrNull()
        ensureActive()
        if (resolved == null) {
          if (queue.size > 1 && consecutiveFailures < 3) {
            consecutiveFailures++
            showBanner("《${song.title}》暂无音源，已自动跳过")
            delay(650L)
            val next = nextIndex(1, automatic = true)
            if (next >= 0 && next != currentIndex) playAt(next)
          } else {
            consecutiveFailures = 0
            showBanner("当前歌曲暂无可播放音源（可扫码登录）")
          }
          return@launch
        }
        uri = Uri.parse(resolved.url)
        actualQuality = resolved.quality
        isTrialStream = resolved.isTrial
      }

      val meta = MediaMetadata.Builder()
        .setTitle(song.title)
        .setArtist(song.artists)
        .setAlbumTitle(song.album)
      song.cover?.let { meta.setArtworkUri(Uri.parse(it)) }
      val item = MediaItem.Builder()
        .setMediaId(song.id)
        .setUri(uri)
        .setMediaMetadata(meta.build())
        .build()
      sourceUri = uri
      ctrl.setMediaItem(item, resumeMs)
      ctrl.setPlaybackSpeed(playbackSpeed)
      if (fadeWindow > 0) ctrl.volume = 0.06f else ctrl.volume = 1f
      ctrl.prepare()
      ctrl.play()
      rampVolumeIn(ctrl)
    }
  }

  fun togglePlay() {
    if (isSyncClientActive()) {
      syncClient.sendCommand(SyncCommandDto("toggle"))
      return
    }
    val ctrl = controller ?: return
    if (ctrl.isPlaying) {
      fadeJob?.cancel()
      ctrl.pause()
    } else if (ctrl.currentMediaItem != null) {
      if (fadeWindow > 0) ctrl.volume = 0.06f
      ctrl.play()
      rampVolumeIn(ctrl)
    } else if (currentIndex >= 0) playAt(currentIndex)
  }

  fun seekTo(ms: Long) {
    val clamped = ms.coerceIn(0L, durationMs.coerceAtLeast(1L))
    if (isSyncClientActive()) {
      elapsedMs = clamped
      syncClient.sendCommand(SyncCommandDto("seek", positionMs = clamped))
      return
    }
    cancelMix()
    elapsedMs = clamped
    controller?.seekTo(clamped)
    publishSyncHostState(clamped)
  }
}

