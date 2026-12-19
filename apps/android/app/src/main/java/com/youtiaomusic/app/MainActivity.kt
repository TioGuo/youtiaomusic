package com.youtiaomusic.app

import android.app.Application
import android.content.ComponentName
import android.net.Uri
import android.os.Bundle
import android.webkit.CookieManager
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.ui.viewinterop.AndroidView
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.automirrored.rounded.QueueMusic
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import coil.compose.AsyncImage
import java.io.File
import java.util.Calendar
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import kotlinx.coroutines.*

class MainActivity : ComponentActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    enableEdgeToEdge(
      statusBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
      navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
    )
    setContent {
      YoutiaoApp()
    }
  }
}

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

  private fun cancelMix() {
    mixTask?.cancel()
    mixTask = null
    deck?.player?.release()
    deck = null
    mixing = false
    controller?.volume = 1f
  }

  private fun tickMix(ctrl: MediaController): Boolean {
    if (!autoMix || !playing || isTrialStream || sleepMode == "track" ||
      playMode == PlayMode.REPEAT || queue.size < 2 || durationMs < 30000 || playJob?.isActive == true) {
      if (mixTask != null) cancelMix()
      return false
    }
    val left = durationMs - elapsedMs
    if (left > 26000L) {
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
    if (left > window + next.shiftMs || p.playbackState != Player.STATE_READY) return false
    if (next.windowMs == 0L) {
      if (left < 700) return false
      next.windowMs = left
      p.setPlaybackSpeed(playbackSpeed * next.rate)
      p.play()
    }
    val phase = (1.0 - left.toDouble() / next.windowMs).coerceIn(0.0, 1.0) * PI / 2
    mixing = p.isPlaying && phase > 0
    ctrl.volume = kotlin.math.cos(phase).toFloat()
    p.volume = sin(phase).toFloat()
    if (left <= 120 && mixing) promoteMix()
    return true
  }

  private fun promoteMix(): Boolean {
    val next = deck ?: return false
    if (!mixing || !next.player.isPlaying || queue.getOrNull(next.index)?.id != next.song.id) return false
    val service = PlaybackService.current ?: return false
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
    lyricSourcePref = prefs.lyricSource
    showTranslation = prefs.showTranslation
    showRomanization = prefs.showRomanization
    fadeSeconds = prefs.fadeSeconds
    themeMode = prefs.themeMode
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
    viewModelScope.launch {
      while (true) {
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
        delay(if (deck != null || playing && lyricsSynced && (expanded || lyricsMode)) 16L else 220L)
      }
    }
  }

  override fun onCleared() {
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
    playing = isPlaying
    if (isPlaying) consecutiveFailures = 0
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
        playFromList(tracks, 0, shuffleStart = true, keepHeartbeat = true)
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
    if (id <= 0L) return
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
    if (account != null) {
      viewModelScope.launch { Catalog.setCloudLiked(song.id, willLike) }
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

  fun enqueueNext(song: Song) {
    if (queue.isEmpty()) {
      playFromList(listOf(song), 0)
      return
    }
    val insertAt = (currentIndex + 1).coerceIn(0, queue.size)
    queue = queue.toMutableList().apply { add(insertAt, song) }
    persistQueueState()
    showBanner("已加入下一首：${song.title}")
  }

  fun removeQueueAt(index: Int) {
    if (index !in queue.indices || index == currentIndex) return
    queue = queue.filterIndexed { i, _ -> i != index }
    if (index < currentIndex) currentIndex--
    persistQueueState()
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
  }

  fun updatePlayQuality(quality: AudioQuality) {
    playQuality = quality
    store.savePlayQuality(quality)
    showBanner("默认播放音质：${quality.label}")
    if (currentSong != null && !isLocalPlayback && currentIndex >= 0) {
      playAt(currentIndex, resumeMs = elapsedMs)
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
    if (!keepHeartbeat) heartbeatActive = false
    queue = songs.toList()
    if (shuffleStart) {
      playMode = PlayMode.SHUFFLE
      playAt(queue.indices.random())
    } else {
      playAt(startIndex.coerceIn(0, queue.lastIndex))
    }
  }

  private fun nextIndex(step: Int, automatic: Boolean = false): Int {
    if (queue.isEmpty()) return -1
    if (queue.size == 1) return if (automatic && playMode == PlayMode.SEQUENTIAL) -1 else 0
    if (playMode == PlayMode.SHUFFLE && !heartbeatActive) {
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
      cancelMix()
      sourceUri = null
    }
    val song = queue.getOrNull(index) ?: return
    currentIndex = index
    currentSong = song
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
    val ctrl = controller ?: return
    if (ctrl.isPlaying) {
      fadeJob?.cancel()
      ctrl.pause()
    } else if (ctrl.currentMediaItem != null) {
      ctrl.play()
      rampVolumeIn(ctrl)
    } else if (currentIndex >= 0) playAt(currentIndex)
  }

  fun seekTo(ms: Long) {
    cancelMix()
    val clamped = ms.coerceIn(0L, durationMs.coerceAtLeast(1L))
    elapsedMs = clamped
    controller?.seekTo(clamped)
  }
}

private fun formatBytes(bytes: Long): String = when {
  bytes >= 1024L * 1024L -> "%.1f MB".format(bytes / (1024.0 * 1024.0))
  bytes >= 1024L -> "${bytes / 1024L} KB"
  bytes > 0L -> "$bytes B"
  else -> "0 MB"
}

private fun greeting(): String = when (Calendar.getInstance().get(Calendar.HOUR_OF_DAY)) {
  in 0..5 -> "夜深了"
  in 6..11 -> "上午好"
  in 12..17 -> "下午好"
  else -> "晚上好"
}

private val LocalIsDarkTheme = compositionLocalOf { true }

private val LIGHT_COLOR_MAP: Map<Color, Color> = mapOf(
  Color(0xFF0B0A0E) to Color(0xFFF6F6F7),
  Color(0xFF0A090E) to Color(0xFFF3F2F6),
  Color(0xFF14121A) to Color(0xFFFFFFFF),
  Color(0xCC0B0A0E) to Color(0xD0F6F6F7),
  Color(0xF50B0A0E) to Color(0xF6F6F6F7),
  Color.White to Color(0xFF16161A),
  Color(0xFFF7F5FA) to Color(0xFF16161A),
  Color(0xFFF6F3FB) to Color(0xFF16161A),
  Color(0xFFF2EFF7) to Color(0xFF1A1820),
  Color(0xFFECE8F3) to Color(0xFF1C1A24),
  Color(0xFFEAE6F2) to Color(0xFF1C1A24),
  Color(0xFFE8E4F0) to Color(0xFF201E28),
  Color(0xFFE7E3EF) to Color(0xFF201E28),
  Color(0xFFE6E2EE) to Color(0xFF22202A),
  Color(0xFFDFDAE8) to Color(0xFF2A2734),
  Color(0xFFDCE5F5) to Color(0xFF283142),
  Color(0xFFD8D2E2) to Color(0xFF34303F),
  Color(0xFFD4CEE0) to Color(0xFF3A3646),
  Color(0xFFD4CEDE) to Color(0xFF3A3646),
  Color(0xFFCFC9DA) to Color(0xFF4A4656),
  Color(0xFFCBC5D6) to Color(0xFF504C5C),
  Color(0xFFC8C2D8) to Color(0xFF524E60),
  Color(0xFFC6C0D2) to Color(0xFF565262),
  Color(0xFFC4BED0) to Color(0xFF585464),
  Color(0xFFB8B2C4) to Color(0xFF5C5868),
  Color(0xFFB5AFC1) to Color(0xFF605C6C),
  Color(0xFFB0AAB9) to Color(0xFF625E6E),
  Color(0xFFA8A2B3) to Color(0xFF666272),
  Color(0xFF9F99AD) to Color(0xFF6C6878),
  Color(0xFF9E98AA) to Color(0xFF6E6A7A),
  Color(0xFF9B95A6) to Color(0xFF706C7C),
  Color(0xFF9A94A6) to Color(0xFF706C7C),
  Color(0xFF8E889C) to Color(0xFF7C7889),
  Color(0xFF8A8694) to Color(0xFF7E7A8A),
  Color(0xFF8A8497) to Color(0xFF807C8D),
  Color(0xFF7E788C) to Color(0xFF868292),
  Color(0xFF7C7689) to Color(0xFF888494),
  Color(0xFF7A7586) to Color(0xFF8A8696),
  Color(0xFF7A7488) to Color(0xFF8A8696),
  Color(0x78FFFFFF) to Color(0x6E16161A),
  Color(0x70FFFFFF) to Color(0x6816161A),
  Color(0xFF141018) to Color.White,
  Color(0x12FFFFFF) to Color(0x0B16161A),
  Color(0x14FFFFFF) to Color(0x0D16161A),
  Color(0x16FFFFFF) to Color(0x0E16161A),
  Color(0x18FFFFFF) to Color(0x0F16161A),
  Color(0x1AFFFFFF) to Color(0x1116161A),
  Color(0x1CFFFFFF) to Color(0x1216161A),
  Color(0x1EFFFFFF) to Color(0x1316161A),
  Color(0x20FFFFFF) to Color(0x1416161A),
  Color(0x22FFFFFF) to Color(0x1516161A),
  Color(0x24FFFFFF) to Color(0x1716161A),
  Color(0x26FFFFFF) to Color(0x1816161A),
  Color(0x28FFFFFF) to Color(0x1A16161A),
  Color(0x2EFFFFFF) to Color(0x1E16161A),
  Color(0x30FFFFFF) to Color(0x2016161A),
  Color(0x32FFFFFF) to Color(0x2216161A),
  Color(0x38FFFFFF) to Color(0x2416161A),
  Color(0x3CFFFFFF) to Color(0x2616161A),
  Color(0xFF231F2B) to Color(0xFFE8E6EE),
  Color(0xFF221E2A) to Color(0xFFE8E6EE),
  Color(0xFF221E28) to Color(0xFFE8E6EE),
  Color(0xFF221D2A) to Color(0xFFE8E6EE),
  Color(0xFF1E1B24) to Color(0xFFEAE8F0),
  Color(0xF016131D) to Color(0xF7FCFBFC),
  Color(0xD81A1522) to Color(0xF2FFFFFF),
  Color(0x80000000) to Color(0x22000000),
  Color(0xFF5EDB99) to Color(0xFF137D4B),
  Color(0xFFFF9E9E) to Color(0xFFC62828),
  Color(0xFFFF8F8F) to Color(0xFFC62828),
  Color(0xFFFFD180) to Color(0xFFB26A00),
  Color(0x38FF5252) to Color(0x24D32F2F),
  Color(0x28FF5252) to Color(0x1FD32F2F),
  Color(0x28FFB74D) to Color(0x22E69500),
  Color(0xFF6E2D4C) to Color(0xFFE06D8D)
)

@Composable
private fun tc(dark: Color): Color {
  if (LocalIsDarkTheme.current) return dark
  return LIGHT_COLOR_MAP[dark] ?: dark
}

@Composable
fun YoutiaoApp(model: MusicModel = viewModel()) {
  val systemDark = isSystemInDarkTheme()
  val isDark = when (model.themeMode) {
    "light" -> false
    "dark" -> true
    else -> systemDark
  }
  val activity = LocalContext.current as? ComponentActivity
  LaunchedEffect(isDark) {
    activity?.enableEdgeToEdge(
      statusBarStyle = if (isDark) SystemBarStyle.dark(android.graphics.Color.TRANSPARENT) else SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT),
      navigationBarStyle = if (isDark) SystemBarStyle.dark(android.graphics.Color.TRANSPARENT) else SystemBarStyle.light(android.graphics.Color.TRANSPARENT, android.graphics.Color.TRANSPARENT)
    )
  }

  val accent by animateColorAsState(if (isDark) model.palette.accent else model.palette.lightAccent, tween(450), label = "accent")
  val glowTop by animateColorAsState(if (isDark) model.palette.glowTop else model.palette.lightGlowTop, tween(550), label = "glowTop")
  val glowMid by animateColorAsState(if (isDark) model.palette.glowMid else model.palette.lightGlowMid, tween(550), label = "glowMid")
  val glassTint by animateColorAsState(if (isDark) model.palette.glassTint else model.palette.lightGlassTint, tween(450), label = "glassTint")
  val dockTint by animateColorAsState(if (isDark) model.palette.dockTint else model.palette.lightDockTint, tween(450), label = "dockTint")

  val scheme = if (isDark) {
    darkColorScheme(primary = accent, background = Color(0xFF0B0A0E), surface = Color(0xFF14121A))
  } else {
    lightColorScheme(primary = accent, background = Color(0xFFF6F6F7), surface = Color(0xFFFFFFFF))
  }

  CompositionLocalProvider(LocalIsDarkTheme provides isDark) {
  MaterialTheme(colorScheme = scheme) {
    BoxWithConstraints(
      Modifier
        .fillMaxSize()
        .background(tc(Color(0xFF0B0A0E)))
    ) {
      val isLandscapePhone = maxWidth > maxHeight && maxHeight < 520.dp
      val wide = maxWidth >= 700.dp && maxHeight >= 520.dp

      BackHandler(enabled = model.qualitySheetOpen || model.playlistPickerSong != null || model.playlistPickerBatch.isNotEmpty() || model.qrOpen || model.settingsOpen || model.queueSheetOpen || (!wide && model.expanded) || model.activeArtist != null || model.activePlaylist != null || (model.activeTab == 0 && model.query.isNotBlank()) || model.activeTab != 0) {
        when {
          model.qualitySheetOpen -> model.qualitySheetOpen = false
          model.playlistPickerSong != null || model.playlistPickerBatch.isNotEmpty() -> {
            model.playlistPickerSong = null
            model.playlistPickerBatch = emptyList()
          }
          model.qrOpen -> model.closeQrLogin()
          model.settingsOpen -> model.settingsOpen = false
          model.queueSheetOpen -> model.queueSheetOpen = false
          !wide && model.expanded -> model.expanded = false
          model.activeArtist != null -> model.activeArtist = null
          model.activePlaylist != null -> when {
            model.playlistSelectMode -> model.exitPlaylistSelectMode()
            model.playlistFilter.isNotBlank() -> model.playlistFilter = ""
            else -> model.activePlaylist = null
          }
          model.activeTab == 0 && model.query.isNotBlank() -> model.clearSearch()
          model.activeTab != 0 -> model.activeTab = 0
        }
      }

      if (wide) {
        Row(Modifier.fillMaxSize()) {
          Box(Modifier.weight(1f).fillMaxHeight()) {
            MainBrowser(model, accent, glowTop, glowMid, glassTint, dockTint, wide = true)
          }
          Box(
            Modifier
              .width(420.dp)
              .fillMaxHeight()
              .border(0.8.dp, tc(Color(0x22FFFFFF)))
          ) {
            NowPlayingStage(model, accent, glowTop, glowMid, glassTint, dockTint, isSplitPane = true, isLandscapePhone = false)
          }
        }
      } else {
        MainBrowser(model, accent, glowTop, glowMid, glassTint, dockTint, wide = false)
        if (model.expanded) {
          NowPlayingStage(model, accent, glowTop, glowMid, glassTint, dockTint, isSplitPane = false, isLandscapePhone = isLandscapePhone)
        }
      }

      if (model.settingsOpen) SettingsDialog(model, accent, dockTint)
      if (model.qrOpen) QrLoginDialog(model, accent, dockTint)
      if (model.createPlaylistOpen) CreatePlaylistDialog(model, accent, dockTint)
      if (model.qualitySheetOpen) QualityPickerDialog(model, accent, dockTint)
      if (model.playlistPickerSong != null || model.playlistPickerBatch.isNotEmpty()) {
        PlaylistPickerDialog(model, model.playlistPickerSong, model.playlistPickerBatch, accent, dockTint)
      }

      if (model.banner.isNotEmpty()) {
        Box(
          Modifier
            .align(Alignment.TopCenter)
            .statusBarsPadding()
            .padding(top = 10.dp)
            .clip(RoundedCornerShape(20.dp))
            .background(tc(Color(0xD81A1522)))
            .border(0.8.dp, tc(Color(0x38FFFFFF)), RoundedCornerShape(20.dp))
            .padding(horizontal = 16.dp, vertical = 9.dp)
        ) {
          Text(model.banner, color = tc(Color.White), fontSize = 13.sp, fontWeight = FontWeight.Medium)
        }
      }
    }
  }
  }
}

@Composable
private fun MainBrowser(
  model: MusicModel,
  accent: Color,
  glowTop: Color,
  glowMid: Color,
  glassTint: Color,
  dockTint: Color,
  wide: Boolean
) {
  Box(Modifier.fillMaxSize()) {
    Box(
      Modifier
        .fillMaxWidth()
        .height(340.dp)
        .background(Brush.verticalGradient(listOf(glowTop, glowMid, Color.Transparent)))
    )

    val bottomPad = if (!wide && model.currentSong != null) 168.dp else 96.dp
    val activeArtist = model.activeArtist
    val activePlaylist = model.activePlaylist
    when {
      activeArtist != null -> ArtistDetailScreen(model, activeArtist, accent, bottomPad)
      activePlaylist != null -> PlaylistDetailScreen(model, activePlaylist, accent, bottomPad)
      model.activeTab == 0 -> HomeTab(model, accent, glassTint, bottomPad)
      else -> LibraryTab(model, accent, bottomPad)
    }

    Box(
      Modifier
        .align(Alignment.BottomCenter)
        .fillMaxWidth()
        .height(if (!wide && model.currentSong != null) 204.dp else 132.dp)
        .background(Brush.verticalGradient(listOf(Color.Transparent, tc(Color(0xCC0B0A0E)), tc(Color(0xF50B0A0E)))))
    )

    Column(
      Modifier
        .align(Alignment.BottomCenter)
        .fillMaxWidth()
        .navigationBarsPadding()
        .padding(horizontal = 14.dp, vertical = 10.dp),
      verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
      if (!wide && model.currentSong != null) {
        FloatingMiniPlayer(model, accent, glassTint)
      }
      FloatingGlassDock(model, accent, dockTint)
    }
  }
}

@Composable
private fun HomeTab(model: MusicModel, accent: Color, glassTint: Color, bottomPad: androidx.compose.ui.unit.Dp) {
  val filters = listOf("全部", "推荐歌单", "热门榜单", "新歌速递")
  LazyColumn(
    Modifier.fillMaxSize().statusBarsPadding(),
    contentPadding = PaddingValues(top = 12.dp, bottom = bottomPad),
    verticalArrangement = Arrangement.spacedBy(18.dp)
  ) {
    item {
      Row(
        Modifier.fillMaxWidth().padding(horizontal = 20.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
      ) {
        Text(greeting(), color = tc(Color.White), fontSize = 28.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        val currentAccount = model.account
        if (currentAccount != null) {
          IconButton(
            onClick = { model.settingsOpen = true },
            modifier = Modifier.size(34.dp).clip(CircleShape).background(tc(Color(0x1AFFFFFF)))
          ) {
            val avatar = currentAccount.avatar
            if (avatar != null) {
              AsyncImage(avatar, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            } else {
              Icon(Icons.Rounded.Settings, null, tint = tc(Color.White), modifier = Modifier.size(18.dp))
            }
          }
        } else {
          Box(
            Modifier.clip(RoundedCornerShape(16.dp)).background(accent).clickable { model.openQrLogin() }.padding(horizontal = 14.dp, vertical = 7.dp)
          ) {
            Text("登录", color = tc(Color(0xFF141018)), fontSize = 13.sp, fontWeight = FontWeight.Bold)
          }
        }
      }
    }

    item {
      Row(
        Modifier
          .fillMaxWidth()
          .padding(horizontal = 20.dp)
          .height(42.dp)
          .clip(RoundedCornerShape(21.dp))
          .background(tc(Color(0x16FFFFFF)))
          .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
      ) {
        Icon(Icons.Rounded.Search, null, tint = tc(Color(0xFF9E98AA)), modifier = Modifier.size(18.dp))
        Box(Modifier.weight(1f)) {
          if (model.query.isEmpty()) Text("搜索歌曲、歌手或歌单", color = tc(Color(0xFF8A8497)), fontSize = 14.sp)
          BasicTextField(
            value = model.query,
            onValueChange = {
              model.query = it
              if (it.isBlank()) {
                model.songResults = emptyList()
                model.artistResults = emptyList()
                model.playlistResults = emptyList()
                model.searchMessage = ""
              }
            },
            singleLine = true,
            textStyle = TextStyle(color = tc(Color.White), fontSize = 14.sp),
            cursorBrush = SolidColor(accent),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { model.runSearch() }),
            modifier = Modifier.fillMaxWidth()
          )
        }
        RecognitionButton(model, accent)
        if (model.query.isNotEmpty()) {
          Icon(Icons.Rounded.Cancel, null, tint = tc(Color(0xFF8E889C)), modifier = Modifier.size(18.dp).clickable { model.clearSearch() })
        }
      }
    }

    if (model.query.isNotBlank()) {
      item {
        Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
          SearchKind.entries.forEach { kind ->
            val active = model.searchKind == kind
            Box(
              Modifier
                .clip(RoundedCornerShape(16.dp))
                .background(if (active) accent else tc(Color(0x1AFFFFFF)))
                .clickable {
                  model.searchKind = kind
                  model.runSearch()
                }
                .padding(horizontal = 14.dp, vertical = 6.dp)
            ) {
              Text(kind.label, color = if (active) tc(Color(0xFF141018)) else tc(Color(0xFFE6E2EE)), fontSize = 13.sp, fontWeight = FontWeight.Bold)
            }
          }
        }
      }
      when {
        model.searching -> item {
          Box(Modifier.fillMaxWidth().padding(40.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) }
        }
        model.searchMessage.isNotEmpty() -> item {
          Text(model.searchMessage, color = tc(Color(0xFF9E98AA)), fontSize = 13.sp, modifier = Modifier.fillMaxWidth().padding(32.dp), textAlign = TextAlign.Center)
        }
        model.searchKind == SearchKind.TRACKS && model.songResults.isNotEmpty() -> {
          itemsIndexed(model.songResults, key = { _, s -> "hs-${s.id}" }) { idx, song ->
            Box(Modifier.padding(horizontal = 10.dp)) {
              TrackRow(song, idx, model.songResults, showIndex = false, model = model, accent = accent)
            }
          }
        }
        model.searchKind == SearchKind.ARTISTS && model.artistResults.isNotEmpty() -> {
          items(model.artistResults, key = { "ha-${it.id}" }) { artist ->
            Row(
              Modifier.fillMaxWidth().clickable { model.openArtist(artist.id, artist.name, artist.cover) }.padding(horizontal = 20.dp, vertical = 6.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
              AsyncImage(artist.cover, null, Modifier.size(48.dp).clip(CircleShape).background(tc(Color(0xFF231F2B))), contentScale = ContentScale.Crop)
              Text(artist.name, color = tc(Color.White), fontSize = 15.sp, fontWeight = FontWeight.Medium, modifier = Modifier.weight(1f), maxLines = 1)
              Icon(Icons.Rounded.ChevronRight, null, tint = tc(Color(0xFF7C7689)))
            }
          }
        }
        model.searchKind == SearchKind.PLAYLISTS && model.playlistResults.isNotEmpty() -> {
          items(model.playlistResults, key = { "hp-${it.id}" }) { pl ->
            Row(
              Modifier.fillMaxWidth().clickable { model.openPlaylist(pl) }.padding(horizontal = 20.dp, vertical = 6.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
              AsyncImage(pl.cover, null, Modifier.size(50.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Crop)
              Column(Modifier.weight(1f)) {
                Text(pl.name, color = tc(Color.White), fontSize = 15.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(pl.subtitle, color = tc(Color(0xFF9B95A6)), fontSize = 12.sp, maxLines = 1)
              }
              Icon(Icons.Rounded.ChevronRight, null, tint = tc(Color(0xFF7C7689)))
            }
          }
        }
        else -> item {
          Text("按键盘搜索键开始查找", color = tc(Color(0xFF8A8497)), fontSize = 13.sp, modifier = Modifier.fillMaxWidth().padding(32.dp), textAlign = TextAlign.Center)
        }
      }
    } else {
    item {
      Row(
        Modifier.fillMaxWidth().padding(horizontal = 20.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp)
      ) {
        Row(
          Modifier
            .weight(1f)
            .height(62.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(tc(Color(0x14FFFFFF)))
            .clickable { if (model.account != null) model.openDailyPlaylist() else model.openQrLogin() }
            .padding(horizontal = 10.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
          if (model.dailySongs.isNotEmpty()) {
            AsyncImage(model.dailySongs.first().cover, null, Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Crop)
          } else {
            Box(Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)).background(tc(Color(0x1EFFFFFF))), contentAlignment = Alignment.Center) {
              Icon(Icons.AutoMirrored.Rounded.QueueMusic, null, tint = accent)
            }
          }
          Column(Modifier.weight(1f)) {
            Text(if (model.account != null) "每日推荐" else "登录网易云", color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 14.sp, maxLines = 1)
            Text(
              if (model.account != null) "${model.dailySongs.size} 首专属日推" else "同步歌单与红心",
              color = tc(Color(0xFF9E98AA)),
              fontSize = 11.sp,
              maxLines = 1
            )
          }
        }

        Row(
          Modifier
            .height(62.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(if (model.heartbeatActive) accent else tc(Color(0x14FFFFFF)))
            .clickable { model.startHeartbeat() }
            .padding(horizontal = 16.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
          Icon(Icons.Rounded.Favorite, null, tint = if (model.heartbeatActive) tc(Color(0xFF141018)) else accent, modifier = Modifier.size(18.dp))
          Text("心动", color = if (model.heartbeatActive) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 14.sp, fontWeight = FontWeight.Bold)
        }
      }
    }

    if (model.homeLoading) {
      item {
        Box(Modifier.fillMaxWidth().padding(48.dp), contentAlignment = Alignment.Center) {
          CircularProgressIndicator(color = accent)
        }
      }
    } else if (model.homeError.isNotEmpty()) {
      item {
        Column(Modifier.fillMaxWidth().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
          Text(model.homeError, color = tc(Color(0xFFD4CEDE)))
          Button(onClick = { model.loadHome() }, colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = tc(Color(0xFF141018)))) {
            Text("重试")
          }
        }
      }
    } else {
      if (model.recommendedPlaylists.isNotEmpty()) {
        item { PlaylistShelf("推荐歌单", model.recommendedPlaylists, model::openPlaylist) }
      }
      if (model.topCharts.isNotEmpty()) {
        item { PlaylistShelf("热门榜单", model.topCharts, model::openPlaylist) }
      }
      if (model.newSongs.isNotEmpty()) {
        item {
          Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("新歌推荐", color = tc(Color.White), fontSize = 19.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
            Text("播放全部", color = accent, fontSize = 13.sp, fontWeight = FontWeight.Medium, modifier = Modifier.clickable { model.playFromList(model.newSongs, 0) })
          }
        }
        itemsIndexed(model.newSongs.take(8), key = { _, s -> "new-${s.id}" }) { idx, song ->
          Box(Modifier.padding(horizontal = 10.dp)) {
            TrackRow(song, idx, model.newSongs, showIndex = false, model = model, accent = accent)
          }
        }
      }
    }
    }
  }
}

@Composable
private fun PlaylistShelf(title: String, items: List<PlaylistSummary>, onClick: (PlaylistSummary) -> Unit) {
  Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    Text(title, color = tc(Color.White), fontSize = 19.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 20.dp))
    LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
      items(items, key = { it.id }) { pl ->
        Column(Modifier.width(142.dp).clickable { onClick(pl) }, verticalArrangement = Arrangement.spacedBy(8.dp)) {
          AsyncImage(
            pl.cover,
            null,
            Modifier.size(142.dp).clip(RoundedCornerShape(14.dp)).background(tc(Color(0xFF1E1B24))),
            contentScale = ContentScale.Crop
          )
          Text(pl.name, color = tc(Color(0xFFE8E4F0)), fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
      }
    }
  }
}

@Composable
private fun PlaylistDetailScreen(model: MusicModel, detail: PlaylistDetail, accent: Color, bottomPad: androidx.compose.ui.unit.Dp) {
  LazyColumn(
    Modifier.fillMaxSize().statusBarsPadding(),
    contentPadding = PaddingValues(top = 10.dp, bottom = bottomPad),
    verticalArrangement = Arrangement.spacedBy(12.dp)
  ) {
    item {
      Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        IconButton(onClick = { model.activePlaylist = null }, modifier = Modifier.size(38.dp).clip(CircleShape).background(tc(Color(0x38FFFFFF)))) {
          Icon(Icons.AutoMirrored.Rounded.ArrowBack, null, tint = tc(Color.White))
        }
        Text(detail.name, color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        if (detail.tracks.isNotEmpty()) {
          Box(
            Modifier
              .clip(RoundedCornerShape(16.dp))
              .background(if (model.playlistSelectMode) accent else tc(Color(0x20FFFFFF)))
              .clickable {
                if (model.playlistSelectMode) model.exitPlaylistSelectMode()
                else {
                  model.playlistSelectMode = true
                  model.selectedTrackIds = emptySet()
                }
              }
              .padding(horizontal = 12.dp, vertical = 7.dp)
          ) {
            Text(if (model.playlistSelectMode) "完成" else "多选", color = if (model.playlistSelectMode) tc(Color(0xFF141018)) else tc(Color(0xFFECE8F3)), fontSize = 13.sp, fontWeight = FontWeight.Medium)
          }
        }
        if (model.isActiveCreatedPlaylist() && !model.playlistSelectMode) {
          IconButton(onClick = { model.deleteActivePlaylist() }, modifier = Modifier.size(38.dp).clip(CircleShape).background(tc(Color(0x30FFFFFF)))) {
            Icon(Icons.Rounded.DeleteOutline, null, tint = tc(Color(0xFFFF8F8F)))
          }
        }
      }
    }
    item {
      Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        AsyncImage(detail.cover, null, Modifier.size(190.dp).clip(RoundedCornerShape(18.dp)).background(tc(Color(0xFF221E2A))), contentScale = ContentScale.Crop)
        Text(detail.name, color = tc(Color.White), fontSize = 22.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center, maxLines = 2)
        if (detail.description.isNotEmpty()) {
          Text(detail.description, color = tc(Color(0xFFB0AAB9)), fontSize = 13.sp, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
          Button(onClick = { model.playFromList(detail.tracks, 0) }, colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = tc(Color(0xFF141018)))) {
            Icon(Icons.Rounded.PlayArrow, null)
            Spacer(Modifier.width(4.dp))
            Text("播放全部", fontWeight = FontWeight.Bold)
          }
          OutlinedButton(onClick = { model.playFromList(detail.tracks, 0, shuffleStart = true) }) {
            Icon(Icons.Rounded.Shuffle, null, tint = tc(Color.White))
            Spacer(Modifier.width(4.dp))
            Text("随机播放", color = tc(Color.White))
          }
        }
      }
    }
    if (model.playlistLoading) {
      item { Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) } }
    } else {
      val visibleTracks = model.filteredActivePlaylistTracks()
      if (detail.tracks.size >= 6) {
        item {
          Row(
            Modifier
              .fillMaxWidth()
              .padding(horizontal = 16.dp)
              .height(38.dp)
              .clip(RoundedCornerShape(19.dp))
              .background(tc(Color(0x16FFFFFF)))
              .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
          ) {
            Icon(Icons.Rounded.Search, null, tint = tc(Color(0xFF9E98AA)), modifier = Modifier.size(16.dp))
            Box(Modifier.weight(1f)) {
              if (model.playlistFilter.isEmpty()) Text("在 ${detail.tracks.size} 首歌曲中筛选…", color = tc(Color(0xFF8A8497)), fontSize = 13.sp)
              BasicTextField(
                value = model.playlistFilter,
                onValueChange = { model.playlistFilter = it },
                singleLine = true,
                textStyle = TextStyle(color = tc(Color.White), fontSize = 13.sp),
                cursorBrush = SolidColor(accent),
                modifier = Modifier.fillMaxWidth()
              )
            }
            if (model.playlistFilter.isNotEmpty()) {
              Icon(Icons.Rounded.Cancel, null, tint = tc(Color(0xFF8E889C)), modifier = Modifier.size(16.dp).clickable { model.playlistFilter = "" })
            }
          }
        }
      }
      if (model.playlistSelectMode) {
        item {
          Row(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
          ) {
            Text(
              if (model.selectedTrackIds.isNotEmpty()) "已选 ${model.selectedTrackIds.size} 首" else "点击多选",
              color = tc(Color.White),
              fontSize = 13.sp,
              fontWeight = FontWeight.Medium,
              modifier = Modifier.weight(1f)
            )
            MiniToggle("全选", false, accent) { model.toggleSelectAllFiltered() }
            MiniToggle("下一首", false, accent) { model.batchEnqueueSelected() }
            MiniToggle("加歌单", false, accent) { model.openBatchPlaylistPicker() }
            MiniToggle("下载", false, accent) { model.batchDownloadSelected() }
            if (model.isActiveCreatedPlaylist() || detail.id == -103L) {
              Box(
                Modifier.clip(RoundedCornerShape(12.dp)).background(tc(Color(0x28FF5252))).clickable { model.batchRemoveSelected() }.padding(horizontal = 9.dp, vertical = 5.dp)
              ) {
                Text("移出", color = tc(Color(0xFFFF9E9E)), fontSize = 11.sp, fontWeight = FontWeight.Bold)
              }
            }
          }
        }
      }
      itemsIndexed(visibleTracks, key = { idx, s -> "pl-${detail.id}-$idx-${s.id}" }) { idx, song ->
        if (model.playlistSelectMode) {
          val picked = song.id in model.selectedTrackIds
          Row(
            Modifier
              .fillMaxWidth()
              .padding(horizontal = 12.dp)
              .clip(RoundedCornerShape(12.dp))
              .background(if (picked) tc(Color(0x20FFFFFF)) else Color.Transparent)
              .clickable { model.toggleTrackSelection(song.id) }
              .padding(horizontal = 10.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
          ) {
            Icon(
              if (picked) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked,
              null,
              tint = if (picked) accent else tc(Color(0xFF7E788C)),
              modifier = Modifier.size(20.dp)
            )
            AsyncImage(song.cover, null, Modifier.size(44.dp).clip(RoundedCornerShape(9.dp)).background(tc(Color(0xFF221E28))), contentScale = ContentScale.Crop)
            Column(Modifier.weight(1f)) {
              Text(song.title, color = tc(Color.White), fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
              Text(song.artists, color = tc(Color(0xFF9B95A6)), fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
          }
        } else {
          Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) {
              TrackRow(song, idx, visibleTracks, showIndex = true, model = model, accent = accent)
            }
            if (detail.id == -103L) {
              IconButton(onClick = { model.exportDownloadedSong(song) }, modifier = Modifier.size(34.dp)) {
                Icon(Icons.Rounded.IosShare, null, tint = accent, modifier = Modifier.size(17.dp))
              }
            }
            if (model.isActiveCreatedPlaylist() || detail.id == -103L) {
              IconButton(onClick = { model.removeSongFromActivePlaylist(song) }, modifier = Modifier.size(34.dp)) {
                Icon(Icons.Rounded.RemoveCircleOutline, null, tint = tc(Color(0xFFFF8F8F)), modifier = Modifier.size(18.dp))
              }
            }
          }
        }
      }
    }
  }
}

@Composable
private fun ArtistDetailScreen(model: MusicModel, detail: ArtistDetail, accent: Color, bottomPad: androidx.compose.ui.unit.Dp) {
  LazyColumn(
    Modifier.fillMaxSize().statusBarsPadding(),
    contentPadding = PaddingValues(top = 10.dp, bottom = bottomPad),
    verticalArrangement = Arrangement.spacedBy(12.dp)
  ) {
    item {
      Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        IconButton(onClick = { model.activeArtist = null }, modifier = Modifier.size(38.dp).clip(CircleShape).background(tc(Color(0x38FFFFFF)))) {
          Icon(Icons.AutoMirrored.Rounded.ArrowBack, null, tint = tc(Color.White))
        }
        Text(detail.name, color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 16.sp, maxLines = 1, modifier = Modifier.weight(1f))
      }
    }
    item {
      Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        AsyncImage(detail.cover, null, Modifier.size(140.dp).clip(CircleShape).background(tc(Color(0xFF221E2A))), contentScale = ContentScale.Crop)
        Text(detail.name, color = tc(Color.White), fontSize = 24.sp, fontWeight = FontWeight.Bold)
        if (detail.description.isNotEmpty()) {
          Text(detail.description, color = tc(Color(0xFFB0AAB9)), fontSize = 12.sp, maxLines = 3, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
          Button(onClick = { model.playFromList(detail.songs, 0) }, colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = tc(Color(0xFF141018)))) {
            Icon(Icons.Rounded.PlayArrow, null)
            Text("播放热门单曲", fontWeight = FontWeight.Bold)
          }
          OutlinedButton(onClick = { model.playFromList(detail.songs, 0, shuffleStart = true) }) {
            Icon(Icons.Rounded.Shuffle, null, tint = tc(Color.White))
            Text("随机", color = tc(Color.White))
          }
        }
      }
    }
    if (model.artistLoading) {
      item { Box(Modifier.fillMaxWidth().padding(32.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) } }
    } else {
      itemsIndexed(detail.songs, key = { idx, s -> "art-${detail.id}-$idx-${s.id}" }) { idx, song ->
        Box(Modifier.padding(horizontal = 8.dp)) {
          TrackRow(song, idx, detail.songs, showIndex = true, model = model, accent = accent)
        }
      }
    }
  }
}

@Composable
private fun SearchTab(model: MusicModel, accent: Color, glassTint: Color, bottomPad: androidx.compose.ui.unit.Dp) {
  Column(Modifier.fillMaxSize().statusBarsPadding().padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
    Text("搜索", color = tc(Color.White), fontSize = 28.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(horizontal = 16.dp))

    Row(
      Modifier
        .fillMaxWidth()
        .padding(horizontal = 16.dp)
        .height(50.dp)
        .clip(RoundedCornerShape(25.dp))
        .background(glassTint)
        .border(0.8.dp, tc(Color(0x2EFFFFFF)), RoundedCornerShape(25.dp))
        .padding(start = 14.dp, end = 8.dp),
      verticalAlignment = Alignment.CenterVertically,
      horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
      Icon(Icons.Rounded.Search, null, tint = tc(Color(0xFFC4BED0)))
      Box(Modifier.weight(1f)) {
        if (model.query.isEmpty()) Text("搜索歌曲、艺人或歌单", color = tc(Color(0xFF8A8497)), fontSize = 15.sp)
        BasicTextField(
          value = model.query,
          onValueChange = {
            model.query = it
            if (it.isBlank()) {
              model.songResults = emptyList()
              model.artistResults = emptyList()
              model.playlistResults = emptyList()
              model.searchMessage = ""
            }
          },
          singleLine = true,
          textStyle = TextStyle(color = tc(Color.White), fontSize = 15.sp),
          cursorBrush = SolidColor(accent),
          keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
          keyboardActions = KeyboardActions(onSearch = { model.runSearch() }),
          modifier = Modifier.fillMaxWidth()
        )
      }
      if (model.query.isNotEmpty()) {
        Icon(Icons.Rounded.Cancel, null, tint = tc(Color(0xFF8E889C)), modifier = Modifier.size(19.dp).clickable {
          model.query = ""
          model.songResults = emptyList()
          model.artistResults = emptyList()
          model.playlistResults = emptyList()
        })
      }
      Box(
        Modifier.clip(RoundedCornerShape(16.dp)).background(accent).clickable { model.runSearch() }.padding(horizontal = 14.dp, vertical = 7.dp)
      ) {
        Text("搜索", color = tc(Color(0xFF141018)), fontSize = 13.sp, fontWeight = FontWeight.Bold)
      }
    }

    Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
      SearchKind.entries.forEach { kind ->
        val active = model.searchKind == kind
        Box(
          Modifier
            .clip(RoundedCornerShape(16.dp))
            .background(if (active) accent else tc(Color(0x20FFFFFF)))
            .clickable {
              model.searchKind = kind
              if (model.query.isNotBlank()) model.runSearch()
            }
            .padding(horizontal = 15.dp, vertical = 6.dp)
        ) {
          Text(kind.label, color = if (active) tc(Color(0xFF141018)) else tc(Color(0xFFE6E2EE)), fontSize = 13.sp, fontWeight = FontWeight.Bold)
        }
      }
    }

    when {
      model.searching -> Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) }
      model.searchKind == SearchKind.TRACKS && model.songResults.isNotEmpty() -> {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 8.dp, end = 8.dp, bottom = bottomPad)) {
          itemsIndexed(model.songResults, key = { _, s -> "sr-${s.id}" }) { idx, song ->
            TrackRow(song, idx, model.songResults, showIndex = false, model = model, accent = accent)
          }
        }
      }
      model.searchKind == SearchKind.ARTISTS && model.artistResults.isNotEmpty() -> {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = bottomPad), verticalArrangement = Arrangement.spacedBy(6.dp)) {
          items(model.artistResults, key = { it.id }) { artist ->
            Row(
              Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(14.dp))
                .background(tc(Color(0x14FFFFFF)))
                .clickable { model.openArtist(artist.id, artist.name, artist.cover) }
                .padding(10.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
              AsyncImage(artist.cover, null, Modifier.size(52.dp).clip(CircleShape).background(tc(Color(0xFF231F2B))), contentScale = ContentScale.Crop)
              Column(Modifier.weight(1f)) {
                Text(artist.name, color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 16.sp)
                Text("查看艺人热门作品", color = tc(Color(0xFF9B95A6)), fontSize = 12.sp)
              }
              Icon(Icons.Rounded.ChevronRight, null, tint = tc(Color(0xFF8A8497)))
            }
          }
        }
      }
      model.searchKind == SearchKind.PLAYLISTS && model.playlistResults.isNotEmpty() -> {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 12.dp, end = 12.dp, bottom = bottomPad), verticalArrangement = Arrangement.spacedBy(6.dp)) {
          items(model.playlistResults, key = { it.id }) { pl ->
            Row(
              Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(14.dp))
                .background(tc(Color(0x14FFFFFF)))
                .clickable { model.openPlaylist(pl) }
                .padding(10.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
              AsyncImage(pl.cover, null, Modifier.size(54.dp).clip(RoundedCornerShape(12.dp)), contentScale = ContentScale.Crop)
              Column(Modifier.weight(1f)) {
                Text(pl.name, color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(pl.subtitle, color = tc(Color(0xFF9B95A6)), fontSize = 12.sp, maxLines = 1)
              }
              Icon(Icons.Rounded.ChevronRight, null, tint = tc(Color(0xFF8A8497)))
            }
          }
        }
      }
      else -> {
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = bottomPad), verticalArrangement = Arrangement.spacedBy(16.dp)) {
          if (model.searchMessage.isNotEmpty()) {
            item { Text(model.searchMessage, color = tc(Color(0xFFD4CEDE)), modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center) }
          }
          item {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
              Text("大家在搜 / 最近搜索", color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 16.sp)
              Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                model.recentQueries.forEach { term ->
                  Box(
                    Modifier
                      .clip(RoundedCornerShape(18.dp))
                      .background(tc(Color(0x1EFFFFFF)))
                      .clickable { model.runSearch(term) }
                      .padding(horizontal = 14.dp, vertical = 7.dp)
                  ) {
                    Text(term, color = tc(Color(0xFFECE8F3)), fontSize = 13.sp)
                  }
                }
              }
            }
          }
          item {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
              Text("浏览全部风格", color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 18.sp)
              BROWSE_CATEGORIES.chunked(2).forEach { pair ->
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                  pair.forEach { cat ->
                    Box(
                      Modifier
                        .weight(1f)
                        .height(92.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .background(Brush.linearGradient(listOf(Color(cat.startColor), Color(cat.endColor))))
                        .clickable {
                          model.searchKind = SearchKind.TRACKS
                          model.runSearch(cat.query)
                        }
                        .padding(14.dp)
                    ) {
                      Column {
                        Text(cat.title, color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 17.sp)
                        Text(cat.subtitle, color = tc(Color(0xFFDCE5F5)), fontSize = 11.sp, maxLines = 1)
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}

@Composable
private fun LibraryTab(model: MusicModel, accent: Color, bottomPad: androidx.compose.ui.unit.Dp) {
  val cloudLiked = model.userPlaylists.firstOrNull { it.group == "liked" }
  val created = model.userPlaylists.filter { it.group == "created" }
  val saved = model.userPlaylists.filter { it.group == "saved" }

  LazyColumn(
    Modifier.fillMaxSize().statusBarsPadding(),
    contentPadding = PaddingValues(top = 12.dp, bottom = bottomPad, start = 16.dp, end = 16.dp),
    verticalArrangement = Arrangement.spacedBy(12.dp)
  ) {
    item {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("音乐库", color = tc(Color.White), fontSize = 28.sp, fontWeight = FontWeight.Bold, modifier = Modifier.weight(1f))
        if (model.account == null) {
          Box(
            Modifier.clip(RoundedCornerShape(16.dp)).background(accent).clickable { model.openQrLogin() }.padding(horizontal = 14.dp, vertical = 7.dp)
          ) {
            Text("登录", color = tc(Color(0xFF141018)), fontSize = 13.sp, fontWeight = FontWeight.Bold)
          }
        } else {
          Row(
            Modifier.clip(RoundedCornerShape(16.dp)).background(tc(Color(0x18FFFFFF))).clickable { model.createPlaylistOpen = true }.padding(horizontal = 12.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp)
          ) {
            Icon(Icons.Rounded.Add, null, tint = tc(Color(0xFFECE8F3)), modifier = Modifier.size(15.dp))
            Text("新建", color = tc(Color(0xFFECE8F3)), fontSize = 13.sp, fontWeight = FontWeight.Medium)
          }
          val avatar = model.account?.avatar
          if (avatar != null) {
            AsyncImage(avatar, null, Modifier.size(34.dp).clip(CircleShape).clickable { model.settingsOpen = true }, contentScale = ContentScale.Crop)
          }
        }
      }
    }

    // 1. 我喜欢的音乐 + 一键心动
    item {
      Row(
        Modifier
          .fillMaxWidth()
          .clip(RoundedCornerShape(16.dp))
          .background(tc(Color(0x14FFFFFF)))
          .clickable {
            if (cloudLiked != null) model.openPlaylist(cloudLiked)
            else model.openVirtualPlaylist(-101L, "我喜欢的音乐", "本机收藏的红心歌曲", model.likedSongs)
          }
          .padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
      ) {
        Box(
          Modifier.size(56.dp).clip(RoundedCornerShape(12.dp)).background(Brush.linearGradient(listOf(accent, tc(Color(0xFF6E2D4C))))),
          contentAlignment = Alignment.Center
        ) {
          if (cloudLiked?.cover != null) {
            AsyncImage(cloudLiked.cover, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            Box(Modifier.fillMaxSize().background(tc(Color(0x4D000000))))
          }
          Icon(Icons.Rounded.Favorite, null, tint = Color.White)
        }
        Column(Modifier.weight(1f)) {
          Text("我喜欢的音乐", color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 16.sp)
          Text(cloudLiked?.subtitle ?: "${model.likedSongs.size} 首本机红心", color = tc(Color(0xFF9E98AA)), fontSize = 12.sp)
        }
        Box(
          Modifier
            .clip(RoundedCornerShape(14.dp))
            .background(if (model.heartbeatActive) accent else tc(Color(0x1CFFFFFF)))
            .clickable { model.startHeartbeat() }
            .padding(horizontal = 11.dp, vertical = 6.dp)
        ) {
          Text("心动", color = if (model.heartbeatActive) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 12.sp, fontWeight = FontWeight.Bold)
        }
      }
    }

    // 2. 轻量单行快捷条：最近 / 下载
    item {
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(
          Modifier.weight(1f).height(38.dp).clip(RoundedCornerShape(12.dp)).background(tc(Color(0x12FFFFFF))).clickable {
            model.openVirtualPlaylist(-102L, "最近播放", "按最近播放时间排序（最多 100 首）", model.recentTracks)
          },
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.Center
        ) {
          Icon(Icons.Rounded.History, null, tint = accent, modifier = Modifier.size(15.dp))
          Spacer(Modifier.width(5.dp))
          Text("最近 ${model.recentTracks.size}", color = tc(Color(0xFFE8E4F0)), fontSize = 12.sp)
        }
        Row(
          Modifier.weight(1f).height(38.dp).clip(RoundedCornerShape(12.dp)).background(tc(Color(0x12FFFFFF))).clickable {
            model.openVirtualPlaylist(-103L, "离线下载", "已下载到本机的离线曲目", model.downloads.map { it.song })
          },
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.Center
        ) {
          Icon(Icons.Rounded.DownloadDone, null, tint = tc(Color(0xFF5EDB99)), modifier = Modifier.size(15.dp))
          Spacer(Modifier.width(5.dp))
          Text("下载 ${model.downloads.size}", color = tc(Color(0xFFE8E4F0)), fontSize = 12.sp)
        }
      }
    }

    if (created.isNotEmpty()) {
      item { Text("创建的歌单 (${created.size})", color = tc(Color(0xFFB0AAB9)), fontSize = 15.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 6.dp)) }
      items(created, key = { "c-${it.id}" }) { pl ->
        LibraryPlaylistRow(pl) { model.openPlaylist(pl) }
      }
    }
    if (saved.isNotEmpty()) {
      item { Text("收藏的歌单 (${saved.size})", color = tc(Color(0xFFB0AAB9)), fontSize = 15.sp, fontWeight = FontWeight.Bold, modifier = Modifier.padding(top = 6.dp)) }
      items(saved, key = { "s-${it.id}" }) { pl ->
        LibraryPlaylistRow(pl) { model.openPlaylist(pl) }
      }
    }
  }
}

@Composable
private fun LibraryPlaylistRow(pl: PlaylistSummary, onClick: () -> Unit) {
  Row(
    Modifier
      .fillMaxWidth()
      .clip(RoundedCornerShape(12.dp))
      .clickable(onClick = onClick)
      .padding(horizontal = 4.dp, vertical = 6.dp),
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(12.dp)
  ) {
    AsyncImage(pl.cover, null, Modifier.size(54.dp).clip(RoundedCornerShape(10.dp)).background(tc(Color(0xFF1E1B24))), contentScale = ContentScale.Crop)
    Column(Modifier.weight(1f)) {
      Text(pl.name, color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
      Text(pl.subtitle, color = tc(Color(0xFF9B95A6)), fontSize = 12.sp, maxLines = 1)
    }
    Icon(Icons.Rounded.ChevronRight, null, tint = tc(Color(0xFF7C7689)))
  }
}

@Composable
private fun ColumnScope.TrackListOrEmpty(
  songs: List<Song>,
  showIndex: Boolean,
  empty: String,
  model: MusicModel,
  accent: Color,
  bottomPad: androidx.compose.ui.unit.Dp
) {
  if (songs.isEmpty()) {
    EmptyBox(empty)
  } else {
    LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = 8.dp, end = 8.dp, bottom = bottomPad)) {
      itemsIndexed(songs, key = { idx, s -> "lib-$idx-${s.id}" }) { idx, song ->
        TrackRow(song, idx, songs, showIndex = showIndex, model = model, accent = accent)
      }
    }
  }
}

@Composable
private fun ColumnScope.EmptyBox(text: String) {
  Box(Modifier.fillMaxWidth().weight(1f).padding(bottom = 120.dp), contentAlignment = Alignment.Center) {
    Text(text, color = tc(Color(0xFF9A94A6)), fontSize = 15.sp)
  }
}

@Composable
private fun TrackRow(song: Song, index: Int, list: List<Song>, showIndex: Boolean, model: MusicModel, accent: Color) {
  val active = model.currentSong?.id == song.id
  Row(
    Modifier
      .fillMaxWidth()
      .clip(RoundedCornerShape(14.dp))
      .background(if (active) tc(Color(0x1AFFFFFF)) else Color.Transparent)
      .clickable { model.playFromList(list, index) }
      .padding(horizontal = 10.dp, vertical = 7.dp),
    verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(10.dp)
  ) {
    if (showIndex) {
      if (active) Icon(Icons.Rounded.GraphicEq, null, tint = accent, modifier = Modifier.width(36.dp))
      else Text("${index + 1}", color = tc(Color(0xFF8A8694)), fontSize = 12.sp, maxLines = 1, softWrap = false, modifier = Modifier.width(36.dp), textAlign = TextAlign.Center)
    }
    AsyncImage(song.cover, null, Modifier.size(48.dp).clip(RoundedCornerShape(10.dp)).background(tc(Color(0xFF221E28))), contentScale = ContentScale.Crop)
    Column(Modifier.weight(1f)) {
      Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
          song.title,
          color = if (active) accent else tc(Color(0xFFF7F5FA)),
          fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
          fontSize = 15.sp,
          maxLines = 1,
          overflow = TextOverflow.Ellipsis,
          modifier = Modifier.weight(1f, fill = false)
        )
        if (model.findDownload(song.id) != null) {
          Icon(Icons.Rounded.CheckCircle, null, tint = tc(Color(0xFF5EDB99)), modifier = Modifier.size(14.dp))
        }
      }
      Text(
        if (song.album.isNotEmpty()) "${song.artists} · ${song.album}" else song.artists,
        color = tc(Color(0xFF9B95A6)),
        fontSize = 12.sp,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis
      )
    }
    IconButton(onClick = { model.enqueueNext(song) }, modifier = Modifier.size(32.dp)) {
      Icon(Icons.Rounded.AddCircleOutline, null, tint = tc(Color(0xFF8E889C)), modifier = Modifier.size(19.dp))
    }
    IconButton(onClick = { model.toggleLike(song) }, modifier = Modifier.size(32.dp)) {
      Icon(
        if (model.isLiked(song.id)) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
        null,
        tint = if (model.isLiked(song.id)) accent else tc(Color(0xFF7A7586)),
        modifier = Modifier.size(19.dp)
      )
    }
  }
}

