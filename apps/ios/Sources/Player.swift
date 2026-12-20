import AVFoundation
import MediaPlayer
import SwiftUI
import UIKit
import WebKit

@MainActor
final class Player: ObservableObject {
  let store = LocalStore()

  // Navigation
  @Published var activeTab = 0
  @Published var homeFilter = 0
  @Published var librarySegment = 0
  @Published var searchKind: SearchKind = .tracks

  // Account & Multi-method Login
  @Published var account: AccountInfo?
  @Published var qrOpen = false
  @Published var loginTab = 0
  @Published var qrUrl = ""
  @Published var qrStatus = "正在生成登录二维码…"
  @Published var qrExpired = false
  @Published var phoneInput = ""
  @Published var captchaInput = ""
  @Published var smsCooldown = 0
  @Published var cookieInput = ""
  @Published var loginBusy = false
  @Published var loginError = ""
  @Published var settingsOpen = false
  @Published var dailySongs: [Song] = []
  @Published var userPlaylists: [PlaylistSummary] = []
  @Published var heartbeatActive = false

  // Discovery, Playlist & Artist
  @Published var homeLoading = true
  @Published var homeError = ""
  @Published var recommendedPlaylists: [PlaylistSummary] = []
  @Published var topCharts: [PlaylistSummary] = []
  @Published var newSongs: [Song] = []
  @Published var activePlaylist: PlaylistDetail?
  @Published var playlistFilter = ""
  @Published var playlistSelectMode = false
  @Published var selectedTrackIds: Set<Int64> = []
  @Published var playlistLoading = false
  @Published var activeArtist: ArtistDetail?
  @Published var artistLoading = false

  // Search
  @Published var query = ""
  @Published var songResults: [Song] = []
  @Published var artistResults: [ArtistRef] = []
  @Published var playlistResults: [PlaylistSummary] = []
  @Published var searching = false
  @Published var searchMessage = ""
  @Published var recentQueries = ["周杰伦", "陈奕迅", "林俊杰", "Taylor Swift"]

  // Playback & Queue
  @Published var queue: [Song] = []
  @Published var currentIndex = -1
  @Published var selected: Song?
  @Published var playing = false
  @Published var elapsed = 0.0
  @Published var duration = 1.0
  @Published var playMode: PlayMode = .loop
  @Published var playQuality: AudioQuality = .exhigh
  @Published var actualQuality: AudioQuality = .exhigh
  @Published var isTrialStream = false
  @Published var isLocalPlayback = false
  @Published var downloadQuality: AudioQuality = .lossless
  @Published var downloadingIds: Set<Int64> = []
  @Published var banner = ""

  // Lyrics & Theme
  @Published var expanded = false
  @Published var lyricsMode = false
  @Published var queueSheetOpen = false
  @Published var qualitySheetOpen = false
  @Published var lyricCacheBytes: Int64 = 0
  @Published var lyricSourcePref: LyricSourcePref = .auto
  @Published var activeLyricSource = "netease"
  @Published var showTranslation = true
  @Published var showRomanization = false
  @Published var lyricLines: [LyricLine] = []
  @Published var plainLyric = ""
  @Published var lyricsSynced = false
  @Published var lyricsLoading = false
  @Published var palette: CoverPalette = .defaultPalette

  // Library
  @Published var recentTracks: [Song] = []
  @Published var likedIds: Set<Int64> = []
  @Published var likedSongs: [Song] = []
  @Published var downloads: [DownloadedItem] = []
  @Published var createPlaylistOpen = false
  @Published var playlistPickerSong: Song?
  @Published var playlistPickerBatch: [Song] = []
  @Published var playlistActionBusy = false

  // Sleep timer, fade, speed & theme
  @Published var sleepMode = "off"
  @Published var sleepRemainingSec = 0
  @Published var fadeSeconds = 2
  @Published var playbackSpeed: Float = 1.0
  @Published var themeMode = "system"

  var preferredColorScheme: ColorScheme? {
    switch themeMode {
    case "light": return .light
    case "dark": return .dark
    default: return nil
    }
  }

  private var audio = AVPlayer()
  @Published var autoMix = UserDefaults.standard.bool(forKey: "yt_autoMix") {
    didSet {
      UserDefaults.standard.set(autoMix, forKey: "yt_autoMix")
      cancelMix()
    }
  }
  @Published private(set) var mixing = false
  var fadeWindow: Int { autoMix && fadeSeconds == 0 ? 4 : fadeSeconds }
  private var deck: MixDeck?
  private var mixTask: Task<Void, Never>?

  private func cancelMix() {
    mixTask?.cancel()
    mixTask = nil
    deck?.player.pause()
    deck = nil
    mixing = false
    audio.volume = 1
  }

