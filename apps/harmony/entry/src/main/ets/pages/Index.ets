import { beatGrid, MixDeck } from '../AutoMix'
import { audioScript, recognitionInput } from '../Recognition'
import { matchAudio } from '../Catalog'
import { common } from '@kit.AbilityKit'
import { audio } from '@kit.AudioKit'
import { media } from '@kit.MediaKit'
import { curves, window } from '@kit.ArkUI'
import { webview } from '@kit.ArkWeb'
import {
  AccountInfo,
  activeLyricIndex,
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
  fetchArtistDetail,
  fetchDailyRecommendations,
  fetchHeartbeatTracks,
  fetchLikedIds,
  fetchLyrics,
  fetchNewSongs,
  fetchPlaylistDetail,
  fetchRecommendedPlaylists,
  fetchTopCharts,
  fetchUserPlaylists,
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
  resolveStream,
  searchArtists,
  SearchKind,
  searchPlaylists,
  searchSongs,
  sendSmsCaptcha,
  setCloudLiked,
  setSessionCookie,
  Song
} from '../Catalog'
import { BackgroundMediaController } from '../BackgroundMedia'
import { CoverPalette, DEFAULT_PALETTE, extractCoverPalette } from '../CoverTheme'
import { applyWindowBarTheme } from '../EntryAbility'
import { LocalStore, ThemeMode } from '../Storage'

type PlayMode = 'sequential' | 'loop' | 'repeat' | 'shuffle'

interface TabItem {
  index: number
  label: string
  icon: Resource
  activeIcon: Resource
}

class SongListDataSource implements IDataSource {
  private items: Song[] = []
  private listeners: DataChangeListener[] = []

  setData(next: Song[]): void {
    this.items = next
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded()
    }
  }

  getDataList(): Song[] {
    return this.items
  }

  totalCount(): number {
    return this.items.length
  }

  getData(index: number): Song {
    return this.items[index]
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener)
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx = this.listeners.indexOf(listener)
    if (idx >= 0) {
      this.listeners.splice(idx, 1)
    }
  }
}

interface SleepOption {
  key: string
  label: string
}

const SLEEP_OPTIONS: SleepOption[] = [
  { key: 'off', label: '关闭' },
  { key: '15', label: '15分' },
  { key: '30', label: '30分' },
  { key: '60', label: '60分' },
  { key: 'track', label: '本首后' }
]

interface FadeOption {
  sec: number
  label: string
}

const FADE_OPTIONS: FadeOption[] = [
  { sec: 0, label: '关闭' },
  { sec: 2, label: '2秒' },
  { sec: 4, label: '4秒' },
  { sec: 6, label: '6秒' }
]

interface SpeedOption {
  rate: number
  label: string
}

const SPEED_OPTIONS: SpeedOption[] = [
  { rate: 0.75, label: '0.75x' },
  { rate: 1.0, label: '1.0x' },
  { rate: 1.25, label: '1.25x' },
  { rate: 1.5, label: '1.5x' }
]

interface ThemeOption {
  key: ThemeMode
  label: string
}

const THEME_OPTIONS: ThemeOption[] = [
  { key: 'system', label: '跟随系统' },
  { key: 'light', label: '浅色' },
  { key: 'dark', label: '深色' }
]

const LIGHT_COLOR_MAP: Map<string, string> = new Map<string, string>([
  ['#0B0A0E', '#F6F6F7'], ['#0E0C13', '#F3F2F6'],
  ['#000B0A0E', '#00F6F6F7'], ['#CC0B0A0E', '#D0F6F6F7'], ['#F50B0A0E', '#F6F6F6F7'],
  ['#FFFFFF', '#16161A'], ['#F7F5FA', '#16161A'], ['#F6F3FB', '#16161A'], ['#F2EFF7', '#1A1820'],
  ['#ECE8F3', '#1C1A24'], ['#EAE6F2', '#1C1A24'], ['#E8E4F0', '#201E28'], ['#E7E3EF', '#201E28'],
  ['#E6E2EE', '#22202A'], ['#E4E0EC', '#22202A'], ['#DFDAE8', '#2A2734'], ['#DCE5F5', '#283142'],
  ['#D8D2E2', '#34303F'], ['#D4CEE0', '#3A3646'], ['#D4CEDE', '#3A3646'],
  ['#CFC9DA', '#4A4656'], ['#CBC5D6', '#504C5C'], ['#C8C2D8', '#524E60'], ['#C8C2D2', '#545060'],
  ['#C6C0D2', '#565262'], ['#C4BED0', '#585464'], ['#B8B2C4', '#5C5868'], ['#B5AFC1', '#605C6C'],
  ['#B0AAB9', '#625E6E'], ['#A8A2B3', '#666272'], ['#A39DB0', '#6A6676'], ['#9F99AD', '#6C6878'],
  ['#9E98AB', '#6E6A7A'], ['#9E98AA', '#6E6A7A'], ['#9B95A6', '#706C7C'],
  ['#8F8A9C', '#7B7788'], ['#8E889C', '#7C7889'], ['#8A8694', '#7E7A8A'], ['#8A8497', '#807C8D'],
  ['#7E788C', '#868292'], ['#7C7689', '#888494'], ['#7A7586', '#8A8696'], ['#7A7488', '#8A8696'],
  ['#78FFFFFF', '#6E16161A'], ['#56FFFFFF', '#5816161A'], ['#4EFFFFFF', '#5016161A'],
  ['#48FFFFFF', '#2E16161A'], ['#45FFFFFF', '#2A16161A'], ['#44FFFFFF', '#2A16161A'],
  ['#42FFFFFF', '#2816161A'], ['#40FFFFFF', '#2616161A'],
  ['#141018', '#FFFFFF'],
  ['#12FFFFFF', '#0B16161A'], ['#14FFFFFF', '#0D16161A'], ['#16FFFFFF', '#0E16161A'],
  ['#18FFFFFF', '#0F16161A'], ['#1AFFFFFF', '#1116161A'], ['#1CFFFFFF', '#1216161A'],
  ['#1EFFFFFF', '#1316161A'], ['#20FFFFFF', '#1416161A'], ['#22FFFFFF', '#1516161A'],
  ['#24FFFFFF', '#1716161A'], ['#26FFFFFF', '#1816161A'], ['#28FFFFFF', '#1A16161A'],
  ['#2AFFFFFF', '#1B16161A'], ['#2BFFFFFF', '#1C16161A'], ['#2CFFFFFF', '#1D16161A'],
  ['#2EFFFFFF', '#1E16161A'], ['#30FFFFFF', '#2016161A'], ['#32FFFFFF', '#2216161A'],
  ['#34FFFFFF', '#2216161A'], ['#38FFFFFF', '#2416161A'], ['#3CFFFFFF', '#2616161A'],
  ['#3EFFFFFF', '#2816161A'],
  ['#25202E', '#E8E6EE'], ['#231F2B', '#E8E6EE'], ['#221E2A', '#E8E6EE'],
  ['#221E28', '#E8E6EE'], ['#221D2A', '#E8E6EE'], ['#1E1B24', '#EAE8F0'],
  ['#EB16131D', '#F7FCFBFC'], ['#DF181520', '#F2FFFFFF'], ['#C4211D2B', '#E8FFFFFF'],
  ['#BF1C1924', '#E8FFFFFF'], ['#B8231E2C', '#E4FFFFFF'], ['#B31F1A28', '#E2FFFFFF'],
  ['#B31E1928', '#E2FFFFFF'], ['#A61E1A28', '#DCFFFFFF'], ['#99221D2B', '#D6FFFFFF'],
  ['#C4000000', '#54000000'], ['#BF000000', '#50000000'], ['#AA000000', '#24000000'],
  ['#99000000', '#48000000'], ['#90000000', '#28000000'], ['#80000000', '#22000000'],
  ['#78000000', '#22000000'], ['#55000000', '#1C000000'], ['#38000000', '#1A000000'],
  ['#5EDB99', '#137D4B'], ['#FF9E9E', '#C62828'], ['#FF8F8F', '#C62828'], ['#FFD180', '#B26A00'],
  ['#28FF5252', '#1FD32F2F'], ['#28FFB74D', '#22E69500'], ['#6E2D4C', '#E06D8D']
])

const TABS: TabItem[] = [
  { index: 0, label: '首页', icon: $r('sys.symbol.house'), activeIcon: $r('sys.symbol.house_fill') },
  { index: 1, label: '音乐库', icon: $r('sys.symbol.music_note_list'), activeIcon: $r('sys.symbol.music_note_list_fill') }
]

const HOME_FILTERS: string[] = ['全部', '推荐歌单', '热门榜单', '新歌速递']

@Entry
@Component
struct Index {
  @StorageProp('safeTop') safeTop: number = 38
  @StorageProp('safeBottom') safeBottom: number = 20
  @StorageProp('systemDark') @Watch('onSystemDarkChange') systemDark: boolean = true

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
  @State private account: AccountInfo | null = null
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
  @State private song: Song | null = null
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

  // Cover-derived dynamic theme
  @State private palette: CoverPalette = DEFAULT_PALETTE
  @State private themeMode: ThemeMode = 'system'

  private searchId: number = 0
  private playId: number = 0
  private playlistReqId: number = 0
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
  @State private mixing: boolean = false
  private mixWeb: webview.WebviewController = new webview.WebviewController()
  private mixId: number = 0
  private mixTimer: number = -1
  private mixAttempt: boolean = false
  private mixSource: string = ''
  private deck?: MixDeck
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

  aboutToAppear(): void {
    this.bootstrap()
  }

