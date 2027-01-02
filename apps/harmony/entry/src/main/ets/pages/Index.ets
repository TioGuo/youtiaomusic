import {
  computeFadeOutVolume,
  computeInitialPlayVolume,
  computeNormalizedVolume,
  isNativeStemAvailable,
  MixDeck,
  MobileMixPlan
} from '../AutoMix'
import { StemModelState, StemModelStatus, StemModelStore } from '../StemModelStore'
import { diagnostics } from '../Diagnostics'
import { MixController } from '../MixController'
import {
  allSongsSelected,
  capQueueForStorage,
  collectSelectedSongs,
  filterSongsByQuery,
  insertSongsAfterIndex,
  mergeNumberIds,
  parseCamelotLabel,
  removeSongIdsFromTracks,
  smartReorderHarmonyQueue,
  syncPlaylistSelection,
  syncQueueIndex,
  toggleNumberInList,
  TrackMixFeature
} from '../PlaylistLogic'
import {
  buildHandoffFromLocalPlayback,
  buildHandoffFromRemoteState,
  buildHostSnapshotDto,
  computeListenTogetherDrift,
  copyTextToPasteboard,
  mapSyncTracksToSongs
} from '../SyncHelpers'
import { audioScript, recognitionInput } from '../Recognition'
import { matchAudio } from '../Catalog'
import { common } from '@kit.AbilityKit'
import { audio } from '@kit.AudioKit'
import { media } from '@kit.MediaKit'
import { scanBarcode, scanCore } from '@kit.ScanKit'
import { curves, window } from '@kit.ArkUI'
import { webview } from '@kit.ArkWeb'
import {
  AccountInfo,
  activeLyricIndex,
  AlbumDetail,
  AlbumSummary,
  Artist,
  ArtistDetail,
  artistText,
  AudioQuality,
  BROWSE_CATEGORIES,
  BrowseCategory,
  checkQrLogin,
  createQrKey,
  createUserPlaylist,
  deleteUserPlaylist,
  DownloadedItem,
  editPlaylistTracks,
  editPlaylistTracksBatch,
  fetchAccount,
  fetchAlbumDetail,
  fetchArtistAlbums,
  fetchArtistDetail,
  fetchArtistSongs,
  fetchDailyRecommendations,
  fetchDynamicCover,
  fetchHeartbeatTracks,
  fetchLikedIds,
  fetchLyrics,
  fetchNewSongs,
  fetchPersonalFm,
  fetchPlaylistDetail,
  fetchRecommendedPlaylists,
  fetchTopCharts,
  fetchUserPlaylists,
  findFmChannel,
  formatPlayCount,
  formatSize,
  formatTime,
  loginWithCookie,
  loginWithSms,
  LyricLine,
  LyricSourcePref,
  LyricWord,
  mediaUrl,
  normalizeAuthCookie,
  PlaylistDetail,
  PlaylistSummary,
  qrLoginUrl,
  QUALITY_OPTIONS,
  qualityLabel,
  QualityOption,
  reportListeningScrobble,
  resolveStream,
  searchArtists,
  SearchKind,
  searchPlaylists,
  searchSongs,
  sendSmsCaptcha,
  setCloudLiked,
  setSessionCookie,
  getSessionCookie,
  Song,
  trashPersonalFmSong
} from '../Catalog'
import { BackgroundMediaController } from '../BackgroundMedia'
import { CoverPalette, DEFAULT_PALETTE, extractCoverPalette } from '../CoverTheme'
import { applyWindowBarTheme } from '../EntryAbility'
import { LocalStore, ThemeMode } from '../Storage'
import {
  estimateSyncPositionMs,
  HarmonySyncClient,
  parseSyncTargetUrl,
  songToSyncTrack,
  SyncDiscoveredHostDto,
  SyncInitialCmd,
  SyncLikeEventDto,
  SyncPeerDto,
  SyncRoomStateDto,
  syncTrackToSong
} from '../SyncClient'
import {
  computeSyncAccountTag,
  generateSyncRoomCode,
  HarmonySyncHost,
  inviteLanDevice,
  SyncIncomingCommand
} from '../SyncHost'
import { resolveThemeColors, ThemeColors } from '../ThemeTokens'
import { FADE_OPTIONS, FadeOption, HOME_FILTERS, PlayMode, SLEEP_OPTIONS, SleepOption, SongListDataSource, SPEED_OPTIONS, SpeedOption, TabItem, THEME_OPTIONS, ThemeOption } from '../UiModels'
import { FloatingGlassDockView, FloatingMiniPlayerView } from '../components/FloatingChrome'
import { AlbumDetailView, ArtistDetailView } from '../components/TrackComponents'
import { HomeTabView, LibraryTabView, PlaylistDetailView } from '../components/BrowseViews'
import { CommentsSheet } from '../components/CommentsSheet'
import { NowPlayingStageView } from '../components/NowPlayingViews'
import {
  CreatePlaylistSheet,
  PlaylistPickerSheet,
  QrLoginSheet,
  QualityPickerSheet,
  RecognizeSheet,
  SettingsSheet,
  SyncSheet
} from '../components/OverlaySheets'

const TABS: TabItem[] = [
  { index: 0, label: '首页', icon: $r('sys.symbol.house'), activeIcon: $r('sys.symbol.house_fill') },
  { index: 1, label: '音乐库', icon: $r('sys.symbol.music_note_list'), activeIcon: $r('sys.symbol.music_note_list_fill') }
]

@Entry
@Component
struct Index {
  @StorageProp('safeTop') safeTop: number = 38
  @StorageProp('safeBottom') safeBottom: number = 20
  @StorageProp('safeLeft') safeLeft: number = 0
  @StorageProp('safeRight') safeRight: number = 0
  @StorageProp('systemDark') @Watch('onSystemDarkChange') systemDark: boolean = true
  @StorageProp('appInForeground') @Watch('onAppVisibilityChange') appInForeground: boolean = true
  @StorageProp('appForegroundTick') @Watch('onAppForegroundTick') appForegroundTick: number = 0

  // Navigation & layout
  @State private activeTab: number = 0
  @State private tabPulse: number = -1
  @State private homeFilter: number = 0
  @State private librarySegment: number = 0
  @State private searchKind: SearchKind = 'tracks'
  @State private wide: boolean = false
  @State private isLandscapePhone: boolean = false
  @State private lyricCacheSizeBytes: number = 0
  @State private dockWidth: number = 320

  // Account & Multi-method Login
  @State @Watch('onAccountChanged') private account: AccountInfo | null = null
  @State private qrSheetOpen: boolean = false
  @State private loginTab: number = 0
  @State private qrUrl: string = ''
  @State private qrStatusText: string = '正在生成登录二维码…'
  @State private qrExpired: boolean = false
  @State private phoneInput: string = ''
  @State private captchaInput: string = ''
  @State private smsCooldown: number = 0
  @State private cookieInput: string = ''
  @State private loginBusy: boolean = false
  @State private loginError: string = ''
  @State private settingsOpen: boolean = false
  @State private dailySongs: Song[] = []
  @State private userPlaylists: PlaylistSummary[] = []
  @State private heartbeatActive: boolean = false
  @State private fmActive: boolean = false
  @State private fmLoading: boolean = false
  @State private fmChannelId: string = 'default'

  // Discovery, playlist & artist detail
  @State private homeLoading: boolean = true
  @State private homeError: string = ''
  @State private recommendedPlaylists: PlaylistSummary[] = []
  @State private topCharts: PlaylistSummary[] = []
  @State private newSongs: Song[] = []
  @State private activePlaylist: PlaylistDetail | null = null
  @State private playlistFilter: string = ''
  @State private playlistSelectMode: boolean = false
  @State private selectedTrackIds: number[] = []
  @State private playlistLoading: boolean = false
  @State private playlistError: string = ''
  @State private activeArtist: ArtistDetail | null = null
  @State private artistLoading: boolean = false
  @State private artistError: string = ''
  @State private artistTab: number = 0
  @State private artistAllSongs: Song[] = []
  @State private artistAllSongsLoading: boolean = false
  @State private artistAllSongsMore: boolean = false
  @State private artistAlbums: AlbumSummary[] = []
  @State private artistAlbumsLoading: boolean = false
  @State private artistAlbumsMore: boolean = false
  @State private activeAlbum: AlbumDetail | null = null
  @State private albumLoading: boolean = false
  @State private albumError: string = ''

  // Search state
  @State private query: string = ''
  @State private songResults: Song[] = []
  @State private artistResults: Artist[] = []
  @State private playlistResults: PlaylistSummary[] = []
  @State private searching: boolean = false
  @State private searchMessage: string = ''
  @State private recentQueries: string[] = ['周杰伦', '陈奕迅', '林俊杰', 'Taylor Swift']

  // Playback state
  @State private queue: Song[] = []
  @State private currentIndex: number = -1
  @State @Watch('onSongChanged') private song: Song | null = null
  @State private dynamicCoverById: Map<number, string> = new Map()
  @State private dynamicCoverResolved: number[] = []
  @State private playing: boolean = false
  @State private playTrigger: number = -1
  @State private heartTrigger: number = -1
  @State private elapsedMs: number = 0
  @State private smoothElapsedMs: number = 0
  @State private duration: number = 0
  @State private seeking: boolean = false
  @State private seekValue: number = 0
  @State private playMode: PlayMode = 'loop'
  @State private playQuality: AudioQuality = 'exhigh'
  @State private actualQuality: AudioQuality = 'exhigh'
  @State private isTrialStream: boolean = false
  @State private isLocalPlayback: boolean = false
  @State private downloadQuality: AudioQuality = 'lossless'
  @State private downloadingIds: number[] = []
  @State private statusBanner: string = ''

  // Lyrics & full-screen player state
  @State private expanded: boolean = false
  @State private lyricsMode: boolean = false
  @State private queueSheetOpen: boolean = false
  @State private qualitySheetOpen: boolean = false
  @State private lyricViewportHeight: number = 420
  @State private lyricSourcePref: LyricSourcePref = 'auto'
  @State private activeLyricSource: 'amll' | 'netease' = 'netease'
  @State private showTranslation: boolean = true
  @State private showRomanization: boolean = false
  @State private lyricLines: LyricLine[] = []
  @State private plainLyric: string = ''
  @State private lyricsSynced: boolean = false
  @State private lyricsLoading: boolean = false
  @State private activeLyricIdx: number = -1

  // Library & local downloads
  @State private recentTracks: Song[] = []
  @State private likedIds: number[] = []
  @State private likedSongs: Song[] = []
  @State private downloads: DownloadedItem[] = []
  @State private createPlaylistOpen: boolean = false
  @State private newPlaylistName: string = ''
  @State private newPlaylistPrivate: boolean = false
  @State private playlistPickerSong: Song | null = null
  @State private playlistPickerBatch: Song[] = []
  @State private playlistActionBusy: boolean = false

  // Sleep timer, fade & speed
  @State private sleepMode: string = 'off'
  @State private sleepRemainingSec: number = 0
  @State private fadeSeconds: number = 2
  @State private playbackSpeed: number = 1.0
  @State private loudnessNorm: boolean = false
  @State private scrobbleEnabled: boolean = false
  private currentStreamGainDb: number = 0
  private scrobbleSongId: number = 0
  private scrobbleAccountId: number = 0
  private scrobbleStarted: boolean = false
  private scrobblePlayedMs: number = 0
  private scrobblePlaySince: number = 0

  // Cover-derived dynamic theme
  @State private palette: CoverPalette = DEFAULT_PALETTE
  @State private themeMode: ThemeMode = 'system'

  private searchId: number = 0
  private playId: number = 0
  private playlistReqId: number = 0
  private albumReqId: number = 0
  private fmReqId: number = 0
  private fmRefillInFlight: boolean = false
  private lastUserPlaylistsRefreshAt: number = 0
  private knownPlaylistCounts: Map<number, number> = new Map()
  private knownPlaylistCountExpiry: Map<number, number> = new Map()
  private artistReqId: number = 0
  private themeReqId: number = 0
  private qrPollTimer: number = -1
  private smsCooldownTimer: number = -1
  private qrKey: string = ''
  private bannerTimer: number = -1
  private sleepTimer: number = -1
  private fadeTimer: number = -1
  private interruptedWhilePlaying: boolean = false
  private consecutivePlayFailures: number = 0
  private lyricClockTimer: number = -1
  private lyricAnchorMs: number = 0
  private lyricAnchorWall: number = 0
  private manualScrollUntil: number = 0
  private openLocalFd: number = -1
  @State private autoMix: boolean = false
  @State private autoSmartOrder: boolean = false
  private mixFeatures: Record<string, TrackMixFeature> = {}
  @State private mixWebReady: boolean = false
  @State private mixState: string = 'idle'
  @State private mixProgress: number = 0
  @State private mixStatusText: string = ''
  @State private mixing: boolean = false
  @State private stemNativeAvailable: boolean = isNativeStemAvailable()
  @State private stemModelState: StemModelState = 'missing'
  @State private stemModelReceived: number = 0
  @State private stemModelTotal: number = 29704436
  private stemModelStore: StemModelStore = new StemModelStore()
  private mixWeb: webview.WebviewController = new webview.WebviewController()
  private mixSource: string = ''
  private mixCtrl: MixController = new MixController({
    getPlayer: () => this.player,
    getQueue: () => this.queue,
    getCurrentIndex: () => this.currentIndex,
    getDuration: () => this.duration,
    getPlayQuality: () => this.playQuality,
    getPlaybackSpeed: () => this.playbackSpeed,
    speedToEnum: (speed: number) => this.speedToEnum(speed),
    getAutoMix: () => this.autoMix,
    getFadeSeconds: () => this.fadeSeconds,
    getTargetVolume: () => this.targetPlaybackVolume(),
    getTargetVolumeForGainDb: (gainDb?: number) => computeNormalizedVolume(this.loudnessNorm, gainDb),
    getSleepMode: () => this.sleepMode,
    getPlayMode: () => this.playMode,
    getMixWeb: () => this.mixWeb,
    getMixSource: () => this.mixSource,
    getStemModelPath: () => this.stemModelStore.readyModelPath(),
    getStore: () => this.store,
    findDownload: (songId: number) => this.findDownload(songId),
    nextIndex: (step: number, automatic: boolean) => this.nextIndex(step, automatic),
    onStateUpdate: (state: string, progress: number, statusText: string, mixing: boolean) => {
      if (this.mixState !== state) this.mixState = state
      if (this.mixProgress !== progress) this.mixProgress = progress
      if (this.mixStatusText !== statusText) this.mixStatusText = statusText
      if (this.mixing !== mixing) this.mixing = mixing
    },
    onFeaturesRecorded: (outSongId: number, inSongId: number, plan: MobileMixPlan) => {
      this.recordTrackMixFeatures(outSongId, inSongId, plan)
    },
    onPromote: (index: number, seekMs: number, deck: MixDeck) => {
      this.playAt(index, seekMs, deck)
    }
  })
  private player?: media.AVPlayer
  private lyricScroller: ListScroller = new ListScroller()
  private playerPageSwiper: SwiperController = new SwiperController()
  private playlistDataSource: SongListDataSource = new SongListDataSource()
  private queueDataSource: SongListDataSource = new SongListDataSource()
  private likedIdSet: Set<number> = new Set<number>()
  private downloadIdSet: Set<number> = new Set<number>()
  private selectedTrackIdSet: Set<number> = new Set<number>()
  private webController: webview.WebviewController = new webview.WebviewController()
  private store: LocalStore = new LocalStore()
  private bgMedia: BackgroundMediaController = new BackgroundMediaController()
  @State private commentSong: Song | null = null
  @State private syncOpen: boolean = false
  @State private syncRole: string = 'off'
  @State private syncLocalHostReady: boolean = false
  @State private syncConnected: boolean = false
  @State private syncConnecting: boolean = false
  @State private syncHostName: string = ''
  @State private syncActiveRemoteUrl: string = ''
  @State private syncHostUrl: string = ''
  @State private syncHostRoomCode: string = generateSyncRoomCode()
  @State private syncHostShareLink: string = ''
  @State private syncHostAllowLanQuick: boolean = false
  @State private syncAccountTag: string = ''
  @State private syncPeers: SyncPeerDto[] = []
  @State private syncTargetInput: string = ''
  @State private syncCodeInput: string = ''
  @State private syncListenTogether: boolean = false
  @State private syncRttMs: number = 0
  @State private syncError: string = ''
  @State private syncDiscovered: SyncDiscoveredHostDto[] = []
  @State private syncRemoteState: SyncRoomStateDto | null = null
  private syncClient: HarmonySyncClient = new HarmonySyncClient()
  private syncHost: HarmonySyncHost = new HarmonySyncHost()
  private syncHostTimer: number = -1
  private syncHostRevision: number = 0
  private syncClockTimer: number = -1
  private syncClockOffsetMs: number = 0
  private syncApplyingRemote: boolean = false
  private syncDriftTickCount: number = 0
  private syncHostLikeSeq: number = 0
  private syncHostLastLikeEvent: SyncLikeEventDto | undefined = undefined
  private syncRemoteLikeSeq: number = 0
  private syncRemoteHostId: string = ''
  private syncPrevRemoteLikedId: string = ''
  private syncPrevRemoteLikedVal: boolean | undefined = undefined
  private syncLocalLikeGuard: Map<string, number> = new Map()

  aboutToAppear(): void {
    this.bootstrap()
  }