  private func tickMix() -> Bool {
    let left = duration - elapsed
    let window = Double(fadeWindow)
    guard autoMix, left <= 26, duration >= 30, !isTrialStream, playMode != .repeatOne,
          queue.count > 1, sleepMode != "track", audio.timeControlStatus == .playing,
          let source = (audio.currentItem?.asset as? AVURLAsset)?.url else {
      if mixTask != nil { cancelMix() }
      return false
    }
    if mixTask == nil && left > window + 0.5 {
      let index = nextIndex(step: 1, automatic: true)
      guard queue.indices.contains(index) else { return false }
      let song = queue[index]
      guard song.durationMs == 0 || song.durationMs >= 30000 else { return false }
      mixTask = Task {
        let next: MixDeck
        if let local = findDownload(song.id), let url = downloadFileURL(for: song.id) {
          next = MixDeck(index: index, id: song.id, url: url, quality: local.quality)
        } else {
          guard let stream = await Catalog.resolveStream(id: song.id, quality: playQuality),
                !stream.isTrial, !Task.isCancelled else { return }
          next = MixDeck(index: index, id: song.id, url: stream.url, quality: stream.quality)
        }
        guard !Task.isCancelled else { return }
        deck = next
        let outDurSec = max(30.0, duration)
        let inDurSec = song.durationMs > 0 ? max(30.0, Double(song.durationMs) / 1000.0) : 180.0
        if let planned = await MixDeck.plan(outUrl: source, outDurationSec: outDurSec, inUrl: next.url, inDurationSec: inDurSec, fadeSec: fadeWindow),
           !Task.isCancelled, next.window == 0 {
          next.plan = planned
          next.rate = computeBridgeRate(outPlaybackRate: planned.outPlaybackRate, progress: 0)
          if planned.inStartSec > 0.25 && !next.inSeekApplied {
            next.inSeekApplied = true
            await next.player.seek(to: CMTime(seconds: planned.inStartSec, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
          }
          return
        }
        guard let a = await MixDeck.grid(source), !Task.isCancelled,
              let b = await MixDeck.grid(next.url), !Task.isCancelled, next.window == 0 else { return }
        let ratio = b[0] / a[0]
        if (0.94...1.06).contains(ratio) {
          next.rate = Float(ratio)
          next.shift = (duration - window - a[1] + b[1] / ratio).truncatingRemainder(dividingBy: a[0])
        }
      }
    }
    guard let next = deck else { return false }
    guard queue.indices.contains(next.index), queue[next.index].id == next.id else { cancelMix(); return false }
    let plan = next.plan
    let shouldStart = plan != nil ? (elapsed >= plan!.outStartSec || left <= window) : (left <= window + next.shift)
    if next.window == 0 {
      guard shouldStart, next.player.currentItem?.status == .readyToPlay, left > 0.7 else { return false }
      next.window = plan != nil ? min(plan!.durationSec, left) : left
      next.startAtOutSec = elapsed
      let initRate = plan != nil ? computeBridgeRate(outPlaybackRate: plan!.outPlaybackRate, progress: 0) : next.rate
      next.lastAppliedRate = initRate
      next.player.playImmediately(atRate: playbackSpeed * initRate)
    }
    let progress = plan != nil
      ? max(0, min(1, (elapsed - next.startAtOutSec) / max(next.window, 0.001)))
      : max(0, min(1, 1 - left / max(next.window, 0.001)))
    let phase = progress * Double.pi / 2
    mixing = next.player.timeControlStatus == .playing && progress > 0
    if let plan, abs(plan.outPlaybackRate - 1) > 0.004 {
      let targetRate = computeBridgeRate(outPlaybackRate: plan.outPlaybackRate, progress: progress)
      if abs(targetRate - next.lastAppliedRate) >= 0.008 {
        next.lastAppliedRate = targetRate
        next.player.rate = playbackSpeed * targetRate
      }
    }
    let (outGain, inGain) = computeMixGains(loudnessRatio: plan?.loudnessRatio ?? 1, progress: progress)
    audio.volume = max(0, min(1, outGain * Float(cos(phase))))
    next.player.volume = max(0, min(1, inGain * Float(sin(phase))))
    if (progress >= 0.985 || left <= 0.12) && mixing {
      next.player.rate = playbackSpeed
      deck = nil
      playAt(next.index, resumeSeconds: next.player.currentTime().seconds, promoted: next)
    }
    return true
  }

  private var loadingTask: Task<Void, Never>?
  private var lyricTask: Task<Void, Never>?
  private var themeTask: Task<Void, Never>?
  private var searchTask: Task<Void, Never>?
  private var qrTask: Task<Void, Never>?
  private var bannerTask: Task<Void, Never>?
  private var sleepTask: Task<Void, Never>?
  private var fadeTask: Task<Void, Never>?
  private var consecutiveFailures = 0
  private var clock: Any?
  private var endedObserver: NSObjectProtocol?
  private var interruptionObserver: NSObjectProtocol?
  private var routeObserver: NSObjectProtocol?
  private var statusObs: NSKeyValueObservation?
  private var itemFailObs: NSKeyValueObservation?
  private var currentArtwork: MPMediaItemArtwork?

  init() {
    let prefs = store.load()
    playQuality = prefs.playQuality
    actualQuality = prefs.playQuality
    downloadQuality = prefs.downloadQuality
    lyricSourcePref = .auto
    showTranslation = prefs.showTranslation
    showRomanization = prefs.showRomanization
    fadeSeconds = prefs.fadeSeconds
    themeMode = prefs.themeMode
    recentTracks = prefs.recentTracks
    likedSongs = prefs.localLikedSongs
    likedIds = Set(prefs.localLikedSongs.map(\.id))
    downloads = prefs.downloads
    if !prefs.lastQueue.isEmpty && prefs.lastQueue.indices.contains(prefs.lastQueueIndex) {
      queue = prefs.lastQueue
      currentIndex = prefs.lastQueueIndex
      let restored = prefs.lastQueue[prefs.lastQueueIndex]
      selected = restored
      duration = max(1, Double(restored.durationMs) / 1000.0)
      loadLyrics(for: restored)
      themeTask = Task {
        let p = await CoverThemeExtractor.extract(from: restored.coverString)
        if !Task.isCancelled { palette = p }
      }
    }
    lyricCacheBytes = store.lyricCacheBytes()
    if !prefs.cookie.isEmpty {
      Catalog.setSessionCookie(prefs.cookie)
      Task { await restoreAccount() }
    }

    observePlayer()
    setupAudioObservers()
    setupRemoteCommands()
    Task { await loadHome() }
  }

  private func observePlayer() {
    let observedPlayer = audio
    clock = audio.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
      Task { @MainActor in
        guard let self, self.audio === observedPlayer else { return }
        if time.seconds.isFinite { self.elapsed = max(0, time.seconds) }
        if let len = self.audio.currentItem?.duration.seconds, len.isFinite, len > 0 {
          self.duration = len
        }
        if !self.tickMix() && self.fadeWindow > 0 && self.playing && self.fadeTask == nil && self.duration > Double(self.fadeWindow * 2) {
          let remaining = self.duration - self.elapsed
          let window = Double(self.fadeWindow)
          if remaining > 0 && remaining <= window {
            self.audio.volume = Float(max(0.04, min(1.0, remaining / window)))
          }
        }
      }
    }

    statusObs = audio.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
      Task { @MainActor in
        guard let self else { return }
        guard self.audio === observedPlayer else { return }
        self.playing = self.audio.timeControlStatus != .paused
        if !self.playing && self.deck != nil { self.cancelMix() }
        self.updateNowPlayingInfo()
      }
    }

  }