@Composable
private fun FloatingMiniPlayer(model: MusicModel, accent: Color, glassTint: Color) {
  val song = model.currentSong ?: return
  val ratio = (model.elapsedMs.toFloat() / model.durationMs.coerceAtLeast(1L)).coerceIn(0f, 1f)
  Box(
    Modifier
      .fillMaxWidth()
      .height(62.dp)
      .clip(RoundedCornerShape(20.dp))
      .background(glassTint)
      .border(0.9.dp, tc(Color(0x3CFFFFFF)), RoundedCornerShape(20.dp))
      .clickable { model.expanded = true }
  ) {
    Row(
      Modifier.fillMaxSize().padding(horizontal = 10.dp),
      verticalAlignment = Alignment.CenterVertically,
      horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
      AsyncImage(song.cover, null, Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Crop)
      Column(Modifier.weight(1f)) {
        Text(song.title, color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(song.artists, color = tc(Color(0xFFCBC5D6)), fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
      }
      IconButton(onClick = { model.toggleLike(song) }, modifier = Modifier.size(34.dp)) {
        Icon(if (model.isLiked(song.id)) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, null, tint = if (model.isLiked(song.id)) accent else tc(Color.White), modifier = Modifier.size(20.dp))
      }
      IconButton(onClick = { model.togglePlay() }, modifier = Modifier.size(38.dp).clip(CircleShape).background(tc(Color(0x24FFFFFF)))) {
        Icon(if (model.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null, tint = tc(Color.White))
      }
      IconButton(onClick = { model.stepTrack(1) }, modifier = Modifier.size(34.dp)) {
        Icon(Icons.Rounded.SkipNext, null, tint = tc(Color.White))
      }
    }
    Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(horizontal = 14.dp).height(2.5.dp).background(tc(Color(0x1EFFFFFF)))) {
      Box(Modifier.fillMaxWidth(ratio).fillMaxHeight().background(accent, RoundedCornerShape(2.dp)))
    }
  }
}

@Composable
private fun FloatingGlassDock(model: MusicModel, accent: Color, dockTint: Color) {
  val tabs = listOf(
    Triple(0, "首页", Icons.Rounded.Home),
    Triple(1, "音乐库", Icons.Rounded.LibraryMusic)
  )
  Row(
    Modifier
      .fillMaxWidth()
      .height(62.dp)
      .clip(RoundedCornerShape(31.dp))
      .background(dockTint)
      .border(0.9.dp, tc(Color(0x3CFFFFFF)), RoundedCornerShape(31.dp))
      .padding(6.dp),
    verticalAlignment = Alignment.CenterVertically
  ) {
    tabs.forEach { (idx, label, icon) ->
      val active = model.activeTab == idx
      Column(
        Modifier
          .weight(1f)
          .fillMaxHeight()
          .clip(RoundedCornerShape(25.dp))
          .background(if (active) tc(Color(0x28FFFFFF)) else Color.Transparent)
          .clickable {
            model.activeTab = idx
            model.activePlaylist = null
            model.activeArtist = null
          },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
      ) {
        Icon(icon, null, tint = if (active) accent else tc(Color(0xFFCFC9DA)), modifier = Modifier.size(21.dp))
        Text(label, color = if (active) tc(Color.White) else tc(Color(0xFFB5AFC1)), fontSize = 10.sp, fontWeight = if (active) FontWeight.Bold else FontWeight.Medium)
      }
    }
  }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SyncedLyricList(
  model: MusicModel,
  activeIdx: Int,
  accent: Color,
  compact: Boolean,
  modifier: Modifier = Modifier
) {
  BoxWithConstraints(modifier) {
    val listState = rememberLazyListState()
    var manualUntil by remember { mutableLongStateOf(0L) }
    val topPad = (maxHeight * 0.42f).coerceAtLeast(100.dp)
    val bottomPad = (maxHeight * 0.46f).coerceAtLeast(120.dp)

    LaunchedEffect(listState.isScrollInProgress) {
      if (listState.isScrollInProgress) manualUntil = System.currentTimeMillis() + 2200L
    }
    LaunchedEffect(activeIdx, model.lyricLines.size) {
      if (model.lyricLines.isNotEmpty() && System.currentTimeMillis() >= manualUntil) {
        val target = activeIdx.coerceAtLeast(0)
        runCatching { listState.animateScrollToItem(target, 0) }
      }
    }

    LazyColumn(
      state = listState,
      modifier = Modifier.fillMaxSize(),
      contentPadding = PaddingValues(top = topPad, bottom = bottomPad),
      verticalArrangement = Arrangement.spacedBy(if (compact) 14.dp else 18.dp)
    ) {
      itemsIndexed(model.lyricLines, key = { idx, l -> "ly-$idx-${l.timeMs}" }) { idx, line ->
        val isCurrent = idx == activeIdx
        val right = line.agent == "v2"
        val align = if (right) TextAlign.End else TextAlign.Start
        val lineScale by animateFloatAsState(
          targetValue = if (isCurrent) 1f else 0.94f,
          animationSpec = spring(stiffness = Spring.StiffnessMediumLow, dampingRatio = 0.78f),
          label = "lyricLineScale"
        )
        val lineAlpha by animateFloatAsState(
          targetValue = when {
            isCurrent -> 1f
            activeIdx >= 0 && abs(idx - activeIdx) == 1 -> 0.62f
            else -> 0.36f
          },
          animationSpec = tween(260),
          label = "lyricLineAlpha"
        )
        Column(
          Modifier
            .fillMaxWidth()
            .graphicsLayer {
              scaleX = lineScale
              scaleY = lineScale
              alpha = lineAlpha
              transformOrigin = TransformOrigin(if (right) 1f else 0f, 0.5f)
            }
            .clickable {
              manualUntil = 0L
              model.seekTo(line.timeMs)
            }
            .padding(vertical = 4.dp)
        ) {
          if (isCurrent && line.words.isNotEmpty()) {
            FlowRow(
              modifier = Modifier.fillMaxWidth(),
              horizontalArrangement = if (right) Arrangement.End else Arrangement.Start
            ) {
              line.words.forEach { w ->
                val dur = (w.endMs - w.startMs).coerceAtLeast(140L).toFloat()
                val p = ((model.elapsedMs - w.startMs) / dur).coerceIn(0f, 1f)
                val sinP = sin(p * PI).toFloat()
                val wordAlpha = 0.36f + 0.64f * p
                val liftPx = if (p > 0f) (-7f * sinP - 2f * p) else 0f
                val popScale = 1f + 0.045f * sinP
                Text(
                  text = w.text,
                  color = tc(Color.White).copy(alpha = wordAlpha),
                  fontSize = if (compact) 21.sp else 24.sp,
                  fontWeight = FontWeight.Bold,
                  lineHeight = if (compact) 30.sp else 35.sp,
                  modifier = Modifier.graphicsLayer {
                    translationY = liftPx
                    scaleX = popScale
                    scaleY = popScale
                  }
                )
              }
            }
          } else {
            Text(
              line.text,
              color = tc(Color.White),
              fontSize = if (isCurrent) (if (compact) 21.sp else 24.sp) else (if (compact) 16.sp else 18.sp),
              fontWeight = if (isCurrent) FontWeight.Bold else FontWeight.Medium,
              lineHeight = if (isCurrent) (if (compact) 30.sp else 34.sp) else (if (compact) 24.sp else 26.sp),
              textAlign = align,
              modifier = Modifier.fillMaxWidth()
            )
          }
          if (model.showRomanization && line.romanization.isNotEmpty()) {
            Text(line.romanization, color = if (isCurrent) tc(Color(0xFFC8C2D8)) else tc(Color(0x70FFFFFF)), fontSize = 12.sp, textAlign = align, modifier = Modifier.fillMaxWidth())
          }
          if (model.showTranslation && line.translation.isNotEmpty()) {
            Text(line.translation, color = if (isCurrent) accent else tc(Color(0x78FFFFFF)), fontSize = if (isCurrent) 14.sp else 13.sp, textAlign = align, modifier = Modifier.fillMaxWidth())
          }
        }
      }
    }
  }
}

@Composable
private fun LandscapeNowPlayingContent(
  model: MusicModel,
  song: Song,
  activeIdx: Int,
  accent: Color,
  coverScale: Float
) {
  var dragging by remember { mutableStateOf(false) }
  var dragPos by remember { mutableFloatStateOf(0f) }
  val shownPos = if (dragging) dragPos else model.elapsedMs.toFloat()

  Row(
    Modifier
      .fillMaxSize()
      .statusBarsPadding()
      .navigationBarsPadding()
      .padding(horizontal = 22.dp, vertical = 10.dp),
    horizontalArrangement = Arrangement.spacedBy(16.dp)
  ) {
    // Left Column (54%): Minimalist Centered Live Lyrics
    Column(Modifier.weight(0.54f).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        IconButton(onClick = { model.expanded = false }, modifier = Modifier.size(34.dp)) {
          Icon(Icons.Rounded.KeyboardArrowDown, null, tint = tc(Color(0xFFD8D2E2)))
        }
        Spacer(Modifier.weight(1f))
        Text(
          if (model.lyricSourcePref == LyricSourcePref.AUTO) (if (model.activeLyricSource == "amll") "AMLL" else "自动") else "网易云",
          color = if (model.activeLyricSource == "amll") accent else tc(Color(0xFF9E98AA)),
          fontSize = 11.sp,
          fontWeight = FontWeight.Medium,
          modifier = Modifier.clickable {
            model.setLyricSource(if (model.lyricSourcePref == LyricSourcePref.AUTO) LyricSourcePref.NETEASE else LyricSourcePref.AUTO)
          }.padding(horizontal = 6.dp, vertical = 4.dp)
        )
        Text(
          "译",
          color = if (model.showTranslation) accent else tc(Color(0xFF7A7488)),
          fontSize = 12.sp,
          fontWeight = if (model.showTranslation) FontWeight.Bold else FontWeight.Normal,
          modifier = Modifier.clickable { model.toggleTranslation() }.padding(horizontal = 5.dp, vertical = 4.dp)
        )
        Text(
          "音",
          color = if (model.showRomanization) accent else tc(Color(0xFF7A7488)),
          fontSize = 12.sp,
          fontWeight = if (model.showRomanization) FontWeight.Bold else FontWeight.Normal,
          modifier = Modifier.clickable { model.toggleRomanization() }.padding(horizontal = 5.dp, vertical = 4.dp)
        )
      }
      if (model.lyricsLoading) {
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) }
      } else if (model.lyricsSynced && model.lyricLines.isNotEmpty()) {
        SyncedLyricList(model, activeIdx, accent, compact = true, modifier = Modifier.weight(1f).fillMaxWidth().padding(horizontal = 8.dp))
      } else {
        Box(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(12.dp)) {
          Text(model.plainLyric.ifBlank { "暂无歌词" }, color = tc(Color(0xFFD4CEE0)), fontSize = 16.sp, lineHeight = 28.sp)
        }
      }
    }

    // Right Column (46%): Vertically Centered Minimalist Cover + Controls
    Column(
      Modifier.weight(0.46f).fillMaxHeight().padding(end = 8.dp),
      verticalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterVertically)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        AsyncImage(
          song.cover,
          null,
          Modifier.size(112.dp).scale(coverScale).clip(RoundedCornerShape(16.dp)).background(tc(Color(0xFF221D2A))),
          contentScale = ContentScale.Crop
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
          Text(song.title, color = tc(Color.White), fontSize = 18.sp, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
          Text(
            song.artists,
            color = tc(Color(0xFFB8B2C4)),
            fontSize = 13.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.clickable {
              if (song.primaryArtistId > 0L) {
                model.expanded = false
                model.openArtist(song.primaryArtistId, song.artists)
              }
            }
          )
          Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(top = 4.dp)) {
            Icon(
              if (model.isLiked(song.id)) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder,
              null,
              tint = if (model.isLiked(song.id)) accent else tc(Color(0xFFB8B2C4)),
              modifier = Modifier.size(20.dp).clickable { model.toggleLike(song) }
            )
            Icon(
              Icons.Rounded.PlaylistAdd,
              null,
              tint = tc(Color(0xFFB8B2C4)),
              modifier = Modifier.size(20.dp).clickable { model.openPlaylistPicker(song) }
            )
            if (song.id in model.downloadingIds) {
              CircularProgressIndicator(Modifier.size(16.dp), color = accent, strokeWidth = 2.dp)
            } else {
              Icon(
                if (model.findDownload(song.id) != null) Icons.Rounded.CheckCircle else Icons.Rounded.Download,
                null,
                tint = if (model.findDownload(song.id) != null) tc(Color(0xFF5EDB99)) else tc(Color(0xFFB8B2C4)),
                modifier = Modifier.size(20.dp).clickable { model.downloadSong(song) }
              )
            }
            Box(
              Modifier.clip(RoundedCornerShape(10.dp)).background(tc(Color(0x1AFFFFFF))).clickable { model.qualitySheetOpen = true }.padding(horizontal = 8.dp, vertical = 3.dp)
            ) {
              Text((if (model.isLocalPlayback) "本地 · ${model.actualQuality.label}" else model.actualQuality.label) + " ▾", color = accent, fontSize = 11.sp, fontWeight = FontWeight.Medium)
            }
          }
        }
      }

      Column {
        if (model.mixing) Text("AutoMix", color = accent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
        Slider(
          modifier = if (model.mixing) Modifier.shadow(12.dp, CircleShape, false, accent, accent) else Modifier,
          value = shownPos.coerceIn(0f, model.durationMs.coerceAtLeast(1L).toFloat()),
          onValueChange = { dragging = true; dragPos = it },
          valueRange = 0f..model.durationMs.coerceAtLeast(1L).toFloat(),
          onValueChangeFinished = { model.seekTo(dragPos.toLong()); dragging = false },
          colors = SliderDefaults.colors(thumbColor = tc(Color.White), activeTrackColor = tc(Color.White), inactiveTrackColor = tc(Color(0x28FFFFFF)))
        )
        Row(Modifier.fillMaxWidth()) {
          Text(Catalog.formatTime(shownPos.toLong()), color = tc(Color(0xFF9E98AA)), fontSize = 10.sp)
          Spacer(Modifier.weight(1f))
          Text(Catalog.formatTime(model.durationMs), color = tc(Color(0xFF9E98AA)), fontSize = 10.sp)
        }
      }

      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        IconButton(onClick = { model.cyclePlayMode() }, modifier = Modifier.size(38.dp)) {
          Icon(
            when (model.playMode) {
              PlayMode.REPEAT -> Icons.Rounded.RepeatOne
              PlayMode.SHUFFLE -> Icons.Rounded.Shuffle
              PlayMode.SEQUENTIAL -> Icons.Rounded.PlaylistPlay
              PlayMode.LOOP -> Icons.Rounded.Repeat
            },
            null,
            tint = if (model.playMode == PlayMode.LOOP && !model.heartbeatActive) tc(Color(0xFF9E98AA)) else accent
          )
        }
        IconButton(onClick = { model.stepTrack(-1) }, modifier = Modifier.size(44.dp)) {
          Icon(Icons.Rounded.SkipPrevious, null, tint = tc(Color(0xFFF2EFF7)), modifier = Modifier.size(28.dp))
        }
        IconButton(onClick = { model.togglePlay() }, modifier = Modifier.size(50.dp).clip(CircleShape).background(tc(Color.White))) {
          Icon(if (model.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null, tint = tc(Color(0xFF141018)), modifier = Modifier.size(26.dp))
        }
        IconButton(onClick = { model.stepTrack(1) }, modifier = Modifier.size(44.dp)) {
          Icon(Icons.Rounded.SkipNext, null, tint = tc(Color(0xFFF2EFF7)), modifier = Modifier.size(28.dp))
        }
        IconButton(onClick = { model.queueSheetOpen = true }, modifier = Modifier.size(38.dp)) {
          Icon(Icons.AutoMirrored.Rounded.QueueMusic, null, tint = if (model.queueSheetOpen) accent else tc(Color(0xFF9E98AA)))
        }
      }
    }
  }
}