  aboutToDisappear(): void {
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
      this.playQuality = prefs.playQuality
      this.actualQuality = prefs.playQuality
      this.downloadQuality = prefs.downloadQuality
      this.lyricSourcePref = prefs.lyricSource
      this.showTranslation = prefs.showTranslation
      this.showRomanization = prefs.showRomanization
      this.autoMix = prefs.autoMix
      this.fadeSeconds = prefs.fadeSeconds
      this.themeMode = prefs.themeMode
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
        onPlay: () => { this.resumePlayback() },
        onPause: () => { this.pausePlayback() },
        onNext: () => { this.stepTrack(1) },
        onPrevious: () => { this.stepTrack(-1) },
        onSeek: (timeMs: number) => { this.seekTo(timeMs) }
      }).catch(() => {})
    }
    this.loadHome()
  }

  onBackPress(): boolean {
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
    this.statusBanner = text
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer)
    }
    this.bannerTimer = setTimeout(() => {
      this.statusBanner = ''
      this.bannerTimer = -1
    }, 2400)
  }

  private switchTab(target: number): void {
    if (target === this.activeTab && this.activePlaylist === null && this.activeArtist === null) return
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 260, 26)
    }, () => {
      this.activeTab = target
      this.tabPulse++
      this.activePlaylist = null
      this.activeArtist = null
    })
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
      const merged: number[] = []
      for (let i = 0; i < cloudLikes.length; i++) merged.push(cloudLikes[i])
      for (let i = 0; i < this.likedIds.length; i++) {
        if (merged.indexOf(this.likedIds[i]) < 0) merged.push(this.likedIds[i])
      }
      this.syncLikedIds(merged)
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
      this.heartbeatActive = true
      this.playMode = 'loop'
      this.playFromList(tracks, 0, true, true)
      this.showBanner(`心动模式已开启 · ${tracks.length} 首`)
    } catch {
      this.showBanner('心动模式加载失败')
    }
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
    if (artistId <= 0) return
    const token = ++this.artistReqId
    this.artistLoading = true
    this.artistError = ''
    this.activePlaylist = null
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 240, 26)
    }, () => {
      this.activeArtist = {
        id: artistId,
        name: fallbackName,
        cover: fallbackCover,
        description: '',
        songs: []
      }
    })
    try {
      const detail = await fetchArtistDetail(artistId)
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

  private closeArtist(): void {
    this.artistReqId++
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 250, 28)
    }, () => {
      this.activeArtist = null
      this.artistLoading = false
      this.artistError = ''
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
    this.recognizeBusy = true
    this.recognizeText = source === '本地文件' ? '正在读取音频' : '正在听 · 12 秒'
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
    if (this.account) {
      setCloudLiked(song.id, willLike).catch(() => {})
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
      this.refreshPlaylistDataSource()
      this.showBanner(`已从「${active.name}」移出`)
      if (this.account) {
        const refreshed = await fetchUserPlaylists(this.account.id).catch((): PlaylistSummary[] => [])
        if (refreshed.length > 0) this.userPlaylists = refreshed
      }
    } catch {
      this.showBanner('移出歌曲失败')
    } finally {
      this.playlistActionBusy = false
    }
  }

  private filteredActivePlaylistTracks(): Song[] {
    const all = this.activePlaylist?.tracks ?? []
    const q = this.playlistFilter.trim().toLowerCase()
    if (!q) return all
    const out: Song[] = []
    for (let i = 0; i < all.length; i++) {
      const s = all[i]
      if (
        s.name.toLowerCase().includes(q) ||
        artistText(s).toLowerCase().includes(q) ||
        s.al.name.toLowerCase().includes(q)
      ) {
        out.push(s)
      }
    }
    return out
  }

  private exitPlaylistSelectMode(): void {
    this.playlistSelectMode = false
    this.syncSelectedTrackIds([])
  }

  private isTrackSelected(id: number): boolean {
    return this.selectedTrackIds.length >= 0 && this.selectedTrackIdSet.has(id)
  }

  private toggleTrackSelection(id: number): void {
    const idx = this.selectedTrackIds.indexOf(id)
    if (idx >= 0) {
      const next: number[] = []
      for (let i = 0; i < this.selectedTrackIds.length; i++) {
        if (i !== idx) next.push(this.selectedTrackIds[i])
      }
      this.syncSelectedTrackIds(next)
    } else {
      this.syncSelectedTrackIds(this.selectedTrackIds.concat([id]))
    }
  }

  private toggleSelectAllFiltered(): void {
    const visible = this.playlistDataSource.getDataList()
    if (visible.length === 0) return
    let allSelected = true
    for (let i = 0; i < visible.length; i++) {
      if (!this.selectedTrackIdSet.has(visible[i].id)) {
        allSelected = false
        break
      }
    }
    if (allSelected) {
      this.syncSelectedTrackIds([])
    } else {
      const ids: number[] = []
      for (let i = 0; i < visible.length; i++) ids.push(visible[i].id)
      this.syncSelectedTrackIds(ids)
    }
  }

  private selectedSongsInActivePlaylist(): Song[] {
    const all = this.activePlaylist?.tracks ?? []
    const out: Song[] = []
    for (let i = 0; i < all.length; i++) {
      if (this.selectedTrackIdSet.has(all[i].id)) out.push(all[i])
    }
    return out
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
      const insertAt = Math.min(this.currentIndex + 1, this.queue.length)
      const nextQueue: Song[] = []
      for (let i = 0; i < this.queue.length; i++) {
        if (i === insertAt) {
          for (let j = 0; j < picked.length; j++) nextQueue.push(picked[j])
        }
        nextQueue.push(this.queue[i])
      }
      if (insertAt >= this.queue.length) {
        for (let j = 0; j < picked.length; j++) nextQueue.push(picked[j])
      }
      this.syncQueue(nextQueue)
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
      const remaining: Song[] = []
      for (let i = 0; i < active.tracks.length; i++) {
        if (!removeSet.has(active.tracks[i].id)) remaining.push(active.tracks[i])
      }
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
      const remaining: Song[] = []
      for (let i = 0; i < active.tracks.length; i++) {
        if (!removeSet.has(active.tracks[i].id)) remaining.push(active.tracks[i])
      }
      this.activePlaylist = {
        id: active.id,
        name: active.name,
        cover: active.cover,
        description: `${remaining.length} 首歌曲`,
        tracks: remaining
      }
      this.refreshPlaylistDataSource()
      this.exitPlaylistSelectMode()
      this.showBanner(`已移出 ${ids.length} 首歌曲`)
      if (this.account) {
        const refreshed = await fetchUserPlaylists(this.account.id).catch((): PlaylistSummary[] => [])
        if (refreshed.length > 0) this.userPlaylists = refreshed
      }
    } catch {
      this.showBanner('批量移出失败')
    } finally {
      this.playlistActionBusy = false
    }
  }

  private persistQueueState(): void {
    const capped: Song[] = []
    let savedIndex = this.currentIndex
    if (this.queue.length <= 100) {
      for (let i = 0; i < this.queue.length; i++) capped.push(this.queue[i])
    } else {
      const start = Math.max(0, Math.min(this.currentIndex - 20, this.queue.length - 100))
      for (let i = start; i < start + 100 && i < this.queue.length; i++) capped.push(this.queue[i])
      savedIndex = Math.max(0, Math.min(this.currentIndex - start, capped.length - 1))
    }
    this.store.saveString('lastQueue', JSON.stringify(capped)).catch(() => {})
    this.store.saveString('lastQueueIndex', String(savedIndex)).catch(() => {})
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

  private tc(darkHex: string): string {
    if (this.isDarkTheme()) return darkHex
    return LIGHT_COLOR_MAP.get(darkHex) ?? darkHex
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

  private rampVolumeIn(player: media.AVPlayer): void {
    this.stopFadeTimer()
    if (this.fadeWindow() <= 0) {
      try { player.setVolume(1.0) } catch {}
      return
    }
    const totalMs = Math.min(this.fadeWindow() * 400, 1400)
    const startWall = Date.now()
    try { player.setVolume(0.06) } catch {}
    this.fadeTimer = setInterval(() => {
      if (this.player !== player || player.state !== 'playing') {
        this.stopFadeTimer()
        return
      }
      const ratio = Math.min(1, (Date.now() - startWall) / totalMs)
      try { player.setVolume(0.06 + 0.94 * ratio) } catch {}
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

  // --- Playback Engine ---

  private cyclePlayMode(): void {
    this.cancelMix()
    if (this.heartbeatActive) {
      this.showBanner('心动模式下锁定列表循环')
      return
    }
    if (this.playMode === 'sequential') {
      this.playMode = 'loop'
      this.showBanner('播放方式：列表循环')
    } else if (this.playMode === 'loop') {
      this.playMode = 'repeat'
      this.showBanner('播放方式：单曲循环')
    } else if (this.playMode === 'repeat') {
      this.playMode = 'shuffle'
      this.showBanner('播放方式：随机播放')
    } else {
      this.playMode = 'sequential'
      this.showBanner('播放方式：列表顺序')
    }
  }

  private cycleQuality(): void {
    const idx = QUALITY_OPTIONS.findIndex((o: QualityOption) => o.key === this.playQuality)
    const next = QUALITY_OPTIONS[(idx + 1) % QUALITY_OPTIONS.length]
    this.setPlayQuality(next.key)
  }

  private setPlayQuality(quality: AudioQuality): void {
    this.playQuality = quality
    this.store.saveString('playQuality', quality).catch(() => {})
    this.showBanner(`默认播放音质：${qualityLabel(quality)}`)
    if (this.song && !this.isLocalPlayback && this.currentIndex >= 0) {
      const resumePos = this.elapsedMs
      this.playAt(this.currentIndex, resumePos)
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

  private playFromList(songs: Song[], startIndex: number, shuffleStart: boolean = false, keepHeartbeat: boolean = false): void {
    if (songs.length === 0) return
    if (!keepHeartbeat) this.heartbeatActive = false
    const copy: Song[] = []
    for (let i = 0; i < songs.length; i++) copy.push(songs[i])
    this.syncQueue(copy)
    if (shuffleStart) {
      this.playMode = 'shuffle'
      const randomIdx = Math.floor(Math.random() * copy.length)
      this.playAt(randomIdx)
    } else {
      this.playAt(startIndex)
    }
  }

  private nextIndex(step: number, automatic: boolean = false): number {
    const count = this.queue.length
    if (count === 0) return -1
    if (count === 1) return automatic && this.playMode === 'sequential' ? -1 : 0
    if (this.playMode === 'shuffle' && !this.heartbeatActive) {
      let pick = Math.floor(Math.random() * count)
      if (pick === this.currentIndex) pick = (pick + 1) % count
      return pick
    }
    if (automatic && this.playMode === 'sequential' && !this.heartbeatActive) {
      const next = this.currentIndex + step
      return next >= 0 && next < count ? next : -1
    }
    return (this.currentIndex + step + count) % count
  }

  private stepTrack(delta: number): void {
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

  private scheduleLyricCenterScroll(animated: boolean, delayMs: number = 80): void {
    if (!this.lyricsSynced || this.lyricLines.length === 0) return
    const targetIdx = this.activeLyricIdx >= 0 ? this.activeLyricIdx : 0
    setTimeout(() => {
      if (!this.isLyricsVisible() || Date.now() < this.manualScrollUntil) return
      try {
        this.lyricScroller.scrollToIndex(targetIdx, animated, ScrollAlign.CENTER)
      } catch {
        // Ignore scroll race while list mounts.
      }
    }, delayMs)
  }

  private syncLyricCursor(timeMs: number): void {
    if (!this.lyricsSynced || this.lyricLines.length === 0) return
    const nextIdx = activeLyricIndex(this.lyricLines, timeMs)
    if (nextIdx !== this.activeLyricIdx) {
      this.activeLyricIdx = nextIdx
      if (nextIdx >= 0 && this.isLyricsVisible() && Date.now() >= this.manualScrollUntil) {
        try {
          this.lyricScroller.scrollToIndex(nextIdx, true, ScrollAlign.CENTER)
        } catch {
          // Ignore scroll race while list is not mounted.
        }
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
    return this.autoMix && !this.fadeSeconds ? 4 : this.fadeSeconds
  }

  private setMixAudioSession(active: boolean): void {
    try {
      const manager = audio.getAudioManager().getSessionManager()
      if (active) {
        const strategy: audio.AudioSessionStrategy = {
          concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_MIX_WITH_OTHERS
        }
        manager.activateAudioSession(strategy).catch(() => {})
      } else {
        manager.deactivateAudioSession().catch(() => {})
      }
    } catch {
      // AudioSessionManager may be unavailable on older devices.
    }
  }

  private cancelMix(): void {
    this.mixId++
    this.mixAttempt = false
    this.mixing = false
    if (this.mixTimer >= 0) clearInterval(this.mixTimer)
    this.mixTimer = -1
    const next = this.deck
    this.deck = undefined
    if (next) {
      next.player.release().catch(() => {}).finally(() => { this.store.closeFd(next.fd) })
    }
    this.setMixAudioSession(false)
    try { this.player?.setVolume(1) } catch {}
  }

  private async prepareMix(): Promise<void> {
    this.mixAttempt = true
    const token = ++this.mixId
    const active = (): boolean => token === this.mixId
    const index = this.nextIndex(1, true)
    if (index < 0 || index === this.currentIndex) return
    const song = this.queue[index]
    if (song.dt > 0 && song.dt < 30000) return
    const local = this.findDownload(song.id)
    const stream = local ? null : await resolveStream(song.id, this.playQuality)
    if (!active() || (!local && (!stream || stream.isTrial))) return
    const player = await media.createAVPlayer()
    if (!active()) {
      await player.release()
      return
    }
    const next = new MixDeck(index, song.id, player, local?.quality ?? stream?.quality ?? this.playQuality)
    this.deck = next
    if (local) {
      const opened = this.store.openLocalFdUrl(local.filePath)
      if (!opened) {
        this.cancelMix()
        this.mixAttempt = true
        return
      }
      next.url = opened.url
      next.fd = opened.fd
    } else if (stream) {
      next.url = stream.url
    }
    const abort = (): void => {
      if (active()) {
        this.cancelMix()
        this.mixAttempt = true
      }
    }
    player.on('error', abort)
    player.on('stateChange', (state: media.AVPlayerState) => {
      if (!active()) return
      if (state === 'initialized') {
        player.audioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_MUSIC, rendererFlags: 0 }
        player.prepare().catch(abort)
      } else if (state === 'prepared') {
        player.setVolume(0)
        if (this.mixTimer >= 0) clearInterval(this.mixTimer)
        this.mixTimer = setInterval(() => { this.tickMix(next) }, 32)
      } else if (state === 'paused' || state === 'completed') {
        abort()
      }
    })
    player.url = next.url
    const a = await beatGrid(this.mixWeb, this.mixSource, active)
    if (a.length !== 2 || !active()) return
    const b = await beatGrid(this.mixWeb, local?.filePath ?? next.url, active)
    if (b.length !== 2 || !active() || next.window > 0) return
    const ratio = b[0] / a[0]
    if (ratio >= 0.94 && ratio <= 1.06) {
      next.rate = ratio
      next.shift = (this.duration - this.fadeWindow() * 1000 - a[1] + b[1] / ratio) % a[0]
    }
  }

  private tickMix(next: MixDeck): void {
    const current = this.player
    if (this.deck !== next) return
    if (!current || current.state !== 'playing' || this.queue[next.index]?.id !== next.id ||
      this.sleepMode === 'track' || this.playMode === 'repeat') {
      this.cancelMix()
      return
    }
    const left = this.duration - current.currentTime
    if (left > this.fadeWindow() * 1000 + next.shift) return
    const p = next.player
    if (next.window === 0) {
      if (left < 700) return
      next.window = left
      this.setMixAudioSession(true)
      try { p.setPlaybackRate(this.playbackSpeed * next.rate) } catch {
        try { p.setSpeed(this.speedToEnum(this.playbackSpeed)) } catch {}
      }
      p.play().catch(() => { if (this.deck === next) this.cancelMix() })
      return
    }
    if (p.state !== 'playing') return
    const phase = Math.max(0, Math.min(1, 1 - left / next.window)) * Math.PI / 2
    this.mixing = phase > 0
    try {
      current.setVolume(Math.cos(phase))
      p.setVolume(Math.sin(phase))
    } catch { this.cancelMix(); return }
    if (left <= 150) this.promoteMix(next)
  }

  private promoteMix(next: MixDeck): void {
    this.deck = undefined
    next.player.off('error')
    next.player.off('stateChange')
    this.playAt(next.index, next.player.currentTime, next)
  }

  private async playAt(index: number, resumeSeekMs: number = 0, promoted?: MixDeck): Promise<void> {
    this.cancelMix()
    this.stopFadeTimer()
    if (index < 0 || index >= this.queue.length) return
    const token = ++this.playId
    const song = this.queue[index]
    this.currentIndex = index
    this.song = song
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

    const previous = this.player
    this.player = undefined
    const prevFd = this.openLocalFd
    this.openLocalFd = -1
    this.interruptedWhilePlaying = false

    const fail = (notice: string = '本曲暂不可播放，试试下一首', allowSkip: boolean = true): void => {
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

    try {
      if (previous) previous.release().catch(() => {}).finally(() => { this.store.closeFd(prevFd) })
      else this.store.closeFd(prevFd)

      // Prefer local offline downloaded file when available!
      let streamUrl = ''
      const offline = this.findDownload(song.id)
      if (promoted) {
        streamUrl = promoted.url
        this.openLocalFd = promoted.fd
        this.actualQuality = promoted.quality
        this.isLocalPlayback = promoted.fd >= 0
      } else if (offline !== null) {
        const opened = this.store.openLocalFdUrl(offline.filePath)
        if (opened !== null) {
          this.openLocalFd = opened.fd
          streamUrl = opened.url
          this.actualQuality = offline.quality
          this.isLocalPlayback = true
          this.isTrialStream = false
        }
      }

      if (!streamUrl) {
        const resolved = await resolveStream(song.id, this.playQuality)
        if (token !== this.playId) return
        if (!resolved || !resolved.url) {
          fail('本曲暂无可播放音源（可尝试登录账号）')
          return
        }
        streamUrl = resolved.url
        this.actualQuality = resolved.quality
        this.isTrialStream = resolved.isTrial
      }

      this.mixSource = this.isLocalPlayback && offline ? offline.filePath : streamUrl
      const player = promoted ? promoted.player : await media.createAVPlayer()
      if (token !== this.playId) {
        await player.release()
        return
      }
      this.player = player
      player.on('error', () => {
        fail('播放遇到网络波动，请重试或切歌', true)
      })
      player.on('audioInterrupt', (info: audio.InterruptEvent) => {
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
        if (token !== this.playId) return
        this.elapsedMs = time
        this.syncSmoothClock(time, false)
        if (!this.seeking) {
          this.seekValue = time
        }
        if (this.autoMix && !this.mixAttempt && this.playing && this.queue.length > 1 && this.duration >= 30000 &&
          this.duration - time < 26000 && this.duration - time > this.fadeWindow() * 1000 + 500 &&
          this.sleepMode !== 'track' && this.playMode !== 'repeat' && !this.isTrialStream) {
          this.prepareMix().catch(() => {})
        }
        if (!this.mixing && this.fadeWindow() > 0 && this.playing && this.fadeTimer < 0 && this.duration > this.fadeWindow() * 2000) {
          const remaining = this.duration - time
          const windowMs = this.fadeWindow() * 1000
          if (remaining > 0 && remaining <= windowMs) {
            const vol = Math.max(0.04, Math.min(1.0, remaining / windowMs))
            try { player.setVolume(vol) } catch {}
          }
        }
        this.syncLyricCursor(time)
      })
      player.on('stateChange', (state: media.AVPlayerState) => {
        if (token !== this.playId) return
        const isNowPlaying = state === 'playing'
        if (isNowPlaying) {
          this.consecutivePlayFailures = 0
        }
        if (isNowPlaying !== this.playing) {
          this.playing = isNowPlaying
          this.playTrigger++
          this.syncSmoothClock(this.elapsedMs, true)
          this.updateLyricClockState()
          this.bgMedia.updatePlaybackState(isNowPlaying, this.elapsedMs).catch(() => {})
          if (isNowPlaying) {
            this.bgMedia.startBackgroundTask().catch(() => {})
          }
        }
        if (state === 'initialized') {
          player.audioRendererInfo = {
            usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
            rendererFlags: 0
          }
          player.prepare().catch(() => fail())
        }
        if (state === 'prepared') {
          if (player.duration > 0) this.duration = player.duration
          this.bgMedia.updateMetadata(song, this.duration).catch(() => {})
          if (this.playbackSpeed !== 1.0) {
            try { player.setSpeed(this.speedToEnum(this.playbackSpeed)) } catch {}
          }
          if (resumeSeekMs > 0) {
            player.seek(Math.floor(resumeSeekMs))
          }
          if (this.fadeWindow() > 0) {
            try { player.setVolume(0.06) } catch {}
          }
          player.play().then(() => {
            this.rampVolumeIn(player)
          }).catch(() => fail())
        }
        if (state === 'paused' || state === 'stopped') this.cancelMix()
        if (state === 'completed') {
          if (this.mixing && this.deck && this.deck.player.state === 'playing' && this.sleepMode !== 'track') {
            this.promoteMix(this.deck)
            return
          }
          this.cancelMix()
          if (this.sleepMode === 'track') {
            this.sleepMode = 'off'
            this.sleepRemainingSec = 0
            this.playing = false
            this.bgMedia.updatePlaybackState(false, this.duration).catch(() => {})
            this.showBanner('已播完本首，定时暂停生效')
            return
          }
          if (this.playMode === 'repeat' && !this.heartbeatActive) {
            player.seek(0)
            player.play().catch(() => fail())
          } else {
            const next = this.nextIndex(1, true)
            if (next >= 0) {
              this.playAt(next)
            } else {
              this.playing = false
              this.bgMedia.updatePlaybackState(false, this.duration).catch(() => {})
            }
          }
        }
      })
      if (promoted) {
        this.playing = true
        this.duration = player.duration > 0 ? player.duration : this.duration
        player.setVolume(1)
        try { player.setSpeed(this.speedToEnum(this.playbackSpeed)) } catch {}
        this.updateLyricClockState()
        this.bgMedia.updateMetadata(song, this.duration).catch(() => {})
        this.bgMedia.updatePlaybackState(true, resumeSeekMs).catch(() => {})
      } else {
        player.url = streamUrl
      }
    } catch {
      fail()
    }
  }

  private pausePlayback(): void {
    this.cancelMix()
    this.stopFadeTimer()
    const player = this.player
    if (player?.state === 'playing') {
      player.pause().catch(() => this.showBanner('暂停失败'))
    }
  }

  private resumePlayback(): void {
    const player = this.player
    if (player?.state === 'paused' || player?.state === 'completed') {
      player.play().then(() => {
        this.rampVolumeIn(player)
      }).catch(() => this.showBanner('继续播放失败'))
    } else if (this.currentIndex >= 0) {
      this.playAt(this.currentIndex)
    }
  }

  private togglePlay(): void {
    if (this.player?.state === 'playing') {
      this.pausePlayback()
    } else {
      this.resumePlayback()
    }
  }

  private seekTo(ms: number): void {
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
    const miniHeight = !this.wide && this.song !== null ? 74 : 0
    return this.safeBottom + 86 + miniHeight
  }

  // --- Reusable Builders ---

  @Builder
  trackRow(song: Song, index: number, list: Song[], showIndex: boolean) {
    Row({ space: 10 }) {
      if (showIndex) {
        if (this.song?.id === song.id) {
          Column() {
            SymbolGlyph($r('sys.symbol.waveform'))
              .fontSize(17)
              .fontColor([this.accent()])
          }
          .width(36)
          .alignItems(HorizontalAlign.Center)
        } else {
          Text(String(index + 1))
            .fontSize(12)
            .minFontSize(10)
            .maxFontSize(12)
            .maxLines(1)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.tc('#8A8694'))
            .width(36)
            .textAlign(TextAlign.Center)
        }
      }

      Stack({ alignContent: Alignment.Center }) {
        Image(mediaUrl(song.al.picUrl, 160))
          .width(48)
          .height(48)
          .borderRadius(10)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.tc('#221E28'))
        if (!showIndex && this.song?.id === song.id) {
          Column() {
            SymbolGlyph($r('sys.symbol.waveform'))
              .fontSize(20)
              .fontColor([this.accent()])
          }
          .width(48)
          .height(48)
          .borderRadius(10)
          .backgroundColor(this.tc('#7A000000'))
          .justifyContent(FlexAlign.Center)
        }
      }

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(song.name)
            .fontSize(15)
            .fontWeight(this.song?.id === song.id ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.song?.id === song.id ? this.accent() : this.tc('#F7F5FA'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.hasDownload(song.id)) {
            SymbolGlyph($r('sys.symbol.checkmark_circle_fill_1'))
              .fontSize(13)
              .fontColor([this.tc('#5EDB99')])
          }
        }
        .width('100%')

        Text(song.al.name ? `${artistText(song)} · ${song.al.name}` : artistText(song))
          .fontSize(12)
          .fontColor(this.tc('#9B95A6'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Column() {
        SymbolGlyph($r('sys.symbol.plus_circle'))
          .fontSize(18)
          .fontColor([this.tc('#8E889C')])
      }
      .width(30)
      .height(34)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.enqueueNext(song)
      })

      Column() {
        SymbolGlyph(this.isLiked(song.id) ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
          .fontSize(19)
          .fontColor([this.isLiked(song.id) ? this.accent() : this.tc('#7A7586')])
      }
      .width(32)
      .height(34)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        this.toggleLike(song)
      })
    }
    .width('100%')
    .padding({ left: 10, right: 6, top: 7, bottom: 7 })
    .borderRadius(14)
    .backgroundColor(this.song?.id === song.id ? this.tc('#1AFFFFFF') : Color.Transparent)
    .onClick(() => {
      this.playFromList(list, index, false)
    })
  }

  @Builder
  playlistShelf(title: string, items: PlaylistSummary[]) {
    Column({ space: 12 }) {
      Text(title)
        .fontSize(19)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.tc('#FFFFFF'))
        .width('100%')
        .padding({ left: 20, right: 20 })

      Scroll() {
        Row({ space: 14 }) {
          ForEach(items, (item: PlaylistSummary) => {
            Column({ space: 8 }) {
              Image(item.cover)
                .width(142)
                .height(142)
                .borderRadius(14)
                .objectFit(ImageFit.Cover)
                .backgroundColor(this.tc('#1E1B24'))

              Text(item.name)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tc('#E8E4F0'))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .lineHeight(18)
                .width(142)
            }
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
              this.openPlaylist(item)
            })
          }, (item: PlaylistSummary) => String(item.id))
        }
        .padding({ left: 20, right: 20 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
  }

  // --- Home Tab (Minimalist) ---

  @Builder
  homeTab() {
    Scroll() {
      Column({ space: 20 }) {
        // Minimalist Header: Greeting + Single Avatar / Login Entry
        Row({ space: 12 }) {
          Text(this.greetingText())
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#FFFFFF'))
            .layoutWeight(1)

          if (this.account) {
            if (this.account.avatar) {
              Image(this.account.avatar)
                .width(34)
                .height(34)
                .borderRadius(17)
                .objectFit(ImageFit.Cover)
                .onClick(() => { this.settingsOpen = true })
            } else {
              Column() {
                SymbolGlyph($r('sys.symbol.gearshape'))
                  .fontSize(18)
                  .fontColor([this.tc('#ECE8F3')])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(this.tc('#1AFFFFFF'))
              .onClick(() => { this.settingsOpen = true })
            }
          } else {
            Text('登录')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#141018'))
              .padding({ left: 14, right: 14, top: 7, bottom: 7 })
              .borderRadius(16)
              .backgroundColor(this.accent())
              .onClick(() => { this.openQrSheet() })
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: this.safeTop + 14 })

        // Clean Inline Search Bar at Top of Home
        Column() {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(17)
              .fontColor([this.tc('#9E98AA')])
            TextInput({ text: this.query, placeholder: '搜索歌曲、歌手或歌单' })
              .placeholderColor(this.tc('#8A8497'))
              .fontColor(this.tc('#FFFFFF'))
              .fontSize(14)
              .caretColor(this.accent())
              .backgroundColor(Color.Transparent)
              .layoutWeight(1)
              .height(40)
              .padding(0)
              .enterKeyType(EnterKeyType.Search)
              .onChange((val: string) => {
                this.query = val
                if (!val.trim()) {
                  this.songResults = []
                  this.artistResults = []
                  this.playlistResults = []
                  this.searchMessage = ''
                }
              })
              .onSubmit(() => {
                this.runSearch()
              })
            Text('识曲').fontColor(this.accent()).fontSize(14).fontWeight(FontWeight.Bold)
              .onClick(() => {
                this.recognizeText = ''
                this.recognizeOpen = !this.recognizeOpen
                if (!this.recognizeOpen) this.recognitionId++
              })
            if (this.query.length > 0) {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .fontSize(17)
                .fontColor([this.tc('#8E889C')])
                .onClick(() => { this.clearSearch() })
            }
          }
          .width('100%')
          .height(42)
          .padding({ left: 14, right: 14 })
          .borderRadius(21)
          .backgroundColor(this.tc('#16FFFFFF'))
          if (this.recognizeOpen) {
            Column({ space: 12 }) {
              Text(this.recognizeText || '在设备上提取指纹，仅将指纹发送至网易云音乐。')
                .fontColor(this.tc('#B6B1C5')).fontSize(12)
              Row({ space: 12 }) {
                if (!this.recognizeBusy) {
                  ForEach(['系统声音', '麦克风', '本地文件'], (source: string) => {
                    Text(source).fontSize(14).fontColor(this.accent()).onClick(() => { this.identify(source) })
                  })
                }
                Text('取消').fontSize(14).fontColor(this.tc('#B6B1C5')).onClick(() => {
                  this.recognitionId++
                  this.recognizeOpen = false
                })
              }
              Web({ src: $rawfile('fingerprint.html'), controller: this.fingerprint })
                .javaScriptAccess(true).width(1).height(1).opacity(0)
            }.padding({ top: 14 })
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20 })

        if (this.query.trim().length > 0) {
          // Inline Minimalist Search Results
          Column({ space: 12 }) {
            Row({ space: 8 }) {
              this.searchKindChip('歌曲', 'tracks')
              this.searchKindChip('歌手', 'artists')
              this.searchKindChip('歌单', 'playlists')
            }
            .width('100%')
            .padding({ left: 20, right: 20 })

            if (this.searching) {
              Column({ space: 10 }) {
                LoadingProgress().width(30).height(30).color(this.accent())
                Text('搜索中…').fontSize(13).fontColor(this.tc('#9E98AA'))
              }
              .width('100%')
              .padding({ top: 36, bottom: 36 })
            } else if (this.searchMessage) {
              Text(this.searchMessage)
                .fontSize(13)
                .fontColor(this.tc('#9E98AA'))
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 32, bottom: 32 })
            } else if (this.searchKind === 'tracks' && this.songResults.length > 0) {
              Column({ space: 2 }) {
                ForEach(this.songResults, (song: Song, idx: number) => {
                  this.trackRow(song, idx, this.songResults, false)
                }, (song: Song) => 'hs-' + song.id)
              }
              .padding({ left: 10, right: 10 })
            } else if (this.searchKind === 'artists' && this.artistResults.length > 0) {
              Column({ space: 6 }) {
                ForEach(this.artistResults, (artist: Artist) => {
                  Row({ space: 12 }) {
                    Image(artist.cover ?? '')
                      .width(48)
                      .height(48)
                      .borderRadius(24)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(this.tc('#231F2B'))
                    Text(artist.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.tc('#FFFFFF'))
                      .maxLines(1)
                      .layoutWeight(1)
                    SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.tc('#7C7689')])
                  }
                  .width('100%')
                  .padding({ left: 20, right: 20, top: 6, bottom: 6 })
                  .onClick(() => {
                    if (artist.id) this.openArtist(artist.id, artist.name, artist.cover ?? '')
                  })
                }, (artist: Artist) => 'ha-' + String(artist.id ?? artist.name))
              }
            } else if (this.searchKind === 'playlists' && this.playlistResults.length > 0) {
              Column({ space: 6 }) {
                ForEach(this.playlistResults, (pl: PlaylistSummary) => {
                  Row({ space: 12 }) {
                    Image(pl.cover)
                      .width(50)
                      .height(50)
                      .borderRadius(10)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(this.tc('#231F2B'))
                    Column({ space: 2 }) {
                      Text(pl.name)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.tc('#FFFFFF'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(pl.subtitle)
                        .fontSize(12)
                        .fontColor(this.tc('#9B95A6'))
                        .maxLines(1)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.tc('#7C7689')])
                  }
                  .width('100%')
                  .padding({ left: 20, right: 20, top: 6, bottom: 6 })
                  .onClick(() => { this.openPlaylist(pl) })
                }, (pl: PlaylistSummary) => 'hp-' + pl.id)
              }
            } else {
              Text('按回车键开始搜索')
                .fontSize(13)
                .fontColor(this.tc('#8A8497'))
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 32, bottom: 32 })
            }
          }
          .width('100%')
        } else {
        // Clean 2-Card Hero Strip: Daily Picks + Heartbeat Mode
        Row({ space: 12 }) {
          Row({ space: 10 }) {
            if (this.dailySongs.length > 0) {
              Image(mediaUrl(this.dailySongs[0].al.picUrl, 160))
                .width(44)
                .height(44)
                .borderRadius(10)
                .objectFit(ImageFit.Cover)
            } else {
              Column() {
                SymbolGlyph($r('sys.symbol.music_note_list'))
                  .fontSize(20)
                  .fontColor([this.accent()])
              }
              .width(44)
              .height(44)
              .borderRadius(10)
              .backgroundColor(this.tc('#1EFFFFFF'))
              .justifyContent(FlexAlign.Center)
            }
            Column({ space: 2 }) {
              Text(this.account ? '每日推荐' : '登录网易云')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tc('#FFFFFF'))
                .maxLines(1)
              Text(this.account ? `${this.dailySongs.length} 首专属日推` : '同步歌单与红心')
                .fontSize(11)
                .fontColor(this.tc('#9E98AA'))
                .maxLines(1)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
          }
          .layoutWeight(1)
          .height(62)
          .padding({ left: 10, right: 12 })
          .borderRadius(16)
          .backgroundColor(this.tc('#14FFFFFF'))
          .onClick(() => {
            if (this.account) {
              this.openDailyPlaylist()
            } else {
              this.openQrSheet()
            }
          })

          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.waveform_path_ecg_heart'))
              .fontSize(20)
              .fontColor([this.heartbeatActive ? this.tc('#141018') : this.accent()])
            Text('心动')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.heartbeatActive ? this.tc('#141018') : this.tc('#FFFFFF'))
          }
          .height(62)
          .padding({ left: 16, right: 18 })
          .borderRadius(16)
          .backgroundColor(this.heartbeatActive ? this.accent() : this.tc('#14FFFFFF'))
          .onClick(() => {
            this.startHeartbeatMode()
          })
        }
        .width('100%')
        .padding({ left: 20, right: 20 })

        if (this.homeLoading) {
          Column({ space: 12 }) {
            LoadingProgress().width(32).height(32).color(this.accent())
            Text('正在加载…').fontSize(13).fontColor(this.tc('#8F8A9C'))
          }
          .width('100%')
          .padding({ top: 44, bottom: 44 })
        } else if (this.homeError) {
          Column({ space: 14 }) {
            Text(this.homeError).fontSize(14).fontColor(this.tc('#C6C0D2'))
            Button('重试')
              .fontSize(13)
              .fontColor(this.tc('#141018'))
              .backgroundColor(this.accent())
              .borderRadius(18)
              .padding({ left: 22, right: 22, top: 8, bottom: 8 })
              .onClick(() => { this.loadHome() })
          }
          .width('100%')
          .padding({ top: 44, bottom: 44 })
        } else {
          if (this.recommendedPlaylists.length > 0) {
            this.playlistShelf('推荐歌单', this.recommendedPlaylists)
          }

          if (this.topCharts.length > 0) {
            this.playlistShelf('热门榜单', this.topCharts)
          }

          if (this.newSongs.length > 0) {
            Column({ space: 10 }) {
              Row() {
                Text('新歌推荐')
                  .fontSize(19)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tc('#FFFFFF'))
                  .layoutWeight(1)
                Text('播放全部')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.accent())
                  .onClick(() => { this.playFromList(this.newSongs, 0, false) })
              }
              .width('100%')
              .padding({ left: 20, right: 20 })

              Column({ space: 2 }) {
                ForEach(this.newSongs.slice(0, 8), (song: Song, idx: number) => {
                  this.trackRow(song, idx, this.newSongs, false)
                }, (song: Song) => 'new-' + song.id)
              }
              .padding({ left: 10, right: 10 })
            }
            .width('100%')
          }
        }
        }
      }
      .padding({ bottom: this.bottomListPadding() })
    }
    .align(Alignment.Top)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  // --- Playlist Detail View ---

  @Builder
  playlistDetailView() {
    List({ space: 2 }) {
      ListItem() {
        Column({ space: 16 }) {
          Row({ space: 12 }) {
            Column() {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(22)
                .fontColor([this.tc('#FFFFFF')])
            }
            .width(38)
            .height(38)
            .borderRadius(19)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(this.tc('#BF1C1924'))
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
            .border({ width: 0.8, color: this.tc('#34FFFFFF') })
            .onClick(() => { this.closePlaylist() })

            Text(this.activePlaylist?.name ?? '')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#FFFFFF'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if ((this.activePlaylist?.tracks.length ?? 0) > 0) {
              Text(this.playlistSelectMode ? '完成' : '多选')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.playlistSelectMode ? this.tc('#141018') : this.tc('#ECE8F3'))
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .borderRadius(16)
                .backgroundColor(this.playlistSelectMode ? this.accent() : this.tc('#20FFFFFF'))
                .onClick(() => {
                  if (this.playlistSelectMode) {
                    this.exitPlaylistSelectMode()
                  } else {
                    this.playlistSelectMode = true
                    this.syncSelectedTrackIds([])
                  }
                })
            }

            if (this.isActiveCreatedPlaylist() && !this.playlistSelectMode) {
              Column() {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(19)
                  .fontColor([this.tc('#FF8F8F')])
              }
              .width(38)
              .height(38)
              .borderRadius(19)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(this.tc('#BF1C1924'))
              .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
              .border({ width: 0.8, color: this.tc('#34FFFFFF') })
              .onClick(() => { this.deleteActivePlaylist() })
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: this.safeTop + 10 })

          Column({ space: 12 }) {
            Image(this.activePlaylist?.cover ?? '')
              .width(190)
              .height(190)
              .borderRadius(18)
              .objectFit(ImageFit.Cover)
              .backgroundColor(this.tc('#221E2A'))
              .shadow({ radius: 32, color: this.tc('#80000000'), offsetY: 14 })

            Text(this.activePlaylist?.name ?? '')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#FFFFFF'))
              .textAlign(TextAlign.Center)
              .maxLines(2)
              .padding({ left: 20, right: 20 })

            if ((this.activePlaylist?.description ?? '').length > 0) {
              Text(this.activePlaylist?.description ?? '')
                .fontSize(13)
                .fontColor(this.tc('#B0AAB9'))
                .textAlign(TextAlign.Center)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .padding({ left: 24, right: 24 })
            }

            Row({ space: 12 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.play_fill')).fontSize(16).fontColor([this.tc('#141018')])
                Text('播放全部').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#141018'))
              }
              .height(42)
              .padding({ left: 22, right: 22 })
              .borderRadius(21)
              .backgroundColor(this.accent())
              .onClick(() => { this.playFromList(this.activePlaylist?.tracks ?? [], 0, false) })

              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.shuffle')).fontSize(16).fontColor([this.tc('#FFFFFF')])
                Text('随机播放').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.tc('#FFFFFF'))
              }
              .height(42)
              .padding({ left: 20, right: 20 })
              .borderRadius(21)
              .backgroundColor(this.tc('#B8231E2C'))
              .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
              .border({ width: 0.8, color: this.tc('#34FFFFFF') })
              .onClick(() => { this.playFromList(this.activePlaylist?.tracks ?? [], 0, true) })
            }
            .padding({ top: 4 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)

          if (this.playlistLoading) {
            Column({ space: 10 }) {
              LoadingProgress().width(32).height(32).color(this.accent())
              Text('正在加载歌单曲目…').fontSize(13).fontColor(this.tc('#A8A2B3'))
            }
            .width('100%')
            .padding({ top: 32, bottom: 32 })
          } else if (this.playlistError) {
            Text(this.playlistError).fontSize(14).fontColor(this.tc('#C8C2D2')).padding({ top: 32 })
          } else {
            if ((this.activePlaylist?.tracks.length ?? 0) >= 6) {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(15).fontColor([this.tc('#9E98AA')])
                TextInput({ text: this.playlistFilter, placeholder: `在 ${this.activePlaylist?.tracks.length ?? 0} 首歌曲中筛选…` })
                  .placeholderColor(this.tc('#8A8497'))
                  .fontColor(this.tc('#FFFFFF'))
                  .fontSize(13)
                  .caretColor(this.accent())
                  .backgroundColor(Color.Transparent)
                  .layoutWeight(1)
                  .height(36)
                  .padding(0)
                  .onChange((val: string) => {
                    this.playlistFilter = val
                    this.refreshPlaylistDataSource()
                  })
                if (this.playlistFilter.length > 0) {
                  SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                    .fontSize(16)
                    .fontColor([this.tc('#8E889C')])
                    .onClick(() => {
                      this.playlistFilter = ''
                      this.refreshPlaylistDataSource()
                    })
                }
              }
              .width('100%')
              .height(38)
              .padding({ left: 12, right: 12 })
              .borderRadius(19)
              .backgroundColor(this.tc('#16FFFFFF'))
              .margin({ left: 16, right: 16 })
            }

            if (this.playlistSelectMode) {
              Row({ space: 8 }) {
                Text(this.selectedTrackIds.length > 0 ? `已选 ${this.selectedTrackIds.length} 首` : '点击歌曲多选')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.tc('#FFFFFF'))
                  .layoutWeight(1)

                Text('全选')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.accent())
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.tc('#1EFFFFFF'))
                  .onClick(() => { this.toggleSelectAllFiltered() })

                Text('下一首')
                  .fontSize(12)
                  .fontColor(this.tc('#FFFFFF'))
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.tc('#22FFFFFF'))
                  .onClick(() => { this.batchEnqueueSelected() })

                Text('加歌单')
                  .fontSize(12)
                  .fontColor(this.tc('#FFFFFF'))
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.tc('#22FFFFFF'))
                  .onClick(() => { this.openBatchPlaylistPicker() })

                Text('下载')
                  .fontSize(12)
                  .fontColor(this.tc('#FFFFFF'))
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.tc('#22FFFFFF'))
                  .onClick(() => { this.batchDownloadSelected() })

                if (this.isActiveCreatedPlaylist() || this.activePlaylist?.id === -103) {
                  Text('移出')
                    .fontSize(12)
                    .fontColor(this.tc('#FF9E9E'))
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(12)
                    .backgroundColor(this.tc('#28FF5252'))
                    .onClick(() => { this.batchRemoveSelected() })
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 6, bottom: 6 })
            }
          }
        }
        .width('100%')
        .padding({ bottom: 8 })
      }

      if (!this.playlistLoading && !this.playlistError) {
        LazyForEach(this.playlistDataSource, (song: Song, idx: number) => {
          ListItem() {
            if (this.playlistSelectMode) {
              Row({ space: 10 }) {
                SymbolGlyph(this.isTrackSelected(song.id) ? $r('sys.symbol.checkmark_circle_fill_1') : $r('sys.symbol.circle'))
                  .fontSize(21)
                  .fontColor([this.isTrackSelected(song.id) ? this.accent() : this.tc('#7E788C')])
                Image(mediaUrl(song.al.picUrl, 160))
                  .width(44)
                  .height(44)
                  .borderRadius(9)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(this.tc('#221E28'))
                Column({ space: 2 }) {
                  Text(song.name)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.tc('#FFFFFF'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(artistText(song))
                    .fontSize(12)
                    .fontColor(this.tc('#9B95A6'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .borderRadius(12)
              .backgroundColor(this.isTrackSelected(song.id) ? this.tc('#20FFFFFF') : Color.Transparent)
              .onClick(() => { this.toggleTrackSelection(song.id) })
            } else {
              Row({ space: 2 }) {
                Column() {
                  this.trackRow(song, idx, this.playlistDataSource.getDataList(), true)
                }
                .layoutWeight(1)
                if (this.activePlaylist?.id === -103) {
                  Column() {
                    SymbolGlyph($r('sys.symbol.share'))
                      .fontSize(17)
                      .fontColor([this.accent()])
                  }
                  .width(32)
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                  .onClick(() => { this.exportDownloadedSong(song) })
                }
                if (this.isActiveCreatedPlaylist() || this.activePlaylist?.id === -103) {
                  Column() {
                    SymbolGlyph($r('sys.symbol.minus_circle'))
                      .fontSize(18)
                      .fontColor([this.tc('#FF8F8F')])
                  }
                  .width(32)
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                  .onClick(() => { this.removeSongFromActivePlaylist(song) })
                }
              }
              .width('100%')
            }
          }
          .padding({ left: 8, right: 8 })
        }, (song: Song, idx: number) => 'pl-' + (this.activePlaylist?.id ?? 0) + '-' + idx + '-' + song.id + '-' + (this.playlistSelectMode ? 's' : 'n'))
      }
    }
    .width('100%')
    .height('100%')
    .cachedCount(6)
    .contentEndOffset(this.bottomListPadding())
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  // --- Artist Detail View ---

  @Builder
  artistDetailView() {
    Scroll() {
      Column({ space: 16 }) {
        Row({ space: 12 }) {
          Column() {
            SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(22).fontColor([this.tc('#FFFFFF')])
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.tc('#BF1C1924'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
          .border({ width: 0.8, color: this.tc('#34FFFFFF') })
          .onClick(() => { this.closeArtist() })

          Text(this.activeArtist?.name ?? '')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#FFFFFF'))
            .maxLines(1)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.safeTop + 10 })

        Column({ space: 12 }) {
          Image(this.activeArtist?.cover ?? '')
            .width(140)
            .height(140)
            .borderRadius(70)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.tc('#221E2A'))
            .shadow({ radius: 28, color: this.tc('#80000000'), offsetY: 10 })

          Text(this.activeArtist?.name ?? '')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#FFFFFF'))

          if ((this.activeArtist?.description ?? '').length > 0) {
            Text(this.activeArtist?.description ?? '')
              .fontSize(12)
              .fontColor(this.tc('#B0AAB9'))
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
          }

          Row({ space: 12 }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.play_fill')).fontSize(16).fontColor([this.tc('#141018')])
              Text('播放热门单曲').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#141018'))
            }
            .height(42)
            .padding({ left: 22, right: 22 })
            .borderRadius(21)
            .backgroundColor(this.accent())
            .onClick(() => { this.playFromList(this.activeArtist?.songs ?? [], 0, false) })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.shuffle')).fontSize(16).fontColor([this.tc('#FFFFFF')])
              Text('随机').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.tc('#FFFFFF'))
            }
            .height(42)
            .padding({ left: 18, right: 18 })
            .borderRadius(21)
            .backgroundColor(this.tc('#B8231E2C'))
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
            .border({ width: 0.8, color: this.tc('#34FFFFFF') })
            .onClick(() => { this.playFromList(this.activeArtist?.songs ?? [], 0, true) })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)

        if (this.artistLoading) {
          Column({ space: 10 }) {
            LoadingProgress().width(32).height(32).color(this.accent())
            Text('正在加载艺人作品…').fontSize(13).fontColor(this.tc('#A8A2B3'))
          }
          .width('100%')
          .padding({ top: 32, bottom: 32 })
        } else if (this.artistError) {
          Text(this.artistError).fontSize(14).fontColor(this.tc('#C8C2D2')).padding({ top: 32 })
        } else {
          Column({ space: 2 }) {
            ForEach(this.activeArtist?.songs ?? [], (song: Song, idx: number) => {
              this.trackRow(song, idx, this.activeArtist?.songs ?? [], true)
            }, (song: Song) => 'art-' + (this.activeArtist?.id ?? 0) + '-' + song.id)
          }
          .padding({ left: 8, right: 8 })
        }
      }
      .width('100%')
      .padding({ bottom: this.bottomListPadding() })
    }
    .align(Alignment.Top)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  // --- Multi-kind Search Tab ---

  @Builder
  searchTab() {
    Column({ space: 12 }) {
      Text('搜索')
        .fontSize(28)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.tc('#FFFFFF'))
        .width('100%')
        .padding({ left: 16, right: 16, top: this.safeTop + 12 })

      Row() {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(19).fontColor([this.tc('#C4BED0')])

          TextInput({ placeholder: '搜索歌曲、艺人或歌单', text: this.query })
            .layoutWeight(1)
            .fontSize(15)
            .fontColor(this.tc('#FFFFFF'))
            .placeholderColor(this.tc('#8A8497'))
            .caretColor(this.accent())
            .backgroundColor(Color.Transparent)
            .enterKeyType(EnterKeyType.Search)
            .onChange((val: string) => {
              this.query = val
              if (!val.trim()) {
                this.songResults = []
                this.artistResults = []
                this.playlistResults = []
                this.searchMessage = ''
              }
            })
            .onSubmit(() => { this.runSearch() })

          if (this.query.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(19)
              .fontColor([this.tc('#8E889C')])
              .onClick(() => {
                this.query = ''
                this.songResults = []
                this.artistResults = []
                this.playlistResults = []
                this.searchMessage = ''
              })
          }

          Text('搜索')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#141018'))
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .borderRadius(16)
            .backgroundColor(this.accent())
            .onClick(() => { this.runSearch() })
        }
        .width('100%')
        .height(50)
        .padding({ left: 14, right: 8 })
        .borderRadius(25)
        .backgroundColor(this.tc('#C4211D2B'))
        .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
        .border({ width: 0.9, color: this.tc('#34FFFFFF') })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      // Multi-kind switcher: 歌曲 / 艺人 / 歌单
      Row({ space: 8 }) {
        this.searchKindChip('歌曲', 'tracks')
        this.searchKindChip('艺人', 'artists')
        this.searchKindChip('歌单', 'playlists')
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      if (this.searching) {
        Column({ space: 12 }) {
          LoadingProgress().width(34).height(34).color(this.accent())
          Text('正在搜索曲库…').fontSize(13).fontColor(this.tc('#A8A2B3'))
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.searchKind === 'tracks' && this.songResults.length > 0) {
        List({ space: 2 }) {
          ForEach(this.songResults, (song: Song, idx: number) => {
            ListItem() {
              this.trackRow(song, idx, this.songResults, false)
            }
          }, (song: Song) => 'sr-' + song.id)
        }
        .layoutWeight(1)
        .padding({ left: 8, right: 8, bottom: this.bottomListPadding() })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      } else if (this.searchKind === 'artists' && this.artistResults.length > 0) {
        List({ space: 6 }) {
          ForEach(this.artistResults, (artist: Artist) => {
            ListItem() {
              Row({ space: 12 }) {
                Image(artist.cover ?? '')
                  .width(52)
                  .height(52)
                  .borderRadius(26)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(this.tc('#231F2B'))
                Column({ space: 3 }) {
                  Text(artist.name)
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tc('#FFFFFF'))
                    .maxLines(1)
                  Text('进入艺人主页查看热门作品')
                    .fontSize(12)
                    .fontColor(this.tc('#9B95A6'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(18).fontColor([this.tc('#8A8497')])
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(14)
              .backgroundColor(this.tc('#14FFFFFF'))
              .onClick(() => {
                if (artist.id) this.openArtist(artist.id, artist.name, artist.cover ?? '')
              })
            }
          }, (artist: Artist) => 'sa-' + String(artist.id ?? artist.name))
        }
        .layoutWeight(1)
        .padding({ left: 12, right: 12, bottom: this.bottomListPadding() })
        .scrollBar(BarState.Off)
      } else if (this.searchKind === 'playlists' && this.playlistResults.length > 0) {
        List({ space: 6 }) {
          ForEach(this.playlistResults, (pl: PlaylistSummary) => {
            ListItem() {
              Row({ space: 12 }) {
                Image(pl.cover)
                  .width(54)
                  .height(54)
                  .borderRadius(12)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(this.tc('#231F2B'))
                Column({ space: 3 }) {
                  Text(pl.name)
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tc('#FFFFFF'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(pl.subtitle)
                    .fontSize(12)
                    .fontColor(this.tc('#9B95A6'))
                    .maxLines(1)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(18).fontColor([this.tc('#8A8497')])
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(14)
              .backgroundColor(this.tc('#14FFFFFF'))
              .onClick(() => { this.openPlaylist(pl) })
            }
          }, (pl: PlaylistSummary) => 'sp-' + pl.id)
        }
        .layoutWeight(1)
        .padding({ left: 12, right: 12, bottom: this.bottomListPadding() })
        .scrollBar(BarState.Off)
      } else {
        Scroll() {
          Column({ space: 20 }) {
            if (this.searchMessage) {
              Text(this.searchMessage)
                .fontSize(14)
                .fontColor(this.tc('#D4CEDE'))
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 12 })
            }

            if (this.recentQueries.length > 0) {
              Column({ space: 10 }) {
                Text('大家在搜 / 最近搜索')
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.tc('#FFFFFF'))
                  .width('100%')
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.recentQueries, (term: string) => {
                    Text(term)
                      .fontSize(13)
                      .fontColor(this.tc('#ECE8F3'))
                      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                      .margin({ right: 8, bottom: 8 })
                      .borderRadius(18)
                      .backgroundColor(this.tc('#1EFFFFFF'))
                      .border({ width: 0.7, color: this.tc('#24FFFFFF') })
                      .onClick(() => { this.runSearch(term) })
                  }, (term: string) => 'rq-' + term)
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16 })
            }

            Column({ space: 12 }) {
              Text('浏览全部风格')
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tc('#FFFFFF'))
                .width('100%')
                .padding({ left: 16, right: 16 })

              Grid() {
                ForEach(BROWSE_CATEGORIES, (cat: BrowseCategory) => {
                  GridItem() {
                    Stack({ alignContent: Alignment.BottomEnd }) {
                      SymbolGlyph($r('sys.symbol.opticaldisc'))
                        .fontSize(54)
                        .fontColor([this.tc('#2CFFFFFF')])
                        .rotate({ angle: 18 })
                        .translate({ x: 8, y: 8 })

                      Column({ space: 4 }) {
                        Text(cat.title).fontSize(17).fontWeight(FontWeight.Bold).fontColor(this.tc('#FFFFFF'))
                        Text(cat.subtitle).fontSize(11).fontColor(this.tc('#DCE5F5')).maxLines(1)
                      }
                      .width('100%')
                      .height('100%')
                      .padding(14)
                      .alignItems(HorizontalAlign.Start)
                      .justifyContent(FlexAlign.Start)
                    }
                    .width('100%')
                    .height(94)
                    .borderRadius(16)
                    .clip(true)
                    .linearGradient({
                      angle: 135,
                      colors: [[cat.startColor, 0], [cat.endColor, 1]]
                    })
                    .border({ width: 0.7, color: this.tc('#2AFFFFFF') })
                    .onClick(() => {
                      this.searchKind = 'tracks'
                      this.runSearch(cat.query)
                    })
                  }
                }, (cat: BrowseCategory) => cat.title)
              }
              .columnsTemplate('1fr 1fr')
              .columnsGap(12)
              .rowsGap(12)
              .width('100%')
              .height(Math.ceil(BROWSE_CATEGORIES.length / 2) * 106)
              .padding({ left: 16, right: 16 })
            }
            .width('100%')
          }
          .padding({ bottom: this.bottomListPadding() })
        }
        .align(Alignment.Top)
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  searchKindChip(label: string, kind: SearchKind) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.searchKind === kind ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.searchKind === kind ? this.tc('#141018') : this.tc('#E6E2EE'))
      .padding({ left: 15, right: 15, top: 6, bottom: 6 })
      .borderRadius(16)
      .backgroundColor(this.searchKind === kind ? this.accent() : this.tc('#20FFFFFF'))
      .onClick(() => { this.switchSearchKind(kind) })
  }

  // --- Library Tab (Desktop & Spotify Playlist-Style Layout) ---

  @Builder
  libraryPlaylistRow(pl: PlaylistSummary) {
    Row({ space: 12 }) {
      Image(pl.cover)
        .width(56)
        .height(56)
        .borderRadius(12)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.tc('#231F2B'))
      Column({ space: 3 }) {
        Text(pl.name)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.tc('#FFFFFF'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(pl.subtitle)
          .fontSize(12)
          .fontColor(this.tc('#9B95A6'))
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(18).fontColor([this.tc('#8A8497')])
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 6, bottom: 6 })
    .borderRadius(12)
    .onClick(() => { this.openPlaylist(pl) })
  }

  @Builder
  libraryTab() {
    Scroll() {
      Column({ space: 20 }) {
        // Minimalist Header: Title + New Playlist / Login + Avatar
        Row({ space: 12 }) {
          Text('音乐库')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#FFFFFF'))
            .layoutWeight(1)

          if (!this.account) {
            Text('登录')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#141018'))
              .padding({ left: 14, right: 14, top: 7, bottom: 7 })
              .borderRadius(16)
              .backgroundColor(this.accent())
              .onClick(() => { this.openQrSheet() })
          } else {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(14)
                .fontColor([this.tc('#ECE8F3')])
              Text('新建')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.tc('#ECE8F3'))
            }
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .borderRadius(16)
            .backgroundColor(this.tc('#18FFFFFF'))
            .onClick(() => {
              this.newPlaylistName = ''
              this.newPlaylistPrivate = false
              this.createPlaylistOpen = true
            })

            if (this.account.avatar) {
              Image(this.account.avatar)
                .width(34)
                .height(34)
                .borderRadius(17)
                .objectFit(ImageFit.Cover)
                .onClick(() => { this.settingsOpen = true })
            }
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: this.safeTop + 14 })

        // Pinned: 我喜欢的音乐 (clean, borderless) + Compact 3-chip bar (最近 / 下载 / 队列)
        Column({ space: 12 }) {
          Row({ space: 12 }) {
            Stack({ alignContent: Alignment.Center }) {
              if (this.likedPlaylistSummary() !== null && this.likedPlaylistSummary()!.cover) {
                Image(this.likedPlaylistSummary()!.cover)
                  .width(56)
                  .height(56)
                  .borderRadius(12)
                  .objectFit(ImageFit.Cover)
                Column()
                  .width(56)
                  .height(56)
                  .borderRadius(12)
                  .backgroundColor(this.tc('#4D000000'))
              } else {
                Column()
                  .width(56)
                  .height(56)
                  .borderRadius(12)
                  .linearGradient({
                    angle: 135,
                    colors: [[this.accent(), 0], [this.tc('#6E2D4C'), 1]]
                  })
              }
              SymbolGlyph($r('sys.symbol.heart_fill')).fontSize(22).fontColor(['#FFFFFF'])
            }

            Column({ space: 3 }) {
              Text('我喜欢的音乐')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tc('#FFFFFF'))
              Text(
                this.likedPlaylistSummary() !== null
                  ? this.likedPlaylistSummary()!.subtitle
                  : `${this.likedSongs.length} 首本机红心`
              )
                .fontSize(12)
                .fontColor(this.tc('#9E98AA'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.waveform_path_ecg_heart'))
                .fontSize(15)
                .fontColor([this.heartbeatActive ? this.tc('#141018') : this.accent()])
              Text('心动')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.heartbeatActive ? this.tc('#141018') : this.tc('#FFFFFF'))
            }
            .padding({ left: 11, right: 11, top: 6, bottom: 6 })
            .borderRadius(14)
            .backgroundColor(this.heartbeatActive ? this.accent() : this.tc('#1CFFFFFF'))
            .onClick(() => { this.startHeartbeatMode() })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(16)
          .backgroundColor(this.tc('#14FFFFFF'))
          .onClick(() => {
            const cloudLiked = this.likedPlaylistSummary()
            if (cloudLiked !== null) {
              this.openPlaylist(cloudLiked)
            } else {
              this.openVirtualPlaylist(-101, '我喜欢的音乐', '本机收藏的红心歌曲', this.likedSongs)
            }
          })

          // Compact 2-chip utility strip: 最近播放 & 离线下载
          Row({ space: 10 }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.worldclock_fill_1')).fontSize(15).fontColor([this.accent()])
              Text(`最近播放 · ${this.recentTracks.length}`).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.tc('#E8E4F0'))
            }
            .layoutWeight(1)
            .height(40)
            .justifyContent(FlexAlign.Center)
            .borderRadius(12)
            .backgroundColor(this.tc('#12FFFFFF'))
            .onClick(() => {
              this.openVirtualPlaylist(-102, '最近播放', '按最近播放时间排序（最多保留 100 首）', this.recentTracks)
            })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.download')).fontSize(15).fontColor([this.tc('#5EDB99')])
              Text(`离线下载 · ${this.downloads.length}`).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.tc('#E8E4F0'))
            }
            .layoutWeight(1)
            .height(40)
            .justifyContent(FlexAlign.Center)
            .borderRadius(12)
            .backgroundColor(this.tc('#12FFFFFF'))
            .onClick(() => {
              const dlSongs: Song[] = []
              for (let i = 0; i < this.downloads.length; i++) dlSongs.push(this.downloads[i].song)
              this.openVirtualPlaylist(-103, '离线下载', '已下载到本机的离线曲目', dlSongs)
            })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20 })

        // Created Playlists Section (Clean Borderless Rows)
        if (this.createdPlaylists().length > 0) {
          Column({ space: 6 }) {
            Text(`创建的歌单 (${this.createdPlaylists().length})`)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#B0AAB9'))
              .width('100%')
              .padding({ left: 4, bottom: 2 })
            ForEach(this.createdPlaylists(), (pl: PlaylistSummary) => {
              this.libraryPlaylistRow(pl)
            }, (pl: PlaylistSummary) => 'cpl-' + pl.id)
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
        }

        // Saved Playlists Section (Clean Borderless Rows)
        if (this.savedPlaylists().length > 0) {
          Column({ space: 6 }) {
            Text(`收藏的歌单 (${this.savedPlaylists().length})`)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#B0AAB9'))
              .width('100%')
              .padding({ left: 4, bottom: 2 })
            ForEach(this.savedPlaylists(), (pl: PlaylistSummary) => {
              this.libraryPlaylistRow(pl)
            }, (pl: PlaylistSummary) => 'spl-' + pl.id)
          }
          .width('100%')
          .padding({ left: 16, right: 16 })
        }

        if (!this.account) {
          Column({ space: 10 }) {
            Text('登录网易云音乐同步个人歌单')
              .fontSize(13)
              .fontColor(this.tc('#9E98AA'))
            Button('立即登录')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#141018'))
              .backgroundColor(this.accent())
              .borderRadius(18)
              .padding({ left: 22, right: 22, top: 8, bottom: 8 })
              .onClick(() => { this.openQrSheet() })
          }
          .width('100%')
          .padding({ top: 12, bottom: 12 })
        }
      }
      .width('100%')
      .padding({ bottom: this.bottomListPadding() })
    }
    .align(Alignment.Top)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  // --- Floating Mini-Player & Glass Dock ---

  @Builder
  floatingMiniPlayer() {
    if (this.song) {
      Stack({ alignContent: Alignment.BottomStart }) {
        Row({ space: 11 }) {
          Image(mediaUrl(this.song.al.picUrl, 160))
            .width(44)
            .height(44)
            .borderRadius(10)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.tc('#25202E'))
            .shadow({ radius: 10, color: this.tc('#55000000'), offsetY: 3 })

          Column({ space: 2 }) {
            Text(this.song.name)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#FFFFFF'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(artistText(this.song))
              .fontSize(12)
              .fontColor(this.tc('#CBC5D6'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column() {
            SymbolGlyph(this.isLiked(this.song.id) ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
              .fontSize(21)
              .fontColor([this.isLiked(this.song.id) ? this.accent() : this.tc('#E4E0EC')])
              .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.heartTrigger)
          }
          .width(36)
          .height(36)
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            if (this.song) this.toggleLike(this.song)
          })

          Column() {
            SymbolGlyph(this.playing ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
              .fontSize(22)
              .fontColor([this.tc('#FFFFFF')])
              .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.playTrigger)
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .backgroundColor(this.tc('#24FFFFFF'))
          .justifyContent(FlexAlign.Center)
          .onClick(() => { this.togglePlay() })

          Column() {
            SymbolGlyph($r('sys.symbol.forward_end_fill')).fontSize(19).fontColor([this.tc('#E4E0EC')])
          }
          .width(34)
          .height(34)
          .justifyContent(FlexAlign.Center)
          .onClick(() => { this.stepTrack(1) })
        }
        .width('100%')
        .height(62)
        .padding({ left: 10, right: 10 })
        .onClick(() => { this.setExpanded(true) })

        Row() {
          Row()
            .width(`${Math.round(this.progressRatio() * 1000) / 10}%`)
            .height(2.5)
            .borderRadius(2)
            .backgroundColor(this.accent())
        }
        .width('100%')
        .height(2.5)
        .backgroundColor(this.tc('#1EFFFFFF'))
        .padding({ left: 14, right: 14 })
      }
      .width('100%')
      .height(62)
      .borderRadius(20)
      .clip(true)
      .backgroundColor(this.glassTint())
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode(), adaptiveColor: AdaptiveColor.AVERAGE })
      .border({ width: 0.9, color: this.tc('#40FFFFFF') })
      .shadow({ radius: 24, color: this.tc('#80000000'), offsetY: 8 })
      .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 20 })))
    }
  }

  @Builder
  floatingGlassDock() {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width(this.tabPillWidth())
        .height(50)
        .borderRadius(25)
        .backgroundColor(this.tc('#2BFFFFFF'))
        .border({ width: 0.8, color: this.tc('#3CFFFFFF') })
        .shadow({ radius: 12, color: this.lightColor(), offsetY: 2 })
        .translate({ x: this.tabPillOffset() })

      Row() {
        ForEach(TABS, (tab: TabItem) => {
          Column({ space: 3 }) {
            SymbolGlyph(this.activeTab === tab.index ? tab.activeIcon : tab.icon)
              .fontSize(21)
              .fontColor([this.activeTab === tab.index ? this.accent() : this.tc('#CFC9DA')])
              .symbolEffect(
                new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
                this.activeTab === tab.index ? this.tabPulse : -1
              )
            Text(tab.label)
              .fontSize(10)
              .fontWeight(this.activeTab === tab.index ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.activeTab === tab.index ? this.tc('#FFFFFF') : this.tc('#B5AFC1'))
          }
          .layoutWeight(1)
          .height(50)
          .justifyContent(FlexAlign.Center)
          .onClick(() => { this.switchTab(tab.index) })
        }, (tab: TabItem) => String(tab.index))
      }
      .width('100%')
      .height(50)
    }
    .width('100%')
    .height(62)
    .padding({ left: 6, right: 6 })
    .borderRadius(31)
    .clip(true)
    .backgroundColor(this.dockTint())
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode(), adaptiveColor: AdaptiveColor.AVERAGE })
    .border({ width: 0.9, color: this.tc('#3EFFFFFF') })
    .shadow({ radius: 28, color: this.tc('#99000000'), offsetY: 10 })
    .onAreaChange((_: Area, area: Area) => {
      const measured = Number(area.width)
      if (measured > 0) this.dockWidth = measured
    })
  }

  // --- Full-Screen Now Playing + AMLL Word-by-Word Duet Lyrics ---

  @Builder
  lyricRow(line: LyricLine, idx: number) {
    Column({ space: 5 }) {
      if (idx === this.activeLyricIdx && line.words.length > 0) {
        Flex({
          wrap: FlexWrap.Wrap,
          justifyContent: line.agent === 'v2' ? FlexAlign.End : FlexAlign.Start,
          alignItems: ItemAlign.Baseline
        }) {
          ForEach(line.words, (word: LyricWord) => {
            Text(word.text)
              .fontSize(this.isLandscapePhone ? 22 : 25)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#FFFFFF'))
              .lineHeight(this.isLandscapePhone ? 32 : 36)
              .opacity(0.36 + 0.64 * this.wordProgress(word))
              .translate({
                y: this.wordProgress(word) > 0
                  ? (-3.2 * Math.sin(this.wordProgress(word) * Math.PI) - 1.0 * this.wordProgress(word))
                  : 0
              })
              .scale({
                x: 1 + 0.045 * Math.sin(this.wordProgress(word) * Math.PI),
                y: 1 + 0.045 * Math.sin(this.wordProgress(word) * Math.PI)
              })
              .textShadow(
                this.wordProgress(word) > 0.02
                  ? {
                      radius: 12 * Math.sin(this.wordProgress(word) * Math.PI) + 4 * this.wordProgress(word),
                      color: this.wordProgress(word) < 0.96 ? this.accent() : this.tc('#42FFFFFF'),
                      offsetX: 0,
                      offsetY: 0
                    }
                  : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
              )
          }, (word: LyricWord, wi: number) => 'w-' + idx + '-' + wi + '-' + word.startMs)
        }
        .width('100%')
      } else {
        Text(line.text)
          .fontSize(idx === this.activeLyricIdx ? (this.isLandscapePhone ? 22 : 25) : (this.isLandscapePhone ? 16 : 18))
          .fontWeight(idx === this.activeLyricIdx ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(idx === this.activeLyricIdx ? this.tc('#FFFFFF') : this.tc('#78FFFFFF'))
          .lineHeight(idx === this.activeLyricIdx ? (this.isLandscapePhone ? 32 : 35) : (this.isLandscapePhone ? 24 : 26))
          .width('100%')
          .textAlign(line.agent === 'v2' ? TextAlign.End : TextAlign.Start)
          .textShadow(
            idx === this.activeLyricIdx
              ? { radius: 8, color: this.tc('#38FFFFFF'), offsetX: 0, offsetY: 0 }
              : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
          )
      }

      if (this.showRomanization && line.romanization) {
        Text(line.romanization)
          .fontSize(12)
          .fontColor(idx === this.activeLyricIdx ? this.tc('#C8C2D8') : this.tc('#4EFFFFFF'))
          .lineHeight(18)
          .width('100%')
          .textAlign(line.agent === 'v2' ? TextAlign.End : TextAlign.Start)
      }

      if (this.showTranslation && line.translation) {
        Text(line.translation)
          .fontSize(idx === this.activeLyricIdx ? (this.isLandscapePhone ? 14 : 15) : 13)
          .fontColor(idx === this.activeLyricIdx ? this.accent() : this.tc('#56FFFFFF'))
          .lineHeight(21)
          .width('100%')
          .textAlign(line.agent === 'v2' ? TextAlign.End : TextAlign.Start)
      }
    }
    .width('100%')
    .padding({ left: this.isLandscapePhone ? 16 : 24, right: this.isLandscapePhone ? 16 : 24, top: 6, bottom: 6 })
    .opacity(
      idx === this.activeLyricIdx
        ? 1
        : (this.activeLyricIdx >= 0 && Math.abs(idx - this.activeLyricIdx) === 1 ? 0.62 : 0.38)
    )
    .scale({
      x: idx === this.activeLyricIdx ? 1.0 : 0.94,
      y: idx === this.activeLyricIdx ? 1.0 : 0.94,
      centerX: line.agent === 'v2' ? '100%' : '0%'
    })
    .animation({ curve: curves.interpolatingSpring(0, 1, 210, 24) })
    .onClick(() => {
      this.manualScrollUntil = 0
      this.seekTo(line.timeMs)
    })
  }

  @Builder
  landscapeNowPlayingContent() {
    if (this.song) {
      Row({ space: 12 }) {
        // Left Column (54%): Minimalist Live Centered Lyrics
        Column({ space: 4 }) {
          Row({ space: 10 }) {
            Column() {
              SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(20).fontColor([this.tc('#D8D2E2')])
            }
            .width(34)
            .height(34)
            .justifyContent(FlexAlign.Center)
            .onClick(() => { this.setExpanded(false) })

            Blank()

            Text(this.lyricSourcePref === 'auto' ? (this.activeLyricSource === 'amll' ? 'AMLL' : '自动') : '网易云')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.activeLyricSource === 'amll' ? this.accent() : this.tc('#9E98AA'))
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .onClick(() => {
                this.setLyricSourcePref(this.lyricSourcePref === 'auto' ? 'netease' : 'auto')
              })
            Text('译')
              .fontSize(12)
              .fontWeight(this.showTranslation ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.showTranslation ? this.accent() : this.tc('#7A7488'))
              .padding({ left: 6, right: 6, top: 4, bottom: 4 })
              .onClick(() => { this.toggleTranslation() })
            Text('音')
              .fontSize(12)
              .fontWeight(this.showRomanization ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.showRomanization ? this.accent() : this.tc('#7A7488'))
              .padding({ left: 6, right: 6, top: 4, bottom: 4 })
              .onClick(() => { this.toggleRomanization() })
          }
          .width('100%')
          .padding({ left: 16, right: 8, top: 10 })

          if (this.lyricsLoading) {
            Column({ space: 8 }) {
              LoadingProgress().width(24).height(24).color(this.accent())
              Text('正在匹配歌词…').fontSize(12).fontColor(this.tc('#9E98AA'))
            }
            .layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
          } else if (this.lyricsSynced && this.lyricLines.length > 0) {
            List({ space: 14, scroller: this.lyricScroller }) {
              ForEach(this.lyricLines, (line: LyricLine, idx: number) => {
                ListItem() { this.lyricRow(line, idx) }
              }, (line: LyricLine, idx: number) => 'lly-' + idx + '-' + line.timeMs)
            }
            .layoutWeight(1)
            .width('100%')
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .contentStartOffset(Math.max(100, Math.round(this.lyricViewportHeight * 0.42)))
            .contentEndOffset(Math.max(120, Math.round(this.lyricViewportHeight * 0.45)))
            .onAreaChange((_: Area, area: Area) => {
              const h = Number(area.height)
              if (h > 80 && Math.abs(h - this.lyricViewportHeight) > 6) {
                this.lyricViewportHeight = h
                this.scheduleLyricCenterScroll(false, 40)
              }
            })
            .onAppear(() => {
              this.updateLyricClockState()
              this.scheduleLyricCenterScroll(false, 80)
            })
            .onScrollStart(() => { this.manualScrollUntil = Date.now() + 2200 })
            .onScrollStop(() => { this.manualScrollUntil = Date.now() + 2200 })
          } else {
            Scroll() {
              Text(this.plainLyric || '暂无歌词')
                .fontSize(16)
                .fontColor(this.tc('#D4CEE0'))
                .lineHeight(28)
                .width('100%')
                .padding({ left: 16, right: 16, top: 20, bottom: 24 })
            }
            .align(Alignment.Top)
            .layoutWeight(1)
            .width('100%')
            .scrollBar(BarState.Off)
          }
        }
        .width('54%')
        .height('100%')
        .padding({ left: 10, bottom: 8 })

        // Right Column (46%): Vertically Centered Minimalist Cover + Controls
        Column({ space: 14 }) {
          Row({ space: 14 }) {
            Image(mediaUrl(this.song.al.picUrl, 480))
              .width(114)
              .height(114)
              .borderRadius(16)
              .objectFit(ImageFit.Cover)
              .backgroundColor(this.tc('#221D2A'))
              .scale({ x: this.playing ? 1 : 0.94, y: this.playing ? 1 : 0.94 })
              .animation({ curve: curves.interpolatingSpring(0, 1, 180, 22) })
              .shadow({ radius: 26, color: this.tc('#78000000'), offsetY: 10 })

            Column({ space: 5 }) {
              Text(this.song.name)
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tc('#FFFFFF'))
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(artistText(this.song))
                .fontSize(13)
                .fontColor(this.tc('#B8B2C4'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .onClick(() => {
                  const firstArtist = this.song?.ar[0]
                  if (firstArtist?.id) {
                    this.setExpanded(false)
                    this.openArtist(firstArtist.id, firstArtist.name)
                  }
                })

              Row({ space: 12 }) {
                SymbolGlyph(this.isLiked(this.song.id) ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                  .fontSize(19)
                  .fontColor([this.isLiked(this.song.id) ? this.accent() : this.tc('#B8B2C4')])
                  .onClick(() => { if (this.song) this.toggleLike(this.song) })

                SymbolGlyph($r('sys.symbol.folder_badge_plus'))
                  .fontSize(18)
                  .fontColor([this.tc('#B8B2C4')])
                  .onClick(() => { if (this.song) this.openPlaylistPicker(this.song) })

                if (this.isDownloading(this.song.id)) {
                  LoadingProgress().width(16).height(16).color(this.accent())
                } else {
                  SymbolGlyph(this.findDownload(this.song.id) !== null ? $r('sys.symbol.checkmark_circle_fill_1') : $r('sys.symbol.download'))
                    .fontSize(18)
                    .fontColor([this.findDownload(this.song.id) !== null ? this.tc('#5EDB99') : this.tc('#B8B2C4')])
                    .onClick(() => { if (this.song) this.downloadSongNow(this.song) })
                }

                Text((this.isLocalPlayback ? `本地 · ${qualityLabel(this.actualQuality)}` : qualityLabel(this.actualQuality)) + ' ▾')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.accent())
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(10)
                  .backgroundColor(this.tc('#1AFFFFFF'))
                  .onClick(() => { this.openQualitySheet() })
              }
              .padding({ top: 4 })
              .alignItems(VerticalAlign.Center)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // Minimalist Slim Progress Bar
          Column({ space: 2 }) {
            if (this.mixing) {
              Text('AutoMix').fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.accent())
            }
            Slider({
              value: this.seeking ? this.seekValue : this.elapsedMs,
              min: 0,
              max: Math.max(this.duration, 1),
              style: SliderStyle.OutSet
            })
              .shadow({ radius: this.mixing ? 10 : 0, color: this.accent() })
              .trackColor(this.tc('#26FFFFFF'))
              .selectedColor(this.tc('#FFFFFF'))
              .blockColor(this.tc('#FFFFFF'))
              .trackThickness(3)
              .onChange((value: number, mode: SliderChangeMode) => {
                this.seeking = mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving
                this.seekValue = value
                if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                  this.seeking = false
                  this.seekTo(value)
                }
              })
            Row() {
              Text(formatTime(this.seeking ? this.seekValue : this.elapsedMs)).fontSize(10).fontColor(this.tc('#9E98AA'))
              Blank()
              Text(formatTime(this.duration)).fontSize(10).fontColor(this.tc('#9E98AA'))
            }
            .width('100%')
            .padding({ left: 4, right: 4 })
          }
          .width('100%')

          // Minimalist Transport Row (Bottom-Right = Queue)
          Row() {
            Column() {
              SymbolGlyph(
                this.playMode === 'sequential' ? $r('sys.symbol.order_play')
                  : this.playMode === 'repeat' ? $r('sys.symbol.repeat_1')
                    : this.playMode === 'shuffle' ? $r('sys.symbol.shuffle') : $r('sys.symbol.repeat')
              )
                .fontSize(19)
                .fontColor([this.playMode === 'loop' && !this.heartbeatActive ? this.tc('#9E98AA') : this.accent()])
            }
            .width(36).height(36).justifyContent(FlexAlign.Center)
            .onClick(() => { this.cyclePlayMode() })

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.backward_end_fill')).fontSize(24).fontColor([this.tc('#F2EFF7')])
            }
            .width(42).height(42).justifyContent(FlexAlign.Center)
            .onClick(() => { this.stepTrack(-1) })

            Blank()

            Column() {
              SymbolGlyph(this.playing ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                .fontSize(24)
                .fontColor([this.tc('#141018')])
                .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.playTrigger)
            }
            .width(50).height(50).borderRadius(25).backgroundColor(this.tc('#FFFFFF')).justifyContent(FlexAlign.Center)
            .onClick(() => { this.togglePlay() })

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.forward_end_fill')).fontSize(24).fontColor([this.tc('#F2EFF7')])
            }
            .width(42).height(42).justifyContent(FlexAlign.Center)
            .onClick(() => { this.stepTrack(1) })

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.list_bullet'))
                .fontSize(19)
                .fontColor([this.queueSheetOpen ? this.accent() : this.tc('#9E98AA')])
            }
            .width(36).height(36).justifyContent(FlexAlign.Center)
            .onClick(() => { this.openQueueSheet() })
          }
          .width('100%')
        }
        .width('46%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ left: 8, right: 28, top: 12, bottom: 12 })
      }
      .width('100%')
      .height('100%')
    }
  }

  @Builder
  nowPlayingStage(isSplitPane: boolean) {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 180,
          colors: [[this.glowTop(), 0], [this.glowMid(), 0.52], [this.tc('#0E0C13'), 1]]
        })

      if (this.isLandscapePhone && !isSplitPane && this.song !== null) {
        this.landscapeNowPlayingContent()
      } else {
      Column({ space: 12 }) {
        // Top Bar
        Row() {
          if (!isSplitPane) {
            Column() {
              SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(22).fontColor([this.tc('#FFFFFF')])
            }
            .width(38)
            .height(38)
            .borderRadius(19)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(this.tc('#A61E1A28'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
          .border({ width: 0.8, color: this.tc('#32FFFFFF') })
            .onClick(() => { this.setExpanded(false) })
          } else {
            Row().width(38).height(38)
          }

          Blank()

          Stack({ alignContent: Alignment.Start }) {
            // Elastic sliding pill indicator
            Column()
              .width(58)
              .height(28)
              .borderRadius(14)
              .backgroundColor(this.tc('#FFFFFF'))
              .shadow({ radius: 10, color: this.tc('#38000000'), offsetY: 2 })
              .translate({ x: this.lyricsMode ? 58 : 0 })
              .animation({ curve: curves.interpolatingSpring(0, 1, 260, 26) })

            Row() {
              Text('封面')
                .fontSize(13)
                .fontWeight(!this.lyricsMode ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(!this.lyricsMode ? this.tc('#141018') : this.tc('#E7E3EF'))
                .width(58)
                .height(28)
                .textAlign(TextAlign.Center)
                .animation({ duration: 200, curve: Curve.EaseInOut })
                .onClick(() => { this.setLyricsMode(false) })

              Text('歌词')
                .fontSize(13)
                .fontWeight(this.lyricsMode ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.lyricsMode ? this.tc('#141018') : this.tc('#E7E3EF'))
                .width(58)
                .height(28)
                .textAlign(TextAlign.Center)
                .animation({ duration: 200, curve: Curve.EaseInOut })
                .onClick(() => { this.setLyricsMode(true) })
            }
          }
          .width(124)
          .height(36)
          .padding(4)
          .borderRadius(18)
          .backgroundColor(this.tc('#B31F1A28'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
          .border({ width: 0.8, color: this.tc('#34FFFFFF') })

          Blank()

          Row().width(38).height(38)
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: isSplitPane ? 18 : this.safeTop + 12 })
        .gesture(
          PanGesture({ direction: PanDirection.Down, distance: 24 })
            .onActionEnd((event: GestureEvent) => {
              if (!isSplitPane && event.offsetY > 48) {
                this.setExpanded(false)
              }
            })
        )

        if (this.song) {
          Swiper(this.playerPageSwiper) {
            // Page 0: Cover & Controls
            Column({ space: 14 }) {
              Column() {
                Image(mediaUrl(this.song.al.picUrl, 640))
                  .width(isSplitPane ? 250 : 288)
                  .height(isSplitPane ? 250 : 288)
                  .borderRadius(24)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(this.tc('#221D2A'))
                  .scale({ x: this.playing ? 1 : 0.91, y: this.playing ? 1 : 0.91 })
                  .animation({ curve: curves.interpolatingSpring(0, 1, 180, 22) })
                  .shadow({ radius: 42, color: this.tc('#90000000'), offsetY: 18 })
                  .onClick(() => { this.setLyricsMode(true) })
              }
              .layoutWeight(1)
              .justifyContent(FlexAlign.Center)

              // Title + Artist (clickable -> Artist Page!) + Add to Playlist + Download + Heart
              Row({ space: 8 }) {
                Column({ space: 4 }) {
                  Text(this.song.name)
                    .fontSize(22)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tc('#FFFFFF'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Row({ space: 6 }) {
                    Text(artistText(this.song))
                      .fontSize(14)
                      .fontColor(this.tc('#D4CEE0'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .onClick(() => {
                        const firstArtist = this.song?.ar[0]
                        if (firstArtist?.id) {
                          if (!isSplitPane) this.setExpanded(false)
                          this.openArtist(firstArtist.id, firstArtist.name)
                        }
                      })
                    if (this.heartbeatActive) {
                      Text('心动')
                        .fontSize(10)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.tc('#141018'))
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(8)
                        .backgroundColor(this.accent())
                    }
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                // Add to playlist button
                Column() {
                  SymbolGlyph($r('sys.symbol.folder_badge_plus'))
                    .fontSize(20)
                    .fontColor([this.tc('#ECE8F3')])
                }
                .width(38)
                .height(38)
                .borderRadius(19)
                .justifyContent(FlexAlign.Center)
                .backgroundColor(this.tc('#99221D2B'))
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
                .border({ width: 0.8, color: this.tc('#2EFFFFFF') })
                .onClick(() => {
                  if (this.song) this.openPlaylistPicker(this.song)
                })

                // Download button
                Column() {
                  if (this.isDownloading(this.song.id)) {
                    LoadingProgress().width(18).height(18).color(this.accent())
                  } else {
                    SymbolGlyph(this.findDownload(this.song.id) !== null ? $r('sys.symbol.checkmark_circle_fill_1') : $r('sys.symbol.download'))
                      .fontSize(20)
                      .fontColor([this.findDownload(this.song.id) !== null ? this.tc('#5EDB99') : this.tc('#ECE8F3')])
                  }
                }
                .width(38)
                .height(38)
                .borderRadius(19)
                .justifyContent(FlexAlign.Center)
                .backgroundColor(this.tc('#99221D2B'))
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
                .border({ width: 0.8, color: this.tc('#2EFFFFFF') })
                .onClick(() => {
                  if (this.song) this.downloadSongNow(this.song)
                })

                // Heart button
                Column() {
                  SymbolGlyph(this.isLiked(this.song.id) ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                    .fontSize(22)
                    .fontColor([this.isLiked(this.song.id) ? this.accent() : this.tc('#ECE8F3')])
                    .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.heartTrigger)
                }
                .width(38)
                .height(38)
                .borderRadius(19)
                .justifyContent(FlexAlign.Center)
                .backgroundColor(this.tc('#99221D2B'))
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
                .border({ width: 0.8, color: this.tc('#2EFFFFFF') })
                .onClick(() => {
                  if (this.song) this.toggleLike(this.song)
                })
              }
              .width('100%')
              .padding({ left: 24, right: 24 })

              // Quality badge + Trial badge + Live Lyric Preview
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  Text((this.isLocalPlayback ? `本地 · ${qualityLabel(this.actualQuality)}` : qualityLabel(this.actualQuality)) + ' ▾')
                    .fontSize(11)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.accent())
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .borderRadius(12)
                    .backgroundColor(this.tc('#24FFFFFF'))
                    .onClick(() => { this.openQualitySheet() })

                  if (this.isTrialStream) {
                    Text('试听片段')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.tc('#FFD180'))
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .borderRadius(12)
                      .backgroundColor(this.tc('#28FFB74D'))
                  }

                  Text(this.activeLyricSource === 'amll' ? 'AMLL 逐字' : '网易云歌词')
                    .fontSize(11)
                    .fontColor(this.tc('#C6C0D2'))
                    .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                    .borderRadius(12)
                    .backgroundColor(this.tc('#1AFFFFFF'))
                    .onClick(() => { this.setLyricsMode(true) })
                }
                .width('100%')

                Column({ space: 3 }) {
                  Text(this.currentLyricPreview())
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.tc('#F6F3FB'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (this.currentLyricTranslation()) {
                    Text(this.currentLyricTranslation())
                      .fontSize(12)
                      .fontColor(this.accent())
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                .borderRadius(16)
                .alignItems(HorizontalAlign.Start)
                .backgroundColor(this.tc('#B31E1928'))
                .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
                .border({ width: 0.8, color: this.tc('#2EFFFFFF') })
                .onClick(() => { this.setLyricsMode(true) })
              }
              .width('100%')
              .padding({ left: 24, right: 24 })
            }
            .width('100%')
            .height('100%')

            // Page 1: Synchronized AMLL / NetEase Lyrics Stage
            Column({ space: 10 }) {
              Row({ space: 10 }) {
                Image(mediaUrl(this.song.al.picUrl, 160))
                  .width(42)
                  .height(42)
                  .borderRadius(10)
                  .objectFit(ImageFit.Cover)
                  .onClick(() => { this.setLyricsMode(false) })
                Column({ space: 2 }) {
                  Text(this.song.name)
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.tc('#FFFFFF'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(artistText(this.song))
                    .fontSize(12)
                    .fontColor(this.tc('#CBC5D6'))
                    .maxLines(1)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                .onClick(() => { this.setLyricsMode(false) })

                // Lyric Source + Translation + Romanization Pills
                Row({ space: 6 }) {
                  Text(this.lyricSourcePref === 'auto' ? (this.activeLyricSource === 'amll' ? 'AMLL' : '自动') : '网易云')
                    .fontSize(11)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.activeLyricSource === 'amll' ? this.tc('#141018') : this.tc('#ECE8F3'))
                    .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                    .borderRadius(12)
                    .backgroundColor(this.activeLyricSource === 'amll' ? this.accent() : this.tc('#26FFFFFF'))
                    .onClick(() => {
                      this.setLyricSourcePref(this.lyricSourcePref === 'auto' ? 'netease' : 'auto')
                    })

                  Text('译')
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.showTranslation ? this.tc('#141018') : this.tc('#CFC9DA'))
                    .width(28)
                    .height(26)
                    .textAlign(TextAlign.Center)
                    .borderRadius(12)
                    .backgroundColor(this.showTranslation ? this.accent() : this.tc('#24FFFFFF'))
                    .onClick(() => { this.toggleTranslation() })

                  Text('音')
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.showRomanization ? this.tc('#141018') : this.tc('#CFC9DA'))
                    .width(28)
                    .height(26)
                    .textAlign(TextAlign.Center)
                    .borderRadius(12)
                    .backgroundColor(this.showRomanization ? this.accent() : this.tc('#24FFFFFF'))
                    .onClick(() => { this.toggleRomanization() })
                }
              }
              .width('100%')
              .padding({ left: 20, right: 20 })

              if (this.lyricsLoading) {
                Column({ space: 10 }) {
                  LoadingProgress().width(32).height(32).color(this.accent())
                  Text('正在匹配 AMLL / 网易云歌词…').fontSize(13).fontColor(this.tc('#CFC9DA'))
                }
                .layoutWeight(1)
                .width('100%')
                .justifyContent(FlexAlign.Center)
              } else if (this.lyricsSynced && this.lyricLines.length > 0) {
                List({ space: 18, scroller: this.lyricScroller }) {
                  ForEach(this.lyricLines, (line: LyricLine, idx: number) => {
                    ListItem() {
                      this.lyricRow(line, idx)
                    }
                  }, (line: LyricLine, idx: number) => 'ly-' + idx + '-' + line.timeMs)
                }
                .layoutWeight(1)
                .width('100%')
                .scrollBar(BarState.Off)
                .edgeEffect(EdgeEffect.Spring)
                .contentStartOffset(Math.max(160, Math.round(this.lyricViewportHeight * 0.42)))
                .contentEndOffset(Math.max(180, Math.round(this.lyricViewportHeight * 0.46)))
                .onAreaChange((_: Area, area: Area) => {
                  const h = Number(area.height)
                  if (h > 80 && Math.abs(h - this.lyricViewportHeight) > 6) {
                    this.lyricViewportHeight = h
                    this.scheduleLyricCenterScroll(false, 40)
                  }
                })
                .onAppear(() => {
                  this.updateLyricClockState()
                  this.scheduleLyricCenterScroll(false, 80)
                })
                .onScrollStart(() => {
                  this.manualScrollUntil = Date.now() + 2200
                })
                .onScrollStop(() => {
                  this.manualScrollUntil = Date.now() + 2200
                })
              } else {
                Scroll() {
                  Text(this.plainLyric || '暂无歌词')
                    .fontSize(18)
                    .fontColor(this.tc('#EAE6F2'))
                    .lineHeight(34)
                    .width('100%')
                    .padding({ left: 24, right: 24, top: 24, bottom: 48 })
                }
                .align(Alignment.Top)
                .layoutWeight(1)
                .width('100%')
                .scrollBar(BarState.Off)
              }
            }
            .width('100%')
            .height('100%')
          }
          .indicator(false)
          .loop(true)
          .duration(340)
          .curve(curves.interpolatingSpring(0, 1, 220, 26))
          .onAnimationStart((_: number, targetIdx: number) => {
            this.getUIContext().animateTo({
              curve: curves.interpolatingSpring(0, 1, 260, 26)
            }, () => {
              this.lyricsMode = targetIdx === 1
            })
          })
          .onChange((idx: number) => {
            this.lyricsMode = idx === 1
            this.updateLyricClockState()
            if (idx === 1) {
              this.scheduleLyricCenterScroll(true, 100)
            }
          })
          .layoutWeight(1)
          .width('100%')

          // Progress Slider
          Column({ space: 4 }) {
            if (this.mixing) {
              Text('AutoMix').fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.accent())
            }
            Slider({
              value: this.seeking ? this.seekValue : this.elapsedMs,
              min: 0,
              max: Math.max(this.duration, 1),
              style: SliderStyle.OutSet
            })
              .shadow({ radius: this.mixing ? 10 : 0, color: this.accent() })
              .trackColor(this.tc('#30FFFFFF'))
              .selectedColor(this.accent())
              .blockColor(this.tc('#FFFFFF'))
              .trackThickness(4)
              .onChange((value: number, mode: SliderChangeMode) => {
                if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                  this.seeking = true
                  this.seekValue = value
                } else {
                  this.seeking = false
                  this.seekTo(value)
                }
              })

            Row() {
              Text(formatTime(this.seeking ? this.seekValue : this.elapsedMs)).fontSize(11).fontColor(this.tc('#B8B2C4'))
              Blank()
              Text(formatTime(this.duration)).fontSize(11).fontColor(this.tc('#B8B2C4'))
            }
            .width('100%')
            .padding({ left: 6, right: 6 })
          }
          .width('100%')
          .padding({ left: 20, right: 20 })

          // Transport Controls
          Row() {
            Column() {
              SymbolGlyph(
                this.playMode === 'sequential'
                  ? $r('sys.symbol.order_play')
                  : this.playMode === 'repeat'
                    ? $r('sys.symbol.repeat_1')
                    : this.playMode === 'shuffle'
                      ? $r('sys.symbol.shuffle')
                      : $r('sys.symbol.repeat')
              )
                .fontSize(22)
                .fontColor([this.playMode === 'loop' && !this.heartbeatActive ? this.tc('#C4BED0') : this.accent()])
            }
            .width(44)
            .height(44)
            .justifyContent(FlexAlign.Center)
            .onClick(() => { this.cyclePlayMode() })

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.backward_end_fill')).fontSize(29).fontColor([this.tc('#FFFFFF')])
            }
            .width(52)
            .height(52)
            .justifyContent(FlexAlign.Center)
            .onClick(() => { this.stepTrack(-1) })

            Blank()

            Column() {
              SymbolGlyph(this.playing ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                .fontSize(30)
                .fontColor([this.tc('#141018')])
                .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.playTrigger)
            }
            .width(68)
            .height(68)
            .borderRadius(34)
            .backgroundColor(this.tc('#FFFFFF'))
            .shadow({ radius: 24, color: this.lightColor(), offsetY: 8 })
            .justifyContent(FlexAlign.Center)
            .onClick(() => { this.togglePlay() })

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.forward_end_fill')).fontSize(29).fontColor([this.tc('#FFFFFF')])
            }
            .width(52)
            .height(52)
            .justifyContent(FlexAlign.Center)
            .onClick(() => { this.stepTrack(1) })

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.list_bullet'))
                .fontSize(22)
                .fontColor([this.queueSheetOpen ? this.accent() : this.tc('#C4BED0')])
            }
            .width(44)
            .height(44)
            .justifyContent(FlexAlign.Center)
            .onClick(() => { this.openQueueSheet() })
          }
          .width('100%')
          .padding({ left: 24, right: 24, bottom: isSplitPane ? 24 : this.safeBottom + 16 })
        } else {
          Column({ space: 12 }) {
            SymbolGlyph($r('sys.symbol.opticaldisc')).fontSize(52).fontColor([this.tc('#45FFFFFF')])
            Text('选择一首喜欢的歌').fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2'))
            Text('播放后会随封面自动提取液态玻璃配色').fontSize(13).fontColor(this.tc('#A39DB0'))
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
      }

      // Queue Drawer
      if (this.queueSheetOpen) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.tc('#BF000000'))
          .onClick(() => { this.closeQueueSheet() })

        Column({ space: 12 }) {
          Row({ space: 10 }) {
            Text(`播放队列 · ${this.queue.length} 首`)
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#FFFFFF'))
              .layoutWeight(1)
            if (this.sleepTimerBadge().length > 0) {
              Text(this.sleepTimerBadge())
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.accent())
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(10)
                .backgroundColor(this.tc('#20FFFFFF'))
                .onClick(() => { this.settingsOpen = true })
            }
            if (this.queue.length > 1) {
              Text('清空待播')
                .fontSize(12)
                .fontColor(this.tc('#B0AAB9'))
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(10)
                .backgroundColor(this.tc('#18FFFFFF'))
                .onClick(() => { this.clearUpcomingQueue() })
            }
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor([this.tc('#D8D2E2')])
              .onClick(() => { this.closeQueueSheet() })
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 16 })

          List({ space: 2 }) {
            LazyForEach(this.queueDataSource, (song: Song, idx: number) => {
              ListItem() {
                Row({ space: 8 }) {
                  Row() {
                    this.trackRow(song, idx, this.queue, true)
                  }.layoutWeight(1)
                  if (idx !== this.currentIndex) {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(14)
                      .fontColor([this.tc('#8E889C')])
                      .padding(8)
                      .onClick(() => { this.removeQueueAt(idx) })
                  }
                }
                .width('100%')
              }
            }, (song: Song, idx: number) => 'drawer-' + idx + '-' + song.id)
          }
          .layoutWeight(1)
          .cachedCount(6)
          .padding({ left: 8, right: 8, bottom: this.safeBottom + 12 })
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .height('62%')
        .borderRadius({ topLeft: 28, topRight: 28 })
        .clip(true)
        .backgroundColor(this.sheetTint())
        .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode() })
        .border({ width: 0.9, color: this.tc('#38FFFFFF') })
        .shadow({ radius: 34, color: this.tc('#AA000000'), offsetY: -8 })
        .transition(TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY))
      }
    }
    .width('100%')
    .height('100%')
  }

  // --- Multi-Method Login Sheet (SMS / WebView / QR / Cookie) ---

  @Builder
  loginTabButton(label: string, idx: number) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.loginTab === idx ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.loginTab === idx ? this.tc('#141018') : this.tc('#E6E2EE'))
      .layoutWeight(1)
      .height(34)
      .textAlign(TextAlign.Center)
      .borderRadius(14)
      .backgroundColor(this.loginTab === idx ? this.accent() : this.tc('#20FFFFFF'))
      .onClick(() => { this.switchLoginTab(idx) })
  }

  @Builder
  qrLoginOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.tc('#C4000000'))
        .onClick(() => { this.closeQrSheet() })

      Column({ space: 14 }) {
        Row() {
          Text('登录网易云音乐')
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#FFFFFF'))
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor([this.tc('#D8D2E2')])
            .onClick(() => { this.closeQrSheet() })
        }
        .width('100%')

        Row({ space: 6 }) {
          this.loginTabButton('验证码', 0)
          this.loginTabButton('网页', 1)
          this.loginTabButton('扫码', 2)
          this.loginTabButton('Cookie', 3)
        }
        .width('100%')

        if (this.loginTab === 0) {
          Column({ space: 12 }) {
            TextInput({ placeholder: '输入 11 位中国大陆手机号', text: this.phoneInput })
              .type(InputType.PhoneNumber)
              .fontSize(15)
              .fontColor(this.tc('#FFFFFF'))
              .placeholderColor(this.tc('#8E889C'))
              .backgroundColor(this.tc('#22FFFFFF'))
              .borderRadius(14)
              .height(46)
              .padding({ left: 14, right: 14 })
              .onChange((val: string) => { this.phoneInput = val })

            Row({ space: 8 }) {
              TextInput({ placeholder: '短信验证码', text: this.captchaInput })
                .type(InputType.Number)
                .fontSize(15)
                .fontColor(this.tc('#FFFFFF'))
                .placeholderColor(this.tc('#8E889C'))
                .backgroundColor(this.tc('#22FFFFFF'))
                .borderRadius(14)
                .height(46)
                .padding({ left: 14, right: 14 })
                .layoutWeight(1)
                .onChange((val: string) => { this.captchaInput = val })

              Text(this.smsCooldown > 0 ? `${this.smsCooldown}s` : '获取验证码')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.smsCooldown > 0 ? this.tc('#9E98AB') : this.tc('#141018'))
                .height(46)
                .padding({ left: 14, right: 14 })
                .textAlign(TextAlign.Center)
                .borderRadius(14)
                .backgroundColor(this.smsCooldown > 0 ? this.tc('#24FFFFFF') : this.accent())
                .onClick(() => { this.requestSmsCode() })
            }
            .width('100%')

            Button(this.loginBusy ? '正在登录…' : '验证码登录')
              .width('100%')
              .height(46)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#141018'))
              .backgroundColor(this.accent())
              .borderRadius(16)
              .onClick(() => { this.submitSmsLogin() })

            Text('若遇风控滑块验证，可切到「网页」直接完成官方登录')
              .fontSize(11)
              .fontColor(this.tc('#9F99AD'))
              .textAlign(TextAlign.Center)
          }
          .width('100%')
        } else if (this.loginTab === 1) {
          Column({ space: 10 }) {
            Web({ src: 'https://y.music.163.com/m/login', controller: this.webController })
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .width('100%')
              .height(340)
              .borderRadius(16)
              .clip(true)
              .backgroundColor('#FFFFFF')
              .onPageEnd(() => {
                this.syncWebViewCookies(false)
              })

            Button('我已完成登录 · 同步账号')
              .width('100%')
              .height(42)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#141018'))
              .backgroundColor(this.accent())
              .borderRadius(14)
              .onClick(() => { this.syncWebViewCookies(true) })
          }
          .width('100%')
        } else if (this.loginTab === 2) {
          Column({ space: 14 }) {
            Column() {
              if (this.qrUrl) {
                QRCode(this.qrUrl)
                  .width(188)
                  .height(188)
                  .color('#111116')
                  .backgroundColor('#FFFFFF')
              } else {
                LoadingProgress().width(42).height(42).color(this.accent())
              }
            }
            .width(214)
            .height(214)
            .borderRadius(20)
            .backgroundColor('#FFFFFF')
            .justifyContent(FlexAlign.Center)

            Text(this.qrStatusText)
              .fontSize(13)
              .fontColor(this.tc('#EAE6F2'))
              .textAlign(TextAlign.Center)

            Button(this.qrExpired ? '刷新二维码' : '重新生成')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#141018'))
              .backgroundColor(this.accent())
              .borderRadius(18)
              .padding({ left: 22, right: 22, top: 7, bottom: 7 })
              .onClick(() => { this.startQrFlow() })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        } else {
          Column({ space: 12 }) {
            TextArea({ placeholder: '粘贴 MUSIC_U 值或完整网易云 Cookie（可在桌面版账号页一键复制）', text: this.cookieInput })
              .fontSize(13)
              .fontColor(this.tc('#FFFFFF'))
              .placeholderColor(this.tc('#8E889C'))
              .backgroundColor(this.tc('#22FFFFFF'))
              .borderRadius(14)
              .height(110)
              .padding(12)
              .onChange((val: string) => { this.cookieInput = val })

            Button(this.loginBusy ? '正在验证…' : '导入并登录')
              .width('100%')
              .height(46)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#141018'))
              .backgroundColor(this.accent())
              .borderRadius(16)
              .onClick(() => { this.submitCookieLogin() })
          }
          .width('100%')
        }

        if (this.loginError) {
          Text(this.loginError)
            .fontSize(12)
            .fontColor(this.tc('#FF9E9E'))
            .textAlign(TextAlign.Center)
            .width('100%')
        }
      }
      .width('90%')
      .constraintSize({ maxWidth: 380 })
      .padding(20)
      .borderRadius(28)
      .clip(true)
      .backgroundColor(this.sheetTint())
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode() })
      .border({ width: 0.9, color: this.tc('#3CFFFFFF') })
      .shadow({ radius: 36, color: this.tc('#AA000000'), offsetY: 12 })
    }
    .width('100%')
    .height('100%')
  }

  // --- Settings Sheet ---

  @Builder
  settingsOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.tc('#C4000000'))
        .onClick(() => { this.settingsOpen = false })

      Column() {
        Row() {
          Text('设置与账号')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#FFFFFF'))
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor([this.tc('#D8D2E2')])
            .onClick(() => { this.settingsOpen = false })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 20, bottom: 12 })

        Scroll() {
          Column({ space: 18 }) {

          // Account box
          Row({ space: 12 }) {
            if (this.account && this.account.avatar) {
              Image(this.account.avatar).width(46).height(46).borderRadius(23).objectFit(ImageFit.Cover)
            } else {
              Column() {
                SymbolGlyph($r('sys.symbol.person_crop_circle_fill_1')).fontSize(30).fontColor([this.accent()])
              }
              .width(46)
              .height(46)
              .borderRadius(23)
              .backgroundColor(this.tc('#22FFFFFF'))
              .justifyContent(FlexAlign.Center)
            }
            Column({ space: 2 }) {
              Text(this.account ? this.account.nickname : '未登录（游客模式）')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.tc('#FFFFFF'))
              Text(this.account ? '会话已加密保存在本机' : '扫码登录以同步每日推荐、歌单和红心')
                .fontSize(12)
                .fontColor(this.tc('#B0AAB9'))
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Text(this.account ? '退出' : '登录')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.account ? this.tc('#FF9E9E') : this.tc('#141018'))
              .padding({ left: 14, right: 14, top: 7, bottom: 7 })
              .borderRadius(16)
              .backgroundColor(this.account ? this.tc('#28FF5252') : this.accent())
              .onClick(() => {
                if (this.account) {
                  this.logoutAccount()
                } else {
                  this.openQrSheet()
                }
              })
          }
          .width('100%')
          .padding(14)
          .borderRadius(18)
          .backgroundColor(this.tc('#18FFFFFF'))

          // Theme Mode
          Column({ space: 8 }) {
            Text('外观主题').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2')).width('100%')
            Row({ space: 8 }) {
              ForEach(THEME_OPTIONS, (opt: ThemeOption) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.themeMode === opt.key ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.themeMode === opt.key ? this.tc('#141018') : this.tc('#E8E4F0'))
                  .layoutWeight(1)
                  .height(34)
                  .textAlign(TextAlign.Center)
                  .borderRadius(14)
                  .backgroundColor(this.themeMode === opt.key ? this.accent() : this.tc('#20FFFFFF'))
                  .onClick(() => { this.setThemeMode(opt.key) })
              }, (opt: ThemeOption) => 'tm-' + opt.key)
            }
            .width('100%')
          }

          // Playback Quality
          Column({ space: 8 }) {
            Text('默认播放音质').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2')).width('100%')
            Row({ space: 8 }) {
              ForEach(QUALITY_OPTIONS, (opt: QualityOption) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.playQuality === opt.key ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.playQuality === opt.key ? this.tc('#141018') : this.tc('#E8E4F0'))
                  .layoutWeight(1)
                  .height(34)
                  .textAlign(TextAlign.Center)
                  .borderRadius(14)
                  .backgroundColor(this.playQuality === opt.key ? this.accent() : this.tc('#20FFFFFF'))
                  .onClick(() => { this.setPlayQuality(opt.key) })
              }, (opt: QualityOption) => 'pq-' + opt.key)
            }
            .width('100%')
          }

          // Download Quality
          Column({ space: 8 }) {
            Text('默认下载音质').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2')).width('100%')
            Row({ space: 8 }) {
              ForEach(QUALITY_OPTIONS, (opt: QualityOption) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.downloadQuality === opt.key ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.downloadQuality === opt.key ? this.tc('#141018') : this.tc('#E8E4F0'))
                  .layoutWeight(1)
                  .height(34)
                  .textAlign(TextAlign.Center)
                  .borderRadius(14)
                  .backgroundColor(this.downloadQuality === opt.key ? this.accent() : this.tc('#20FFFFFF'))
                  .onClick(() => { this.setDownloadQuality(opt.key) })
              }, (opt: QualityOption) => 'dq-' + opt.key)
            }
            .width('100%')
          }

          // Lyrics Preferences
          Column({ space: 8 }) {
            Text('歌词偏好').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2')).width('100%')
            Row({ space: 8 }) {
              Text('自动 · AMLL 优先')
                .fontSize(12)
                .fontWeight(this.lyricSourcePref === 'auto' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.lyricSourcePref === 'auto' ? this.tc('#141018') : this.tc('#E8E4F0'))
                .layoutWeight(1)
                .height(34)
                .textAlign(TextAlign.Center)
                .borderRadius(14)
                .backgroundColor(this.lyricSourcePref === 'auto' ? this.accent() : this.tc('#20FFFFFF'))
                .onClick(() => { this.setLyricSourcePref('auto') })
              Text('仅网易云')
                .fontSize(12)
                .fontWeight(this.lyricSourcePref === 'netease' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.lyricSourcePref === 'netease' ? this.tc('#141018') : this.tc('#E8E4F0'))
                .layoutWeight(1)
                .height(34)
                .textAlign(TextAlign.Center)
                .borderRadius(14)
                .backgroundColor(this.lyricSourcePref === 'netease' ? this.accent() : this.tc('#20FFFFFF'))
                .onClick(() => { this.setLyricSourcePref('netease') })
            }
            .width('100%')

            Row({ space: 8 }) {
              Text(this.showTranslation ? '显示译文：开' : '显示译文：关')
                .fontSize(12)
                .fontColor(this.showTranslation ? this.tc('#141018') : this.tc('#E8E4F0'))
                .layoutWeight(1)
                .height(34)
                .textAlign(TextAlign.Center)
                .borderRadius(14)
                .backgroundColor(this.showTranslation ? this.accent() : this.tc('#20FFFFFF'))
                .onClick(() => { this.toggleTranslation() })
              Text(this.showRomanization ? '显示罗马音：开' : '显示罗马音：关')
                .fontSize(12)
                .fontColor(this.showRomanization ? this.tc('#141018') : this.tc('#E8E4F0'))
                .layoutWeight(1)
                .height(34)
                .textAlign(TextAlign.Center)
                .borderRadius(14)
                .backgroundColor(this.showRomanization ? this.accent() : this.tc('#20FFFFFF'))
                .onClick(() => { this.toggleRomanization() })
            }
            .width('100%')
          }

          // Smooth Fade Section
          Column({ space: 8 }) {
            Row() {
              Text('AutoMix 智能衔接').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2'))
              Blank()
              Toggle({ type: ToggleType.Switch, isOn: this.autoMix }).selectedColor(this.accent())
                .onChange((enabled: boolean) => {
                  this.cancelMix()
                  this.autoMix = enabled
                  this.store.saveString('autoMix', enabled ? '1' : '0').catch(() => {})
                })
            }.width('100%')
            Text('平滑淡入淡出').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2')).width('100%')
            Row({ space: 6 }) {
              ForEach(FADE_OPTIONS, (opt: FadeOption) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.fadeWindow() === opt.sec ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.fadeWindow() === opt.sec ? this.tc('#141018') : this.tc('#E8E4F0'))
                  .layoutWeight(1)
                  .height(34)
                  .textAlign(TextAlign.Center)
                  .borderRadius(12)
                  .backgroundColor(this.fadeWindow() === opt.sec ? this.accent() : this.tc('#20FFFFFF'))
                  .onClick(() => { this.setFadeSeconds(opt.sec) })
              }, (opt: FadeOption) => 'fd-' + opt.sec)
            }
            .width('100%')
          }

          // Playback Speed Section
          Column({ space: 8 }) {
            Text('播放倍速').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2')).width('100%')
            Row({ space: 6 }) {
              ForEach(SPEED_OPTIONS, (opt: SpeedOption) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.playbackSpeed === opt.rate ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.playbackSpeed === opt.rate ? this.tc('#141018') : this.tc('#E8E4F0'))
                  .layoutWeight(1)
                  .height(34)
                  .textAlign(TextAlign.Center)
                  .borderRadius(12)
                  .backgroundColor(this.playbackSpeed === opt.rate ? this.accent() : this.tc('#20FFFFFF'))
                  .onClick(() => { this.setPlaybackSpeed(opt.rate) })
              }, (opt: SpeedOption) => 'sp-' + opt.rate)
            }
            .width('100%')
          }

          // Sleep Timer Section
          Column({ space: 8 }) {
            Row() {
              Text('定时关闭').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2')).layoutWeight(1)
              if (this.sleepTimerBadge().length > 0) {
                Text(this.sleepTimerBadge())
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.accent())
              }
            }
            .width('100%')
            Row({ space: 6 }) {
              ForEach(SLEEP_OPTIONS, (opt: SleepOption) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.sleepMode === opt.key ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.sleepMode === opt.key ? this.tc('#141018') : this.tc('#E8E4F0'))
                  .layoutWeight(1)
                  .height(34)
                  .textAlign(TextAlign.Center)
                  .borderRadius(12)
                  .backgroundColor(this.sleepMode === opt.key ? this.accent() : this.tc('#20FFFFFF'))
                  .onClick(() => { this.setSleepTimer(opt.key) })
              }, (opt: SleepOption) => 'slp-' + opt.key)
            }
            .width('100%')
          }

          // Local Cache Section
          Row({ space: 12 }) {
            Column({ space: 3 }) {
              Text('本地缓存').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.tc('#EAE6F2'))
              Text(`歌词缓存 ${formatSize(this.lyricCacheSizeBytes) || '0 MB'} · 离线音频 ${formatSize(this.totalDownloadsBytes()) || '0 MB'}`)
                .fontSize(12)
                .fontColor(this.tc('#A8A2B3'))
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            Text('清理歌词')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#FFFFFF'))
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .borderRadius(14)
              .backgroundColor(this.tc('#28FFFFFF'))
              .onClick(() => { this.clearLyricDiskCache() })
          }
          .width('100%')
          .padding(14)
          .borderRadius(16)
          .backgroundColor(this.tc('#16FFFFFF'))
        }
        .padding({ left: 20, right: 20, top: 4, bottom: this.safeBottom + 24 })
        }
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .constraintSize({ maxHeight: '78%' })
      .borderRadius({ topLeft: 28, topRight: 28 })
      .clip(true)
      .backgroundColor(this.sheetTint())
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode() })
      .border({ width: 0.9, color: this.tc('#38FFFFFF') })
      .shadow({ radius: 36, color: this.tc('#AA000000'), offsetY: -8 })
      .transition(TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY))
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  createPlaylistOverlay() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.tc('#C4000000'))
        .onClick(() => { this.createPlaylistOpen = false })

      Column({ space: 14 }) {
        Row() {
          Text('新建歌单')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#FFFFFF'))
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(20)
            .fontColor([this.tc('#B0AAB9')])
            .onClick(() => { this.createPlaylistOpen = false })
        }
        .width('100%')

        TextInput({ text: this.newPlaylistName, placeholder: '输入歌单名称（最多 40 字）' })
          .placeholderColor(this.tc('#8A8497'))
          .fontColor(this.tc('#FFFFFF'))
          .caretColor(this.accent())
          .height(44)
          .width('100%')
          .padding({ left: 14, right: 14 })
          .borderRadius(12)
          .backgroundColor(this.tc('#1EFFFFFF'))
          .maxLength(40)
          .onChange((val: string) => { this.newPlaylistName = val })
          .onSubmit(() => { this.submitCreatePlaylist() })

        Row() {
          Text('设为隐私歌单')
            .fontSize(14)
            .fontColor(this.tc('#DFDAE8'))
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.newPlaylistPrivate })
            .selectedColor(this.accent())
            .onChange((isOn: boolean) => { this.newPlaylistPrivate = isOn })
        }
        .width('100%')

        Row({ space: 10 }) {
          Text('取消')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.tc('#CFC9DA'))
            .layoutWeight(1)
            .height(42)
            .textAlign(TextAlign.Center)
            .borderRadius(21)
            .backgroundColor(this.tc('#20FFFFFF'))
            .onClick(() => { this.createPlaylistOpen = false })

          Text(this.playlistActionBusy ? '创建中…' : '创建')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#141018'))
            .layoutWeight(1)
            .height(42)
            .textAlign(TextAlign.Center)
            .borderRadius(21)
            .backgroundColor(this.accent())
            .onClick(() => { this.submitCreatePlaylist() })
        }
        .width('100%')
      }
      .width('86%')
      .constraintSize({ maxWidth: 360 })
      .padding(20)
      .borderRadius(24)
      .backgroundColor(this.tc('#EB16131D'))
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode() })
      .border({ width: 0.9, color: this.tc('#38FFFFFF') })
      .shadow({ radius: 40, color: this.tc('#AA000000'), offsetY: 16 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  playlistPickerOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.tc('#C4000000'))
        .onClick(() => {
          this.playlistPickerSong = null
          this.playlistPickerBatch = []
        })

      Column({ space: 12 }) {
        Column()
          .width(40)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.tc('#48FFFFFF'))
          .margin({ top: 10 })

        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text('添加到歌单')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#FFFFFF'))
            Text(this.playlistPickerBatch.length > 0 ? `已选 ${this.playlistPickerBatch.length} 首歌曲` : (this.playlistPickerSong?.name ?? ''))
              .fontSize(12)
              .fontColor(this.tc('#A8A2B3'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('+ 新建')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.tc('#141018'))
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(14)
            .backgroundColor(this.accent())
            .onClick(() => {
              this.playlistPickerSong = null
              this.playlistPickerBatch = []
              this.newPlaylistName = ''
              this.newPlaylistPrivate = false
              this.createPlaylistOpen = true
            })

          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(20)
            .fontColor([this.tc('#B0AAB9')])
            .onClick(() => {
              this.playlistPickerSong = null
              this.playlistPickerBatch = []
            })
        }
        .width('100%')
        .padding({ left: 20, right: 20 })

        Scroll() {
          Column({ space: 8 }) {
            if (this.createdPlaylists().length === 0) {
              Text('还没有自建歌单，点右上角「+ 新建」创建一个')
                .fontSize(13)
                .fontColor(this.tc('#9B95A6'))
                .padding({ top: 24, bottom: 24 })
            } else {
              ForEach(this.createdPlaylists(), (pl: PlaylistSummary) => {
                Row({ space: 12 }) {
                  Image(pl.cover)
                    .width(48)
                    .height(48)
                    .borderRadius(10)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(this.tc('#231F2B'))
                  Column({ space: 2 }) {
                    Text(pl.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.tc('#FFFFFF'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(pl.subtitle)
                      .fontSize(12)
                      .fontColor(this.tc('#9B95A6'))
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.plus_circle'))
                    .fontSize(20)
                    .fontColor([this.accent()])
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .borderRadius(14)
                .backgroundColor(this.tc('#18FFFFFF'))
                .onClick(() => {
                  if (this.playlistPickerBatch.length > 0) {
                    this.addBatchToPlaylist(pl, this.playlistPickerBatch)
                  } else if (this.playlistPickerSong !== null) {
                    this.addSongToPlaylist(pl, this.playlistPickerSong)
                  }
                })
              }, (pl: PlaylistSummary) => 'pick-' + pl.id)
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: this.safeBottom + 24 })
        }
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .constraintSize({ maxHeight: '68%' })
      .borderRadius({ topLeft: 28, topRight: 28 })
      .clip(true)
      .backgroundColor(this.sheetTint())
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode() })
      .border({ width: 0.9, color: this.tc('#38FFFFFF') })
      .shadow({ radius: 36, color: this.tc('#AA000000'), offsetY: -8 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  qualityPickerOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.tc('#99000000'))
        .onClick(() => { this.closeQualitySheet() })

      Column({ space: 10 }) {
        Column()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.tc('#44FFFFFF'))
          .margin({ top: 8 })

        Row() {
          Column({ space: 2 }) {
            Text('选择播放音质')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.tc('#FFFFFF'))
            Text(this.isLocalPlayback ? `当前正在播放本地离线音频（${qualityLabel(this.actualQuality)}）` : `当前流媒体：${qualityLabel(this.actualQuality)}`)
              .fontSize(12)
              .fontColor(this.tc('#9E98AA'))
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(18)
            .fontColor([this.tc('#B0AAB9')])
            .onClick(() => { this.closeQualitySheet() })
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 2, bottom: 4 })

        Column({ space: 6 }) {
          ForEach(QUALITY_OPTIONS, (opt: QualityOption) => {
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text(opt.label)
                  .fontSize(15)
                  .fontWeight(this.playQuality === opt.key ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.playQuality === opt.key ? this.accent() : this.tc('#FFFFFF'))
                Text(this.qualitySubtitle(opt.key))
                  .fontSize(12)
                  .fontColor(this.tc('#9E98AA'))
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.playQuality === opt.key) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(18)
                  .fontColor([this.accent()])
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
            .borderRadius(14)
            .backgroundColor(this.playQuality === opt.key ? this.tc('#24FFFFFF') : this.tc('#12FFFFFF'))
            .onClick(() => {
              this.closeQualitySheet()
              if (this.playQuality !== opt.key) {
                this.setPlayQuality(opt.key)
              }
            })
          }, (opt: QualityOption) => 'qpick-' + opt.key)
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: this.safeBottom + 18 })
      }
      .width('100%')
      .constraintSize({ maxWidth: 440 })
      .borderRadius({ topLeft: 26, topRight: 26 })
      .clip(true)
      .backgroundColor(this.sheetTint())
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode() })
      .border({ width: 0.9, color: this.tc('#38FFFFFF') })
      .shadow({ radius: 34, color: this.tc('#AA000000'), offsetY: -8 })
      .transition(TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY))
    }
    .width('100%')
    .height('100%')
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
          colors: [[this.glowTop(), 0], [this.glowMid(), 0.45], [this.tc('#000B0A0E'), 1]]
        })
        .position({ x: 0, y: 0 })

      Column() {
        if (this.activeArtist !== null) {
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
        .height((!this.wide && this.song !== null ? 196 : 126) + this.safeBottom)
        .linearGradient({
          angle: 180,
          colors: [[this.tc('#000B0A0E'), 0], [this.tc('#CC0B0A0E'), 0.58], [this.tc('#F50B0A0E'), 1]]
        })
        .hitTestBehavior(HitTestMode.None)

      Column({ space: 10 }) {
        if (!this.wide && this.song !== null) {
          this.floatingMiniPlayer()
        }
        this.floatingGlassDock()
      }
      .width('100%')
      .padding({ left: 14, right: 14, bottom: this.safeBottom + 10 })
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
          .border({ width: { left: 0.8 }, color: this.tc('#20FFFFFF') })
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

      if (this.autoMix) {
        Web({ src: $rawfile('fingerprint.html'), controller: this.mixWeb })
          .javaScriptAccess(true).width(1).height(1).opacity(0)
      }
      if (this.statusBanner) {
        Text(this.statusBanner)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.tc('#FFFFFF'))
          .padding({ left: 16, right: 16, top: 9, bottom: 9 })
          .borderRadius(20)
          .margin({ top: this.safeTop + 10 })
          .backgroundColor(this.tc('#DF181520'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode() })
          .border({ width: 0.9, color: this.tc('#3CFFFFFF') })
          .shadow({ radius: 18, color: this.tc('#80000000'), offsetY: 6 })
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -12 })))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.tc('#0B0A0E'))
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