  aboutToDisappear(): void {
    this.settleScrobbleRound()
    this.stopSyncClockTimer()
    this.stopSyncHost(true)
    this.syncClient.stopDiscovery()
    this.syncClient.disconnect()
    this.cancelMix()
    this.recognitionId++
    this.searchId++
    this.playId++
    this.playlistReqId++
    this.artistReqId++
    this.themeReqId++
    this.stopQrPolling()
    if (this.smsCooldownTimer >= 0) {
      clearInterval(this.smsCooldownTimer)
      this.smsCooldownTimer = -1
    }
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer)
      this.bannerTimer = -1
    }
    this.stopSleepTimer()
    this.stopFadeTimer()
    this.stopLyricClock()
    this.store.closeFd(this.openLocalFd)
    this.openLocalFd = -1
    this.player?.release().catch(() => {})
    this.bgMedia.destroy().catch(() => {})
  }

  private async bootstrap(): Promise<void> {
    const context = AppStorage.get<common.UIAbilityContext>('abilityContext')
    if (context) {
      const prefs = await this.store.init(context)
      this.stemNativeAvailable = isNativeStemAvailable()
      this.stemModelStore.setFilesDir(this.store.getFilesDir())
      this.stemModelStore.refreshStatus((st: StemModelStatus) => {
        this.stemModelState = st.state
        this.stemModelReceived = st.received
        this.stemModelTotal = st.total
      }).catch(() => {})
      this.playQuality = prefs.playQuality
      this.actualQuality = prefs.playQuality
      this.downloadQuality = prefs.downloadQuality
      this.lyricSourcePref = prefs.lyricSource
      this.showTranslation = prefs.showTranslation
      this.showRomanization = prefs.showRomanization
      this.autoMix = prefs.autoMix
      this.autoSmartOrder = prefs.autoSmartOrder
      this.loudnessNorm = prefs.loudnessNorm
      this.scrobbleEnabled = prefs.scrobbleEnabled
      this.mixFeatures = prefs.mixFeatures
      this.fadeSeconds = prefs.fadeSeconds
      this.themeMode = prefs.themeMode
      this.syncHostAllowLanQuick = prefs.syncAllowLanQuick
      this.fmChannelId = findFmChannel(prefs.fmChannelId).id
      this.syncSystemBarTheme()
      this.recentTracks = prefs.recentTracks
      this.likedSongs = prefs.localLikedSongs
      this.syncDownloads(prefs.downloads)
      if (prefs.lastQueue.length > 0 && prefs.lastQueueIndex >= 0 && prefs.lastQueueIndex < prefs.lastQueue.length) {
        this.syncQueue(prefs.lastQueue)
        this.currentIndex = prefs.lastQueueIndex
        const restored = prefs.lastQueue[prefs.lastQueueIndex]
        this.song = restored
        this.duration = Math.max(restored.dt, 1)
        this.updateCoverTheme(restored.al.picUrl)
        this.reloadLyricsFor(restored.id, this.playId, restored.name, artistText(restored))
      }
      this.refreshCacheMetrics()
      const ids: number[] = []
      for (let i = 0; i < prefs.localLikedSongs.length; i++) {
        ids.push(prefs.localLikedSongs[i].id)
      }
      this.syncLikedIds(ids)
      if (prefs.cookie) {
        setSessionCookie(prefs.cookie)
        this.restoreAccount()
      }

      this.bgMedia.init(context, {
        onPlay: () => {
          if (this.isSyncClientActive()) {
            this.syncClient.sendCommand('play')
          } else {
            this.resumePlayback()
          }
        },
        onPause: () => {
          if (this.isSyncClientActive()) {
            this.syncClient.sendCommand('pause')
          } else {
            this.pausePlayback()
          }
        },
        onNext: () => { this.stepTrack(1) },
        onPrevious: () => { this.stepTrack(-1) },
        onSeek: (timeMs: number) => { this.seekTo(timeMs) },
        onToggleFavorite: () => {
          if (this.song) this.toggleLike(this.song)
        },
        onSetLoopMode: (mode: PlayMode) => {
          if (this.heartbeatActive) {
            this.bgMedia.syncFavoriteAndMode(this.song !== null && this.isLiked(this.song.id), this.playMode).catch(() => {})
            return
          }
          this.cancelMix()
          this.playMode = mode
          this.bgMedia.syncFavoriteAndMode(this.song !== null && this.isLiked(this.song.id), this.playMode).catch(() => {})
        }
      }).catch(() => {})
    }
    this.syncClient.setSelfHostId(this.syncHost.getHostId(), () => {
      this.syncHost.sendBeaconNow()
    })
    this.syncClient.startDiscovery((hosts: SyncDiscoveredHostDto[]) => {
      this.syncDiscovered = hosts
    })
    this.startSyncHost(true).catch(() => {})
    this.loadHome()
  }

  onBackPress(): boolean {
    if (this.commentSong) {
      this.commentSong = null
      return true
    }
    if (this.syncOpen) {
      this.closeSyncSheet()
      return true
    }
    if (this.qualitySheetOpen) {
      this.qualitySheetOpen = false
      return true
    }
    if (this.playlistPickerSong !== null || this.playlistPickerBatch.length > 0) {
      this.playlistPickerSong = null
      this.playlistPickerBatch = []
      return true
    }
    if (this.createPlaylistOpen) {
      this.createPlaylistOpen = false
      return true
    }
    if (this.qrSheetOpen) {
      this.closeQrSheet()
      return true
    }
    if (this.settingsOpen) {
      this.settingsOpen = false
      return true
    }
    if (this.queueSheetOpen) {
      this.closeQueueSheet()
      return true
    }
    if (this.expanded && !this.wide) {
      this.setExpanded(false)
      return true
    }
    if (this.activeAlbum !== null) {
      this.closeAlbum()
      return true
    }
    if (this.activeArtist !== null) {
      this.closeArtist()
      return true
    }
    if (this.activePlaylist !== null) {
      if (this.playlistSelectMode) {
        this.exitPlaylistSelectMode()
        return true
      }
      if (this.playlistFilter.trim().length > 0) {
        this.playlistFilter = ''
        this.refreshPlaylistDataSource()
        return true
      }
      this.closePlaylist()
      return true
    }
    if (this.activeTab === 0 && this.query.trim().length > 0) {
      this.clearSearch()
      return true
    }
    if (this.activeTab !== 0) {
      this.switchTab(0)
      return true
    }
    return false
  }

  private clearSearch(): void {
    this.searchId++
    this.query = ''
    this.searching = false
    this.searchMessage = ''
    this.songResults = []
    this.artistResults = []
    this.playlistResults = []
  }

  private greetingText(): string {
    const hour = new Date().getHours()
    if (hour < 6) return '夜深了'
    if (hour < 12) return '上午好'
    if (hour < 18) return '下午好'
    return '晚上好'
  }

  private showBanner(text: string): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 240, 22)
    }, () => {
      this.statusBanner = text
    })
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer)
    }
    this.bannerTimer = setTimeout(() => {
      this.getUIContext().animateTo({
        duration: 220,
        curve: Curve.EaseIn
      }, () => {
        this.statusBanner = ''
      })
      this.bannerTimer = -1
    }, 2400)
  }

  private switchTab(target: number): void {
    if (target === this.activeTab && this.activePlaylist === null && this.activeArtist === null && this.activeAlbum === null) return
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 260, 26)
    }, () => {
      this.activeTab = target
      this.tabPulse++
      this.activePlaylist = null
      this.activeArtist = null
      this.activeAlbum = null
    })
    if (target === 1 && this.account && Date.now() - this.lastUserPlaylistsRefreshAt > 15000) {
      this.refreshUserPlaylistsSafe()
    }
  }

  private applyKnownCountsToPlaylists(list: PlaylistSummary[]): PlaylistSummary[] {
    const now = Date.now()
    const out: PlaylistSummary[] = []
    for (let i = 0; i < list.length; i++) {
      const item = list[i]
      const expiry = this.knownPlaylistCountExpiry.get(item.id) ?? 0
      const known = expiry > now ? this.knownPlaylistCounts.get(item.id) : undefined
      if (known !== undefined) {
        out.push({
          id: item.id,
          name: item.name,
          cover: item.cover,
          subtitle: `${known} 首歌曲`,
          playCount: item.playCount,
          group: item.group
        })
      } else {
        out.push(item)
      }
    }
    return out
  }

  private syncPlaylistSummaryCount(playlistId: number, count: number, pinMs: number = 25000): void {
    if (playlistId <= 0 || count < 0) return
    this.knownPlaylistCounts.set(playlistId, count)
    this.knownPlaylistCountExpiry.set(playlistId, Date.now() + pinMs)
    let changed = false
    const next: PlaylistSummary[] = []
    for (let i = 0; i < this.userPlaylists.length; i++) {
      const item = this.userPlaylists[i]
      if (item.id === playlistId) {
        const nextSub = `${count} 首歌曲`
        if (item.subtitle !== nextSub) changed = true
        next.push({
          id: item.id,
          name: item.name,
          cover: item.cover,
          subtitle: nextSub,
          playCount: item.playCount,
          group: item.group
        })
      } else {
        next.push(item)
      }
    }
    if (changed) this.userPlaylists = next
  }

  private refreshUserPlaylistsSafe(): void {
    if (!this.account) return
    const uid = this.account.id
    this.lastUserPlaylistsRefreshAt = Date.now()
    fetchUserPlaylists(uid).then((refreshed: PlaylistSummary[]) => {
      if (this.account && this.account.id === uid && refreshed.length > 0) {
        this.userPlaylists = this.applyKnownCountsToPlaylists(refreshed)
      }
    }).catch(() => {})
  }

  private setExpanded(open: boolean): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 220, 25)
    }, () => {
      this.expanded = open
      if (!open) {
        this.queueSheetOpen = false
        this.qualitySheetOpen = false
        this.lyricsMode = false
      }
    })
    this.updateLyricClockState()
    if (open && (this.isLandscapePhone || this.lyricsMode)) {
      this.scheduleLyricCenterScroll(false, 120)
    }
  }

  private setLyricsMode(open: boolean): void {
    const target = open ? 1 : 0
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 260, 26)
    }, () => {
      this.lyricsMode = open
    })
    try {
      this.playerPageSwiper.changeIndex(target, true)
    } catch {
      // Ignore if Swiper is not currently mounted.
    }
    this.updateLyricClockState()
    if (open) {
      this.scheduleLyricCenterScroll(true, 120)
    }
  }

  private openQualitySheet(): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 250, 26)
    }, () => {
      this.qualitySheetOpen = true
    })
  }

  private closeQualitySheet(): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 250, 28)
    }, () => {
      this.qualitySheetOpen = false
    })
  }

  private qualitySubtitle(key: AudioQuality): string {
    if (key === 'standard') return '128 kbps · 流畅省流'
    if (key === 'exhigh') return '320 kbps · 极高立体声'
    if (key === 'lossless') return 'FLAC · CD 级无损'
    return 'Hi-Res · 高解析度母带'
  }

  private openQueueSheet(): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 240, 26)
    }, () => {
      this.queueSheetOpen = true
    })
  }

  private closeQueueSheet(): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 250, 28)
    }, () => {
      this.queueSheetOpen = false
    })
  }

  // --- Account & QR Login ---

  private onAccountChanged(): void {
    const tag = this.account ? computeSyncAccountTag(String(this.account.id)) : ''
    this.syncAccountTag = tag
    this.syncHost.setAccountTag(tag)
    this.syncHost.sendBeaconNow()
    if (!this.account) {
      this.dynamicCoverById = new Map()
      this.dynamicCoverResolved = []
      return
    }
    if (this.song && this.dynamicCoverResolved.indexOf(this.song.id) < 0) this.onSongChanged()
  }

  private onSongChanged(): void {
    const current = this.song
    if (!current || !getSessionCookie() || this.dynamicCoverResolved.indexOf(current.id) >= 0) return
    this.dynamicCoverResolved = this.dynamicCoverResolved.concat([current.id])
    const id = current.id
    fetchDynamicCover(id).then((url: string) => {
      if (!url) return
      const next = new Map(this.dynamicCoverById)
      next.set(id, url)
      this.dynamicCoverById = next
    }).catch(() => {})
  }

  private async restoreAccount(): Promise<void> {
    try {
      const info = await fetchAccount()
      if (!info) {
        this.account = null
        return
      }
      this.account = info
      this.loadAccountData(info.id)
    } catch {
      this.account = null
    }
  }

  private async loadAccountData(uid: number): Promise<void> {
    const dailyPromise = fetchDailyRecommendations().catch((): Song[] => [])
    const playlistsPromise = fetchUserPlaylists(uid).catch((): PlaylistSummary[] => [])
    const likedIdsPromise = fetchLikedIds(uid).catch((): number[] => [])
    const daily = await dailyPromise
    const playlists = await playlistsPromise
    const cloudLikes = await likedIdsPromise
    this.dailySongs = daily
    this.userPlaylists = playlists
    if (cloudLikes.length > 0) {
      this.syncLikedIds(mergeNumberIds(cloudLikes, this.likedIds))
    }
  }

  private stopQrPolling(): void {
    if (this.qrPollTimer >= 0) {
      clearInterval(this.qrPollTimer)
      this.qrPollTimer = -1
    }
  }

  private async openQrSheet(initialTab: number = 0): Promise<void> {
    this.settingsOpen = false
    this.qrSheetOpen = true
    this.loginTab = initialTab
    this.loginError = ''
    this.loginBusy = false
    if (initialTab === 2) {
      this.startQrFlow()
    } else {
      this.stopQrPolling()
    }
  }

  private switchLoginTab(tab: number): void {
    this.loginTab = tab
    this.loginError = ''
    if (tab === 2) {
      this.startQrFlow()
    } else {
      this.stopQrPolling()
    }
  }

  private async startQrFlow(): Promise<void> {
    this.qrExpired = false
    this.qrUrl = ''
    this.qrStatusText = '正在生成登录二维码…'
    this.stopQrPolling()
    try {
      const key = await createQrKey()
      if (!key) {
        this.qrStatusText = '获取二维码失败，请稍后重试'
        this.qrExpired = true
        return
      }
      this.qrKey = key
      this.qrUrl = qrLoginUrl(key)
      this.qrStatusText = '请用另一台设备的网易云 App 扫码确认'
      this.qrPollTimer = setInterval(() => {
        this.pollQrStatus()
      }, 2200)
    } catch {
      this.qrStatusText = '网络连接失败，请重试'
      this.qrExpired = true
    }
  }

  private async completeLoginWithCookie(cookie: string): Promise<void> {
    if (!cookie) {
      this.loginError = '未获取到登录凭证（MUSIC_U），请改用网页或 Cookie 登录'
      return
    }
    const res = await loginWithCookie(cookie)
    if (res.ok && res.account) {
      await this.store.saveCookie(res.cookie)
      this.account = res.account
      this.loadAccountData(res.account.id)
      this.closeQrSheet()
      this.showBanner(`欢迎回来，${res.account.nickname}`)
    } else {
      this.loginError = res.message || '登录状态校验未通过，请重试或换一种登录方式'
    }
  }

  private async pollQrStatus(): Promise<void> {
    if (!this.qrSheetOpen || this.loginTab !== 2 || !this.qrKey) return
    try {
      const result = await checkQrLogin(this.qrKey)
      if (result.status === 'scanned') {
        this.qrStatusText = result.nickname ? `已扫码（${result.nickname}），请在手机确认` : '已扫码，请在手机确认登录'
      } else if (result.status === 'expired') {
        this.qrStatusText = '二维码已过期，点击刷新'
        this.qrExpired = true
        this.stopQrPolling()
      } else if (result.status === 'authorized') {
        this.stopQrPolling()
        await this.completeLoginWithCookie(result.cookie)
      }
    } catch {
      // Keep polling on transient network hiccup.
    }
  }

  private async requestSmsCode(): Promise<void> {
    if (this.smsCooldown > 0 || this.loginBusy) return
    this.loginError = ''
    this.loginBusy = true
    try {
      const err = await sendSmsCaptcha(this.phoneInput)
      if (err) {
        this.loginError = err
      } else {
        this.showBanner('验证码已发送，请查收短信')
        this.smsCooldown = 60
        if (this.smsCooldownTimer >= 0) clearInterval(this.smsCooldownTimer)
        this.smsCooldownTimer = setInterval(() => {
          if (this.smsCooldown > 1) {
            this.smsCooldown--
          } else {
            this.smsCooldown = 0
            clearInterval(this.smsCooldownTimer)
            this.smsCooldownTimer = -1
          }
        }, 1000)
      }
    } catch {
      this.loginError = '发送失败，请检查网络或切换「网页登录」'
    } finally {
      this.loginBusy = false
    }
  }

  private async submitSmsLogin(): Promise<void> {
    if (this.loginBusy) return
    this.loginError = ''
    this.loginBusy = true
    try {
      const res = await loginWithSms(this.phoneInput, this.captchaInput)
      if (res.ok && res.cookie) {
        await this.completeLoginWithCookie(res.cookie)
      } else {
        this.loginError = res.message
      }
    } catch {
      this.loginError = '登录请求失败，请检查网络'
    } finally {
      this.loginBusy = false
    }
  }

  private async submitCookieLogin(): Promise<void> {
    if (this.loginBusy) return
    this.loginError = ''
    this.loginBusy = true
    try {
      const res = await loginWithCookie(this.cookieInput)
      if (res.ok && res.account) {
        await this.store.saveCookie(res.cookie)
        this.account = res.account
        this.loadAccountData(res.account.id)
        this.closeQrSheet()
        this.showBanner(`欢迎回来，${res.account.nickname}`)
      } else {
        this.loginError = res.message
      }
    } catch {
      this.loginError = 'Cookie 验证失败，请检查输入'
    } finally {
      this.loginBusy = false
    }
  }

  private async syncWebViewCookies(manual: boolean): Promise<void> {
    try {
      const raw1 = webview.WebCookieManager.fetchCookieSync('https://music.163.com') ?? ''
      const raw2 = webview.WebCookieManager.fetchCookieSync('https://y.music.163.com') ?? ''
      const cookie = normalizeAuthCookie(raw1 + ';' + raw2)
      if (cookie) {
        await this.completeLoginWithCookie(cookie)
      } else if (manual) {
        this.loginError = '暂未检测到登录状态，请先在网页中完成登录'
      }
    } catch {
      if (manual) this.loginError = '读取网页 Cookie 失败，请改用短信或 Cookie 导入'
    }
  }

  private closeQrSheet(): void {
    this.stopQrPolling()
    this.qrSheetOpen = false
    this.loginError = ''
  }

  private async logoutAccount(): Promise<void> {
    setSessionCookie('')
    await this.store.saveCookie('')
    try {
      webview.WebCookieManager.clearAllCookiesSync()
    } catch {
      // Ignore WebView cookie cleanup failure if WebView not initialized.
    }
    this.account = null
    this.dailySongs = []
    this.userPlaylists = []
    this.heartbeatActive = false
    this.settingsOpen = false
    this.showBanner('已退出登录，切换为游客模式')
  }

  private async startHeartbeatMode(): Promise<void> {
    if (this.isSyncClientActive()) {
      const next = !this.heartbeatActive
      this.syncClient.sendCommand('setHeartbeat', { heartbeat: next })
      this.showBanner(next ? '已请求主设备开启心动模式' : '已请求主设备退出心动模式')
      return
    }
    if (!this.account) {
      this.showBanner('请先登录以使用心动模式')
      this.openQrSheet()
      return
    }
    if (this.userPlaylists.length === 0) {
      this.userPlaylists = await fetchUserPlaylists(this.account.id).catch((): PlaylistSummary[] => [])
    }
    let likedPid = 0
    for (let i = 0; i < this.userPlaylists.length; i++) {
      if (this.userPlaylists[i].group === 'liked') {
        likedPid = this.userPlaylists[i].id
        break
      }
    }
    if (this.likedIds.length === 0) {
      const freshIds = await fetchLikedIds(this.account.id).catch((): number[] => [])
      if (freshIds.length > 0) this.syncLikedIds(freshIds)
    }
    const currentIsLiked = this.song !== null && this.isLiked(this.song.id)
    const randomLikedId = this.likedIds.length > 0
      ? this.likedIds[Math.floor(Math.random() * this.likedIds.length)]
      : 0
    const seedId = currentIsLiked && this.song !== null ? this.song.id : randomLikedId
    if (likedPid <= 0 || seedId <= 0) {
      this.showBanner('请先红心收藏至少一首歌曲')
      return
    }
    this.showBanner('正在开启心动模式…')
    try {
      let tracks = await fetchHeartbeatTracks(seedId, likedPid).catch((): Song[] => [])
      if (tracks.length === 0) {
        // Fallback when NetEase intelligence API is throttled or behind VPN: mix liked playlist + daily picks.
        const likedDetail = await fetchPlaylistDetail(likedPid).catch((): PlaylistDetail | null => null)
        const pool: Song[] = []
        const seen = new Set<number>()
        const likedList = likedDetail?.tracks ?? []
        for (let i = 0; i < likedList.length; i++) {
          if (!seen.has(likedList[i].id)) {
            seen.add(likedList[i].id)
            pool.push(likedList[i])
          }
        }
        for (let i = 0; i < this.dailySongs.length; i++) {
          if (!seen.has(this.dailySongs[i].id)) {
            seen.add(this.dailySongs[i].id)
            pool.push(this.dailySongs[i])
          }
        }
        tracks = pool
      }
      if (tracks.length === 0) {
        this.showBanner('暂时无法获取心动推荐列表')
        return
      }
      this.fmActive = false
      this.heartbeatActive = true
      this.playMode = 'loop'
      this.bgMedia.syncFavoriteAndMode(this.song !== null && this.isLiked(this.song.id), 'loop').catch(() => {})
      this.playFromList(tracks, 0, false, true, false)
      this.publishSyncHostState()
      this.showBanner(`心动模式已开启 · ${tracks.length} 首`)
    } catch {
      this.showBanner('心动模式加载失败')
    }
  }

  private async startPersonalFm(channelId?: string, expandNowPlaying: boolean = false): Promise<void> {
    const channel = findFmChannel(channelId ?? this.fmChannelId)
    this.fmChannelId = channel.id
    this.store.saveString('fmChannelId', channel.id).catch(() => {})
    if (this.isSyncClientActive()) {
      this.syncClient.sendCommand('setFm', { fmActive: true, fmChannelId: channel.id })
      this.showBanner(`已请求主设备开启私人 FM · ${channel.label}`)
      if (expandNowPlaying && !this.wide) {
        this.setExpanded(true)
      }
      return
    }
    const token = ++this.fmReqId
    this.fmLoading = true
    try {
      const tracks = await fetchPersonalFm(channel.mode, channel.subMode)
      if (token !== this.fmReqId) return
      if (tracks.length === 0) {
        this.showBanner('暂时无法获取私人 FM 推荐，请稍后重试')
        return
      }
      this.heartbeatActive = false
      this.fmActive = true
      this.playMode = 'sequential'
      this.bgMedia.syncFavoriteAndMode(this.song !== null && this.isLiked(this.song.id), 'sequential').catch(() => {})
      this.playFromList(tracks, 0, false, false, true)
      this.publishSyncHostState()
      this.showBanner(`私人 FM · ${channel.label}`)
      if (expandNowPlaying && !this.wide) {
        this.setExpanded(true)
      }
    } catch {
      if (token === this.fmReqId) this.showBanner('私人 FM 加载失败')
    } finally {
      if (token === this.fmReqId) this.fmLoading = false
    }
  }

  private ensureFmRefill(activeIndex: number): void {
    if (!this.fmActive || this.fmRefillInFlight) return
    if (this.queue.length - 1 - activeIndex > 2) return
    const channel = findFmChannel(this.fmChannelId)
    this.fmRefillInFlight = true
    fetchPersonalFm(channel.mode, channel.subMode).then((fetched: Song[]) => {
      if (!this.fmActive || this.fmChannelId !== channel.id || fetched.length === 0) return
      const recentIds = new Set<number>()
      const start = Math.max(0, this.queue.length - 30)
      for (let i = start; i < this.queue.length; i++) recentIds.add(this.queue[i].id)
      const fresh: Song[] = []
      for (let i = 0; i < fetched.length; i++) {
        if (!recentIds.has(fetched[i].id)) fresh.push(fetched[i])
      }
      const appendList = fresh.length > 0 ? fresh : fetched
      const nextQueue: Song[] = []
      for (let i = 0; i < this.queue.length; i++) nextQueue.push(this.queue[i])
      for (let i = 0; i < appendList.length; i++) nextQueue.push(appendList[i])
      this.syncQueue(nextQueue)
      this.publishSyncHostState()
    }).catch(() => {}).finally(() => {
      this.fmRefillInFlight = false
    })
  }

  private async trashCurrentFmSong(): Promise<void> {
    if (!this.fmActive || !this.song) return
    if (this.isSyncClientActive()) {
      this.syncClient.sendCommand('trashFm')
      this.showBanner('已跳过，将减少类似推荐')
      return
    }
    const targetId = this.song.id
    if (this.account) {
      trashPersonalFmSong(targetId).catch(() => {})
    }
    this.showBanner('已跳过，将减少类似推荐')
    const next = this.nextIndex(1, true)
    if (next >= 0) {
      this.playAt(next)
      return
    }
    await this.startPersonalFm(this.fmChannelId)
  }

  // --- Discovery, Playlist & Artist ---

  private async loadHome(): Promise<void> {
    this.homeLoading = true
    this.homeError = ''
    try {
      const playlistsPromise = fetchRecommendedPlaylists(12).catch((): PlaylistSummary[] => [])
      const chartsPromise = fetchTopCharts(8).catch((): PlaylistSummary[] => [])
      const newSongsPromise = fetchNewSongs(12).catch((): Song[] => [])
      const playlists = await playlistsPromise
      const charts = await chartsPromise
      const freshSongs = await newSongsPromise
      this.recommendedPlaylists = playlists
      this.topCharts = charts
      this.newSongs = freshSongs
      if (playlists.length === 0 && charts.length === 0 && freshSongs.length === 0) {
        this.homeError = '无法连接推荐内容，请检查网络后重试'
      }
    } catch {
      this.homeError = '加载推荐内容失败，请检查网络'
    } finally {
      this.homeLoading = false
    }
  }

  private syncLikedIds(ids: number[]): void {
    const nextSet = new Set<number>()
    for (let i = 0; i < ids.length; i++) nextSet.add(ids[i])
    this.likedIdSet = nextSet
    this.likedIds = ids
  }

  private syncDownloads(items: DownloadedItem[]): void {
    const nextSet = new Set<number>()
    for (let i = 0; i < items.length; i++) nextSet.add(items[i].song.id)
    this.downloadIdSet = nextSet
    this.downloads = items
  }

  private syncSelectedTrackIds(ids: number[]): void {
    const nextSet = new Set<number>()
    for (let i = 0; i < ids.length; i++) nextSet.add(ids[i])
    this.selectedTrackIdSet = nextSet
    this.selectedTrackIds = ids
  }

  private syncQueue(next: Song[]): void {
    this.queue = next
    this.queueDataSource.setData(next)
  }

  private refreshPlaylistDataSource(): void {
    this.playlistDataSource.setData(this.filteredActivePlaylistTracks())
  }

  private async openPlaylist(summary: PlaylistSummary): Promise<void> {
    const token = ++this.playlistReqId
    this.playlistLoading = true
    this.playlistError = ''
    this.playlistFilter = ''
    this.playlistSelectMode = false
    this.syncSelectedTrackIds([])
    this.playlistDataSource.setData([])
    this.activeArtist = null
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 240, 26)
    }, () => {
      this.activePlaylist = {
        id: summary.id,
        name: summary.name,
        cover: summary.cover,
        description: summary.subtitle,
        tracks: []
      }
    })
    try {
      const detail = await fetchPlaylistDetail(summary.id)
      if (token !== this.playlistReqId) return
      this.activePlaylist = {
        id: detail.id,
        name: detail.name || summary.name,
        cover: detail.cover || summary.cover,
        description: detail.description || (detail.tracks.length > 0 ? `${detail.tracks.length} 首歌曲` : summary.subtitle),
        tracks: detail.tracks
      }
      this.syncPlaylistSummaryCount(detail.id, detail.tracks.length)
      this.refreshPlaylistDataSource()
      if (detail.tracks.length === 0) {
        this.playlistError = '该歌单暂无可展示的曲目'
      }
    } catch {
      if (token === this.playlistReqId) {
        this.playlistError = '歌单加载失败，请稍后重试'
      }
    } finally {
      if (token === this.playlistReqId) {
        this.playlistLoading = false
      }
    }
  }

  private likedPlaylistSummary(): PlaylistSummary | null {
    for (let i = 0; i < this.userPlaylists.length; i++) {
      if (this.userPlaylists[i].group === 'liked') return this.userPlaylists[i]
    }
    return null
  }

  private createdPlaylists(): PlaylistSummary[] {
    const out: PlaylistSummary[] = []
    for (let i = 0; i < this.userPlaylists.length; i++) {
      if (this.userPlaylists[i].group === 'created') out.push(this.userPlaylists[i])
    }
    return out
  }

  private savedPlaylists(): PlaylistSummary[] {
    const out: PlaylistSummary[] = []
    for (let i = 0; i < this.userPlaylists.length; i++) {
      if (this.userPlaylists[i].group === 'saved') out.push(this.userPlaylists[i])
    }
    return out
  }

  private openVirtualPlaylist(id: number, name: string, description: string, tracks: Song[]): void {
    this.activeArtist = null
    this.playlistLoading = false
    this.playlistFilter = ''
    this.playlistSelectMode = false
    this.syncSelectedTrackIds([])
    this.playlistError = tracks.length === 0 ? '这里还没有歌曲' : ''
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 240, 26)
    }, () => {
      this.activePlaylist = {
        id: id,
        name: name,
        cover: tracks.length > 0 ? mediaUrl(tracks[0].al.picUrl, 500) : '',
        description: description,
        tracks: tracks
      }
    })
    this.refreshPlaylistDataSource()
  }

  private openDailyPlaylist(): void {
    if (this.dailySongs.length === 0) {
      this.showBanner('暂无每日推荐歌曲')
      return
    }
    this.openVirtualPlaylist(-100, '每日歌曲推荐', '根据你的音乐口味每日更新', this.dailySongs)
  }

  private closePlaylist(): void {
    this.playlistReqId++
    this.playlistFilter = ''
    this.playlistSelectMode = false
    this.syncSelectedTrackIds([])
    this.playlistDataSource.setData([])
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 250, 28)
    }, () => {
      this.activePlaylist = null
      this.playlistLoading = false
      this.playlistError = ''
    })
  }

  private async openArtist(artistId: number, fallbackName: string = '艺人主页', fallbackCover: string = ''): Promise<void> {
    let resolvedId = artistId
    let resolvedCover = fallbackCover
    if (resolvedId <= 0) {
      const cleanName = fallbackName.trim()
      if (!cleanName || cleanName === '艺人主页' || cleanName === '未知艺人') return
      try {
        const matches = await searchArtists(cleanName)
        const firstId = matches.length > 0 ? (matches[0].id ?? 0) : 0
        if (firstId > 0) {
          resolvedId = firstId
          const firstCover = matches[0].cover ?? ''
          if (!resolvedCover && firstCover.length > 0) resolvedCover = firstCover
        }
      } catch {}
    }
    if (resolvedId <= 0) {
      this.showBanner('暂未找到该歌手主页')
      return
    }
    const token = ++this.artistReqId
    this.artistLoading = true
    this.artistError = ''
    this.artistTab = 0
    this.artistAllSongs = []
    this.artistAllSongsLoading = false
    this.artistAllSongsMore = false
    this.artistAlbums = []
    this.artistAlbumsLoading = false
    this.artistAlbumsMore = false
    this.activeAlbum = null
    this.activePlaylist = null
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 240, 26)
    }, () => {
      this.activeArtist = {
        id: resolvedId,
        name: fallbackName,
        cover: resolvedCover,
        description: '',
        songs: []
      }
    })
    try {
      const detail = await fetchArtistDetail(resolvedId)
      if (token !== this.artistReqId) return
      this.activeArtist = detail
      if (detail.songs.length === 0) {
        this.artistError = '暂无该艺人的热门单曲'
      }
    } catch {
      if (token === this.artistReqId) {
        this.artistError = '艺人信息加载失败'
      }
    } finally {
      if (token === this.artistReqId) {
        this.artistLoading = false
      }
    }
  }

  private selectArtistTab(tab: number): void {
    if (this.artistTab === tab) return
    this.artistTab = tab
    if (tab === 1 && this.artistAllSongs.length === 0 && !this.artistAllSongsLoading) {
      this.loadArtistAllSongs(false)
    } else if (tab === 2 && this.artistAlbums.length === 0 && !this.artistAlbumsLoading) {
      this.loadArtistAlbums(false)
    }
  }

  private async loadArtistAllSongs(more: boolean): Promise<void> {
    if (!this.activeArtist || this.artistAllSongsLoading) return
    const artistId = this.activeArtist.id
    const token = this.artistReqId
    const offset = more ? this.artistAllSongs.length : 0
    this.artistAllSongsLoading = true
    try {
      const page = await fetchArtistSongs(artistId, offset, 'time')
      if (token !== this.artistReqId) return
      if (more) {
        const next: Song[] = []
        for (let i = 0; i < this.artistAllSongs.length; i++) next.push(this.artistAllSongs[i])
        for (let i = 0; i < page.songs.length; i++) next.push(page.songs[i])
        this.artistAllSongs = next
      } else {
        this.artistAllSongs = page.songs
      }
      this.artistAllSongsMore = page.hasMore
    } catch {
      if (token === this.artistReqId && !more) this.showBanner('加载艺人歌曲失败')
    } finally {
      if (token === this.artistReqId) this.artistAllSongsLoading = false
    }
  }

  private async loadArtistAlbums(more: boolean): Promise<void> {
    if (!this.activeArtist || this.artistAlbumsLoading) return
    const artistId = this.activeArtist.id
    const token = this.artistReqId
    const offset = more ? this.artistAlbums.length : 0
    this.artistAlbumsLoading = true
    try {
      const page = await fetchArtistAlbums(artistId, offset)
      if (token !== this.artistReqId) return
      if (more) {
        const next: AlbumSummary[] = []
        for (let i = 0; i < this.artistAlbums.length; i++) next.push(this.artistAlbums[i])
        for (let i = 0; i < page.albums.length; i++) next.push(page.albums[i])
        this.artistAlbums = next
      } else {
        this.artistAlbums = page.albums
      }
      this.artistAlbumsMore = page.hasMore
    } catch {
      if (token === this.artistReqId && !more) this.showBanner('加载艺人专辑失败')
    } finally {
      if (token === this.artistReqId) this.artistAlbumsLoading = false
    }
  }

  private async openAlbum(album: AlbumSummary): Promise<void> {
    if (album.id <= 0) return
    const token = ++this.albumReqId
    this.albumLoading = true
    this.albumError = ''
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 240, 26)
    }, () => {
      this.activeAlbum = {
        id: album.id,
        name: album.name,
        cover: album.cover,
        artistId: album.artistId,
        artistName: album.artistName,
        publishTime: album.publishTime,
        size: album.size,
        subType: album.subType,
        description: '',
        tracks: []
      }
    })
    try {
      const detail = await fetchAlbumDetail(album.id)
      if (token !== this.albumReqId) return
      this.activeAlbum = detail
      if (detail.tracks.length === 0) {
        this.albumError = '该专辑暂无可播放曲目'
      }
    } catch {
      if (token === this.albumReqId) {
        this.albumError = '专辑加载失败，请稍后重试'
      }
    } finally {
      if (token === this.albumReqId) {
        this.albumLoading = false
      }
    }
  }

  private closeAlbum(): void {
    this.albumReqId++
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 250, 28)
    }, () => {
      this.activeAlbum = null
      this.albumLoading = false
      this.albumError = ''
    })
  }

  private closeArtist(): void {
    this.artistReqId++
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 250, 28)
    }, () => {
      this.activeArtist = null
      this.artistLoading = false
      this.artistError = ''
      this.artistTab = 0
      this.artistAllSongs = []
      this.artistAlbums = []
    })
  }

  private recognitionId: number = 0
  private fingerprint: webview.WebviewController = new webview.WebviewController()
  @State private recognizeOpen: boolean = false
  @State private recognizeBusy: boolean = false
  @State private recognizeText: string = ''

  private async identify(source: string): Promise<void> {
    const context = AppStorage.get<common.UIAbilityContext>('abilityContext')
    if (!context || this.recognizeBusy) return
    const token = ++this.recognitionId
    const active = (): boolean => token === this.recognitionId
    const needBgRecording = source !== '本地文件'
    this.recognizeBusy = true
    this.recognizeText = source === '本地文件' ? '正在读取音频' : '正在听 · 12 秒（可切后台播放目标歌曲）'
    if (needBgRecording) {
      if (this.playing) this.togglePlay()
      await this.bgMedia.startRecordingTask()
    }
    try {
      const bytes = await recognitionInput(context, source, active)
      if (!active()) return
      this.recognizeText = '正在匹配…'
      const key = await audioScript(this.fingerprint, bytes, source === '本地文件' ? 0 : 48000, 'analyze', active)
      if (!active()) return
      if (!key.includes(':')) {
        this.recognizeText = key === 'silent' ? '没有采集到足够的声音' : '无法解码音频'
        return
      }
      const matches = await matchAudio(key)
      if (!active()) return
      if (!matches.length) {
        this.recognizeText = '没有找到匹配，请换一段试试'
        return
      }
      this.clearSearch()
      this.query = '听歌识曲'
      this.searchKind = 'tracks'
      this.songResults = matches
      this.recognizeOpen = false
    } catch {
      if (active()) this.recognizeText = '识别未完成，请检查授权、音源或网络'
    } finally {
      if (needBgRecording) await this.bgMedia.stopRecordingTask()
      this.recognizeBusy = false
    }
  }

  // --- Search ---

  private async runSearch(keyword?: string): Promise<void> {
    const target = (keyword !== undefined ? keyword : this.query).trim()
    if (!target) return
    this.query = target
    const token = ++this.searchId
    this.searching = true
    this.searchMessage = ''
    this.rememberQuery(target)
    try {
      if (this.searchKind === 'tracks') {
        const songs = await searchSongs(target)
        if (token !== this.searchId) return
        this.songResults = songs
        this.searchMessage = songs.length > 0 ? '' : '没有找到相关歌曲'
      } else if (this.searchKind === 'artists') {
        const artists = await searchArtists(target)
        if (token !== this.searchId) return
        this.artistResults = artists
        this.searchMessage = artists.length > 0 ? '' : '没有找到相关艺人'
      } else {
        const playlists = await searchPlaylists(target)
        if (token !== this.searchId) return
        this.playlistResults = playlists
        this.searchMessage = playlists.length > 0 ? '' : '没有找到相关歌单'
      }
    } catch {
      if (token === this.searchId) {
        this.searchMessage = '搜索失败，请检查网络后重试'
      }
    } finally {
      if (token === this.searchId) {
        this.searching = false
      }
    }
  }

  private switchSearchKind(kind: SearchKind): void {
    if (this.searchKind === kind) return
    this.searchKind = kind
    if (this.query.trim()) {
      this.runSearch()
    }
  }

  private rememberQuery(term: string): void {
    const next: string[] = [term]
    for (let i = 0; i < this.recentQueries.length && next.length < 8; i++) {
      if (this.recentQueries[i] !== term) next.push(this.recentQueries[i])
    }
    this.recentQueries = next
  }

  // --- Likes, Downloads, Recent & Queue ---

  private isLiked(songId: number): boolean {
    return this.likedIds.length >= 0 && this.likedIdSet.has(songId)
  }

  private hasDownload(songId: number): boolean {
    return this.downloads.length >= 0 && this.downloadIdSet.has(songId)
  }

  private applyLikeLocally(songId: number, willLike: boolean, songHint?: Song | null): void {
    const currently = this.isLiked(songId)
    if (currently === willLike) return
    if (willLike) {
      this.syncLikedIds([songId, ...this.likedIds])
      if (songHint) {
        const filtered: Song[] = [songHint]
        for (let i = 0; i < this.likedSongs.length; i++) {
          if (this.likedSongs[i].id !== songId) filtered.push(this.likedSongs[i])
        }
        this.likedSongs = filtered
      }
    } else {
      const nextIds: number[] = []
      const nextSongs: Song[] = []
      for (let i = 0; i < this.likedIds.length; i++) {
        if (this.likedIds[i] !== songId) nextIds.push(this.likedIds[i])
      }
      for (let i = 0; i < this.likedSongs.length; i++) {
        if (this.likedSongs[i].id !== songId) nextSongs.push(this.likedSongs[i])
      }
      this.syncLikedIds(nextIds)
      this.likedSongs = nextSongs
    }
    this.store.saveString('localLikedSongs', JSON.stringify(this.likedSongs)).catch(() => {})
    if (this.song && this.song.id === songId) {
      this.bgMedia.syncFavoriteAndMode(willLike, this.playMode).catch(() => {})
    }
  }

  private toggleLike(song: Song): void {
    const willLike = !this.isLiked(song.id)
    if (willLike) {
      this.syncLikedIds([song.id, ...this.likedIds])
      const filtered: Song[] = [song]
      for (let i = 0; i < this.likedSongs.length; i++) {
        if (this.likedSongs[i].id !== song.id) filtered.push(this.likedSongs[i])
      }
      this.likedSongs = filtered
      this.heartTrigger++
      this.showBanner(this.account ? '已同步红心到云端' : '已加入本机红心')
    } else {
      const nextIds: number[] = []
      const nextSongs: Song[] = []
      for (let i = 0; i < this.likedIds.length; i++) {
        if (this.likedIds[i] !== song.id) nextIds.push(this.likedIds[i])
      }
      for (let i = 0; i < this.likedSongs.length; i++) {
        if (this.likedSongs[i].id !== song.id) nextSongs.push(this.likedSongs[i])
      }
      this.syncLikedIds(nextIds)
      this.likedSongs = nextSongs
      this.showBanner('已取消喜欢')
    }
    this.store.saveString('localLikedSongs', JSON.stringify(this.likedSongs)).catch(() => {})
    if (this.song && this.song.id === song.id) {
      this.bgMedia.syncFavoriteAndMode(willLike, this.playMode).catch(() => {})
    }
    const syncedCloud = this.account !== null
    if (this.account) {
      setCloudLiked(song.id, willLike).catch(() => {})
    }
    const tidStr = String(song.id)
    this.syncLocalLikeGuard.set(tidStr, Date.now())
    if (this.isSyncClientActive()) {
      this.syncClient.sendCommand('setLike', {
        trackId: tidStr,
        liked: willLike,
        syncedToCloud: syncedCloud,
        track: songToSyncTrack(song)
      })
    } else if (this.syncRole === 'host' && this.syncHost.isRunning()) {
      this.syncHostLastLikeEvent = {
        trackId: tidStr,
        liked: willLike,
        seq: ++this.syncHostLikeSeq
      }
      this.publishSyncHostState()
    }
  }

  private findDownload(songId: number): DownloadedItem | null {
    for (let i = 0; i < this.downloads.length; i++) {
      if (this.downloads[i].song.id === songId) return this.downloads[i]
    }
    return null
  }

  private isDownloading(songId: number): boolean {
    return this.downloadingIds.indexOf(songId) >= 0
  }

  private async downloadSongNow(song: Song): Promise<void> {
    if (this.findDownload(song.id) !== null) {
      this.showBanner('该歌曲已离线下载')
      return
    }
    if (this.isDownloading(song.id)) return
    this.downloadingIds = [...this.downloadingIds, song.id]
    this.showBanner(`开始下载（${qualityLabel(this.downloadQuality)}）…`)
    try {
      const stream = await resolveStream(song.id, this.downloadQuality)
      if (!stream || !stream.url || stream.isTrial) {
        this.showBanner(stream?.isTrial ? '当前账号无法下载完整音源（仅试听）' : '当前账号暂无该曲下载音源')
        return
      }
      const item = await this.store.downloadTrack(song, stream.url, stream.quality)
      const next: DownloadedItem[] = [item]
      for (let i = 0; i < this.downloads.length; i++) {
        if (this.downloads[i].song.id !== song.id) next.push(this.downloads[i])
      }
      this.syncDownloads(next)
      await this.store.saveString('downloads', JSON.stringify(next))
      this.showBanner(`下载完成 · ${qualityLabel(item.quality)} ${formatSize(item.sizeBytes)}`)
    } catch {
      this.showBanner('下载失败，请检查网络')
    } finally {
      const remaining: number[] = []
      for (let i = 0; i < this.downloadingIds.length; i++) {
        if (this.downloadingIds[i] !== song.id) remaining.push(this.downloadingIds[i])
      }
      this.downloadingIds = remaining
    }
  }

  private async deleteDownload(item: DownloadedItem): Promise<void> {
    this.store.removeDownloadFile(item.filePath)
    const next: DownloadedItem[] = []
    for (let i = 0; i < this.downloads.length; i++) {
      if (this.downloads[i].song.id !== item.song.id) next.push(this.downloads[i])
    }
    this.syncDownloads(next)
    await this.store.saveString('downloads', JSON.stringify(next))
    this.showBanner('已删除本地下载')
  }

  private isActiveCreatedPlaylist(): boolean {
    if (this.activePlaylist === null || !this.account) return false
    const pid = this.activePlaylist.id
    for (let i = 0; i < this.userPlaylists.length; i++) {
      if (this.userPlaylists[i].id === pid && this.userPlaylists[i].group === 'created') {
        return true
      }
    }
    return false
  }

  private openPlaylistPicker(song: Song): void {
    if (!this.account) {
      this.showBanner('登录后可将歌曲加入歌单')
      this.openQrSheet()
      return
    }
    this.playlistPickerSong = song
  }

  private async submitCreatePlaylist(): Promise<void> {
    const clean = this.newPlaylistName.trim()
    if (!clean) {
      this.showBanner('请输入歌单名称')
      return
    }
    if (this.playlistActionBusy) return
    this.playlistActionBusy = true
    try {
      const created = await createUserPlaylist(clean, this.newPlaylistPrivate)
      if (!created) {
        this.showBanner('创建歌单失败')
        return
      }
      this.createPlaylistOpen = false
      this.newPlaylistName = ''
      this.newPlaylistPrivate = false
      if (this.account) {
        const refreshed = await fetchUserPlaylists(this.account.id).catch((): PlaylistSummary[] => [])
        if (refreshed.length > 0) {
          this.userPlaylists = refreshed
        } else {
          this.userPlaylists = [created].concat(this.userPlaylists)
        }
      }
      this.showBanner(`已创建歌单「${created.name}」`)
    } catch {
      this.showBanner('创建歌单失败，请稍后重试')
    } finally {
      this.playlistActionBusy = false
    }
  }

  private async deleteActivePlaylist(): Promise<void> {
    if (!this.isActiveCreatedPlaylist() || this.activePlaylist === null || this.playlistActionBusy) return
    const target = this.activePlaylist
    this.playlistActionBusy = true
    try {
      const ok = await deleteUserPlaylist(target.id)
      if (!ok) {
        this.showBanner('删除歌单失败')
        return
      }
      const next: PlaylistSummary[] = []
      for (let i = 0; i < this.userPlaylists.length; i++) {
        if (this.userPlaylists[i].id !== target.id) next.push(this.userPlaylists[i])
      }
      this.userPlaylists = next
      this.closePlaylist()
      this.showBanner(`已删除歌单「${target.name}」`)
    } catch {
      this.showBanner('删除歌单失败，请稍后重试')
    } finally {
      this.playlistActionBusy = false
    }
  }

  private async addSongToPlaylist(playlist: PlaylistSummary, song: Song): Promise<void> {
    if (this.playlistActionBusy) return
    this.playlistActionBusy = true
    try {
      const ok = await editPlaylistTracks(playlist.id, song.id, 'add')
      if (!ok) {
        this.showBanner('添加失败，歌曲可能已在歌单中')
        return
      }
      this.playlistPickerSong = null
      this.showBanner(`已添加到「${playlist.name}」`)
      if (this.account) {
        const refreshed = await fetchUserPlaylists(this.account.id).catch((): PlaylistSummary[] => [])
        if (refreshed.length > 0) this.userPlaylists = refreshed
      }
    } catch {
      this.showBanner('添加到歌单失败')
    } finally {
      this.playlistActionBusy = false
    }
  }

  private async removeSongFromActivePlaylist(song: Song): Promise<void> {
    const active = this.activePlaylist
    if (active === null || this.playlistActionBusy) return
    if (active.id === -103) {
      const dl = this.findDownload(song.id)
      if (dl !== null) {
        await this.deleteDownload(dl)
      }
      const remaining: Song[] = []
      for (let i = 0; i < active.tracks.length; i++) {
        if (active.tracks[i].id !== song.id) remaining.push(active.tracks[i])
      }
      this.activePlaylist = {
        id: active.id,
        name: active.name,
        cover: remaining.length > 0 ? mediaUrl(remaining[0].al.picUrl, 500) : active.cover,
        description: active.description,
        tracks: remaining
      }
      this.refreshPlaylistDataSource()
      return
    }
    if (!this.isActiveCreatedPlaylist()) return
    this.playlistActionBusy = true
    try {
      const ok = await editPlaylistTracks(active.id, song.id, 'del')
      if (!ok) {
        this.showBanner('移出歌曲失败')
        return
      }
      const remaining: Song[] = []
      for (let i = 0; i < active.tracks.length; i++) {
        if (active.tracks[i].id !== song.id) remaining.push(active.tracks[i])
      }
      this.activePlaylist = {
        id: active.id,
        name: active.name,
        cover: active.cover,
        description: `${remaining.length} 首歌曲`,
        tracks: remaining
      }
      this.syncPlaylistSummaryCount(active.id, remaining.length)
      this.refreshPlaylistDataSource()
      this.showBanner(`已从「${active.name}」移出`)
      this.refreshUserPlaylistsSafe()
    } catch {
      this.showBanner('移出歌曲失败')
    } finally {
      this.playlistActionBusy = false
    }
  }

  private filteredActivePlaylistTracks(): Song[] {
    return filterSongsByQuery(this.activePlaylist?.tracks ?? [], this.playlistFilter)
  }

  private exitPlaylistSelectMode(): void {
    this.playlistSelectMode = false
    this.syncSelectedTrackIds([])
  }

  private isTrackSelected(id: number): boolean {
    return this.selectedTrackIds.length >= 0 && this.selectedTrackIdSet.has(id)
  }

  private toggleTrackSelection(id: number): void {
    this.syncSelectedTrackIds(toggleNumberInList(this.selectedTrackIds, id))
  }

  private toggleSelectAllFiltered(): void {
    const visible = this.playlistDataSource.getDataList()
    if (visible.length === 0) return
    if (allSongsSelected(visible, this.selectedTrackIdSet)) {
      this.syncSelectedTrackIds([])
    } else {
      const ids: number[] = []
      for (let i = 0; i < visible.length; i++) ids.push(visible[i].id)
      this.syncSelectedTrackIds(ids)
    }
  }

  private selectedSongsInActivePlaylist(): Song[] {
    return collectSelectedSongs(this.activePlaylist?.tracks ?? [], this.selectedTrackIdSet)
  }

  private batchEnqueueSelected(): void {
    const picked = this.selectedSongsInActivePlaylist()
    if (picked.length === 0) {
      this.showBanner('请先选择至少一首歌曲')
      return
    }
    if (this.queue.length === 0) {
      this.playFromList(picked, 0, false)
    } else {
      this.syncQueue(insertSongsAfterIndex(this.queue, this.currentIndex, picked))
      this.persistQueueState()
    }
    this.exitPlaylistSelectMode()
    this.showBanner(`已将 ${picked.length} 首加入下一首播放`)
  }

  private openBatchPlaylistPicker(): void {
    const picked = this.selectedSongsInActivePlaylist()
    if (picked.length === 0) {
      this.showBanner('请先选择至少一首歌曲')
      return
    }
    if (!this.account) {
      this.showBanner('登录后可将歌曲加入歌单')
      this.openQrSheet()
      return
    }
    this.playlistPickerSong = null
    this.playlistPickerBatch = picked
  }

  private async addBatchToPlaylist(playlist: PlaylistSummary, songs: Song[]): Promise<void> {
    if (this.playlistActionBusy || songs.length === 0) return
    this.playlistActionBusy = true
    try {
      const ids: number[] = []
      for (let i = 0; i < songs.length; i++) ids.push(songs[i].id)
      const ok = await editPlaylistTracksBatch(playlist.id, ids, 'add')
      if (!ok) {
        this.showBanner('批量添加失败，请稍后重试')
        return
      }
      this.playlistPickerBatch = []
      this.exitPlaylistSelectMode()
      this.showBanner(`已添加 ${songs.length} 首到「${playlist.name}」`)
      if (this.account) {
        const refreshed = await fetchUserPlaylists(this.account.id).catch((): PlaylistSummary[] => [])
        if (refreshed.length > 0) this.userPlaylists = refreshed
      }
    } catch {
      this.showBanner('批量添加到歌单失败')
    } finally {
      this.playlistActionBusy = false
    }
  }

  private async batchDownloadSelected(): Promise<void> {
    const picked = this.selectedSongsInActivePlaylist()
    if (picked.length === 0) {
      this.showBanner('请先选择至少一首歌曲')
      return
    }
    this.exitPlaylistSelectMode()
    let queued = 0
    for (let i = 0; i < picked.length; i++) {
      if (this.findDownload(picked[i].id) === null && !this.isDownloading(picked[i].id)) {
        queued++
        this.downloadSongNow(picked[i])
      }
    }
    this.showBanner(queued > 0 ? `开始批量下载 ${queued} 首歌曲…` : '所选歌曲均已离线下载')
  }

  private async batchRemoveSelected(): Promise<void> {
    const active = this.activePlaylist
    const picked = this.selectedSongsInActivePlaylist()
    if (active === null || picked.length === 0 || this.playlistActionBusy) return
    if (active.id === -103) {
      for (let i = 0; i < picked.length; i++) {
        const dl = this.findDownload(picked[i].id)
        if (dl !== null) await this.deleteDownload(dl)
      }
      const removeSet = new Set<number>()
      for (let i = 0; i < picked.length; i++) removeSet.add(picked[i].id)
      const remaining = removeSongIdsFromTracks(active.tracks, removeSet)
      this.activePlaylist = {
        id: active.id,
        name: active.name,
        cover: remaining.length > 0 ? mediaUrl(remaining[0].al.picUrl, 500) : active.cover,
        description: active.description,
        tracks: remaining
      }
      this.refreshPlaylistDataSource()
      this.exitPlaylistSelectMode()
      this.showBanner(`已删除 ${picked.length} 首离线下载`)
      return
    }
    if (!this.isActiveCreatedPlaylist()) return
    this.playlistActionBusy = true
    try {
      const ids: number[] = []
      for (let i = 0; i < picked.length; i++) ids.push(picked[i].id)
      const ok = await editPlaylistTracksBatch(active.id, ids, 'del')
      if (!ok) {
        this.showBanner('批量移出失败')
        return
      }
      const removeSet = new Set<number>()
      for (let i = 0; i < ids.length; i++) removeSet.add(ids[i])
      const remaining = removeSongIdsFromTracks(active.tracks, removeSet)
      this.activePlaylist = {
        id: active.id,
        name: active.name,
        cover: active.cover,
        description: `${remaining.length} 首歌曲`,
        tracks: remaining
      }
      this.syncPlaylistSummaryCount(active.id, remaining.length)
      this.refreshPlaylistDataSource()
      this.exitPlaylistSelectMode()
      this.showBanner(`已移出 ${ids.length} 首歌曲`)
      this.refreshUserPlaylistsSafe()
    } catch {
      this.showBanner('批量移出失败')
    } finally {
      this.playlistActionBusy = false
    }
  }

  private persistQueueState(): void {
    const capped = capQueueForStorage(this.queue, this.currentIndex, 100)
    this.store.saveString('lastQueue', JSON.stringify(capped.tracks)).catch(() => {})
    this.store.saveString('lastQueueIndex', String(capped.index)).catch(() => {})
  }

  private clearUpcomingQueue(): void {
    if (this.queue.length <= 1) return
    if (this.song !== null && this.currentIndex >= 0 && this.currentIndex < this.queue.length) {
      this.syncQueue([this.queue[this.currentIndex]])
      this.currentIndex = 0
      this.persistQueueState()
      this.showBanner('已清空待播队列')
    }
  }

  private async exportDownloadedSong(song: Song): Promise<void> {
    const item = this.findDownload(song.id)
    if (item === null) {
      this.showBanner('未找到本地音频文件')
      return
    }
    const context = AppStorage.get<common.UIAbilityContext>('abilityContext')
    if (!context) {
      this.showBanner('当前环境不支持导出')
      return
    }
    try {
      const ok = await this.store.exportDownloadFile(context, item, `${artistText(song)} - ${song.name}`)
      if (ok) this.showBanner('已导出音频文件')
    } catch {
      this.showBanner('导出失败，请重试')
    }
  }

  private stopFadeTimer(): void {
    if (this.fadeTimer >= 0) {
      clearInterval(this.fadeTimer)
      this.fadeTimer = -1
    }
  }

  private onSystemDarkChange(): void {
    this.syncSystemBarTheme()
  }

  private isDarkTheme(): boolean {
    if (this.themeMode === 'dark') return true
    if (this.themeMode === 'light') return false
    return this.systemDark
  }

  private syncSystemBarTheme(): void {
    const mainWin = AppStorage.get<window.Window>('mainWindow')
    applyWindowBarTheme(mainWin, this.isDarkTheme())
  }

  private setThemeMode(mode: ThemeMode): void {
    this.themeMode = mode
    this.store.saveString('themeMode', mode).catch(() => {})
    this.syncSystemBarTheme()
    const label = mode === 'light' ? '浅色模式' : (mode === 'dark' ? '深色模式' : '跟随系统')
    this.showBanner('外观主题：' + label)
  }

  private accent(): string {
    return this.isDarkTheme() ? this.palette.accent : this.palette.lightAccent
  }

  private glowTop(): string {
    return this.isDarkTheme() ? this.palette.glowTop : this.palette.lightGlowTop
  }

  private glowMid(): string {
    return this.isDarkTheme() ? this.palette.glowMid : this.palette.lightGlowMid
  }

  private glassTint(): string {
    return this.isDarkTheme() ? this.palette.glassTint : this.palette.lightGlassTint
  }

  private dockTint(): string {
    return this.isDarkTheme() ? this.palette.dockTint : this.palette.lightDockTint
  }

  private sheetTint(): string {
    return this.isDarkTheme() ? this.palette.sheetTint : this.palette.lightSheetTint
  }

  private lightColor(): string {
    return this.isDarkTheme() ? this.palette.lightColor : this.palette.lightGlowShadow
  }

  private blurMode(): ThemeColorMode {
    return this.isDarkTheme() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT
  }

  private colors(): ThemeColors {
    return resolveThemeColors(!this.isDarkTheme())
  }

  private setFadeSeconds(sec: number): void {
    if (this.autoMix && sec === 0) return
    this.cancelMix()
    this.fadeSeconds = sec
    this.store.saveString('fadeSeconds', String(sec)).catch(() => {})
    this.showBanner(sec > 0 ? `平滑淡入淡出：${sec} 秒` : '已关闭淡入淡出')
  }

  private speedToEnum(rate: number): media.PlaybackSpeed {
    if (rate <= 0.8) return media.PlaybackSpeed.SPEED_FORWARD_0_75_X
    if (rate >= 1.45) return media.PlaybackSpeed.SPEED_FORWARD_1_50_X
    if (rate >= 1.2) return media.PlaybackSpeed.SPEED_FORWARD_1_25_X
    return media.PlaybackSpeed.SPEED_FORWARD_1_00_X
  }

  private setPlaybackSpeed(rate: number): void {
    this.cancelMix()
    this.playbackSpeed = rate
    const p = this.player
    if (p && (p.state === 'prepared' || p.state === 'playing' || p.state === 'paused' || p.state === 'completed')) {
      try { p.setSpeed(this.speedToEnum(rate)) } catch {}
    }
    this.syncSmoothClock(this.elapsedMs, true)
    this.showBanner(`播放倍速：${rate}x`)
  }

  private targetPlaybackVolume(): number {
    return computeNormalizedVolume(this.loudnessNorm, this.currentStreamGainDb)
  }

  private initialPlayVolume(): number {
    return computeInitialPlayVolume(this.targetPlaybackVolume(), this.fadeWindow())
  }

  private settleScrobbleRound(): void {
    if (this.scrobblePlaySince > 0) {
      this.scrobblePlayedMs += Math.max(0, Date.now() - this.scrobblePlaySince)
      this.scrobblePlaySince = 0
    }
    const playedSec = Math.round(this.scrobblePlayedMs / 1000)
    if (
      this.scrobbleEnabled &&
      this.scrobbleStarted &&
      this.scrobbleSongId > 0 &&
      playedSec > 0 &&
      this.account !== null &&
      this.account.id === this.scrobbleAccountId
    ) {
      reportListeningScrobble(this.scrobbleSongId, playedSec, 'play').catch(() => {})
    }
    this.scrobbleSongId = 0
    this.scrobbleAccountId = 0
    this.scrobbleStarted = false
    this.scrobblePlayedMs = 0
    this.scrobblePlaySince = 0
  }

  private beginScrobbleRound(songId: number): void {
    this.settleScrobbleRound()
    this.scrobbleSongId = songId
    this.scrobbleAccountId = this.account?.id ?? 0
    this.scrobbleStarted = false
    this.scrobblePlayedMs = 0
    this.scrobblePlaySince = 0
  }

  private onScrobblePlaybackState(isNowPlaying: boolean): void {
    if (this.scrobbleSongId <= 0) return
    if (isNowPlaying) {
      if (
        !this.scrobbleStarted &&
        this.scrobbleEnabled &&
        this.account !== null &&
        this.account.id === this.scrobbleAccountId
      ) {
        this.scrobbleStarted = true
        reportListeningScrobble(this.scrobbleSongId, 0, 'startPlay').catch(() => {})
      }
      if (this.scrobblePlaySince <= 0) {
        this.scrobblePlaySince = Date.now()
      }
    } else if (this.scrobblePlaySince > 0) {
      this.scrobblePlayedMs += Math.max(0, Date.now() - this.scrobblePlaySince)
      this.scrobblePlaySince = 0
    }
  }

  private rampVolumeIn(player: media.AVPlayer): void {
    this.stopFadeTimer()
    const target = this.targetPlaybackVolume()
    if (this.fadeWindow() <= 0) {
      try { player.setVolume(target) } catch {}
      return
    }
    const totalMs = Math.min(this.fadeWindow() * 400, 1400)
    const startWall = Date.now()
    const floor = computeInitialPlayVolume(target, this.fadeWindow())
    try { player.setVolume(floor) } catch {}
    this.fadeTimer = setInterval(() => {
      if (this.player !== player || player.state !== 'playing') {
        this.stopFadeTimer()
        return
      }
      const ratio = Math.min(1, (Date.now() - startWall) / totalMs)
      try { player.setVolume(floor + (target - floor) * ratio) } catch {}
      if (ratio >= 1) {
        this.stopFadeTimer()
      }
    }, 50)
  }

  private stopSleepTimer(): void {
    if (this.sleepTimer >= 0) {
      clearInterval(this.sleepTimer)
      this.sleepTimer = -1
    }
  }

  private setSleepTimer(mode: string): void {
    this.stopSleepTimer()
    this.sleepMode = mode
    if (mode === 'off') {
      this.sleepRemainingSec = 0
      this.showBanner('已关闭定时停止')
      return
    }
    if (mode === 'track') {
      this.sleepRemainingSec = 0
      this.showBanner('将在播完当前曲目后暂停')
      return
    }
    const mins = Number(mode)
    if (isNaN(mins) || mins <= 0) {
      this.sleepMode = 'off'
      this.sleepRemainingSec = 0
      return
    }
    this.sleepRemainingSec = mins * 60
    this.showBanner(`已设定时关闭：${mins} 分钟`)
    this.sleepTimer = setInterval(() => {
      if (this.sleepRemainingSec > 1) {
        this.sleepRemainingSec--
      } else {
        this.stopSleepTimer()
        this.sleepMode = 'off'
        this.sleepRemainingSec = 0
        this.pausePlayback()
        this.showBanner('定时关闭已生效，祝好梦')
      }
    }, 1000)
  }

  private sleepTimerBadge(): string {
    if (this.sleepMode === 'track') return '播完本首'
    if (this.sleepMode !== 'off' && this.sleepRemainingSec > 0) {
      const m = Math.floor(this.sleepRemainingSec / 60)
      const s = this.sleepRemainingSec % 60
      return `${m}:${s < 10 ? '0' + s : s}`
    }
    return ''
  }

  private enqueueNext(song: Song): void {
    if (this.isSyncClientActive()) {
      this.syncClient.sendCommand('enqueue', { track: songToSyncTrack(song) })
      this.showBanner('已添加到主设备待播队列')
      return
    }
    if (this.queue.length === 0) {
      this.playFromList([song], 0, false)
      return
    }
    const nextQueue: Song[] = []
    const insertAt = Math.min(this.currentIndex + 1, this.queue.length)
    for (let i = 0; i < this.queue.length; i++) {
      if (i === insertAt) nextQueue.push(song)
      nextQueue.push(this.queue[i])
    }
    if (insertAt >= this.queue.length) nextQueue.push(song)
    this.syncQueue(nextQueue)
    this.persistQueueState()
    this.publishSyncHostState()
    this.showBanner(`已加入下一首：${song.name}`)
  }

  private removeQueueAt(index: number): void {
    if (index < 0 || index >= this.queue.length || index === this.currentIndex) return
    const nextQueue: Song[] = []
    for (let i = 0; i < this.queue.length; i++) {
      if (i !== index) nextQueue.push(this.queue[i])
    }
    if (index < this.currentIndex) {
      this.currentIndex--
    }
    this.syncQueue(nextQueue)
    this.persistQueueState()
  }

  private recordRecent(song: Song): void {
    const next: Song[] = [song]
    for (let i = 0; i < this.recentTracks.length && next.length < 100; i++) {
      if (this.recentTracks[i].id !== song.id) next.push(this.recentTracks[i])
    }
    this.recentTracks = next
    this.store.saveString('recentTracks', JSON.stringify(next)).catch(() => {})
  }

  private refreshSyncKeepAlive(): void {
    const activeSync = this.syncRole === 'client' || this.syncPeers.length > 0
    this.bgMedia.setSyncKeepAlive(activeSync).catch(() => {})
  }

  private onAppVisibilityChange(): void {
    if (!this.appInForeground) {
      if (this.syncRole === 'client' || this.syncPeers.length > 0 || this.syncLocalHostReady) {
        this.bgMedia.setSyncKeepAlive(true).catch(() => {})
        this.bgMedia.requestSuspendDelay('youtiao-sync-keepalive')
      }
      return
    }
    this.bgMedia.cancelSuspendDelay()
    this.refreshSyncKeepAlive()
  }

  private onAppForegroundTick(): void {
    if (!this.appInForeground) return
    this.bgMedia.cancelSuspendDelay()
    if (this.syncRole === 'client') {
      this.syncClient.ensureConnected()
    }
    if (this.syncLocalHostReady) {
      if (!this.syncHost.isRunning()) {
        this.startSyncHost(true).catch(() => {})
      } else {
        this.syncHost.sendBeaconNow()
        this.syncClient.sendDiscoveryProbe()
      }
    }
    this.refreshSyncKeepAlive()
  }

  private isSyncClientActive(): boolean {
    return this.syncRole === 'client' && this.syncConnected && !this.syncApplyingRemote
  }

  private stopSyncClockTimer(): void {
    if (this.syncClockTimer >= 0) {
      clearInterval(this.syncClockTimer)
      this.syncClockTimer = -1
    }
  }

  private openSyncSheet(): void {
    this.syncOpen = true
    this.syncError = ''
    this.syncClient.startDiscovery((hosts: SyncDiscoveredHostDto[]) => {
      this.syncDiscovered = hosts
    })
  }

  private closeSyncSheet(): void {
    this.syncOpen = false
  }

  private copySyncShareLink(): void {
    if (!this.syncHostShareLink) return
    copyTextToPasteboard(this.syncHostShareLink).then((ok: boolean) => {
      this.showBanner(ok ? '已复制配对口令，粘贴到电脑端即可连接' : '复制失败，请手动输入配对码')
    })
  }

  private publishSyncHostState(overridePosMs?: number): void {
    if (this.syncRole !== 'host' || !this.syncHost.isRunning()) return
    let posMs = this.elapsedMs
    if (overridePosMs !== undefined && Number.isFinite(overridePosMs)) {
      posMs = overridePosMs
    } else if (this.player && this.player.state === 'playing') {
      // A paused AVPlayer can keep reporting the pre-seek time until playback resumes.
      const pTime = this.player.currentTime
      if (Number.isFinite(pTime) && pTime >= 0) posMs = pTime
    }
    const snapshot = buildHostSnapshotDto({
      revision: ++this.syncHostRevision,
      hostId: this.syncHost.getHostId(),
      hostName: this.syncHostName,
      playing: this.playing,
      song: this.song,
      queue: this.queue,
      currentIndex: this.currentIndex,
      durationMs: this.duration,
      positionMs: posMs,
      playMode: this.playMode,
      heartbeat: this.heartbeatActive,
      fmActive: this.fmActive,
      fmChannelId: this.fmChannelId,
      quality: this.actualQuality,
      liked: this.song !== null && this.account !== null ? this.isLiked(this.song.id) : undefined,
      likeSync: this.syncHostLastLikeEvent
    })
    this.syncHost.publishState(snapshot)
  }

  private handleSyncHostCommand(cmd: SyncIncomingCommand, peer: SyncPeerDto): void {
    if (!this.syncHost.isRunning()) return
    if (
      this.syncRole === 'client' &&
      (cmd.action === 'becomeHost' || cmd.action === 'playTracks' || cmd.action === 'play' || cmd.action === 'playIndex')
    ) {
      this.disconnectSyncClientOnly(true)
    }
    if (cmd.action === 'play') {
      if (!this.playing) this.resumePlayback()
    } else if (cmd.action === 'pause') {
      if (this.playing) this.pausePlayback()
    } else if (cmd.action === 'toggle') {
      if (this.playing) this.pausePlayback()
      else this.resumePlayback()
    } else if (cmd.action === 'next') {
      const target = this.nextIndex(1, false)
      if (target >= 0) this.playAt(target)
    } else if (cmd.action === 'prev') {
      const target = this.nextIndex(-1, false)
      if (target >= 0) this.playAt(target)
    } else if (cmd.action === 'seek') {
      if (cmd.positionMs !== undefined && Number.isFinite(cmd.positionMs)) {
        this.seekTo(cmd.positionMs)
      }
    } else if (cmd.action === 'playIndex') {
      if (cmd.index !== undefined) {
        const target = syncQueueIndex(this.queue, this.currentIndex, cmd.index, cmd.trackId)
        if (target >= 0) this.playAt(target)
      }
    } else if (cmd.action === 'playTracks') {
      if (cmd.tracks && cmd.tracks.length > 0) {
        const list: Song[] = []
        for (let i = 0; i < cmd.tracks.length; i++) {
          list.push(syncTrackToSong(cmd.tracks[i]))
        }
        const idx = cmd.index !== undefined && cmd.index >= 0 && cmd.index < list.length ? cmd.index : 0
        const resumeMs = cmd.positionMs !== undefined && Number.isFinite(cmd.positionMs) && cmd.positionMs > 0
          ? Math.floor(cmd.positionMs)
          : 0
        this.heartbeatActive = false
        this.fmActive = false
        if (cmd.mode) this.playMode = cmd.mode
        this.syncQueue(list)
        this.playAt(idx, resumeMs)
        this.showBanner(`已切换至本机播放 · 来自 ${peer.name}`)
      }
    } else if (cmd.action === 'enqueue') {
      if (cmd.track) {
        this.enqueueNext(syncTrackToSong(cmd.track))
      }
    } else if (cmd.action === 'setMode') {
      if (cmd.mode) {
        this.heartbeatActive = false
        this.fmActive = false
        this.cancelMix()
        this.playMode = cmd.mode
        this.bgMedia.syncFavoriteAndMode(this.song !== null && this.isLiked(this.song.id), this.playMode).catch(() => {})
        this.publishSyncHostState()
      }
    } else if (cmd.action === 'setQuality') {
      if (cmd.quality) {
        this.setPlayQuality(cmd.quality)
      }
    } else if (cmd.action === 'setHeartbeat') {
      if (cmd.heartbeat) {
        this.startHeartbeatMode().catch(() => {})
      } else {
        this.heartbeatActive = false
        this.publishSyncHostState()
      }
    } else if (cmd.action === 'setFm') {
      if (cmd.fmActive) {
        this.startPersonalFm(cmd.fmChannelId).catch(() => {})
      } else {
        this.fmActive = false
        this.publishSyncHostState()
      }
    } else if (cmd.action === 'trashFm') {
      this.trashCurrentFmSong().catch(() => {})
    } else if (cmd.action === 'setVolume') {
      if (cmd.volume !== undefined && Number.isFinite(cmd.volume) && this.player) {
        const clamped = Math.max(0, Math.min(1, cmd.volume))
        try { this.player.setVolume(clamped * this.targetPlaybackVolume()) } catch {}
      }
    } else if (cmd.action === 'setLike') {
      const rawTid = cmd.trackId || (cmd.track ? cmd.track.id : (this.song ? String(this.song.id) : ''))
      const numTid = Number(rawTid)
      if (rawTid.length > 0 && Number.isFinite(numTid) && numTid > 0 && cmd.liked !== undefined) {
        const hint: Song | null = cmd.track ? syncTrackToSong(cmd.track) : (this.song && this.song.id === numTid ? this.song : null)
        this.applyLikeLocally(numTid, cmd.liked, hint)
        if (cmd.syncedToCloud !== true && this.account) {
          setCloudLiked(numTid, cmd.liked).catch(() => {})
        }
        this.syncHostLastLikeEvent = {
          trackId: rawTid,
          liked: cmd.liked,
          seq: ++this.syncHostLikeSeq
        }
        this.publishSyncHostState()
      }
    } else if (cmd.action === 'becomeHost') {
      this.publishSyncHostState()
      this.showBanner('已切换为本机主设备')
    } else if (cmd.action === 'followHost') {
      const nextUrl = cmd.hostUrl ?? ''
      if (nextUrl.length > 0 && nextUrl !== this.syncHostUrl) {
        const wantListen = cmd.listenTogether === true
        if (!wantListen) this.pausePlayback()
        this.syncTargetInput = nextUrl
        this.syncCodeInput = cmd.quickToken ?? ''
        this.syncListenTogether = wantListen
        if (cmd.hostName) this.syncHostName = cmd.hostName
        this.connectSync()
      }
    }
  }

  private async startSyncHost(silent: boolean = false): Promise<void> {
    this.syncError = ''
    const hostLabel = this.account ? `${this.account.nickname}的手机` : 'Mate 80 Pro Max'
    this.syncAccountTag = this.account ? computeSyncAccountTag(String(this.account.id)) : ''
    this.syncHost.setAccountTag(this.syncAccountTag)
    try {
      const res = await this.syncHost.start(
        hostLabel,
        this.syncHostRoomCode,
        this.syncHostAllowLanQuick,
        {
          onPeersChange: (peers: SyncPeerDto[]) => {
            this.syncPeers = peers
            this.refreshSyncKeepAlive()
          },
          onCommand: (cmd: SyncIncomingCommand, peer: SyncPeerDto) => {
            this.handleSyncHostCommand(cmd, peer)
          },
          onError: (message: string) => {
            this.syncError = message
          }
        }
      )
      this.syncLocalHostReady = true
      if (this.syncRole !== 'client') {
        this.syncRole = 'host'
        this.syncConnected = true
        this.syncConnecting = false
        this.syncHostName = res.hostName
      }
      this.syncHostUrl = res.hostUrl
      this.syncHostRoomCode = res.roomCode
      this.syncHostShareLink = res.shareLink
      this.syncClient.setSelfAdvertise(res.hostUrl, this.syncHostAllowLanQuick ? res.roomCode : '', res.broadcasts)
      this.syncPeers = []
      if (this.syncHostTimer >= 0) clearInterval(this.syncHostTimer)
      this.syncHostTimer = setInterval(() => {
        this.publishSyncHostState()
      }, 1500)
      this.publishSyncHostState()
      if (!silent) this.showBanner('已开启附近设备发现')
    } catch {
      this.syncLocalHostReady = false
      if (!silent) this.syncError = '开启本机发现失败，请确认已连接 Wi-Fi'
    }
  }

  private stopSyncHost(silent: boolean = false): void {
    if (this.syncHostTimer >= 0) {
      clearInterval(this.syncHostTimer)
      this.syncHostTimer = -1
    }
    this.syncHost.stop()
    this.syncLocalHostReady = false
    this.syncClient.setSelfAdvertise('', '', ['255.255.255.255'])
    this.syncPeers = []
    if (this.syncRole === 'host') {
      this.syncRole = 'off'
      this.syncConnected = false
    }
    if (!silent) this.showBanner('已关闭附近设备发现')
  }

  private disconnectSyncClientOnly(silent: boolean = false): void {
    const wasListening = this.syncListenTogether
    this.stopSyncClockTimer()
    this.syncClient.disconnect()
    this.syncRole = this.syncHost.isRunning() ? 'host' : 'off'
    this.syncConnected = this.syncHost.isRunning()
    this.syncConnecting = false
    this.syncListenTogether = false
    this.heartbeatActive = false
    this.fmActive = false
    this.syncRemoteState = null
    this.syncActiveRemoteUrl = ''
    this.syncRemoteLikeSeq = 0
    this.syncRemoteHostId = ''
    this.syncPrevRemoteLikedId = ''
    this.syncPrevRemoteLikedVal = undefined
    this.refreshSyncKeepAlive()
    if (wasListening) this.pausePlayback()
    if (!silent) this.showBanner('已断开远端设备连接')
  }

  private async pullDeviceIntoSync(host: SyncDiscoveredHostDto): Promise<void> {
    if (this.syncAccountTag.length === 0) {
      this.showBanner('请先登录网易云账号再使用同账号拉入协同')
      return
    }
    this.syncError = ''
    if (this.syncRole === 'client') {
      this.disconnectSyncClientOnly(true)
    }
    if (!this.syncLocalHostReady || this.syncHostUrl.length === 0) {
      await this.startSyncHost(true)
    }
    if (!this.syncLocalHostReady || this.syncHostUrl.length === 0) {
      this.syncError = '本机协同主机未就绪，请检查 Wi-Fi'
      return
    }
    this.publishSyncHostState()
    const res = await inviteLanDevice(
      host,
      this.syncAccountTag,
      this.syncHostUrl,
      this.syncHostRoomCode,
      this.syncHostName || '鸿蒙手机',
      false
    )
    if (res.ok) {
      this.showBanner(`已拉入「${host.hostName}」协同（本机为主设备）`)
    } else {
      this.syncError = res.error
      this.showBanner(res.error)
    }
  }

  private switchToDevice(host: SyncDiscoveredHostDto): void {
    if (this.syncRole === 'client' && this.syncActiveRemoteUrl === host.wsUrl) {
      this.syncOpen = false
      return
    }
    this.syncTargetInput = host.wsUrl
    this.syncHostName = host.hostName
    if (host.quickToken.length === 0) {
      this.syncCodeInput = ''
      this.showBanner(`已填入 ${host.hostName}，请在下方输入 6 位配对码`)
      return
    }
    let initCmd: SyncInitialCmd | undefined = undefined
    if (this.syncRole === 'client' && this.syncConnected && this.syncRemoteState) {
      initCmd = buildHandoffFromRemoteState(this.syncRemoteState, this.syncClockOffsetMs)
      if (initCmd) this.syncClient.sendCommand('pause')
    } else if (!this.isSyncClientActive() && this.song && this.playing) {
      const curPosMs = this.player && this.player.state === 'playing' ? this.player.currentTime : this.elapsedMs
      initCmd = buildHandoffFromLocalPlayback(
        this.queue,
        this.currentIndex,
        this.song,
        this.duration,
        curPosMs,
        this.playMode
      )
      this.pausePlayback()
    }
    this.syncCodeInput = host.quickToken
    this.syncOpen = false
    this.syncHost.redirectOtherPeers(host.wsUrl, host.quickToken, host.hostName)
    this.connectSync(initCmd ?? { action: 'becomeHost' })
  }

  private async scanSyncQr(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext()
      if (!ctx) {
        this.syncError = '无法启动系统扫码'
        return
      }
      const opts: scanBarcode.ScanOptions = {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      }
      const res = await scanBarcode.startScanForResult(ctx, opts)
      const raw = res?.originalValue?.trim() ?? ''
      if (!raw) return
      const parsed = parseSyncTargetUrl(raw, '')
      if (!parsed) {
        this.syncError = '未识别到有效的油条音乐协同二维码'
        return
      }
      this.syncTargetInput = parsed.wsUrl
      this.syncCodeInput = parsed.token
      this.connectSync()
    } catch {
      // User cancelled scan
    }
  }

  private startSyncClockTimer(): void {
    this.stopSyncClockTimer()
    this.syncDriftTickCount = 0
    this.syncClockTimer = setInterval(() => {
      if (this.syncRole !== 'client' || !this.syncConnected || !this.syncRemoteState) return
      const state = this.syncRemoteState
      const liveMs = estimateSyncPositionMs(state, Date.now(), this.syncClockOffsetMs)
      if (!this.syncListenTogether) {
        if (!this.seeking) {
          this.elapsedMs = liveMs
          this.seekValue = liveMs
          if (!state.playing || Math.abs(liveMs - this.smoothElapsedMs) > 140) {
            this.syncSmoothClock(liveMs, true)
          }
          this.syncLyricCursor(liveMs)
        }
        return
      }
      this.syncDriftTickCount++
      if (this.syncDriftTickCount % 6 === 0 && state.playing && this.player && this.player.state === 'playing') {
        const corr = computeListenTogetherDrift(liveMs, this.player.currentTime)
        if (corr.action === 'seek') {
          try { this.player.seek(corr.targetMs) } catch (err) {
            diagnostics.record('sync', 'listenTogether drift seek failed', err)
          }
        } else if (corr.action === 'rate') {
          try { this.player.setPlaybackRate(this.playbackSpeed * corr.rateMultiplier) } catch (err) {
            diagnostics.record('sync', 'listenTogether drift rate failed', err)
          }
        } else {
          try { this.player.setPlaybackRate(this.playbackSpeed) } catch {}
        }
      }
    }, 200)
  }

  private connectSync(initialCmd?: SyncInitialCmd): void {
    const raw = this.syncTargetInput.trim()
    if (!raw) {
      this.syncError = '请输入局域网 IP或粘贴配对口令'
      return
    }
    this.syncError = ''
    this.syncRole = 'client'
    this.syncConnecting = true
    this.syncActiveRemoteUrl = raw
    const deviceLabel = this.account ? `${this.account.nickname}的鸿蒙设备` : 'Mate 80 Pro Max'
    const ok = this.syncClient.connect(raw, this.syncCodeInput, deviceLabel, this.syncListenTogether, {
      onConnected: (hostName: string) => {
        this.syncRole = 'client'
        this.syncConnected = true
        this.syncConnecting = false
        this.heartbeatActive = false
        this.fmActive = false
        if (hostName) this.syncHostName = hostName
        this.syncError = ''
        this.startSyncClockTimer()
        this.refreshSyncKeepAlive()
        if (!this.syncListenTogether) {
          this.pausePlayback()
        }
        this.showBanner(`已切换至 ${this.syncHostName || '主设备'} 播放`)
      },
      onDisconnected: (reason: string, reconnecting: boolean) => {
        this.pausePlayback()
        this.syncConnected = reconnecting ? false : this.syncHost.isRunning()
        this.syncConnecting = reconnecting
        this.syncError = reason
        if (!reconnecting) {
          this.syncRole = this.syncHost.isRunning() ? 'host' : 'off'
          this.syncListenTogether = false
          this.heartbeatActive = false
          this.fmActive = false
          this.syncRemoteState = null
          this.syncActiveRemoteUrl = ''
          this.syncRemoteLikeSeq = 0
          this.syncRemoteHostId = ''
          this.syncPrevRemoteLikedId = ''
          this.syncPrevRemoteLikedVal = undefined
          this.stopSyncClockTimer()
          this.refreshSyncKeepAlive()
          this.showBanner(reason || '协同连接已断开，已自动切回本机并暂停播放')
        }
      },
      onState: (state: SyncRoomStateDto, offsetMs: number) => {
        this.applyRemoteSyncState(state, offsetMs)
      },
      onPeers: (peers: SyncPeerDto[]) => {
        this.syncPeers = peers
      },
      onMetrics: (offsetMs: number, rttMs: number) => {
        this.syncClockOffsetMs = offsetMs
        this.syncRttMs = rttMs
      },
      onRedirect: (nextUrl: string, nextToken: string, nextName: string) => {
        if (nextUrl.length > 0 && nextUrl !== this.syncHostUrl) {
          this.syncTargetInput = nextUrl
          this.syncCodeInput = nextToken
          if (nextName) this.syncHostName = nextName
          this.connectSync()
        }
      }
    }, initialCmd)
    if (!ok) {
      this.syncRole = this.syncHost.isRunning() ? 'host' : 'off'
      this.syncActiveRemoteUrl = ''
      this.syncConnecting = false
      this.syncError = '仅支持局域网直连，请检查地址或配对口令'
    }
  }

  private applyRemoteSyncState(state: SyncRoomStateDto, offsetMs: number): void {
    this.syncRemoteState = state
    this.syncClockOffsetMs = offsetMs
    this.heartbeatActive = state.heartbeat === true
    this.fmActive = state.fmActive === true
    if (state.fmChannelId && state.fmChannelId.length > 0) {
      this.fmChannelId = findFmChannel(state.fmChannelId).id
    }
    if (state.hostName) this.syncHostName = state.hostName
    this.playMode = state.playMode
    if (state.quality) {
      this.actualQuality = state.quality
      if (!this.syncListenTogether) this.playQuality = state.quality
    }
    if (state.hostId && state.hostId !== this.syncRemoteHostId) {
      this.syncRemoteHostId = state.hostId
      this.syncRemoteLikeSeq = 0
      this.syncPrevRemoteLikedId = ''
      this.syncPrevRemoteLikedVal = undefined
    }
    const nowMs = Date.now()
    if (state.likeSync && state.likeSync.seq > this.syncRemoteLikeSeq && state.likeSync.trackId.length > 0) {
      this.syncRemoteLikeSeq = state.likeSync.seq
      const guardAt = this.syncLocalLikeGuard.get(state.likeSync.trackId) ?? 0
      const numId = Number(state.likeSync.trackId)
      if (nowMs - guardAt > 1500 && Number.isFinite(numId) && numId > 0) {
        const hint: Song | null = state.track && state.track.id === state.likeSync.trackId ? syncTrackToSong(state.track) : null
        this.applyLikeLocally(numId, state.likeSync.liked, hint)
      }
    }
    if (state.track && state.liked !== undefined) {
      const tid = state.track.id
      const changed = tid !== this.syncPrevRemoteLikedId || state.liked !== this.syncPrevRemoteLikedVal
      this.syncPrevRemoteLikedId = tid
      this.syncPrevRemoteLikedVal = state.liked
      if (changed) {
        const guardAt = this.syncLocalLikeGuard.get(tid) ?? 0
        const numId = Number(tid)
        if (nowMs - guardAt > 1500 && Number.isFinite(numId) && numId > 0) {
          this.applyLikeLocally(numId, state.liked, syncTrackToSong(state.track))
        }
      }
    }
    if (!state.track) return

    const mappedQueue = mapSyncTracksToSongs(state.queue, state.track)
    const targetSong = syncTrackToSong(state.track)
    const targetIdx = state.currentIndex >= 0 && state.currentIndex < mappedQueue.length ? state.currentIndex : 0
    const liveMs = estimateSyncPositionMs(state, Date.now(), offsetMs)
    const prevSongId = this.song ? this.song.id : -1

    this.syncApplyingRemote = true
    try {
      this.syncQueue(mappedQueue)
      this.currentIndex = targetIdx
      if (!this.syncListenTogether) {
        if (this.player && this.player.state === 'playing') {
          this.pausePlayback()
        }
        this.song = targetSong
        this.playing = state.playing
        this.duration = Math.max(targetSong.dt, 1)
        if (!this.seeking) {
          this.elapsedMs = liveMs
          this.seekValue = liveMs
          this.syncSmoothClock(liveMs, true)
        }
        if (prevSongId !== targetSong.id) {
          this.updateCoverTheme(targetSong.al.picUrl)
          this.reloadLyricsFor(targetSong.id, ++this.playId, targetSong.name, artistText(targetSong), false)
          this.bgMedia.updateMetadata(targetSong, this.duration).catch(() => {})
        } else {
          this.syncLyricCursor(liveMs)
        }
        this.bgMedia.updatePlaybackState(state.playing, liveMs, this.isLiked(targetSong.id), this.playMode).catch(() => {})
        this.updateLyricClockState()
      } else {
        if (prevSongId !== targetSong.id) {
          this.playAt(targetIdx, liveMs)
        } else {
          if (state.playing && this.player && this.player.state === 'paused') {
            this.resumePlayback()
          } else if (!state.playing && this.player && this.player.state === 'playing') {
            this.pausePlayback()
          }
          if (this.player && (this.player.state === 'playing' || this.player.state === 'paused')) {
            if (Math.abs(liveMs - this.player.currentTime) > 650) {
              try { this.player.seek(liveMs) } catch {}
            }
          }
        }
      }
    } finally {
      this.syncApplyingRemote = false
    }
  }

  private toggleSyncListenTogether(enabled: boolean): void {
    this.syncListenTogether = enabled
    if (this.syncRole !== 'client' || !this.syncConnected) return
    this.syncClient.setListenTogether(enabled)
    if (enabled && this.syncRemoteState && this.syncRemoteState.track) {
      const liveMs = estimateSyncPositionMs(this.syncRemoteState, Date.now(), this.syncClockOffsetMs)
      const idx = this.currentIndex >= 0 && this.currentIndex < this.queue.length ? this.currentIndex : 0
      this.playAt(idx, liveMs)
      this.showBanner('已开启本机同步出声（一起听）')
    } else if (!enabled) {
      this.pausePlayback()
      this.showBanner('已切换为纯遥控模式')
    }
  }

  private handoffSyncToLocal(pauseHost: boolean): void {
    const state = this.syncRemoteState
    const offset = this.syncClockOffsetMs
    const wasListening = this.syncListenTogether
    if (pauseHost && this.syncRole === 'client' && this.syncConnected) {
      if (this.syncLocalHostReady && this.syncHostUrl.length > 0) {
        this.syncClient.sendCommand('followHost', {
          hostUrl: this.syncHostUrl,
          quickToken: this.syncHostAllowLanQuick ? this.syncHostRoomCode : '',
          hostName: this.syncHostName || 'Mate 80 Pro Max'
        })
      } else {
        this.syncClient.sendCommand('pause')
      }
    }
    this.disconnectSyncClientOnly(true)
    this.heartbeatActive = false
    this.syncOpen = false

    if (state && state.track) {
      const targetMs = estimateSyncPositionMs(state, Date.now(), offset)
      const mappedQueue = mapSyncTracksToSongs(state.queue, state.track)
      const idx = state.currentIndex >= 0 && state.currentIndex < mappedQueue.length ? state.currentIndex : 0
      this.syncQueue(mappedQueue)
      if (wasListening && this.player && (this.player.state === 'playing' || this.player.state === 'paused') && this.song?.id === mappedQueue[idx].id) {
        try { this.player.setPlaybackRate(this.playbackSpeed) } catch {}
        this.seekTo(targetMs)
        if (this.player.state !== 'playing') this.resumePlayback()
      } else {
        this.playAt(idx, targetMs)
      }
      this.showBanner(pauseHost ? '已切换回本机播放' : '已退出协同，本机独立续播')
    } else {
      this.showBanner('已切换回本机播放')
    }
  }

  private disconnectSyncOnly(): void {
    if (this.syncRole === 'client') {
      this.disconnectSyncClientOnly(false)
      return
    }
    this.stopSyncHost(false)
  }

  // --- Playback Engine ---

  private cyclePlayMode(): void {
    this.cancelMix()
    if (this.isSyncClientActive()) {
      if (this.heartbeatActive) {
        this.showBanner('心动模式下锁定列表循环')
        return
      }
      if (this.fmActive) {
        this.showBanner('私人 FM 模式下锁定顺序漫游')
        return
      }
      let nextMode: PlayMode = 'loop'
      if (this.playMode === 'sequential') {
        nextMode = 'loop'
        this.showBanner('播放方式：列表循环')
      } else if (this.playMode === 'loop') {
        nextMode = 'repeat'
        this.showBanner('播放方式：单曲循环')
      } else if (this.playMode === 'repeat') {
        nextMode = 'shuffle'
        this.showBanner('播放方式：随机播放')
      } else {
        nextMode = 'sequential'
        this.showBanner('播放方式：列表顺序')
      }
      this.playMode = nextMode
      this.syncClient.sendCommand('setMode', { mode: nextMode })
      return
    }
    if (this.heartbeatActive) {
      this.showBanner('心动模式下锁定列表循环')
      return
    }
    if (this.fmActive) {
      this.showBanner('私人 FM 模式下锁定顺序漫游')
      return
    }
    let nextMode: PlayMode = 'loop'
    if (this.playMode === 'sequential') {
      nextMode = 'loop'
      this.showBanner('播放方式：列表循环')
    } else if (this.playMode === 'loop') {
      nextMode = 'repeat'
      this.showBanner('播放方式：单曲循环')
    } else if (this.playMode === 'repeat') {
      nextMode = 'shuffle'
      this.showBanner('播放方式：随机播放')
    } else {
      nextMode = 'sequential'
      this.showBanner('播放方式：列表顺序')
    }
    this.playMode = nextMode
    if (this.autoSmartOrder && nextMode !== 'repeat') {
      this.applyAutoSmartOrder(this.autoMix)
    }
    this.bgMedia.syncFavoriteAndMode(this.song !== null && this.isLiked(this.song.id), this.playMode).catch(() => {})
    this.publishSyncHostState()
  }

  private cycleQuality(): void {
    const idx = QUALITY_OPTIONS.findIndex((o: QualityOption) => o.key === this.playQuality)
    const next = QUALITY_OPTIONS[(idx + 1) % QUALITY_OPTIONS.length]
    this.setPlayQuality(next.key)
  }

  private setPlayQuality(quality: AudioQuality): void {
    if (this.isSyncClientActive()) {
      this.playQuality = quality
      this.actualQuality = quality
      this.syncClient.sendCommand('setQuality', { quality: quality })
      this.showBanner(`已切换主设备音质：${qualityLabel(quality)}`)
      return
    }
    this.playQuality = quality
    this.store.saveString('playQuality', quality).catch(() => {})
    this.showBanner(`默认播放音质：${qualityLabel(quality)}`)
    if (this.song && !this.isLocalPlayback && this.currentIndex >= 0) {
      const resumePos = this.elapsedMs
      this.playAt(this.currentIndex, resumePos)
    } else {
      this.publishSyncHostState()
    }
  }

  private setDownloadQuality(quality: AudioQuality): void {
    this.downloadQuality = quality
    this.store.saveString('downloadQuality', quality).catch(() => {})
    this.showBanner(`默认下载音质：${qualityLabel(quality)}`)
  }

  private setLyricSourcePref(pref: LyricSourcePref): void {
    this.lyricSourcePref = pref
    this.store.saveString('lyricSource', pref).catch(() => {})
    this.showBanner(pref === 'auto' ? '歌词来源：自动 · AMLL 优先' : '歌词来源：仅网易云')
    if (this.song) {
      this.reloadLyricsFor(this.song.id, this.playId, this.song.name, artistText(this.song), true)
    }
  }

  private toggleTranslation(): void {
    this.showTranslation = !this.showTranslation
    this.store.saveBool('showTranslation', this.showTranslation).catch(() => {})
  }

  private toggleRomanization(): void {
    this.showRomanization = !this.showRomanization
    this.store.saveBool('showRomanization', this.showRomanization).catch(() => {})
  }

  private playFromList(songs: Song[], startIndex: number, shuffleStart: boolean = false, keepHeartbeat: boolean = false, keepFm: boolean = false): void {
    if (songs.length === 0) return
    if (this.isSyncClientActive()) {
      const idx = shuffleStart ? Math.floor(Math.random() * songs.length) : Math.max(0, Math.min(songs.length - 1, startIndex))
      const selection = syncPlaylistSelection(songs, idx)
      this.syncClient.sendCommand('playTracks', { tracks: selection.tracks, index: selection.index })
      return
    }
    if (!keepHeartbeat) this.heartbeatActive = false
    if (!keepFm) this.fmActive = false
    const copy: Song[] = []
    for (let i = 0; i < songs.length; i++) copy.push(songs[i])
    this.syncQueue(copy)
    if (shuffleStart) {
      if (!keepHeartbeat && !keepFm) this.playMode = 'shuffle'
      const randomIdx = Math.floor(Math.random() * copy.length)
      this.playAt(randomIdx)
    } else {
      this.playAt(startIndex)
    }
  }

  private nextIndex(step: number, automatic: boolean = false): number {
    const count = this.queue.length
    if (count === 0) return -1
    if (count === 1) return automatic && (this.playMode === 'sequential' || this.fmActive) ? -1 : 0
    if (this.playMode === 'shuffle' && !this.heartbeatActive && !this.fmActive && !this.autoSmartOrder) {
      let pick = Math.floor(Math.random() * count)
      if (pick === this.currentIndex) pick = (pick + 1) % count
      return pick
    }
    if (automatic && (this.playMode === 'sequential' || this.fmActive) && !this.heartbeatActive) {
      const next = this.currentIndex + step
      return next >= 0 && next < count ? next : -1
    }
    return (this.currentIndex + step + count) % count
  }

  private stepTrack(delta: number): void {
    if (this.isSyncClientActive()) {
      this.syncClient.sendCommand(delta >= 0 ? 'next' : 'prev')
      return
    }
    const target = this.nextIndex(delta, false)
    if (target >= 0) this.playAt(target)
  }

  private updateCoverTheme(cover: string): void {
    const token = ++this.themeReqId
    extractCoverPalette(cover).then((extracted: CoverPalette) => {
      if (token !== this.themeReqId) return
      this.getUIContext().animateTo({
        duration: 520,
        curve: Curve.EaseOut
      }, () => {
        this.palette = extracted
      })
    }).catch(() => {})
  }

  private isLyricsVisible(): boolean {
    if (this.wide) return this.lyricsMode
    if (!this.expanded) return false
    return this.isLandscapePhone || this.lyricsMode
  }

  private syncSmoothClock(timeMs: number, forceSnap: boolean = true): void {
    this.lyricAnchorMs = timeMs
    this.lyricAnchorWall = Date.now()
    if (forceSnap || !this.playing || Math.abs(timeMs - this.smoothElapsedMs) > 90 || timeMs < this.smoothElapsedMs - 30) {
      this.smoothElapsedMs = timeMs
    }
  }

  private stopLyricClock(): void {
    if (this.lyricClockTimer >= 0) {
      clearInterval(this.lyricClockTimer)
      this.lyricClockTimer = -1
    }
  }

  private updateLyricClockState(): void {
    const shouldTick = this.playing && this.lyricsSynced && this.lyricLines.length > 0 && this.isLyricsVisible()
    if (shouldTick) {
      if (this.lyricClockTimer < 0) {
        this.lyricAnchorMs = this.elapsedMs
        this.lyricAnchorWall = Date.now()
        this.smoothElapsedMs = this.elapsedMs
        this.lyricClockTimer = setInterval(() => {
          if (!this.playing || !this.isLyricsVisible()) {
            this.stopLyricClock()
            return
          }
          const projected = Math.min(
            Math.max(this.duration, 1),
            this.lyricAnchorMs + Math.max(0, Date.now() - this.lyricAnchorWall) * this.playbackSpeed
          )
          this.smoothElapsedMs = projected
          this.syncLyricCursor(projected)
        }, 16)
      }
    } else {
      this.stopLyricClock()
      this.smoothElapsedMs = this.elapsedMs
    }
  }

  private wordProgress(word: LyricWord): number {
    const dur = Math.max(word.endMs - word.startMs, 140)
    const raw = (this.smoothElapsedMs - word.startMs) / dur
    if (raw <= 0) return 0
    if (raw >= 1) return 1
    return raw
  }

  private scrollLyricToCenter(targetIdx: number, animated: boolean): void {
    if (targetIdx < 0 || !this.lyricsSynced || this.lyricLines.length === 0) return
    try {
      if (animated && this.lyricViewportHeight > 80) {
        const rect = this.lyricScroller.getItemRect(targetIdx)
        const cur = this.lyricScroller.currentOffset()
        if (rect && rect.height > 0 && cur !== undefined) {
          const targetCenterY = this.lyricViewportHeight * 0.42
          const itemCenterY = rect.y + rect.height * 0.5
          const delta = itemCenterY - targetCenterY
          if (Math.abs(delta) > 1.5) {
            this.lyricScroller.scrollTo({
              xOffset: 0,
              yOffset: cur.yOffset + delta,
              animation: {
                duration: 640,
                curve: curves.cubicBezierCurve(0.22, 1, 0.36, 1),
                canOverScroll: false
              }
            })
          }
          return
        }
      }
      this.lyricScroller.scrollToIndex(targetIdx, animated, ScrollAlign.CENTER)
    } catch {
      // Ignore scroll race while list mounts.
    }
  }

  private scheduleLyricCenterScroll(animated: boolean, delayMs: number = 80): void {
    if (!this.lyricsSynced || this.lyricLines.length === 0) return
    const targetIdx = this.activeLyricIdx >= 0 ? this.activeLyricIdx : 0
    setTimeout(() => {
      if (!this.isLyricsVisible() || Date.now() < this.manualScrollUntil) return
      this.scrollLyricToCenter(targetIdx, animated)
    }, delayMs)
  }

  private syncLyricCursor(timeMs: number): void {
    if (!this.lyricsSynced || this.lyricLines.length === 0) return
    const nextIdx = activeLyricIndex(this.lyricLines, timeMs)
    if (nextIdx !== this.activeLyricIdx) {
      this.activeLyricIdx = nextIdx
      if (nextIdx >= 0 && this.isLyricsVisible() && Date.now() >= this.manualScrollUntil) {
        this.scrollLyricToCenter(nextIdx, true)
      }
    }
  }

  private totalDownloadsBytes(): number {
    let sum = 0
    for (let i = 0; i < this.downloads.length; i++) {
      sum += this.downloads[i].sizeBytes
    }
    return sum
  }

  private refreshCacheMetrics(): void {
    this.lyricCacheSizeBytes = this.store.lyricCacheBytes()
  }

  private clearLyricDiskCache(): void {
    this.store.clearLyricCache()
    this.refreshCacheMetrics()
    this.showBanner('已清理歌词缓存')
  }

  private reloadLyricsFor(
    songId: number,
    token: number,
    title: string = '',
    artists: string = '',
    forceRefresh: boolean = false
  ): void {
    if (!forceRefresh) {
      const cached = this.store.readCachedLyrics(songId, this.lyricSourcePref)
      if (cached !== null) {
        this.lyricLines = cached.lines
        this.plainLyric = cached.plain
        this.lyricsSynced = cached.synced
        this.activeLyricSource = cached.source
        this.lyricsLoading = false
        this.syncLyricCursor(this.elapsedMs)
        this.updateLyricClockState()
        this.scheduleLyricCenterScroll(false, 90)
        return
      }
    }
    this.lyricsLoading = true
    fetchLyrics(songId, this.lyricSourcePref, title, artists).then((parsed) => {
      if (token !== this.playId) return
      this.lyricLines = parsed.lines
      this.plainLyric = parsed.plain
      this.lyricsSynced = parsed.synced
      this.activeLyricSource = parsed.source
      this.lyricsLoading = false
      this.store.writeCachedLyrics(songId, this.lyricSourcePref, parsed)
      this.refreshCacheMetrics()
      this.syncLyricCursor(this.elapsedMs)
      this.updateLyricClockState()
      this.scheduleLyricCenterScroll(false, 90)
    }).catch(() => {
      if (token === this.playId) {
        this.lyricLines = []
        this.plainLyric = '暂无歌词'
        this.lyricsSynced = false
        this.activeLyricSource = 'netease'
        this.lyricsLoading = false
      }
    })
  }

  private fadeWindow(): number {
    return this.mixCtrl.fadeWindow()
  }

  private cancelMix(restoreVolume: boolean = true): void {
    this.mixCtrl.cancel(restoreVolume)
  }

  private recordTrackMixFeatures(outSongId: number, inSongId: number, plan: MobileMixPlan): void {
    let updated = false
    const saveOne = (id: number, bpm: number, keyLabel: string) => {
      if (id <= 0 || !Number.isFinite(bpm) || bpm <= 0) return
      const parsed = parseCamelotLabel(keyLabel)
      const feat: TrackMixFeature = {
        bpm: Math.round(bpm * 10) / 10,
        camelotNumber: parsed ? parsed.camelotNumber : 0,
        camelotMode: parsed ? parsed.camelotMode : 'B'
      }
      this.mixFeatures[String(id)] = feat
      updated = true
    }
    saveOne(outSongId, plan.bpmOut, plan.outKey)
    saveOne(inSongId, plan.bpmIn, plan.inKey)
    if (updated) {
      this.store.saveMixFeatures(this.mixFeatures).catch(() => {})
      if (this.autoSmartOrder) {
        this.applyAutoSmartOrder(true)
      }
    }
  }

  private applyAutoSmartOrder(preserveImmediateNext: boolean): number {
    if (this.heartbeatActive || this.playMode === 'repeat' || this.isSyncClientActive() || this.currentIndex < 0) {
      return 0
    }
    const res = smartReorderHarmonyQueue(this.queue, this.currentIndex, this.mixFeatures, preserveImmediateNext)
    if (res.changed) {
      this.syncQueue(res.tracks)
      this.persistQueueState()
      this.publishSyncHostState()
    }
    return res.knownCount
  }

  private toggleAutoSmartOrder(enabled: boolean): void {
    this.autoSmartOrder = enabled
    this.store.saveString('autoSmartOrder', enabled ? '1' : '0').catch(() => {})
    if (!enabled) {
      this.showBanner('已关闭自动顺滑排歌')
      return
    }
    const count = this.applyAutoSmartOrder(this.mixing)
    this.showBanner(count >= 2 ? `已开启自动顺滑 · 已优化 ${count} 首` : '已开启自动顺滑 · 听歌积累节拍后自动重排')
  }

  private handlePlayFailure(token: number, song: Song, notice: string = '本曲暂不可播放，试试下一首', allowSkip: boolean = true): void {
    if (token !== this.playId) return
    this.playing = false
    if (allowSkip && this.queue.length > 1 && this.consecutivePlayFailures < 3) {
      this.consecutivePlayFailures++
      this.showBanner(`《${song.name}》暂不可播，已自动跳过`)
      setTimeout(() => {
        if (token === this.playId) {
          const next = this.nextIndex(1, true)
          if (next >= 0 && next !== this.currentIndex) this.playAt(next)
        }
      }, 650)
    } else {
      this.consecutivePlayFailures = 0
      this.showBanner(notice)
    }
  }

  private async resolvePlayableSource(song: Song, token: number, promoted?: MixDeck): Promise<string | null> {
    const offline = this.findDownload(song.id)
    if (promoted) {
      this.openLocalFd = promoted.fd
      this.actualQuality = promoted.quality
      this.currentStreamGainDb = promoted.gainDb ?? 0
      this.isLocalPlayback = promoted.fd >= 0
      this.mixSource = this.isLocalPlayback && offline ? offline.filePath : promoted.url
      return promoted.url
    }
    if (offline !== null) {
      const opened = this.store.openLocalFdUrl(offline.filePath)
      if (opened !== null) {
        this.openLocalFd = opened.fd
        this.actualQuality = offline.quality
        this.isLocalPlayback = true
        this.isTrialStream = false
        this.mixSource = offline.filePath
        return opened.url
      }
    }
    const resolved = await resolveStream(song.id, this.playQuality)
    if (token !== this.playId) return null
    if (!resolved || !resolved.url) {
      this.handlePlayFailure(token, song, '本曲暂无可播放音源（可尝试登录账号）')
      return null
    }
    this.actualQuality = resolved.quality
    this.isTrialStream = resolved.isTrial
    this.currentStreamGainDb = resolved.gainDb ?? 0
    this.mixSource = resolved.url
    return resolved.url
  }

  private handleAudioInterrupt(token: number, info: audio.InterruptEvent): void {
    if (token !== this.playId) return
    if (info.forceType === audio.InterruptForceType.INTERRUPT_FORCE) {
      if (info.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE) {
        if (this.playing) this.interruptedWhilePlaying = true
        this.playing = false
        this.updateLyricClockState()
        this.bgMedia.updatePlaybackState(false, this.elapsedMs).catch(() => {})
      } else if (info.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
        this.interruptedWhilePlaying = false
        this.playing = false
        this.updateLyricClockState()
        this.bgMedia.updatePlaybackState(false, this.elapsedMs).catch(() => {})
      }
    } else if (
      info.forceType === audio.InterruptForceType.INTERRUPT_SHARE &&
      info.hintType === audio.InterruptHint.INTERRUPT_HINT_RESUME &&
      this.interruptedWhilePlaying
    ) {
      this.interruptedWhilePlaying = false
      this.resumePlayback()
    }
  }

  private handlePlayerTimeUpdate(token: number, player: media.AVPlayer, time: number): void {
    if (token !== this.playId) return
    this.elapsedMs = time
    this.syncSmoothClock(time, false)
    if (!this.seeking) {
      this.seekValue = time
    }
    if (this.autoMix && !this.mixCtrl.hasAttempted() && this.playing && this.queue.length > 1 && this.duration >= 30000 &&
      this.duration - time < 34000 && this.duration - time > this.fadeWindow() * 1000 + 500 &&
      this.sleepMode !== 'track' && this.playMode !== 'repeat' && !this.isTrialStream) {
      this.mixCtrl.prepare().catch((err: Object) => diagnostics.record('automix', 'prepareMix failed', err))
    }
    if (!this.mixing && this.fadeWindow() > 0 && this.playing && this.fadeTimer < 0 && this.duration > this.fadeWindow() * 2000) {
      const remaining = this.duration - time
      const windowMs = this.fadeWindow() * 1000
      if (remaining > 0 && remaining <= windowMs) {
        const vol = computeFadeOutVolume(this.targetPlaybackVolume(), remaining, windowMs)
        try { player.setVolume(vol) } catch {}
      }
    }
    this.syncLyricCursor(time)
  }

  private handlePlayerStateChange(
    token: number,
    player: media.AVPlayer,
    song: Song,
    resumeSeekMs: number,
    state: media.AVPlayerState
  ): void {
    if (token !== this.playId) return
    const isNowPlaying = state === 'playing'
    if (isNowPlaying) {
      this.consecutivePlayFailures = 0
    }
    if (isNowPlaying !== this.playing) {
      this.playing = isNowPlaying
      this.onScrobblePlaybackState(isNowPlaying)
      this.playTrigger++
      this.syncSmoothClock(this.elapsedMs, true)
      this.updateLyricClockState()
      this.bgMedia.updatePlaybackState(isNowPlaying, this.elapsedMs).catch(() => {})
      if (isNowPlaying) {
        this.bgMedia.startBackgroundTask().catch(() => {})
      }
      this.publishSyncHostState()
    }
    if (state === 'initialized') {
      player.audioRendererInfo = {
        usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
        rendererFlags: 0
      }
      player.prepare().catch(() => this.handlePlayFailure(token, song))
    } else if (state === 'prepared') {
      if (player.duration > 0) this.duration = player.duration
      this.bgMedia.updateMetadata(song, this.duration).catch(() => {})
      this.bgMedia.syncFavoriteAndMode(this.isLiked(song.id), this.playMode).catch(() => {})
      if (this.playbackSpeed !== 1.0) {
        try { player.setSpeed(this.speedToEnum(this.playbackSpeed)) } catch {}
      }
      if (resumeSeekMs > 0) {
        player.seek(Math.floor(resumeSeekMs))
      }
      try { player.setVolume(this.initialPlayVolume()) } catch {}
      player.play().then(() => {
        this.rampVolumeIn(player)
      }).catch(() => this.handlePlayFailure(token, song))
    } else if (state === 'paused' || state === 'stopped') {
      this.cancelMix(false)
    } else if (state === 'completed') {
      this.handleTrackCompleted(token, player, song)
    }
  }

  private handleTrackCompleted(token: number, player: media.AVPlayer, song: Song): void {
    if (this.mixing && this.sleepMode !== 'track' && this.mixCtrl.promoteActiveIfPlaying()) {
      return
    }
    this.cancelMix(false)
    if (this.sleepMode === 'track') {
      this.sleepMode = 'off'
      this.sleepRemainingSec = 0
      this.playing = false
      this.bgMedia.updatePlaybackState(false, this.duration).catch(() => {})
      this.showBanner('已播完本首，定时暂停生效')
      return
    }
    if (this.playMode === 'repeat' && !this.heartbeatActive && !this.fmActive) {
      try { player.setVolume(this.initialPlayVolume()) } catch {}
      player.seek(0)
      player.play().then(() => {
        this.rampVolumeIn(player)
      }).catch(() => this.handlePlayFailure(token, song))
      return
    }
    const next = this.nextIndex(1, true)
    if (next >= 0) {
      this.playAt(next)
    } else if (this.fmActive) {
      const channel = findFmChannel(this.fmChannelId)
      fetchPersonalFm(channel.mode, channel.subMode).then((fetched: Song[]) => {
        if (!this.fmActive || fetched.length === 0) {
          this.playing = false
          this.bgMedia.updatePlaybackState(false, this.duration).catch(() => {})
          return
        }
        const nextIdx = this.queue.length
        const nextQueue: Song[] = []
        for (let i = 0; i < this.queue.length; i++) nextQueue.push(this.queue[i])
        for (let i = 0; i < fetched.length; i++) nextQueue.push(fetched[i])
        this.syncQueue(nextQueue)
        this.playAt(nextIdx)
      }).catch(() => {
        this.playing = false
        this.bgMedia.updatePlaybackState(false, this.duration).catch(() => {})
      })
    } else {
      this.playing = false
      this.bgMedia.updatePlaybackState(false, this.duration).catch(() => {})
    }
  }

  private async playAt(index: number, resumeSeekMs: number = 0, promoted?: MixDeck): Promise<void> {
    this.cancelMix(false)
    this.stopFadeTimer()
    if (index < 0 || index >= this.queue.length) return
    const token = ++this.playId
    const song = this.queue[index]
    this.currentStreamGainDb = 0
    this.beginScrobbleRound(song.id)
    this.currentIndex = index
    this.song = song
    if (this.fmActive) {
      this.ensureFmRefill(index)
    }
    if (this.autoSmartOrder && !this.fmActive) {
      this.applyAutoSmartOrder(false)
    }
    this.playing = false
    this.elapsedMs = resumeSeekMs
    this.syncSmoothClock(resumeSeekMs, true)
    this.stopLyricClock()
    this.seekValue = resumeSeekMs
    this.seeking = false
    this.duration = Math.max(song.dt, 1)
    this.isTrialStream = false
    this.isLocalPlayback = false
    this.lyricLines = []
    this.plainLyric = ''
    this.lyricsSynced = false
    this.activeLyricIdx = -1
    this.recordRecent(song)
    this.persistQueueState()
    this.updateCoverTheme(song.al.picUrl)
    this.reloadLyricsFor(song.id, token, song.name, artistText(song))
    this.publishSyncHostState(resumeSeekMs)

    const previous = this.player
    this.player = undefined
    const prevFd = this.openLocalFd
    this.openLocalFd = -1
    this.interruptedWhilePlaying = false

    try {
      if (previous) previous.release().catch(() => {}).finally(() => { this.store.closeFd(prevFd) })
      else this.store.closeFd(prevFd)

      const streamUrl = await this.resolvePlayableSource(song, token, promoted)
      if (!streamUrl || token !== this.playId) return

      const player = promoted ? promoted.player : await media.createAVPlayer()
      if (token !== this.playId) {
        await player.release()
        return
      }
      this.player = player
      player.on('error', () => {
        this.handlePlayFailure(token, song, '播放遇到网络波动，请重试或切歌', true)
      })
      player.on('audioInterrupt', (info: audio.InterruptEvent) => {
        this.handleAudioInterrupt(token, info)
      })
      player.on('audioOutputDeviceChangeWithInfo', (info: audio.AudioStreamDeviceChangeInfo) => {
        if (token !== this.playId) return
        if (info.changeReason === audio.AudioStreamDeviceChangeReason.REASON_OLD_DEVICE_UNAVAILABLE && this.playing) {
          this.interruptedWhilePlaying = false
          this.pausePlayback()
          this.showBanner('耳机已断开，已暂停播放')
        }
      })
      player.on('timeUpdate', (time: number) => {
        this.handlePlayerTimeUpdate(token, player, time)
      })
      player.on('stateChange', (state: media.AVPlayerState) => {
        this.handlePlayerStateChange(token, player, song, resumeSeekMs, state)
      })
      if (promoted) {
        this.playing = true
        this.duration = player.duration > 0 ? player.duration : this.duration
        player.setVolume(this.targetPlaybackVolume())
        try { player.setSpeed(this.speedToEnum(this.playbackSpeed)) } catch {}
        this.updateLyricClockState()
        this.bgMedia.updateMetadata(song, this.duration).catch(() => {})
        this.bgMedia.updatePlaybackState(true, resumeSeekMs, this.isLiked(song.id), this.playMode).catch(() => {})
      } else {
        player.url = streamUrl
      }
    } catch {
      this.handlePlayFailure(token, song)
    }
  }

  private pausePlayback(): void {
    this.cancelMix(false)
    this.stopFadeTimer()
    const player = this.player
    if (player?.state === 'playing') {
      player.pause().then(() => {
        this.bgMedia.updatePlaybackState(false, this.elapsedMs).catch(() => {})
      }).catch(() => this.showBanner('暂停失败'))
    }
  }

  private resumePlayback(): void {
    const player = this.player
    this.stopFadeTimer()
    this.bgMedia.startBackgroundTask().catch(() => {})
    this.bgMedia.activateSession().catch(() => {})
    if (player?.state === 'paused' || player?.state === 'completed' || player?.state === 'prepared') {
      try { player.setVolume(this.initialPlayVolume()) } catch {}
      player.play().then(() => {
        this.rampVolumeIn(player)
        this.bgMedia.updatePlaybackState(true, this.elapsedMs, undefined, undefined, this.playbackSpeed).catch(() => {})
      }).catch(() => {
        if (this.currentIndex >= 0) {
          this.playAt(this.currentIndex, this.elapsedMs)
        } else {
          this.showBanner('继续播放失败')
        }
      })
    } else if (this.currentIndex >= 0) {
      this.playAt(this.currentIndex, this.elapsedMs)
    }
  }

  private togglePlay(): void {
    if (this.isSyncClientActive()) {
      this.syncClient.sendCommand('toggle')
      return
    }
    if (this.player?.state === 'playing') {
      this.pausePlayback()
    } else {
      this.resumePlayback()
    }
  }

  private seekTo(ms: number): void {
    if (this.isSyncClientActive()) {
      const clamped = Math.max(0, Math.min(Math.floor(ms), Math.max(this.duration, 1)))
      this.elapsedMs = clamped
      this.seekValue = clamped
      this.syncSmoothClock(clamped, true)
      this.syncLyricCursor(clamped)
      this.syncClient.sendCommand('seek', { positionMs: clamped })
      return
    }
    this.cancelMix()
    const clamped = Math.max(0, Math.min(Math.floor(ms), Math.max(this.duration, 1)))
    this.elapsedMs = clamped
    this.syncSmoothClock(clamped, true)
    this.seekValue = clamped
    this.syncLyricCursor(clamped)
    if (this.player && (this.player.state === 'playing' || this.player.state === 'paused' || this.player.state === 'prepared' || this.player.state === 'completed')) {
      this.player.seek(clamped)
      this.bgMedia.updatePlaybackState(this.playing, clamped).catch(() => {})
    }
    this.publishSyncHostState(clamped)
  }

  private progressRatio(): number {
    const total = Math.max(this.duration, 1)
    const current = this.seeking ? this.seekValue : this.elapsedMs
    return Math.max(0, Math.min(1, current / total))
  }

  private currentLyricPreview(): string {
    if (this.lyricsLoading) return '正在同步歌词…'
    if (this.lyricsSynced && this.lyricLines.length > 0) {
      const idx = this.activeLyricIdx >= 0 ? this.activeLyricIdx : 0
      return this.lyricLines[idx].text
    }
    return this.plainLyric ? this.plainLyric.split('\n')[0] : '点击查看歌词'
  }

  private currentLyricTranslation(): string {
    if (!this.showTranslation) return ''
    if (this.lyricsSynced && this.activeLyricIdx >= 0 && this.activeLyricIdx < this.lyricLines.length) {
      return this.lyricLines[this.activeLyricIdx].translation
    }
    return ''
  }

  private quickPicks(): PlaylistSummary[] {
    const picks: PlaylistSummary[] = []
    for (let i = 0; i < this.recommendedPlaylists.length && picks.length < 4; i++) {
      picks.push(this.recommendedPlaylists[i])
    }
    for (let i = 0; i < this.topCharts.length && picks.length < 6; i++) {
      picks.push(this.topCharts[i])
    }
    return picks
  }

  private tabPillWidth(): number {
    return Math.max(0, (this.dockWidth - 12) / TABS.length)
  }

  private tabPillOffset(): number {
    return this.tabPillWidth() * this.activeTab
  }

  private bottomListPadding(): number {
    if (this.isLandscapePhone && !this.wide) {
      return Math.max(10, this.safeBottom) + 74
    }
    const miniHeight = !this.wide && this.song !== null ? 74 : 0
    return this.safeBottom + 86 + miniHeight
  }

  private downloadIdList(): number[] {
    const ids: number[] = []
    for (let i = 0; i < this.downloads.length; i++) {
      ids.push(this.downloads[i].song.id)
    }
    return ids
  }

  // --- Browse & Detail Tabs (delegated to components/BrowseViews.ets & TrackComponents.ets) ---

  @Builder
  homeTab() {
    HomeTabView({
      greeting: this.greetingText(),
      account: this.account,
      query: this.query,
      searchKind: this.searchKind,
      searching: this.searching,
      searchMessage: this.searchMessage,
      songResults: this.songResults,
      artistResults: this.artistResults,
      playlistResults: this.playlistResults,
      recognizeOpen: this.recognizeOpen,
      recognizeBusy: this.recognizeBusy,
      recognizeText: this.recognizeText,
      dailySongs: this.dailySongs,
      heartbeatActive: this.heartbeatActive,
      fmActive: this.fmActive,
      fmLoading: this.fmLoading,
      fmChannelId: this.fmChannelId,
      homeLoading: this.homeLoading,
      homeError: this.homeError,
      recommendedPlaylists: this.recommendedPlaylists,
      topCharts: this.topCharts,
      newSongs: this.newSongs,
      currentSongId: this.song?.id ?? -1,
      likedIds: this.likedIds,
      downloadIds: this.downloadIdList(),
      safeTop: this.safeTop,
      safeLeft: this.safeLeft,
      safeRight: this.safeRight,
      isLandscapePhone: this.isLandscapePhone,
      syncConnected: (this.syncRole === 'client' && this.syncConnected) || this.syncPeers.length > 0,
      bottomPad: this.bottomListPadding(),
      accent: this.accent(),
      colors: this.colors(),
      fingerprintController: this.fingerprint,
      onOpenSync: () => { this.openSyncSheet() },
      onOpenSettings: () => { this.settingsOpen = true },
      onOpenLogin: () => { this.openQrSheet() },
      onQueryChange: (val: string) => {
        this.query = val
        if (!val.trim()) {
          this.songResults = []
          this.artistResults = []
          this.playlistResults = []
          this.searchMessage = ''
        }
      },
      onRunSearch: () => { this.runSearch() },
      onClearSearch: () => { this.clearSearch() },
      onSelectSearchKind: (kind: SearchKind) => {
        this.searchKind = kind
        if (this.query.trim()) this.runSearch()
      },
      onToggleRecognize: () => {
        const nextOpen = !this.recognizeOpen
        if (!nextOpen) this.recognitionId++
        this.recognizeText = ''
        this.recognizeOpen = nextOpen
      },
      onIdentify: (source: string) => { this.identify(source) },
      onCancelRecognize: () => {
        this.recognitionId++
        this.recognizeOpen = false
      },
      onOpenDaily: () => { this.openDailyPlaylist() },
      onStartHeartbeat: () => { this.startHeartbeatMode() },
      onOpenFm: () => {
        if (this.fmActive && !this.wide) {
          this.setExpanded(true)
        } else {
          this.startPersonalFm(this.fmChannelId, true)
        }
      },
      onReloadHome: () => { this.loadHome() },
      onOpenPlaylist: (pl: PlaylistSummary) => { this.openPlaylist(pl) },
      onOpenArtist: (id: number, name: string, cover: string) => { this.openArtist(id, name, cover) },
      onPlayList: (songs: Song[], idx: number, shuffle: boolean) => { this.playFromList(songs, idx, shuffle) },
      onEnqueue: (song: Song) => { this.enqueueNext(song) },
      onToggleLike: (song: Song) => { this.toggleLike(song) }
    })
  }

  @Builder
  playlistDetailView() {
    PlaylistDetailView({
      playlist: this.activePlaylist,
      loading: this.playlistLoading,
      errorText: this.playlistError,
      isCreated: this.isActiveCreatedPlaylist(),
      selectMode: this.playlistSelectMode,
      filterText: this.playlistFilter,
      selectedTrackIds: this.selectedTrackIds,
      currentSongId: this.song?.id ?? -1,
      likedIds: this.likedIds,
      downloadIds: this.downloadIdList(),
      safeTop: this.safeTop,
      safeLeft: this.safeLeft,
      safeRight: this.safeRight,
      isLandscapePhone: this.isLandscapePhone,
      bottomPad: this.bottomListPadding(),
      accent: this.accent(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      dataSource: this.playlistDataSource,
      onClose: () => { this.closePlaylist() },
      onToggleSelectMode: () => {
        if (this.playlistSelectMode) {
          this.exitPlaylistSelectMode()
        } else {
          this.playlistSelectMode = true
          this.syncSelectedTrackIds([])
        }
      },
      onDeletePlaylist: () => { this.deleteActivePlaylist() },
      onPlayList: (songs: Song[], idx: number, shuffle: boolean) => { this.playFromList(songs, idx, shuffle) },
      onFilterChange: (val: string) => {
        this.playlistFilter = val
        this.refreshPlaylistDataSource()
      },
      onClearFilter: () => {
        this.playlistFilter = ''
        this.refreshPlaylistDataSource()
      },
      onToggleSelectAll: () => { this.toggleSelectAllFiltered() },
      onBatchEnqueue: () => { this.batchEnqueueSelected() },
      onBatchAddPlaylist: () => { this.openBatchPlaylistPicker() },
      onBatchDownload: () => { this.batchDownloadSelected() },
      onBatchRemove: () => { this.batchRemoveSelected() },
      onToggleTrackSelection: (songId: number) => { this.toggleTrackSelection(songId) },
      onEnqueue: (song: Song) => { this.enqueueNext(song) },
      onToggleLike: (song: Song) => { this.toggleLike(song) },
      onExportDownload: (song: Song) => { this.exportDownloadedSong(song) },
      onRemoveSong: (song: Song) => { this.removeSongFromActivePlaylist(song) }
    })
  }

  @Builder
  artistDetailView() {
    ArtistDetailView({
      artist: this.activeArtist,
      loading: this.artistLoading,
      errorText: this.artistError,
      currentSongId: this.song?.id ?? -1,
      likedIds: this.likedIds,
      downloadIds: this.downloadIdList(),
      activeTab: this.artistTab,
      allSongs: this.artistAllSongs,
      allSongsLoading: this.artistAllSongsLoading,
      allSongsMore: this.artistAllSongsMore,
      albums: this.artistAlbums,
      albumsLoading: this.artistAlbumsLoading,
      albumsMore: this.artistAlbumsMore,
      safeTop: this.safeTop,
      safeLeft: this.safeLeft,
      safeRight: this.safeRight,
      isLandscapePhone: this.isLandscapePhone,
      bottomPad: this.bottomListPadding(),
      accent: this.accent(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      onClose: () => { this.closeArtist() },
      onSelectTab: (tab: number) => { this.selectArtistTab(tab) },
      onLoadMoreSongs: () => { this.loadArtistAllSongs(true) },
      onLoadMoreAlbums: () => { this.loadArtistAlbums(true) },
      onOpenAlbum: (album: AlbumSummary) => { this.openAlbum(album) },
      onPlayList: (songs: Song[], idx: number, shuffle: boolean) => { this.playFromList(songs, idx, shuffle) },
      onEnqueue: (song: Song) => { this.enqueueNext(song) },
      onToggleLike: (song: Song) => { this.toggleLike(song) }
    })
  }

  @Builder
  albumDetailView() {
    AlbumDetailView({
      album: this.activeAlbum,
      loading: this.albumLoading,
      errorText: this.albumError,
      currentSongId: this.song?.id ?? -1,
      likedIds: this.likedIds,
      downloadIds: this.downloadIdList(),
      safeTop: this.safeTop,
      safeLeft: this.safeLeft,
      safeRight: this.safeRight,
      isLandscapePhone: this.isLandscapePhone,
      bottomPad: this.bottomListPadding(),
      accent: this.accent(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      onClose: () => { this.closeAlbum() },
      onOpenArtist: (id: number, name: string) => { this.openArtist(id, name) },
      onPlayList: (songs: Song[], idx: number, shuffle: boolean) => { this.playFromList(songs, idx, shuffle) },
      onEnqueue: (song: Song) => { this.enqueueNext(song) },
      onToggleLike: (song: Song) => { this.toggleLike(song) }
    })
  }

  @Builder
  libraryTab() {
    LibraryTabView({
      account: this.account,
      likedPlaylist: this.likedPlaylistSummary(),
      likedSongsCount: this.likedSongs.length,
      heartbeatActive: this.heartbeatActive,
      recentCount: this.recentTracks.length,
      downloadsCount: this.downloads.length,
      createdPlaylists: this.createdPlaylists(),
      savedPlaylists: this.savedPlaylists(),
      safeTop: this.safeTop,
      safeLeft: this.safeLeft,
      safeRight: this.safeRight,
      isLandscapePhone: this.isLandscapePhone,
      bottomPad: this.bottomListPadding(),
      accent: this.accent(),
      colors: this.colors(),
      onOpenLogin: () => { this.openQrSheet() },
      onOpenCreatePlaylist: () => {
        this.newPlaylistName = ''
        this.newPlaylistPrivate = false
        this.createPlaylistOpen = true
      },
      onOpenSettings: () => { this.settingsOpen = true },
      onStartHeartbeat: () => { this.startHeartbeatMode() },
      onOpenLiked: () => {
        const cloudLiked = this.likedPlaylistSummary()
        if (cloudLiked !== null) {
          this.openPlaylist(cloudLiked)
        } else {
          this.openVirtualPlaylist(-101, '我喜欢的音乐', '本机收藏的红心歌曲', this.likedSongs)
        }
      },
      onOpenRecent: () => {
        this.openVirtualPlaylist(-102, '最近播放', '按最近播放时间排序（最多保留 100 首）', this.recentTracks)
      },
      onOpenDownloads: () => {
        const dlSongs: Song[] = []
        for (let i = 0; i < this.downloads.length; i++) dlSongs.push(this.downloads[i].song)
        this.openVirtualPlaylist(-103, '离线下载', '已下载到本机的离线曲目', dlSongs)
      },
      onOpenPlaylist: (pl: PlaylistSummary) => { this.openPlaylist(pl) }
    })
  }

  // --- Floating Mini-Player & Glass Dock ---

  @Builder
  floatingMiniPlayer() {
    FloatingMiniPlayerView({
      compact: this.isLandscapePhone && !this.wide,
      song: this.song,
      liked: this.song !== null && this.isLiked(this.song.id),
      playing: this.playing,
      heartTrigger: this.heartTrigger,
      playTrigger: this.playTrigger,
      progressRatio: this.progressRatio(),
      accent: this.accent(),
      glassTint: this.glassTint(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      onToggleLike: (s: Song) => { this.toggleLike(s) },
      onTogglePlay: () => { this.togglePlay() },
      onNext: () => { this.stepTrack(1) },
      onExpand: () => { this.setExpanded(true) }
    })
  }

  @Builder
  floatingGlassDock() {
    FloatingGlassDockView({
      compact: this.isLandscapePhone && !this.wide,
      tabs: TABS,
      activeTab: this.activeTab,
      tabPulse: this.tabPulse,
      pillWidth: this.tabPillWidth(),
      pillOffset: this.tabPillOffset(),
      accent: this.accent(),
      dockTint: this.dockTint(),
      lightColor: this.lightColor(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      onSwitchTab: (index: number) => { this.switchTab(index) },
      onMeasureWidth: (width: number) => { this.dockWidth = width }
    })
  }

  // --- Full-Screen Now Playing (delegated to components/NowPlayingViews.ets) ---

  @Builder
  nowPlayingStage(isSplitPane: boolean) {
    NowPlayingStageView({
      isSplitPane: isSplitPane,
      isLandscapePhone: this.isLandscapePhone,
      song: this.song,
      dynamicCoverUrl: this.song === null ? '' : (this.dynamicCoverById.get(this.song.id) ?? ''),
      playing: this.playing,
      playTrigger: this.playTrigger,
      heartTrigger: this.heartTrigger,
      liked: this.song !== null && this.isLiked(this.song.id),
      downloaded: this.song !== null && this.findDownload(this.song.id) !== null,
      downloading: this.song !== null && this.isDownloading(this.song.id),
      likedIds: this.likedIds,
      downloadIds: this.downloadIdList(),
      isLocalPlayback: this.isLocalPlayback,
      isTrialStream: this.isTrialStream,
      actualQuality: this.actualQuality,
      heartbeatActive: this.heartbeatActive,
      fmActive: this.fmActive,
      fmLoading: this.fmLoading,
      fmChannelId: this.fmChannelId,
      playMode: this.playMode,
      mixing: this.mixing,
      seeking: this.seeking,
      seekValue: this.seekValue,
      elapsedMs: this.elapsedMs,
      smoothElapsedMs: this.smoothElapsedMs,
      duration: this.duration,
      lyricsMode: this.lyricsMode,
      lyricsLoading: this.lyricsLoading,
      lyricsSynced: this.lyricsSynced,
      lyricLines: this.lyricLines,
      plainLyric: this.plainLyric,
      activeLyricIdx: this.activeLyricIdx,
      lyricViewportHeight: this.lyricViewportHeight,
      lyricSourcePref: this.lyricSourcePref,
      activeLyricSource: this.activeLyricSource,
      showTranslation: this.showTranslation,
      showRomanization: this.showRomanization,
      lyricPreview: this.currentLyricPreview(),
      lyricTranslation: this.currentLyricTranslation(),
      queueSheetOpen: this.queueSheetOpen,
      autoSmartOrder: this.autoSmartOrder,
      queue: this.queue,
      currentIndex: this.currentIndex,
      sleepBadge: this.sleepTimerBadge(),
      safeTop: this.safeTop,
      safeBottom: this.safeBottom,
      safeLeft: this.safeLeft,
      safeRight: this.safeRight,
      syncRemoteName: this.syncRole === 'client' && this.syncConnected ? (this.syncHostName || '其他设备') : '',
      syncPeersCount: this.syncPeers.length,
      accent: this.accent(),
      glowTop: this.glowTop(),
      glowMid: this.glowMid(),
      lightColor: this.lightColor(),
      sheetTint: this.sheetTint(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      lyricScroller: this.lyricScroller,
      playerPageSwiper: this.playerPageSwiper,
      queueDataSource: this.queueDataSource,
      onCollapse: () => { this.setExpanded(false) },
      onSetLyricsMode: (open: boolean) => { this.setLyricsMode(open) },
      onSwiperAnimationStart: (targetIdx: number) => {
        this.getUIContext().animateTo({
          curve: curves.interpolatingSpring(0, 1, 260, 26)
        }, () => {
          this.lyricsMode = targetIdx === 1
        })
      },
      onSwiperChange: (idx: number) => {
        this.lyricsMode = idx === 1
        this.updateLyricClockState()
        if (idx === 1) {
          this.scheduleLyricCenterScroll(true, 100)
        }
      },
      onToggleLyricSource: () => {
        this.setLyricSourcePref(this.lyricSourcePref === 'auto' ? 'netease' : 'auto')
      },
      onToggleTranslation: () => { this.toggleTranslation() },
      onToggleRomanization: () => { this.toggleRomanization() },
      onLyricViewportChange: (h: number) => {
        this.lyricViewportHeight = h
        this.scheduleLyricCenterScroll(false, 40)
      },
      onLyricAppear: () => {
        this.updateLyricClockState()
        this.scheduleLyricCenterScroll(false, 80)
      },
      onManualScrollTouch: () => { this.manualScrollUntil = Date.now() + 2200 },
      onSeekLyric: (timeMs: number) => {
        this.manualScrollUntil = 0
        this.seekTo(timeMs)
      },
      onOpenArtist: (id: number, name: string) => { this.openArtist(id, name) },
      onToggleLike: (song: Song) => { this.toggleLike(song) },
      onOpenPlaylistPicker: (song: Song) => { this.openPlaylistPicker(song) },
      onDownload: (song: Song) => { this.downloadSongNow(song) },
      onOpenQuality: () => { this.openQualitySheet() },
      onSliderChange: (value: number, mode: SliderChangeMode) => {
        if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
          this.seeking = true
          this.seekValue = value
        } else {
          this.seeking = false
          this.seekTo(value)
        }
      },
      onCyclePlayMode: () => { this.cyclePlayMode() },
      onSelectFmChannel: (channelId: string) => { this.startPersonalFm(channelId) },
      onTrashFm: () => { this.trashCurrentFmSong() },
      onStepTrack: (delta: number) => { this.stepTrack(delta) },
      onTogglePlay: () => { this.togglePlay() },
      onOpenQueue: () => { this.openQueueSheet() },
      onCloseQueue: () => { this.closeQueueSheet() },
      onOpenComments: () => { this.commentSong = this.song },
      onOpenDevices: () => { this.openSyncSheet() },
      onOpenSettings: () => { this.settingsOpen = true },
      onClearUpcoming: () => { this.clearUpcomingQueue() },
      onToggleAutoSmartOrder: () => { this.toggleAutoSmartOrder(!this.autoSmartOrder) },
      onPlayFromQueue: (index: number) => {
        if (this.isSyncClientActive()) {
          const selected = this.queue[index]
          if (selected) this.syncClient.sendCommand('playIndex', { index: index, trackId: String(selected.id) })
        } else {
          this.playFromList(this.queue, index, false)
        }
      },
      onEnqueueSong: (song: Song) => { this.enqueueNext(song) },
      onRemoveQueueAt: (index: number) => { this.removeQueueAt(index) }
    })
  }

  // --- Overlays (delegated to components/OverlaySheets.ets) ---

  @Builder
  qrLoginOverlay() {
    QrLoginSheet({
      loginTab: this.loginTab,
      phoneInput: this.phoneInput,
      captchaInput: this.captchaInput,
      smsCooldown: this.smsCooldown,
      loginBusy: this.loginBusy,
      qrUrl: this.qrUrl,
      qrStatusText: this.qrStatusText,
      qrExpired: this.qrExpired,
      cookieInput: this.cookieInput,
      loginError: this.loginError,
      accent: this.accent(),
      sheetTint: this.sheetTint(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      webController: this.webController,
      onClose: () => { this.closeQrSheet() },
      onSwitchTab: (tab: number) => { this.switchLoginTab(tab) },
      onPhoneChange: (val: string) => { this.phoneInput = val },
      onCaptchaChange: (val: string) => { this.captchaInput = val },
      onCookieChange: (val: string) => { this.cookieInput = val },
      onRequestSms: () => { this.requestSmsCode() },
      onSubmitSms: () => { this.submitSmsLogin() },
      onSyncWebCookies: (manual: boolean) => { this.syncWebViewCookies(manual) },
      onStartQr: () => { this.startQrFlow() },
      onSubmitCookie: () => { this.submitCookieLogin() }
    })
  }

  @Builder
  settingsOverlay() {
    SettingsSheet({
      account: this.account,
      themeMode: this.themeMode,
      playQuality: this.playQuality,
      downloadQuality: this.downloadQuality,
      lyricSourcePref: this.lyricSourcePref,
      showTranslation: this.showTranslation,
      showRomanization: this.showRomanization,
      autoMix: this.autoMix,
      autoSmartOrder: this.autoSmartOrder,
      loudnessNorm: this.loudnessNorm,
      scrobbleEnabled: this.scrobbleEnabled,
      mixWebReady: this.mixWebReady,
      mixState: this.mixState,
      mixProgress: this.mixProgress,
      mixStatusText: this.mixStatusText,
      stemNativeAvailable: this.stemNativeAvailable,
      stemModelState: this.stemModelState,
      stemModelReceived: this.stemModelReceived,
      stemModelTotal: this.stemModelTotal,
      fadeWindow: this.fadeWindow(),
      playbackSpeed: this.playbackSpeed,
      sleepMode: this.sleepMode,
      sleepBadge: this.sleepTimerBadge(),
      lyricCacheSizeBytes: this.lyricCacheSizeBytes,
      downloadsBytes: this.totalDownloadsBytes(),
      safeBottom: this.safeBottom,
      safeLeft: this.safeLeft,
      safeRight: this.safeRight,
      isLandscapePhone: this.isLandscapePhone,
      accent: this.accent(),
      sheetTint: this.sheetTint(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      onClose: () => { this.settingsOpen = false },
      onLogout: () => { this.logoutAccount() },
      onOpenLogin: () => { this.openQrSheet() },
      onSetThemeMode: (mode: ThemeMode) => { this.setThemeMode(mode) },
      onSetPlayQuality: (q: AudioQuality) => { this.setPlayQuality(q) },
      onSetDownloadQuality: (q: AudioQuality) => { this.setDownloadQuality(q) },
      onSetLyricSourcePref: (pref: LyricSourcePref) => { this.setLyricSourcePref(pref) },
      onToggleTranslation: () => { this.toggleTranslation() },
      onToggleRomanization: () => { this.toggleRomanization() },
      onToggleAutoMix: (enabled: boolean) => {
        this.cancelMix()
        this.autoMix = enabled
        if (!enabled) this.mixWebReady = false
        this.store.saveString('autoMix', enabled ? '1' : '0').catch(() => {})
      },
      onToggleAutoSmartOrder: (enabled: boolean) => {
        this.toggleAutoSmartOrder(enabled)
      },
      onToggleLoudnessNorm: (enabled: boolean) => {
        this.loudnessNorm = enabled
        this.store.saveString('loudnessNorm', enabled ? '1' : '0').catch(() => {})
        if (this.player && this.playing) {
          try { this.player.setVolume(this.targetPlaybackVolume()) } catch {}
        }
        this.showBanner(enabled ? '已开启音量均衡' : '已关闭音量均衡')
      },
      onToggleScrobble: (enabled: boolean) => {
        this.scrobbleEnabled = enabled
        this.store.saveString('scrobbleEnabled', enabled ? '1' : '0').catch(() => {})
        this.showBanner(enabled ? '已开启听歌打卡' : '已关闭听歌打卡')
      },
      onDownloadStemModel: () => {
        this.stemModelStore.download((st: StemModelStatus) => {
          this.stemModelState = st.state
          this.stemModelReceived = st.received
          this.stemModelTotal = st.total
        }).then((ok: boolean) => {
          this.showBanner(ok ? 'Stem 人声分离模型已就绪' : 'Stem 模型下载失败，请稍后重试')
        }).catch(() => {
          this.showBanner('Stem 模型下载失败，请稍后重试')
        })
      },
      onDeleteStemModel: () => {
        this.stemModelStore.deleteModel((st: StemModelStatus) => {
          this.stemModelState = st.state
          this.stemModelReceived = st.received
          this.stemModelTotal = st.total
        })
        this.showBanner('已删除 Stem 人声分离模型')
      },
      onSetFadeSeconds: (sec: number) => { this.setFadeSeconds(sec) },
      onSetPlaybackSpeed: (rate: number) => { this.setPlaybackSpeed(rate) },
      onSetSleepTimer: (key: string) => { this.setSleepTimer(key) },
      onClearLyricCache: () => { this.clearLyricDiskCache() }
    })
  }

  @Builder
  createPlaylistOverlay() {
    CreatePlaylistSheet({
      name: this.newPlaylistName,
      isPrivate: this.newPlaylistPrivate,
      busy: this.playlistActionBusy,
      accent: this.accent(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      onNameChange: (val: string) => { this.newPlaylistName = val },
      onPrivateChange: (val: boolean) => { this.newPlaylistPrivate = val },
      onClose: () => { this.createPlaylistOpen = false },
      onSubmit: () => { this.submitCreatePlaylist() }
    })
  }

  @Builder
  playlistPickerOverlay() {
    PlaylistPickerSheet({
      song: this.playlistPickerSong,
      batch: this.playlistPickerBatch,
      playlists: this.createdPlaylists(),
      safeBottom: this.safeBottom,
      safeLeft: this.safeLeft,
      safeRight: this.safeRight,
      isLandscapePhone: this.isLandscapePhone,
      accent: this.accent(),
      sheetTint: this.sheetTint(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      onClose: () => {
        this.playlistPickerSong = null
        this.playlistPickerBatch = []
      },
      onCreateNew: () => {
        this.playlistPickerSong = null
        this.playlistPickerBatch = []
        this.newPlaylistName = ''
        this.newPlaylistPrivate = false
        this.createPlaylistOpen = true
      },
      onPickPlaylist: (pl: PlaylistSummary) => {
        if (this.playlistPickerBatch.length > 0) {
          this.addBatchToPlaylist(pl, this.playlistPickerBatch)
        } else if (this.playlistPickerSong !== null) {
          this.addSongToPlaylist(pl, this.playlistPickerSong)
        }
      }
    })
  }

  @Builder
  qualityPickerOverlay() {
    QualityPickerSheet({
      playQuality: this.playQuality,
      actualQuality: this.actualQuality,
      isLocalPlayback: this.isLocalPlayback,
      safeBottom: this.safeBottom,
      accent: this.accent(),
      sheetTint: this.sheetTint(),
      blurMode: this.blurMode(),
      colors: this.colors(),
      onClose: () => { this.closeQualitySheet() },
      onSelect: (q: AudioQuality) => {
        this.closeQualitySheet()
        if (this.playQuality !== q) {
          this.setPlayQuality(q)
        }
      }
    })
  }

  // --- Root Shell ---

  @Builder
  mainBrowser() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height(340)
        .linearGradient({
          angle: 180,
          colors: [[this.glowTop(), 0], [this.glowMid(), 0.45], [this.colors().bgScrimTop, 1]]
        })
        .position({ x: 0, y: 0 })

      Column() {
        if (this.activeAlbum !== null) {
          this.albumDetailView()
        } else if (this.activeArtist !== null) {
          this.artistDetailView()
        } else if (this.activePlaylist !== null) {
          this.playlistDetailView()
        } else if (this.activeTab === 0) {
          this.homeTab()
        } else {
          this.libraryTab()
        }
      }
      .width('100%')
      .height('100%')

      // Soft dark bottom scrim so cards scrolling behind the floating glass dock never clash
      Column()
        .width('100%')
        .height((this.isLandscapePhone && !this.wide ? 82 : (!this.wide && this.song !== null ? 196 : 126)) + this.safeBottom)
        .linearGradient({
          angle: 180,
          colors: [[this.colors().bgScrimTop, 0], [this.colors().bgScrimMid, 0.58], [this.colors().bgScrimBottom, 1]]
        })
        .hitTestBehavior(HitTestMode.None)

      if (this.isLandscapePhone && !this.wide) {
        Row({ space: 10 }) {
          if (this.song !== null) {
            Column() {
              this.floatingGlassDock()
            }
            .width(196)

            Column() {
              this.floatingMiniPlayer()
            }
            .layoutWeight(1)
          } else {
            Blank()
            Column() {
              this.floatingGlassDock()
            }
            .width(220)
            Blank()
          }
        }
        .width('100%')
        .padding({
          left: Math.max(18, this.safeLeft + 10),
          right: Math.max(18, this.safeRight + 10),
          bottom: Math.max(8, this.safeBottom)
        })
      } else {
        Column({ space: 10 }) {
          if (!this.wide && this.song !== null) {
            this.floatingMiniPlayer()
          }
          this.floatingGlassDock()
        }
        .width('100%')
        .padding({ left: 14, right: 14, bottom: this.safeBottom + 10 })
      }
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.wide) {
        Row() {
          Column() {
            this.mainBrowser()
          }
          .layoutWeight(1)
          .height('100%')

          Column() {
            this.nowPlayingStage(true)
          }
          .width(420)
          .height('100%')
          .border({ width: { left: 0.8 }, color: this.colors().surfaceCard })
        }
        .width('100%')
        .height('100%')
      } else {
        this.mainBrowser()

        if (this.expanded) {
          Column() {
            this.nowPlayingStage(false)
          }
          .width('100%')
          .height('100%')
          .transition(TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY))
        }
      }

      if (this.settingsOpen) {
        this.settingsOverlay()
      }

      if (this.qrSheetOpen) {
        this.qrLoginOverlay()
      }

      if (this.createPlaylistOpen) {
        this.createPlaylistOverlay()
      }

      if (this.playlistPickerSong !== null || this.playlistPickerBatch.length > 0) {
        this.playlistPickerOverlay()
      }

      if (this.qualitySheetOpen) {
        this.qualityPickerOverlay()
      }

      if (this.recognizeOpen) {
        RecognizeSheet({
          busy: this.recognizeBusy,
          statusText: this.recognizeText,
          safeBottom: this.safeBottom,
          accent: this.accent(),
          sheetTint: this.sheetTint(),
          blurMode: this.blurMode(),
          colors: this.colors(),
          onIdentify: (source: string) => { this.identify(source) },
          onClose: () => {
            this.recognitionId++
            this.recognizeOpen = false
            this.recognizeText = ''
          }
        })
      }

      if (this.commentSong) {
        CommentsSheet({
          songId: this.commentSong.id,
          title: this.commentSong.name,
          signedIn: this.account !== null,
          safeBottom: this.safeBottom,
          colors: this.colors(),
          accent: this.accent(),
          onClose: () => { this.commentSong = null }
        })
      }
      if (this.syncOpen) {
        SyncSheet({
          role: this.syncRole,
          localHostReady: this.syncLocalHostReady,
          connected: this.syncConnected,
          connecting: this.syncConnecting,
          localTrackTitle: this.song ? this.song.name : '',
          hostName: this.syncHostName,
          activeRemoteUrl: this.syncActiveRemoteUrl,
          hostUrl: this.syncHostUrl,
          hostRoomCode: this.syncHostRoomCode,
          hostShareLink: this.syncHostShareLink,
          hostAllowLanQuick: this.syncHostAllowLanQuick,
          localAccountTag: this.syncAccountTag,
          peers: this.syncPeers,
          targetInput: this.syncTargetInput,
          codeInput: this.syncCodeInput,
          listenTogether: this.syncListenTogether,
          rttMs: this.syncRttMs,
          errorText: this.syncError,
          discovered: this.syncDiscovered,
          remoteState: this.syncRemoteState,
          safeBottom: this.safeBottom,
          safeLeft: this.safeLeft,
          safeRight: this.safeRight,
          isLandscapePhone: this.isLandscapePhone,
          accent: this.accent(),
          sheetTint: this.sheetTint(),
          blurMode: this.blurMode(),
          colors: this.colors(),
          onClose: () => { this.closeSyncSheet() },
          onRefreshDiscovery: () => { this.syncClient.sendDiscoveryProbe() },
          onPickThisDevice: () => {
            if (this.syncRole === 'client') this.handoffSyncToLocal(true)
            else this.syncOpen = false
          },
          onSwitchToDevice: (host: SyncDiscoveredHostDto) => { this.switchToDevice(host) },
          onPullDevice: (host: SyncDiscoveredHostDto) => { void this.pullDeviceIntoSync(host) },
          onToggleDiscoverable: (enabled: boolean) => {
            if (enabled) this.startSyncHost(false).catch(() => {})
            else this.stopSyncHost(false)
          },
          onToggleLanQuick: (enabled: boolean) => {
            this.syncHostAllowLanQuick = enabled
            this.store.saveBool('syncAllowLanQuick', enabled).catch(() => {})
            if (this.syncLocalHostReady) this.startSyncHost(true).catch(() => {})
          },
          onCopyShareLink: () => { this.copySyncShareLink() },
          onTargetChange: (val: string) => { this.syncTargetInput = val },
          onCodeChange: (val: string) => { this.syncCodeInput = val },
          onToggleListenTogether: (enabled: boolean) => { this.toggleSyncListenTogether(enabled) },
          onScanQr: () => { this.scanSyncQr().catch(() => {}) },
          onConnect: () => { this.connectSync() },
          onLeaveKeepPlaying: () => { this.handoffSyncToLocal(false) },
          onDisconnect: () => { this.disconnectSyncOnly() }
        })
      }

      Web({ src: $rawfile('fingerprint.html'), controller: this.fingerprint })
        .javaScriptAccess(true).width(1).height(1).opacity(0).hitTestBehavior(HitTestMode.None)

      if (this.autoMix) {
        Web({ src: $rawfile('fingerprint.html'), controller: this.mixWeb })
          .javaScriptAccess(true).width(1).height(1).opacity(0).hitTestBehavior(HitTestMode.None)
          .onPageEnd(() => { this.mixWebReady = true })
      }
      if (this.statusBanner) {
        Row() {
          Text(this.statusBanner)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().textPrimary)
            .textAlign(TextAlign.Center)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .height(38)
        .constraintSize({ minWidth: this.expanded ? 228 : 168, maxWidth: '84%' })
        .padding({ left: 18, right: 18 })
        .borderRadius(19)
        .margin({ top: this.isLandscapePhone ? Math.max(10, this.safeTop > 0 ? 8 : 10) : this.safeTop + 12 })
        .backgroundColor(this.colors().bgBanner)
        .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode() })
        .border({ width: 0.9, color: this.colors().borderStrong })
        .shadow({ radius: 22, color: this.colors().shadowColor, offsetY: 8 })
        .hitTestBehavior(HitTestMode.None)
        .transition(
          TransitionEffect.asymmetric(
            TransitionEffect.OPACITY
              .combine(TransitionEffect.scale({ x: 0.86, y: 0.86 }))
              .combine(TransitionEffect.translate({ y: -10 }))
              .animation({ curve: curves.interpolatingSpring(0, 1, 240, 22) }),
            TransitionEffect.OPACITY
              .combine(TransitionEffect.scale({ x: 0.92, y: 0.92 }))
              .combine(TransitionEffect.translate({ y: -8 }))
              .animation({ duration: 220, curve: Curve.EaseIn })
          )
        )
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().bgPrimary)
    .onAreaChange((_: Area, area: Area) => {
      const w = Number(area.width)
      const h = Number(area.height)
      const nextLandscape = w > h && h < 560
      const changed = nextLandscape !== this.isLandscapePhone
      this.isLandscapePhone = nextLandscape
      this.wide = w >= 720 && h >= 560
      if (changed) {
        this.updateLyricClockState()
        this.scheduleLyricCenterScroll(false, 120)
      }
    })
  }
}