@Composable
private fun NowPlayingStage(
  model: MusicModel,
  accent: Color,
  glowTop: Color,
  glowMid: Color,
  glassTint: Color,
  dockTint: Color,
  isSplitPane: Boolean,
  isLandscapePhone: Boolean = false
) {
  val song = model.currentSong
  val activeIdx = Catalog.activeLyricIndex(model.lyricLines, model.elapsedMs)
  val coverScale by animateFloatAsState(
    targetValue = if (model.playing) 1f else 0.91f,
    animationSpec = spring(stiffness = Spring.StiffnessLow, dampingRatio = 0.72f),
    label = "coverScale"
  )
  val pillOffset by animateDpAsState(
    targetValue = if (model.lyricsMode) 58.dp else 0.dp,
    animationSpec = spring(stiffness = Spring.StiffnessMediumLow, dampingRatio = 0.78f),
    label = "playerPillOffset"
  )

  Box(
    Modifier
      .fillMaxSize()
      .background(Brush.verticalGradient(listOf(glowTop, glowMid, tc(Color(0xFF0A090E)))))
  ) {
    if (isLandscapePhone && !isSplitPane && song != null) {
      LandscapeNowPlayingContent(model, song, activeIdx, accent, coverScale)
    } else {
    Column(
      Modifier
        .fillMaxSize()
        .statusBarsPadding()
        .navigationBarsPadding()
        .padding(horizontal = 20.dp, vertical = 12.dp),
      verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        if (!isSplitPane) {
          IconButton(onClick = { model.expanded = false }, modifier = Modifier.size(38.dp).clip(CircleShape).background(tc(Color(0x32FFFFFF)))) {
            Icon(Icons.Rounded.KeyboardArrowDown, null, tint = tc(Color.White))
          }
        } else {
          Spacer(Modifier.size(38.dp))
        }
        Spacer(Modifier.weight(1f))
        Box(
          Modifier
            .width(124.dp)
            .height(36.dp)
            .clip(RoundedCornerShape(18.dp))
            .background(tc(Color(0x30FFFFFF)))
            .padding(4.dp)
        ) {
          Box(
            Modifier
              .offset(x = pillOffset)
              .width(58.dp)
              .height(28.dp)
              .clip(RoundedCornerShape(14.dp))
              .background(tc(Color.White))
          )
          Row(Modifier.fillMaxSize()) {
            listOf(false to "封面", true to "歌词").forEach { (isLyric, label) ->
              val selected = model.lyricsMode == isLyric
              Box(
                Modifier
                  .width(58.dp)
                  .height(28.dp)
                  .clickable { model.lyricsMode = isLyric },
                contentAlignment = Alignment.Center
              ) {
                Text(label, color = if (selected) tc(Color(0xFF141018)) else tc(Color(0xFFE7E3EF)), fontSize = 13.sp, fontWeight = FontWeight.Bold)
              }
            }
          }
        }
        Spacer(Modifier.weight(1f))
        Spacer(Modifier.size(38.dp))
      }

      if (song == null) {
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
          Text("选择一首喜欢的歌开始播放", color = tc(Color(0xFFB5AFC1)))
        }
      } else {
        val pagerState = rememberPagerState(initialPage = if (model.lyricsMode) 1 else 0, pageCount = { 2 })
        LaunchedEffect(model.lyricsMode) {
          val target = if (model.lyricsMode) 1 else 0
          if (pagerState.currentPage != target) pagerState.animateScrollToPage(target)
        }
        LaunchedEffect(pagerState.currentPage) {
          model.lyricsMode = pagerState.currentPage == 1
        }
        HorizontalPager(state = pagerState, modifier = Modifier.weight(1f).fillMaxWidth()) { page ->
          if (page == 0) {
            Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
              Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                AsyncImage(
                  song.cover,
                  null,
                  Modifier
                    .size(if (isSplitPane) 250.dp else 290.dp)
                    .scale(coverScale)
                    .clip(RoundedCornerShape(24.dp))
                    .background(tc(Color(0xFF221D2A)))
                    .clickable { model.lyricsMode = true },
                  contentScale = ContentScale.Crop
                )
              }
              Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Column(Modifier.weight(1f)) {
                  Text(song.title, color = tc(Color.White), fontSize = 22.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                  Text(
                    song.artists,
                    color = tc(Color(0xFFD4CEE0)),
                    fontSize = 14.sp,
                    maxLines = 1,
                    modifier = Modifier.clickable {
                      if (song.primaryArtistId > 0L) {
                        if (!isSplitPane) model.expanded = false
                        model.openArtist(song.primaryArtistId, song.artists)
                      }
                    }
                  )
                }
                IconButton(
                  onClick = { model.openPlaylistPicker(song) },
                  modifier = Modifier.size(38.dp).clip(CircleShape).background(tc(Color(0x24FFFFFF)))
                ) {
                  Icon(Icons.Rounded.PlaylistAdd, null, tint = tc(Color.White))
                }
                IconButton(
                  onClick = { model.downloadSong(song) },
                  modifier = Modifier.size(38.dp).clip(CircleShape).background(tc(Color(0x24FFFFFF)))
                ) {
                  if (song.id in model.downloadingIds) {
                    CircularProgressIndicator(Modifier.size(18.dp), color = accent, strokeWidth = 2.dp)
                  } else {
                    Icon(
                      if (model.findDownload(song.id) != null) Icons.Rounded.CheckCircle else Icons.Rounded.Download,
                      null,
                      tint = if (model.findDownload(song.id) != null) tc(Color(0xFF5EDB99)) else tc(Color.White)
                    )
                  }
                }
                IconButton(
                  onClick = { model.toggleLike(song) },
                  modifier = Modifier.size(38.dp).clip(CircleShape).background(tc(Color(0x24FFFFFF)))
                ) {
                  Icon(if (model.isLiked(song.id)) Icons.Rounded.Favorite else Icons.Rounded.FavoriteBorder, null, tint = if (model.isLiked(song.id)) accent else tc(Color.White))
                }
              }

              Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(
                  Modifier
                    .clip(RoundedCornerShape(12.dp))
                    .background(tc(Color(0x24FFFFFF)))
                    .clickable { model.qualitySheetOpen = true }
                    .padding(horizontal = 10.dp, vertical = 4.dp)
                ) {
                  Text(
                    (if (model.isLocalPlayback) "本地 · ${model.actualQuality.label}" else model.actualQuality.label) + " ▾",
                    color = accent,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold
                  )
                }
                if (model.isTrialStream) {
                  Box(Modifier.clip(RoundedCornerShape(12.dp)).background(tc(Color(0x28FFB74D))).padding(horizontal = 9.dp, vertical = 4.dp)) {
                    Text("试听片段", color = tc(Color(0xFFFFD180)), fontSize = 11.sp)
                  }
                }
                Box(
                  Modifier
                    .clip(RoundedCornerShape(12.dp))
                    .background(tc(Color(0x1AFFFFFF)))
                    .clickable { model.lyricsMode = true }
                    .padding(horizontal = 9.dp, vertical = 4.dp)
                ) {
                  Text(if (model.activeLyricSource == "amll") "AMLL 逐字" else "网易云歌词", color = tc(Color(0xFFC6C0D2)), fontSize = 11.sp)
                }
              }

              val preview = when {
                model.lyricsLoading -> "正在同步歌词…"
                model.lyricsSynced && model.lyricLines.isNotEmpty() -> model.lyricLines[activeIdx.coerceAtLeast(0)].text
                else -> model.plainLyric.lineSequence().firstOrNull().orEmpty().ifBlank { "点击查看歌词" }
              }
              Column(
                Modifier
                  .fillMaxWidth()
                  .clip(RoundedCornerShape(16.dp))
                  .background(glassTint)
                  .border(0.7.dp, tc(Color(0x28FFFFFF)), RoundedCornerShape(16.dp))
                  .clickable { model.lyricsMode = true }
                  .padding(horizontal = 16.dp, vertical = 10.dp)
              ) {
                Text(preview, color = tc(Color(0xFFF6F3FB)), fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                val trans = if (model.showTranslation && activeIdx in model.lyricLines.indices) model.lyricLines[activeIdx].translation else ""
                if (trans.isNotEmpty()) Text(trans, color = accent, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
              }
            }
          } else {
            // AMLL Word-by-Word + Duet Lyrics Stage
            Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
              Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                AsyncImage(song.cover, null, Modifier.size(40.dp).clip(RoundedCornerShape(10.dp)).clickable { model.lyricsMode = false }, contentScale = ContentScale.Crop)
                Column(Modifier.weight(1f).clickable { model.lyricsMode = false }) {
                  Text(song.title, color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                  Text(song.artists, color = tc(Color(0xFFCBC5D6)), fontSize = 12.sp, maxLines = 1)
                }
                MiniToggle(
                  label = if (model.lyricSourcePref == LyricSourcePref.AUTO) (if (model.activeLyricSource == "amll") "AMLL" else "自动") else "网易云",
                  active = model.activeLyricSource == "amll",
                  accent = accent
                ) {
                  model.setLyricSource(if (model.lyricSourcePref == LyricSourcePref.AUTO) LyricSourcePref.NETEASE else LyricSourcePref.AUTO)
                }
                MiniToggle("译", model.showTranslation, accent) { model.toggleTranslation() }
                MiniToggle("音", model.showRomanization, accent) { model.toggleRomanization() }
              }

              if (model.lyricsLoading) {
                Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = accent) }
              } else if (model.lyricsSynced && model.lyricLines.isNotEmpty()) {
                SyncedLyricList(model, activeIdx, accent, compact = false, modifier = Modifier.weight(1f).fillMaxWidth())
              } else {
              Box(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = 20.dp)) {
                Text(model.plainLyric.ifBlank { "暂无歌词" }, color = tc(Color(0xFFEAE6F2)), fontSize = 18.sp, lineHeight = 32.sp)
              }
            }
          }
          }
        }

        // Slider & Transport Controls
        var dragging by remember { mutableStateOf(false) }
        var dragPos by remember { mutableFloatStateOf(0f) }
        val shownPos = if (dragging) dragPos else model.elapsedMs.toFloat()

        Column {
          if (model.mixing) Text("AutoMix", color = accent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
          Slider(
            modifier = if (model.mixing) Modifier.shadow(12.dp, CircleShape, false, accent, accent) else Modifier,
            value = shownPos.coerceIn(0f, model.durationMs.coerceAtLeast(1L).toFloat()),
            onValueChange = { dragging = true; dragPos = it },
            valueRange = 0f..model.durationMs.coerceAtLeast(1L).toFloat(),
            onValueChangeFinished = { model.seekTo(dragPos.toLong()); dragging = false },
            colors = SliderDefaults.colors(thumbColor = tc(Color.White), activeTrackColor = accent, inactiveTrackColor = tc(Color(0x30FFFFFF)))
          )
          Row(Modifier.fillMaxWidth()) {
            Text(Catalog.formatTime(shownPos.toLong()), color = tc(Color(0xFFB8B2C4)), fontSize = 11.sp)
            Spacer(Modifier.weight(1f))
            Text(Catalog.formatTime(model.durationMs), color = tc(Color(0xFFB8B2C4)), fontSize = 11.sp)
          }
        }

        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
          IconButton(onClick = { model.cyclePlayMode() }) {
            Icon(
              when (model.playMode) {
                PlayMode.REPEAT -> Icons.Rounded.RepeatOne
                PlayMode.SHUFFLE -> Icons.Rounded.Shuffle
                PlayMode.SEQUENTIAL -> Icons.Rounded.PlaylistPlay
                PlayMode.LOOP -> Icons.Rounded.Repeat
              },
              null,
              tint = if (model.playMode == PlayMode.LOOP && !model.heartbeatActive) tc(Color(0xFFC4BED0)) else accent
            )
          }
          IconButton(onClick = { model.stepTrack(-1) }, modifier = Modifier.size(52.dp)) {
            Icon(Icons.Rounded.SkipPrevious, null, tint = tc(Color.White), modifier = Modifier.size(34.dp))
          }
          IconButton(
            onClick = { model.togglePlay() },
            modifier = Modifier.size(66.dp).clip(CircleShape).background(tc(Color.White))
          ) {
            Icon(if (model.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null, tint = tc(Color(0xFF141018)), modifier = Modifier.size(34.dp))
          }
          IconButton(onClick = { model.stepTrack(1) }, modifier = Modifier.size(52.dp)) {
            Icon(Icons.Rounded.SkipNext, null, tint = tc(Color.White), modifier = Modifier.size(34.dp))
          }
          IconButton(onClick = { model.queueSheetOpen = true }) {
            Icon(Icons.AutoMirrored.Rounded.QueueMusic, null, tint = if (model.queueSheetOpen) accent else tc(Color(0xFFC4BED0)))
          }
        }
      }
    }
    }

    if (model.queueSheetOpen) {
      Box(Modifier.fillMaxSize().background(tc(Color(0x80000000))).clickable { model.queueSheetOpen = false }) {
        Column(
          Modifier
            .align(Alignment.BottomCenter)
            .fillMaxWidth()
            .fillMaxHeight(0.62f)
            .clip(RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp))
            .background(dockTint)
            .clickable(enabled = false) {}
            .navigationBarsPadding()
            .padding(16.dp)
        ) {
          Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("播放队列 · ${model.queue.size} 首", color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 17.sp, modifier = Modifier.weight(1f))
            val badge = model.sleepTimerBadge()
            if (badge.isNotEmpty()) {
              Box(
                Modifier.clip(RoundedCornerShape(10.dp)).background(tc(Color(0x20FFFFFF))).clickable { model.settingsOpen = true }.padding(horizontal = 8.dp, vertical = 4.dp)
              ) {
                Text(badge, color = accent, fontSize = 11.sp, fontWeight = FontWeight.Bold)
              }
            }
            if (model.queue.size > 1) {
              Box(
                Modifier.clip(RoundedCornerShape(10.dp)).background(tc(Color(0x18FFFFFF))).clickable { model.clearUpcomingQueue() }.padding(horizontal = 8.dp, vertical = 4.dp)
              ) {
                Text("清空待播", color = tc(Color(0xFFB0AAB9)), fontSize = 12.sp)
              }
            }
            IconButton(onClick = { model.queueSheetOpen = false }) { Icon(Icons.Rounded.Close, null, tint = tc(Color.White)) }
          }
          LazyColumn(Modifier.weight(1f)) {
            itemsIndexed(model.queue, key = { idx, s -> "qd-$idx-${s.id}" }) { idx, s ->
              Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { TrackRow(s, idx, model.queue, showIndex = true, model = model, accent = accent) }
                if (idx != model.currentIndex) {
                  IconButton(onClick = { model.removeQueueAt(idx) }, modifier = Modifier.size(32.dp)) {
                    Icon(Icons.Rounded.Close, null, tint = tc(Color(0xFF8E889C)), modifier = Modifier.size(16.dp))
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}

@Composable
private fun MiniToggle(label: String, active: Boolean, accent: Color, onClick: () -> Unit) {
  Box(
    Modifier
      .clip(RoundedCornerShape(12.dp))
      .background(if (active) accent else tc(Color(0x26FFFFFF)))
      .clickable(onClick = onClick)
      .padding(horizontal = 9.dp, vertical = 5.dp)
  ) {
    Text(label, color = if (active) tc(Color(0xFF141018)) else tc(Color(0xFFECE8F3)), fontSize = 11.sp, fontWeight = FontWeight.Bold)
  }
}

@Composable
private fun QrLoginDialog(model: MusicModel, accent: Color, dockTint: Color) {
  val qrBitmap = remember(model.qrUrl) { if (model.qrUrl.isNotEmpty()) generateQrBitmap(model.qrUrl) else null }
  val tabs = listOf("验证码", "网页", "扫码", "Cookie")
  Dialog(onDismissRequest = { model.closeQrLogin() }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(28.dp))
        .background(tc(Color(0xF016131D)))
        .border(0.9.dp, tc(Color(0x3CFFFFFF)), RoundedCornerShape(28.dp))
        .padding(20.dp),
      horizontalAlignment = Alignment.CenterHorizontally,
      verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("登录网易云音乐", color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 18.sp, modifier = Modifier.weight(1f))
        IconButton(onClick = { model.closeQrLogin() }) { Icon(Icons.Rounded.Close, null, tint = tc(Color.White)) }
      }

      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        tabs.forEachIndexed { idx, label ->
          val active = model.loginTab == idx
          Box(
            Modifier
              .weight(1f)
              .clip(RoundedCornerShape(14.dp))
              .background(if (active) accent else tc(Color(0x22FFFFFF)))
              .clickable { model.switchLoginTab(idx) }
              .padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) tc(Color(0xFF141018)) else tc(Color(0xFFE6E2EE)), fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      when (model.loginTab) {
        0 -> {
          OutlinedTextField(
            value = model.phoneInput,
            onValueChange = { model.phoneInput = it },
            placeholder = { Text("输入 11 位中国大陆手机号") },
            singleLine = true,
            modifier = Modifier.fillMaxWidth()
          )
          Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            OutlinedTextField(
              value = model.captchaInput,
              onValueChange = { model.captchaInput = it },
              placeholder = { Text("短信验证码") },
              singleLine = true,
              modifier = Modifier.weight(1f)
            )
            Button(
              onClick = { model.requestSmsCode() },
              enabled = model.smsCooldown == 0 && !model.loginBusy,
              colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = tc(Color(0xFF141018)))
            ) {
              Text(if (model.smsCooldown > 0) "${model.smsCooldown}s" else "获取", fontWeight = FontWeight.Bold)
            }
          }
          Button(
            onClick = { model.submitSmsLogin() },
            enabled = !model.loginBusy,
            modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = tc(Color(0xFF141018)))
          ) {
            Text(if (model.loginBusy) "正在登录…" else "验证码登录", fontWeight = FontWeight.Bold)
          }
          Text("遇滑块风控时可切到「网页」直接完成官方登录", color = tc(Color(0xFF9F99AD)), fontSize = 11.sp)
        }
        1 -> {
          AndroidView(
            factory = { ctx ->
              WebView(ctx).apply {
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                CookieManager.getInstance().setAcceptCookie(true)
                CookieManager.getInstance().setAcceptThirdPartyCookies(this, true)
                webViewClient = object : WebViewClient() {
                  override fun onPageFinished(view: WebView?, url: String?) {
                    model.syncWebViewCookies(manual = false)
                  }
                }
                loadUrl("https://y.music.163.com/m/login")
              }
            },
            modifier = Modifier.fillMaxWidth().height(340.dp).clip(RoundedCornerShape(16.dp))
          )
          Button(
            onClick = { model.syncWebViewCookies(manual = true) },
            modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = tc(Color(0xFF141018)))
          ) {
            Text("我已完成登录 · 同步账号", fontWeight = FontWeight.Bold)
          }
        }
        2 -> {
          Box(
            Modifier.size(210.dp).clip(RoundedCornerShape(20.dp)).background(Color.White),
            contentAlignment = Alignment.Center
          ) {
            if (qrBitmap != null) Image(qrBitmap, null, Modifier.size(188.dp))
            else CircularProgressIndicator(color = accent)
          }
          Text(model.qrStatus, color = tc(Color(0xFFEAE6F2)), fontSize = 13.sp, textAlign = TextAlign.Center)
          Button(
            onClick = { model.startQrFlow() },
            colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = tc(Color(0xFF141018)))
          ) {
            Text(if (model.qrExpired) "刷新二维码" else "重新生成", fontWeight = FontWeight.Bold)
          }
        }
        else -> {
          OutlinedTextField(
            value = model.cookieInput,
            onValueChange = { model.cookieInput = it },
            placeholder = { Text("粘贴 MUSIC_U 值或完整 Cookie") },
            minLines = 3,
            maxLines = 5,
            modifier = Modifier.fillMaxWidth()
          )
          Button(
            onClick = { model.submitCookieLogin() },
            enabled = !model.loginBusy,
            modifier = Modifier.fillMaxWidth(),
            colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = tc(Color(0xFF141018)))
          ) {
            Text(if (model.loginBusy) "正在验证…" else "导入并登录", fontWeight = FontWeight.Bold)
          }
        }
      }

      if (model.loginError.isNotEmpty()) {
        Text(model.loginError, color = tc(Color(0xFFFF9E9E)), fontSize = 12.sp, textAlign = TextAlign.Center)
      }
    }
  }
}