  private func setupAudioObservers() {
    interruptionObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance(),
      queue: .main
    ) { [weak self] note in
      Task { @MainActor in
        guard let self,
              let info = note.userInfo,
              let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeRaw)
        else { return }
        if type == .began {
          self.audio.pause()
        } else if type == .ended,
                  let optRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                  AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume) {
          self.audio.play()
        }
      }
    }

    routeObserver = NotificationCenter.default.addObserver(
      forName: AVAudioSession.routeChangeNotification,
      object: AVAudioSession.sharedInstance(),
      queue: .main
    ) { [weak self] note in
      Task { @MainActor in
        guard let self,
              let info = note.userInfo,
              let reasonRaw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: reasonRaw) == .oldDeviceUnavailable
        else { return }
        self.audio.pause()
      }
    }
  }

  private func setupRemoteCommands() {
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.audio.play() }
      return .success
    }
    center.pauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.audio.pause() }
      return .success
    }
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.togglePlay() }
      return .success
    }
    center.nextTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.stepTrack(1) }
      return .success
    }
    center.previousTrackCommand.addTarget { [weak self] _ in
      Task { @MainActor in self?.stepTrack(-1) }
      return .success
    }
    center.changePlaybackPositionCommand.addTarget { [weak self] event in
      guard let pos = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
      Task { @MainActor in self?.seek(pos.positionTime) }
      return .success
    }
  }

  func showBanner(_ text: String) {
    banner = text
    bannerTask?.cancel()
    bannerTask = Task {
      try? await Task.sleep(nanoseconds: 2_400_000_000)
      if !Task.isCancelled { banner = "" }
    }
  }

  func loadHome() async {
    homeLoading = true
    homeError = ""
    async let playlists = (try? Catalog.fetchRecommendedPlaylists(limit: 12)) ?? []
    async let charts = (try? Catalog.fetchTopCharts(limit: 8)) ?? []
    async let songs = (try? Catalog.fetchNewSongs(limit: 12)) ?? []
    recommendedPlaylists = await playlists
    topCharts = await charts
    newSongs = await songs
    if recommendedPlaylists.isEmpty && topCharts.isEmpty && newSongs.isEmpty {
      homeError = "无法连接推荐内容，请检查网络后重试"
    }
    homeLoading = false
  }

  private func restoreAccount() async {
    account = try? await Catalog.fetchAccount()
    if let acc = account {
      async let daily = (try? Catalog.fetchDailyRecommendations()) ?? []
      async let pls = (try? Catalog.fetchUserPlaylists(uid: acc.id)) ?? []
      async let likes = (try? Catalog.fetchLikedIds(uid: acc.id)) ?? []
      dailySongs = await daily
      userPlaylists = await pls
      likedIds.formUnion(await likes)
    }
  }

  func openQrLogin(initialTab: Int = 0) {
    settingsOpen = false
    qrOpen = true
    loginTab = initialTab
    loginError = ""
    loginBusy = false
    if initialTab == 2 { startQrFlow() } else { qrTask?.cancel() }
  }

  func switchLoginTab(_ tab: Int) {
    loginTab = tab
    loginError = ""
    if tab == 2 { startQrFlow() } else { qrTask?.cancel() }
  }

  func startQrFlow() {
    qrExpired = false
    qrUrl = ""
    qrStatus = "正在生成登录二维码…"
    qrTask?.cancel()
    qrTask = Task {
      guard let key = try? await Catalog.createQrKey(), !key.isEmpty else {
        self.qrStatus = "获取二维码失败，请重试"
        self.qrExpired = true
        return
      }
      self.qrUrl = Catalog.qrLoginUrl(key)
      self.qrStatus = "请用网易云音乐 App 扫码登录"
      while !Task.isCancelled && self.qrOpen && self.loginTab == 2 {
        try? await Task.sleep(nanoseconds: 2_200_000_000)
        guard let res = try? await Catalog.checkQrLogin(key) else { continue }
        if res.status == "scanned" {
          self.qrStatus = res.nickname.isEmpty ? "已扫码，请在手机确认" : "已扫码（\(res.nickname)），请在手机确认"
        } else if res.status == "expired" {
          self.qrStatus = "二维码已过期，点击刷新"
          self.qrExpired = true
          break
        } else if res.status == "authorized" {
          await self.completeLoginWithCookie(res.cookie)
          break
        }
      }
    }
  }

  func completeLoginWithCookie(_ cookie: String) async {
    guard !cookie.isEmpty else {
      loginError = "未获取到登录凭证（MUSIC_U），请改用网页或 Cookie 登录"
      return
    }
    let res = await Catalog.loginWithCookie(cookie)
    if res.ok, let acc = res.account {
      store.saveCookie(res.cookie)
      account = acc
      await restoreAccount()
      closeQrLogin()
      showBanner("欢迎回来，\(acc.nickname)")
    } else {
      loginError = res.message.isEmpty ? "登录状态校验未通过，请重试" : res.message
    }
  }

  func requestSmsCode() {
    guard smsCooldown == 0, !loginBusy else { return }
    loginError = ""
    loginBusy = true
    Task {
      let err = await Catalog.sendSmsCaptcha(phone: self.phoneInput)
      self.loginBusy = false
      if !err.isEmpty {
        self.loginError = err
      } else {
        self.showBanner("验证码已发送，请查收短信")
        self.smsCooldown = 60
        while self.smsCooldown > 0 {
          try? await Task.sleep(nanoseconds: 1_000_000_000)
          self.smsCooldown -= 1
        }
      }
    }
  }

  func submitSmsLogin() {
    guard !loginBusy else { return }
    loginError = ""
    loginBusy = true
    Task {
      let res = await Catalog.loginWithSms(phone: self.phoneInput, captcha: self.captchaInput)
      self.loginBusy = false
      if res.ok && !res.cookie.isEmpty {
        await self.completeLoginWithCookie(res.cookie)
      } else {
        self.loginError = res.message
      }
    }
  }

  func submitCookieLogin() {
    guard !loginBusy else { return }
    loginError = ""
    loginBusy = true
    Task {
      let res = await Catalog.loginWithCookie(self.cookieInput)
      self.loginBusy = false
      if res.ok, let acc = res.account {
        self.store.saveCookie(res.cookie)
        self.account = acc
        await self.restoreAccount()
        self.closeQrLogin()
        self.showBanner("欢迎回来，\(acc.nickname)")
      } else {
        self.loginError = res.message
      }
    }
  }

  func closeQrLogin() {
    qrTask?.cancel()
    qrOpen = false
    loginError = ""
  }

  func logout() {
    Catalog.setSessionCookie("")
    store.saveCookie("")
    if let cookies = HTTPCookieStorage.shared.cookies {
      for cookie in cookies where cookie.domain.contains("music.163.com") {
        HTTPCookieStorage.shared.deleteCookie(cookie)
      }
    }
    let webStore = WKWebsiteDataStore.default()
    webStore.httpCookieStore.getAllCookies { cookies in
      for cookie in cookies where cookie.domain.contains("music.163.com") {
        webStore.httpCookieStore.delete(cookie)
      }
    }
    webStore.removeData(
      ofTypes: [WKWebsiteDataTypeCookies, WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeSessionStorage],
      modifiedSince: .distantPast
    ) {}
    account = nil
    dailySongs = []
    userPlaylists = []
    heartbeatActive = false
    settingsOpen = false
    showBanner("已退出登录")
  }

  func startHeartbeat() {
    guard let acc = account else {
      showBanner("请先登录以使用心动模式")
      openQrLogin()
      return
    }
    showBanner("正在开启心动模式…")
    Task {
      if userPlaylists.isEmpty {
        userPlaylists = (try? await Catalog.fetchUserPlaylists(uid: acc.id)) ?? []
      }
      let likedPid = userPlaylists.first(where: { $0.group == "liked" })?.id ?? 0
      if likedIds.isEmpty {
        let fresh = (try? await Catalog.fetchLikedIds(uid: acc.id)) ?? []
        if !fresh.isEmpty { likedIds = fresh }
      }
      let seed: Int64
      if let cur = selected, likedIds.contains(cur.id) {
        seed = cur.id
      } else {
        seed = likedIds.randomElement() ?? 0
      }
      guard likedPid > 0, seed > 0 else {
        showBanner("请先红心收藏至少一首歌曲")
        return
      }
      var tracks = (try? await Catalog.fetchHeartbeatTracks(seedSongId: seed, likedPlaylistId: likedPid)) ?? []
      if tracks.isEmpty {
        let likedDetail = try? await Catalog.fetchPlaylistDetail(id: likedPid)
        var seen = Set<Int64>()
        tracks = ((likedDetail?.tracks ?? []) + dailySongs).filter { seen.insert($0.id).inserted }
      }
      if tracks.isEmpty {
        showBanner("暂时无法获取心动推荐列表")
      } else {
        heartbeatActive = true
        playMode = .loop
        playFromList(tracks, startIndex: 0, shuffleStart: false, keepHeartbeat: true)
        showBanner("心动模式已开启 · \(tracks.count) 首")
      }
    }
  }

  func isActiveCreatedPlaylist() -> Bool {
    guard account != nil, let pid = activePlaylist?.id else { return false }
    return userPlaylists.contains(where: { $0.id == pid && $0.group == "created" })
  }

  func openPlaylistPicker(_ song: Song) {
    guard account != nil else {
      showBanner("登录后可将歌曲加入歌单")
      openQrLogin()
      return
    }
    playlistPickerSong = song
  }

  func submitCreatePlaylist(name: String, isPrivate: Bool) {
    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty, !playlistActionBusy else { return }
    playlistActionBusy = true
    Task {
      defer { playlistActionBusy = false }
      let created = try? await Catalog.createUserPlaylist(name: clean, isPrivate: isPrivate)
      guard let created else {
        showBanner("创建歌单失败")
        return
      }
      createPlaylistOpen = false
      if let acc = account, let refreshed = try? await Catalog.fetchUserPlaylists(uid: acc.id), !refreshed.isEmpty {
        userPlaylists = refreshed
      } else {
        userPlaylists.insert(created, at: 0)
      }
      showBanner("已创建歌单「\(created.name)」")
    }
  }

  func deleteActivePlaylist() {
    guard let target = activePlaylist, isActiveCreatedPlaylist(), !playlistActionBusy else { return }
    playlistActionBusy = true
    Task {
      defer { playlistActionBusy = false }
      let ok = await Catalog.deleteUserPlaylist(id: target.id)
      guard ok else {
        showBanner("删除歌单失败")
        return
      }
      userPlaylists.removeAll { $0.id == target.id }
      activePlaylist = nil
      showBanner("已删除歌单「\(target.name)」")
    }
  }

  func addSongToPlaylist(_ playlist: PlaylistSummary, song: Song) {
    guard !playlistActionBusy else { return }
    playlistActionBusy = true
    Task {
      defer { playlistActionBusy = false }
      let ok = await Catalog.editPlaylistTracks(playlistId: playlist.id, songId: song.id, op: "add")
      guard ok else {
        showBanner("添加失败，歌曲可能已在歌单中")
        return
      }
      playlistPickerSong = nil
      showBanner("已添加到「\(playlist.name)」")
      if let acc = account, let refreshed = try? await Catalog.fetchUserPlaylists(uid: acc.id), !refreshed.isEmpty {
        userPlaylists = refreshed
      }
    }
  }

  func removeSongFromActivePlaylist(_ song: Song) {
    guard let active = activePlaylist, !playlistActionBusy else { return }
    if active.id == -103 {
      if let dl = findDownload(song.id) { deleteDownload(dl) }
      let remaining = active.tracks.filter { $0.id != song.id }
      activePlaylist = PlaylistDetail(id: active.id, name: active.name, cover: remaining.first?.cover ?? active.cover, description: active.description, tracks: remaining)
      return
    }
    guard isActiveCreatedPlaylist() else { return }
    playlistActionBusy = true
    Task {
      defer { playlistActionBusy = false }
      let ok = await Catalog.editPlaylistTracks(playlistId: active.id, songId: song.id, op: "del")
      guard ok else {
        showBanner("移出歌曲失败")
        return
      }
      let remaining = active.tracks.filter { $0.id != song.id }
      activePlaylist = PlaylistDetail(id: active.id, name: active.name, cover: active.cover, description: "\(remaining.count) 首歌曲", tracks: remaining)
      showBanner("已从「\(active.name)」移出")
      if let acc = account, let refreshed = try? await Catalog.fetchUserPlaylists(uid: acc.id), !refreshed.isEmpty {
        userPlaylists = refreshed
      }
    }
  }

  func openPlaylist(_ summary: PlaylistSummary) {
    activeArtist = nil
    playlistFilter = ""
    playlistSelectMode = false
    selectedTrackIds = []
    playlistLoading = true
    activePlaylist = PlaylistDetail(id: summary.id, name: summary.name, cover: summary.cover, description: summary.subtitle, tracks: [])
    Task {
      if let detail = try? await Catalog.fetchPlaylistDetail(id: summary.id) {
        activePlaylist = detail
      }
      playlistLoading = false
    }
  }

  func openVirtualPlaylist(id: Int64, name: String, description: String, tracks: [Song]) {
    activeArtist = nil
    playlistFilter = ""
    playlistSelectMode = false
    selectedTrackIds = []
    playlistLoading = false
    activePlaylist = PlaylistDetail(id: id, name: name, cover: tracks.first?.cover, description: description, tracks: tracks)
  }

  func filteredActivePlaylistTracks() -> [Song] {
    guard let all = activePlaylist?.tracks else { return [] }
    let q = playlistFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if q.isEmpty { return all }
    return all.filter {
      $0.name.lowercased().contains(q) || $0.artists.lowercased().contains(q) || $0.album.lowercased().contains(q)
    }
  }

  func exitPlaylistSelectMode() {
    playlistSelectMode = false
    selectedTrackIds = []
  }

  func toggleTrackSelection(_ id: Int64) {
    if selectedTrackIds.contains(id) { selectedTrackIds.remove(id) }
    else { selectedTrackIds.insert(id) }
  }

  func toggleSelectAllFiltered() {
    let visible = filteredActivePlaylistTracks()
    guard !visible.isEmpty else { return }
    if visible.allSatisfy({ selectedTrackIds.contains($0.id) }) {
      selectedTrackIds = []
    } else {
      selectedTrackIds = Set(visible.map(\.id))
    }
  }

  private func selectedSongs() -> [Song] {
    (activePlaylist?.tracks ?? []).filter { selectedTrackIds.contains($0.id) }
  }

  func batchEnqueueSelected() {
    let picked = selectedSongs()
    guard !picked.isEmpty else { showBanner("请先选择至少一首歌曲"); return }
    if queue.isEmpty {
      playFromList(picked, startIndex: 0)
    } else {
      let idx = min(max(0, currentIndex + 1), queue.count)
      queue.insert(contentsOf: picked, at: idx)
      persistQueueState()
    }
    exitPlaylistSelectMode()
    showBanner("已将 \(picked.count) 首加入下一首播放")
  }

  func openBatchPlaylistPicker() {
    let picked = selectedSongs()
    guard !picked.isEmpty else { showBanner("请先选择至少一首歌曲"); return }
    guard account != nil else {
      showBanner("登录后可将歌曲加入歌单")
      openQrLogin()
      return
    }
    playlistPickerSong = nil
    playlistPickerBatch = picked
  }

  func addBatchToPlaylist(_ playlist: PlaylistSummary, songs: [Song]) {
    guard !playlistActionBusy, !songs.isEmpty else { return }
    playlistActionBusy = true
    Task {
      defer { playlistActionBusy = false }
      let ok = await Catalog.editPlaylistTracksBatch(playlistId: playlist.id, songIds: songs.map(\.id), op: "add")
      guard ok else { showBanner("批量添加失败"); return }
      playlistPickerBatch = []
      exitPlaylistSelectMode()
      showBanner("已添加 \(songs.count) 首到「\(playlist.name)」")
      if let acc = account, let refreshed = try? await Catalog.fetchUserPlaylists(uid: acc.id), !refreshed.isEmpty {
        userPlaylists = refreshed
      }
    }
  }

  func batchDownloadSelected() {
    let picked = selectedSongs()
    guard !picked.isEmpty else { showBanner("请先选择至少一首歌曲"); return }
    exitPlaylistSelectMode()
    var queued = 0
    for song in picked {
      if findDownload(song.id) == nil && !downloadingIds.contains(song.id) {
        queued += 1
        downloadSong(song)
      }
    }
    showBanner(queued > 0 ? "开始批量下载 \(queued) 首歌曲…" : "所选歌曲均已离线下载")
  }

  func batchRemoveSelected() {
    guard let active = activePlaylist, !playlistActionBusy else { return }
    let picked = selectedSongs()
    guard !picked.isEmpty else { return }
    if active.id == -103 {
      for song in picked { if let dl = findDownload(song.id) { deleteDownload(dl) } }
      let idSet = Set(picked.map(\.id))
      let remaining = active.tracks.filter { !idSet.contains($0.id) }
      activePlaylist = PlaylistDetail(id: active.id, name: active.name, cover: remaining.first?.cover ?? active.cover, description: active.description, tracks: remaining)
      exitPlaylistSelectMode()
      showBanner("已删除 \(picked.count) 首离线下载")
      return
    }
    guard isActiveCreatedPlaylist() else { return }
    playlistActionBusy = true
    Task {
      defer { playlistActionBusy = false }
      let ids = picked.map(\.id)
      let ok = await Catalog.editPlaylistTracksBatch(playlistId: active.id, songIds: ids, op: "del")
      guard ok else { showBanner("批量移出失败"); return }
      let idSet = Set(ids)
      let remaining = active.tracks.filter { !idSet.contains($0.id) }
      activePlaylist = PlaylistDetail(id: active.id, name: active.name, cover: active.cover, description: "\(remaining.count) 首歌曲", tracks: remaining)
      exitPlaylistSelectMode()
      showBanner("已移出 \(ids.count) 首歌曲")
      if let acc = account, let refreshed = try? await Catalog.fetchUserPlaylists(uid: acc.id), !refreshed.isEmpty {
        userPlaylists = refreshed
      }
    }
  }

  private func persistQueueState() {
    let capped: [Song]
    let savedIdx: Int
    if queue.count <= 100 {
      capped = queue
      savedIdx = currentIndex
    } else {
      let start = max(0, min(currentIndex - 20, queue.count - 100))
      capped = Array(queue[start..<(start + 100)])
      savedIdx = max(0, min(currentIndex - start, capped.count - 1))
    }
    store.saveLastQueue(capped, index: savedIdx)
  }

  func clearUpcomingQueue() {
    guard queue.count > 1, queue.indices.contains(currentIndex) else { return }
    queue = [queue[currentIndex]]
    currentIndex = 0
    persistQueueState()
    showBanner("已清空待播队列")
  }

  func setFadeSeconds(_ sec: Int) {
    if autoMix && sec == 0 { return }
    cancelMix()
    fadeSeconds = sec
    store.saveFadeSeconds(sec)
    showBanner(sec > 0 ? "平滑淡入淡出：\(sec) 秒" : "已关闭淡入淡出")
  }

  func setPlaybackSpeed(_ rate: Float) {
    cancelMix()
    playbackSpeed = rate
    if playing { audio.rate = rate }
    showBanner("播放倍速：\(rate)x")
  }

  func setThemeMode(_ mode: String) {
    themeMode = mode
    store.saveThemeMode(mode)
    let label = mode == "light" ? "浅色模式" : (mode == "dark" ? "深色模式" : "跟随系统")
    showBanner("外观主题：\(label)")
  }

  private func rampVolumeIn() {
    fadeTask?.cancel()
    fadeTask = nil
    guard fadeWindow > 0 else {
      audio.volume = 1.0
      return
    }
    let total = min(Double(fadeWindow) * 0.4, 1.4)
    audio.volume = 0.06
    let start = Date()
    fadeTask = Task {
      while !Task.isCancelled && self.audio.rate > 0 {
        let ratio = min(1.0, Date().timeIntervalSince(start) / total)
        self.audio.volume = Float(0.06 + 0.94 * ratio)
        if ratio >= 1.0 { break }
        try? await Task.sleep(nanoseconds: 50_000_000)
      }
      self.fadeTask = nil
    }
  }

  func downloadFileURL(for songId: Int64) -> URL? {
    guard let item = findDownload(songId) else { return nil }
    let url = store.fileURL(for: item)
    return FileManager.default.fileExists(atPath: url.path) ? url : nil
  }

  func setSleepTimer(_ mode: String) {
    sleepTask?.cancel()
    sleepMode = mode
    if mode == "off" {
      sleepRemainingSec = 0
      showBanner("已关闭定时停止")
      return
    }
    if mode == "track" {
      sleepRemainingSec = 0
      showBanner("将在播完当前曲目后暂停")
      return
    }
    guard let mins = Int(mode), mins > 0 else { return }
    sleepRemainingSec = mins * 60
    showBanner("已设定时关闭：\(mins) 分钟")
    sleepTask = Task {
      while !Task.isCancelled && sleepRemainingSec > 0 {
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        if Task.isCancelled { return }
        sleepRemainingSec -= 1
      }
      if !Task.isCancelled {
        sleepMode = "off"
        audio.pause()
        showBanner("定时关闭已生效，祝好梦")
      }
    }
  }

  func sleepTimerBadge() -> String {
    if sleepMode == "track" { return "播完本首" }
    if sleepMode != "off" && sleepRemainingSec > 0 {
      return String(format: "%d:%02d", sleepRemainingSec / 60, sleepRemainingSec % 60)
    }
    return ""
  }

  func openDailyPlaylist() {
    guard !dailySongs.isEmpty else {
      showBanner("暂无每日推荐")
      return
    }
    openVirtualPlaylist(id: -100, name: "每日歌曲推荐", description: "根据你的音乐口味每日更新", tracks: dailySongs)
  }

  func openArtist(id: Int64, fallbackName: String = "艺人主页", fallbackCover: URL? = nil) {
    guard id > 0 else { return }
    activePlaylist = nil
    artistLoading = true
    activeArtist = ArtistDetail(id: id, name: fallbackName, cover: fallbackCover, description: "", songs: [])
    Task {
      if let detail = try? await Catalog.fetchArtistDetail(id: id) {
        activeArtist = detail
      }
      artistLoading = false
    }
  }

  func clearSearch() {
    searchTask?.cancel()
    query = ""
    searching = false
    searchMessage = ""
    songResults = []
    artistResults = []
    playlistResults = []
  }

  func totalDownloadBytes() -> Int64 {
    downloads.reduce(0) { $0 + $1.sizeBytes }
  }

  func clearLyricCache() {
    store.clearLyricCache()
    lyricCacheBytes = store.lyricCacheBytes()
    showBanner("已清理歌词缓存")
  }

  func runSearch(_ keyword: String? = nil) {
    let term = (keyword ?? query).trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty else { return }
    query = term
    recentQueries = Array(([term] + recentQueries.filter { $0 != term }).prefix(8))
    searchTask?.cancel()
    searching = true
    searchMessage = ""
    searchTask = Task {
      do {
        switch searchKind {
        case .tracks:
          let res = try await Catalog.searchSongs(term)
          try Task.checkCancellation()
          songResults = res
          searchMessage = res.isEmpty ? "没有找到相关歌曲" : ""
        case .artists:
          let res = try await Catalog.searchArtists(term)
          try Task.checkCancellation()
          artistResults = res
          searchMessage = res.isEmpty ? "没有找到相关艺人" : ""
        case .playlists:
          let res = try await Catalog.searchPlaylists(term)
          try Task.checkCancellation()
          playlistResults = res
          searchMessage = res.isEmpty ? "没有找到相关歌单" : ""
        }
      } catch {
        if !Task.isCancelled { searchMessage = "搜索失败，请检查网络" }
      }
      if !Task.isCancelled { searching = false }
    }
  }

  func isLiked(_ id: Int64) -> Bool { likedIds.contains(id) }

  func toggleLike(_ song: Song) {
    let willLike = !isLiked(song.id)
    if willLike {
      likedIds.insert(song.id)
      likedSongs = [song] + likedSongs.filter { $0.id != song.id }
      showBanner(account != nil ? "已同步红心到云端" : "已加入本机红心")
    } else {
      likedIds.remove(song.id)
      likedSongs.removeAll { $0.id == song.id }
      showBanner("已取消喜欢")
    }
    store.saveLocalLiked(likedSongs)
    if account != nil {
      Task { await Catalog.setCloudLiked(songId: song.id, liked: willLike) }
    }
  }

  func findDownload(_ id: Int64) -> DownloadedItem? { downloads.first { $0.song.id == id } }

  func downloadSong(_ song: Song) {
    if findDownload(song.id) != nil {
      showBanner("该歌曲已离线下载")
      return
    }
    guard !downloadingIds.contains(song.id) else { return }
    downloadingIds.insert(song.id)
    showBanner("开始下载（\(downloadQuality.label)）…")
    Task {
      defer { downloadingIds.remove(song.id) }
      let resolved = await Catalog.resolveStream(id: song.id, quality: downloadQuality)
      guard let resolved, !resolved.isTrial else {
        showBanner(resolved?.isTrial == true ? "当前账号无法下载完整音源（仅试听）" : "暂无可下载音源")
        return
      }
      do {
        let item = try await store.downloadTrack(song: song, url: resolved.url, quality: resolved.quality)
        downloads = [item] + downloads.filter { $0.song.id != song.id }
        store.saveDownloads(downloads)
        showBanner("下载完成 · \(item.quality.label)")
      } catch {
        showBanner("下载失败，请检查网络")
      }
    }
  }

  func deleteDownload(_ item: DownloadedItem) {
    store.deleteDownload(item)
    downloads.removeAll { $0.song.id == item.song.id }
    store.saveDownloads(downloads)
    showBanner("已删除本地下载")
  }

  func enqueueNext(_ song: Song) {
    if queue.isEmpty {
      playFromList([song], startIndex: 0)
      return
    }
    let idx = min(max(0, currentIndex + 1), queue.count)
    queue.insert(song, at: idx)
    persistQueueState()
    showBanner("已加入下一首：\(song.name)")
  }

  func removeQueueAt(_ idx: Int) {
    guard queue.indices.contains(idx), idx != currentIndex else { return }
    queue.remove(at: idx)
    if idx < currentIndex { currentIndex -= 1 }
    persistQueueState()
  }

  func cyclePlayMode() {
    cancelMix()
    if heartbeatActive {
      showBanner("心动模式下锁定列表循环")
      return
    }
    let all = PlayMode.allCases
    if let idx = all.firstIndex(of: playMode) {
      playMode = all[(idx + 1) % all.count]
      showBanner("播放方式：\(playMode.rawValue)")
    }
  }

  func setPlayQuality(_ quality: AudioQuality) {
    playQuality = quality
    store.savePlayQuality(quality)
    showBanner("默认播放音质：\(quality.label)")
    if selected != nil && !isLocalPlayback && currentIndex >= 0 {
      playAt(currentIndex, resumeSeconds: elapsed)
    }
  }

  func setDownloadQuality(_ quality: AudioQuality) {
    downloadQuality = quality
    store.saveDownloadQuality(quality)
    showBanner("默认下载音质：\(quality.label)")
  }

  func setLyricSource(_ pref: LyricSourcePref) {
    lyricSourcePref = pref
    store.saveLyricSource(pref)
    showBanner("歌词来源：\(pref.label)")
    if let song = selected { loadLyrics(for: song, forceRefresh: true) }
  }

  func toggleTranslation() {
    showTranslation.toggle()
    store.saveShowTranslation(showTranslation)
  }

  func toggleRomanization() {
    showRomanization.toggle()
    store.saveShowRomanization(showRomanization)
  }

  func playFromList(_ songs: [Song], startIndex: Int, shuffleStart: Bool = false, keepHeartbeat: Bool = false) {
    guard !songs.isEmpty else { return }
    if !keepHeartbeat { heartbeatActive = false }
    queue = songs
    if shuffleStart {
      if !keepHeartbeat { playMode = .shuffle }
      playAt(Int.random(in: songs.indices))
    } else {
      playAt(min(max(0, startIndex), songs.count - 1))
    }
  }

  private func nextIndex(step: Int, automatic: Bool) -> Int {
    guard !queue.isEmpty else { return -1 }
    if queue.count == 1 { return (automatic && playMode == .sequential) ? -1 : 0 }
    if playMode == .shuffle && !heartbeatActive {
      let pick = Int.random(in: queue.indices)
      return pick == currentIndex ? (pick + 1) % queue.count : pick
    }
    if automatic && playMode == .sequential && !heartbeatActive {
      let next = currentIndex + step
      return queue.indices.contains(next) ? next : -1
    }
    return (currentIndex + step + queue.count) % queue.count
  }

  func stepTrack(_ delta: Int) {
    let target = nextIndex(step: delta, automatic: false)
    if target >= 0 { playAt(target) }
  }

  func togglePlay() {
    if audio.currentItem == nil || audio.currentItem?.status == .failed {
      if currentIndex >= 0 { playAt(currentIndex) }
    } else if playing {
      fadeTask?.cancel()
      fadeTask = nil
      audio.pause()
    } else {
      if duration > 0 && elapsed >= duration - 0.25 { seek(0) }
      audio.play()
      if playbackSpeed != 1.0 { audio.rate = playbackSpeed }
      rampVolumeIn()
    }
  }

  func seek(_ seconds: Double) {
    cancelMix()
    let clamped = min(max(0, seconds), max(1, duration))
    audio.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
    elapsed = clamped
    updateNowPlayingInfo()
  }

  private func loadLyrics(for song: Song, forceRefresh: Bool = false) {
    lyricTask?.cancel()
    if !forceRefresh, let cached = store.readCachedLyrics(songId: song.id, pref: lyricSourcePref) {
      lyricLines = cached.lines
      plainLyric = cached.plain
      lyricsSynced = cached.synced
      activeLyricSource = cached.source
      lyricsLoading = false
      return
    }
    lyricsLoading = true
    lyricTask = Task {
      let parsed = await Catalog.fetchLyrics(id: song.id, sourcePref: lyricSourcePref, title: song.name, artists: song.artists)
      guard !Task.isCancelled else { return }
      lyricLines = parsed.lines
      plainLyric = parsed.plain
      lyricsSynced = parsed.synced
      activeLyricSource = parsed.source
      lyricsLoading = false
      store.writeCachedLyrics(songId: song.id, pref: lyricSourcePref, parsed: parsed)
      lyricCacheBytes = store.lyricCacheBytes()
    }
  }

  private func updateNowPlayingInfo() {
    guard let song = selected else { return }
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: song.name,
      MPMediaItemPropertyArtist: song.artists,
      MPMediaItemPropertyAlbumTitle: song.album,
      MPMediaItemPropertyPlaybackDuration: max(1, duration),
      MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0
    ]
    if let art = currentArtwork {
      info[MPMediaItemPropertyArtwork] = art
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  func playAt(_ index: Int, resumeSeconds: Double = 0, promoted: MixDeck? = nil) {
    cancelMix()
    fadeTask?.cancel()
    fadeTask = nil
    guard queue.indices.contains(index) else { return }
    currentIndex = index
    let song = queue[index]
    selected = song
    elapsed = resumeSeconds
    duration = max(1, Double(song.durationMs) / 1000.0)
    isTrialStream = false
    isLocalPlayback = false
    currentArtwork = nil
    recentTracks = Array(([song] + recentTracks.filter { $0.id != song.id }).prefix(100))
    store.saveRecent(recentTracks)
    persistQueueState()

    loadLyrics(for: song)
    themeTask?.cancel()
    themeTask = Task {
      let nextPalette = await CoverThemeExtractor.extract(from: song.coverString)
      if !Task.isCancelled {
        withAnimation(.easeOut(duration: 0.5)) { palette = nextPalette }
      }
      if let coverUrl = song.cover, let (data, _) = try? await URLSession.shared.data(from: coverUrl), let img = UIImage(data: data) {
        if !Task.isCancelled {
          currentArtwork = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
          updateNowPlayingInfo()
        }
      }
    }

    loadingTask?.cancel()
    if let endedObserver { NotificationCenter.default.removeObserver(endedObserver) }
    itemFailObs = nil
    if let promoted {
      if let clock { audio.removeTimeObserver(clock) }
      statusObs = nil
      audio.pause()
      audio = promoted.player
      audio.volume = 1
      audio.rate = playbackSpeed
      observePlayer()
    } else {
      audio.replaceCurrentItem(with: nil)
    }

    loadingTask = Task {
      let streamURL: URL
      if let promoted {
        streamURL = promoted.url
        actualQuality = promoted.quality
        isLocalPlayback = streamURL.isFileURL
      } else if let offline = findDownload(song.id) {
        let localURL = store.fileURL(for: offline)
        if FileManager.default.fileExists(atPath: localURL.path) {
          streamURL = localURL
          actualQuality = offline.quality
          isLocalPlayback = true
        } else {
          guard let resolved = await Catalog.resolveStream(id: song.id, quality: playQuality) else {
            showBanner("当前歌曲暂无可播放音源")
            return
          }
          streamURL = resolved.url
          actualQuality = resolved.quality
          isTrialStream = resolved.isTrial
        }
      } else {
        guard let resolved = await Catalog.resolveStream(id: song.id, quality: playQuality) else {
          if queue.count > 1 && consecutiveFailures < 3 {
            consecutiveFailures += 1
            showBanner("《\(song.name)》暂无音源，已自动跳过")
            try? await Task.sleep(nanoseconds: 650_000_000)
            if !Task.isCancelled {
              let next = nextIndex(step: 1, automatic: true)
              if next >= 0 && next != currentIndex { playAt(next) }
            }
          } else {
            consecutiveFailures = 0
            showBanner("当前歌曲暂无可播放音源（可扫码登录）")
          }
          return
        }
        streamURL = resolved.url
        actualQuality = resolved.quality
        isTrialStream = resolved.isTrial
      }

      guard !Task.isCancelled else { return }
      do {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
      } catch {
        // Continue playback attempt even if simulator audio session complains.
      }

      let item = promoted?.player.currentItem ?? AVPlayerItem(url: streamURL)
      endedObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
        Task { @MainActor in
          guard let self, self.audio.currentItem === item else { return }
          if self.sleepMode == "track" {
            self.sleepMode = "off"
            self.sleepRemainingSec = 0
            self.audio.pause()
            self.showBanner("已播完本首，定时暂停生效")
            return
          }
          if self.playMode == .repeatOne && !self.heartbeatActive {
            self.seek(0)
            self.audio.play()
          } else if let activeDeck = self.deck, activeDeck.window > 0,
                    self.queue.indices.contains(activeDeck.index),
                    self.queue[activeDeck.index].id == activeDeck.id {
            self.deck = nil
            self.playAt(activeDeck.index, resumeSeconds: activeDeck.player.currentTime().seconds, promoted: activeDeck)
          } else {
            let next = self.nextIndex(step: 1, automatic: true)
            if next >= 0 { self.playAt(next) }
          }
        }
      }
      itemFailObs = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
        Task { @MainActor in
          guard let self, self.audio.currentItem === observed else { return }
          if observed.status == .readyToPlay {
            self.consecutiveFailures = 0
          } else if observed.status == .failed {
            if self.queue.count > 1 && self.consecutiveFailures < 3 {
              self.consecutiveFailures += 1
              self.showBanner("《\(song.name)》播放异常，已自动跳过")
              try? await Task.sleep(nanoseconds: 650_000_000)
              let next = self.nextIndex(step: 1, automatic: true)
              if next >= 0 && next != self.currentIndex { self.playAt(next) }
            } else {
              self.consecutiveFailures = 0
              self.showBanner("播放遇到波动，试试切歌")
            }
          }
        }
      }
      if promoted != nil {
        updateNowPlayingInfo()
        return
      }
      audio.replaceCurrentItem(with: item)
      if resumeSeconds > 0 {
        await audio.seek(to: CMTime(seconds: resumeSeconds, preferredTimescale: 600))
      }
      audio.volume = fadeWindow > 0 ? 0.06 : 1.0
      audio.play()
      if playbackSpeed != 1.0 { audio.rate = playbackSpeed }
      rampVolumeIn()
      updateNowPlayingInfo()
    }
  }
}