@Composable
private fun SettingsDialog(model: MusicModel, accent: Color, dockTint: Color) {
  Dialog(onDismissRequest = { model.settingsOpen = false }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(28.dp))
        .background(dockTint)
        .border(0.9.dp, tc(Color(0x3CFFFFFF)), RoundedCornerShape(28.dp))
        .verticalScroll(rememberScrollState())
        .padding(20.dp),
      verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("设置与账号", color = tc(Color.White), fontWeight = FontWeight.Bold, fontSize = 19.sp, modifier = Modifier.weight(1f))
        IconButton(onClick = { model.settingsOpen = false }) { Icon(Icons.Rounded.Close, null, tint = tc(Color.White)) }
      }
      Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(tc(Color(0x18FFFFFF))).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
      ) {
        Column(Modifier.weight(1f)) {
          Text(model.account?.nickname ?: "未登录（游客模式）", color = tc(Color.White), fontWeight = FontWeight.Bold)
          Text(if (model.account != null) "已登录网易云账号" else "扫码同步日推、歌单与红心", color = tc(Color(0xFFB0AAB9)), fontSize = 12.sp)
        }
        Button(
          onClick = { if (model.account != null) model.logout() else model.openQrLogin() },
          colors = ButtonDefaults.buttonColors(containerColor = if (model.account != null) tc(Color(0x38FF5252)) else accent, contentColor = if (model.account != null) tc(Color(0xFFFF9E9E)) else tc(Color(0xFF141018)))
        ) {
          Text(if (model.account != null) "退出" else "登录", fontWeight = FontWeight.Bold)
        }
      }

      Text("外观主题", color = tc(Color(0xFFEAE6F2)), fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf("system" to "跟随系统", "light" to "浅色", "dark" to "深色").forEach { (mode, label) ->
          val active = model.themeMode == mode
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (active) accent else tc(Color(0x20FFFFFF))).clickable { model.updateThemeMode(mode) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Text("默认播放音质", color = tc(Color(0xFFEAE6F2)), fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        AudioQuality.entries.forEach { q ->
          val active = model.playQuality == q
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (active) accent else tc(Color(0x20FFFFFF))).clickable { model.updatePlayQuality(q) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(q.label, color = if (active) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Text("默认下载音质", color = tc(Color(0xFFEAE6F2)), fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        AudioQuality.entries.forEach { q ->
          val active = model.downloadQuality == q
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (active) accent else tc(Color(0x20FFFFFF))).clickable { model.updateDownloadQuality(q) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(q.label, color = if (active) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Text("歌词偏好", color = tc(Color(0xFFEAE6F2)), fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        listOf(LyricSourcePref.AUTO to "AMLL 优先", LyricSourcePref.NETEASE to "仅网易云").forEach { (pref, label) ->
          val active = model.lyricSourcePref == pref
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (active) accent else tc(Color(0x20FFFFFF))).clickable { model.setLyricSource(pref) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(
          Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (model.showTranslation) accent else tc(Color(0x20FFFFFF))).clickable { model.toggleTranslation() }.padding(vertical = 8.dp),
          contentAlignment = Alignment.Center
        ) {
          Text(if (model.showTranslation) "显示译文：开" else "显示译文：关", color = if (model.showTranslation) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 12.sp)
        }
        Box(
          Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).background(if (model.showRomanization) accent else tc(Color(0x20FFFFFF))).clickable { model.toggleRomanization() }.padding(vertical = 8.dp),
          contentAlignment = Alignment.Center
        ) {
          Text(if (model.showRomanization) "罗马音：开" else "罗马音：关", color = if (model.showRomanization) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 12.sp)
        }
      }

      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("AutoMix 智能衔接", color = tc(Color.White), modifier = Modifier.weight(1f))
        Switch(checked = model.autoMix, onCheckedChange = model::enableAutoMix)
      }
      Text("平滑淡入淡出", color = tc(Color(0xFFEAE6F2)), fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf(0 to "关闭", 2 to "2秒", 4 to "4秒", 6 to "6秒").forEach { (sec, label) ->
          val active = model.fadeWindow == sec
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(if (active) accent else tc(Color(0x20FFFFFF))).clickable { model.updateFadeSeconds(sec) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Text("播放倍速", color = tc(Color(0xFFEAE6F2)), fontWeight = FontWeight.Bold, fontSize = 14.sp)
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf(0.75f to "0.75x", 1.0f to "1.0x", 1.25f to "1.25x", 1.5f to "1.5x").forEach { (rate, label) ->
          val active = model.playbackSpeed == rate
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(if (active) accent else tc(Color(0x20FFFFFF))).clickable { model.updatePlaybackSpeed(rate) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 12.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("定时关闭", color = tc(Color(0xFFEAE6F2)), fontWeight = FontWeight.Bold, fontSize = 14.sp, modifier = Modifier.weight(1f))
        val slp = model.sleepTimerBadge()
        if (slp.isNotEmpty()) Text(slp, color = accent, fontSize = 12.sp, fontWeight = FontWeight.Bold)
      }
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf("off" to "关闭", "15" to "15分", "30" to "30分", "60" to "60分", "track" to "本首后").forEach { (key, label) ->
          val active = model.sleepMode == key
          Box(
            Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).background(if (active) accent else tc(Color(0x20FFFFFF))).clickable { model.setSleepTimer(key) }.padding(vertical = 8.dp),
            contentAlignment = Alignment.Center
          ) {
            Text(label, color = if (active) tc(Color(0xFF141018)) else tc(Color.White), fontSize = 11.sp, fontWeight = FontWeight.Bold)
          }
        }
      }

      Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(tc(Color(0x16FFFFFF))).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
      ) {
        Column(Modifier.weight(1f)) {
          Text("本地缓存", color = tc(Color(0xFFEAE6F2)), fontWeight = FontWeight.Bold, fontSize = 14.sp)
          Text("歌词 ${formatBytes(model.lyricCacheBytes)} · 离线 ${formatBytes(model.totalDownloadBytes())}", color = tc(Color(0xFFA8A2B3)), fontSize = 11.sp)
        }
        Box(
          Modifier.clip(RoundedCornerShape(12.dp)).background(tc(Color(0x26FFFFFF))).clickable { model.clearLyricCache() }.padding(horizontal = 12.dp, vertical = 6.dp)
        ) {
          Text("清理歌词", color = tc(Color.White), fontSize = 12.sp, fontWeight = FontWeight.Bold)
        }
      }
    }
  }
}

@Composable
private fun QualityPickerDialog(model: MusicModel, accent: Color, dockTint: Color) {
  Dialog(onDismissRequest = { model.qualitySheetOpen = false }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(24.dp))
        .background(dockTint)
        .border(0.9.dp, tc(Color(0x38FFFFFF)), RoundedCornerShape(24.dp))
        .padding(18.dp),
      verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
          Text("选择播放音质", color = tc(Color.White), fontSize = 18.sp, fontWeight = FontWeight.Bold)
          Text(
            if (model.isLocalPlayback) "当前正在播放本地离线音频（${model.actualQuality.label}）" else "当前流媒体：${model.actualQuality.label}",
            color = tc(Color(0xFF9E98AA)),
            fontSize = 12.sp
          )
        }
        IconButton(onClick = { model.qualitySheetOpen = false }) {
          Icon(Icons.Rounded.Close, null, tint = tc(Color(0xFFB0AAB9)))
        }
      }
      AudioQuality.entries.forEach { q ->
        val active = model.playQuality == q
        Row(
          Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(if (active) tc(Color(0x24FFFFFF)) else tc(Color(0x12FFFFFF)))
            .clickable {
              model.qualitySheetOpen = false
              if (model.playQuality != q) model.updatePlayQuality(q)
            }
            .padding(horizontal = 14.dp, vertical = 12.dp),
          verticalAlignment = Alignment.CenterVertically,
          horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
          Column(Modifier.weight(1f)) {
            Text(q.label, color = if (active) accent else tc(Color.White), fontSize = 15.sp, fontWeight = if (active) FontWeight.Bold else FontWeight.Medium)
            Text(q.subtitle, color = tc(Color(0xFF9E98AA)), fontSize = 12.sp)
          }
          if (active) {
            Icon(Icons.Rounded.Check, null, tint = accent, modifier = Modifier.size(18.dp))
          }
        }
      }
    }
  }
}

@Composable
private fun CreatePlaylistDialog(model: MusicModel, accent: Color, dockTint: Color) {
  var name by remember { mutableStateOf("") }
  var isPrivate by remember { mutableStateOf(false) }
  Dialog(onDismissRequest = { model.createPlaylistOpen = false }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(24.dp))
        .background(dockTint)
        .border(0.9.dp, tc(Color(0x38FFFFFF)), RoundedCornerShape(24.dp))
        .padding(20.dp),
      verticalArrangement = Arrangement.spacedBy(14.dp)
    ) {
      Text("新建歌单", color = tc(Color.White), fontSize = 18.sp, fontWeight = FontWeight.Bold)
      OutlinedTextField(
        value = name,
        onValueChange = { if (it.length <= 40) name = it },
        singleLine = true,
        placeholder = { Text("输入歌单名称（最多 40 字）", color = tc(Color(0xFF8A8497))) },
        modifier = Modifier.fillMaxWidth()
      )
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text("设为隐私歌单", color = tc(Color(0xFFDFDAE8)), fontSize = 14.sp, modifier = Modifier.weight(1f))
        Switch(checked = isPrivate, onCheckedChange = { isPrivate = it })
      }
      Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        OutlinedButton(onClick = { model.createPlaylistOpen = false }, modifier = Modifier.weight(1f)) {
          Text("取消", color = tc(Color(0xFFCFC9DA)))
        }
        Button(
          onClick = { model.submitCreatePlaylist(name, isPrivate) },
          enabled = !model.playlistActionBusy,
          colors = ButtonDefaults.buttonColors(containerColor = accent, contentColor = tc(Color(0xFF141018))),
          modifier = Modifier.weight(1f)
        ) {
          Text(if (model.playlistActionBusy) "创建中…" else "创建", fontWeight = FontWeight.Bold)
        }
      }
    }
  }
}

@Composable
private fun PlaylistPickerDialog(model: MusicModel, song: Song?, batch: List<Song>, accent: Color, dockTint: Color) {
  val created = model.userPlaylists.filter { it.group == "created" }
  Dialog(onDismissRequest = {
    model.playlistPickerSong = null
    model.playlistPickerBatch = emptyList()
  }) {
    Column(
      Modifier
        .fillMaxWidth()
        .clip(RoundedCornerShape(24.dp))
        .background(dockTint)
        .border(0.9.dp, tc(Color(0x38FFFFFF)), RoundedCornerShape(24.dp))
        .padding(18.dp),
      verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
      Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
          Text("添加到歌单", color = tc(Color.White), fontSize = 18.sp, fontWeight = FontWeight.Bold)
          Text(
            if (batch.isNotEmpty()) "已选 ${batch.size} 首歌曲" else song?.title.orEmpty(),
            color = tc(Color(0xFFA8A2B3)),
            fontSize = 12.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
          )
        }
        TextButton(onClick = {
          model.playlistPickerSong = null
          model.playlistPickerBatch = emptyList()
          model.createPlaylistOpen = true
        }) {
          Text("+ 新建", color = accent, fontWeight = FontWeight.Bold)
        }
      }
      if (created.isEmpty()) {
        Text("还没有自建歌单，点右上角「+ 新建」创建一个", color = tc(Color(0xFF9B95A6)), fontSize = 13.sp, modifier = Modifier.padding(vertical = 16.dp))
      } else {
        Column(Modifier.heightIn(max = 320.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(6.dp)) {
          created.forEach { pl ->
            Row(
              Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(tc(Color(0x16FFFFFF)))
                .clickable {
                  if (batch.isNotEmpty()) model.addBatchToPlaylist(pl, batch)
                  else if (song != null) model.addSongToPlaylist(pl, song)
                }
                .padding(horizontal = 10.dp, vertical = 8.dp),
              verticalAlignment = Alignment.CenterVertically,
              horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
              AsyncImage(pl.cover, null, Modifier.size(44.dp).clip(RoundedCornerShape(8.dp)), contentScale = ContentScale.Crop)
              Column(Modifier.weight(1f)) {
                Text(pl.name, color = tc(Color.White), fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(pl.subtitle, color = tc(Color(0xFF9B95A6)), fontSize = 11.sp)
              }
              Icon(Icons.Rounded.AddCircleOutline, null, tint = accent)
            }
          }
        }
      }
    }
  }
}
