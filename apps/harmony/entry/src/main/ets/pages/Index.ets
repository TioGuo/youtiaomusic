import { media } from '@kit.MediaKit'
import { curves } from '@kit.ArkUI'
import {
  activeLyricIndex,
  artistText,
  BROWSE_CATEGORIES,
  BrowseCategory,
  fetchLyrics,
  fetchNewSongs,
  fetchPlaylistDetail,
  fetchRecommendedPlaylists,
  fetchTopCharts,
  formatPlayCount,
  formatTime,
  LyricLine,
  mediaUrl,
  PlaylistDetail,
  PlaylistSummary,
  searchSongs,
  Song,
  songUrl
} from '../Catalog'
import { CoverPalette, DEFAULT_PALETTE, extractCoverPalette } from '../CoverTheme'
import { LiquidGlassModifier } from '../GlassModifier'

type PlayMode = 'loop' | 'repeat' | 'shuffle'

interface TabItem {
  index: number
  label: string
  icon: Resource
  activeIcon: Resource
}

const TABS: TabItem[] = [
  { index: 0, label: '首页', icon: $r('sys.symbol.house'), activeIcon: $r('sys.symbol.house_fill') },
  { index: 1, label: '搜索', icon: $r('sys.symbol.magnifyingglass'), activeIcon: $r('sys.symbol.magnifyingglass') },
  { index: 2, label: '音乐库', icon: $r('sys.symbol.music_note_list'), activeIcon: $r('sys.symbol.music_note_list_fill') }
]

const HOME_FILTERS: string[] = ['全部', '推荐歌单', '热门榜单', '新歌速递']

@Entry
@Component
struct Index {
  @StorageProp('safeTop') safeTop: number = 38
  @StorageProp('safeBottom') safeBottom: number = 20

  // Navigation & layout
  @State private activeTab: number = 0
  @State private tabPulse: number = -1
  @State private homeFilter: number = 0
  @State private librarySegment: number = 0
  @State private wide: boolean = false
  @State private dockWidth: number = 320

  // Discovery & playlist state
  @State private homeLoading: boolean = true
  @State private homeError: string = ''
  @State private recommendedPlaylists: PlaylistSummary[] = []
  @State private topCharts: PlaylistSummary[] = []
  @State private newSongs: Song[] = []
  @State private activePlaylist: PlaylistDetail | null = null
  @State private playlistLoading: boolean = false
  @State private playlistError: string = ''

  // Search state
  @State private query: string = ''
  @State private results: Song[] = []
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
  @State private duration: number = 0
  @State private seeking: boolean = false
  @State private seekValue: number = 0
  @State private playMode: PlayMode = 'loop'
  @State private statusBanner: string = ''

  // Lyrics & full-screen player state
  @State private expanded: boolean = false
  @State private lyricsMode: boolean = false
  @State private queueSheetOpen: boolean = false
  @State private lyricLines: LyricLine[] = []
  @State private plainLyric: string = ''
  @State private lyricsSynced: boolean = false
  @State private lyricsLoading: boolean = false
  @State private activeLyricIdx: number = -1

  // Library state
  @State private recentTracks: Song[] = []
  @State private likedIds: number[] = []
  @State private likedSongs: Song[] = []

  // Cover-derived dynamic theme
  @State private palette: CoverPalette = DEFAULT_PALETTE

  private searchId: number = 0
  private playId: number = 0
  private playlistReqId: number = 0
  private themeReqId: number = 0
  private bannerTimer: number = -1
  private player?: media.AVPlayer
  private lyricScroller: ListScroller = new ListScroller()

  aboutToAppear(): void {
    this.loadHome()
  }

  aboutToDisappear(): void {
    this.searchId++
    this.playId++
    this.playlistReqId++
    this.themeReqId++
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer)
      this.bannerTimer = -1
    }
    this.player?.release().catch(() => {})
  }

  onBackPress(): boolean {
    if (this.queueSheetOpen) {
      this.closeQueueSheet()
      return true
    }
    if (this.expanded && !this.wide) {
      this.setExpanded(false)
      return true
    }
    if (this.activePlaylist !== null) {
      this.closePlaylist()
      return true
    }
    if (this.activeTab !== 0) {
      this.switchTab(0)
      return true
    }
    return false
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
    if (target === this.activeTab && this.activePlaylist === null) return
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 260, 26)
    }, () => {
      this.activeTab = target
      this.tabPulse++
      if (target !== 0) {
        this.activePlaylist = null
      }
    })
  }

  private setExpanded(open: boolean): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 220, 25)
    }, () => {
      this.expanded = open
      if (!open) {
        this.queueSheetOpen = false
      }
    })
  }

  private setLyricsMode(open: boolean): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 250, 28)
    }, () => {
      this.lyricsMode = open
    })
    if (open && this.activeLyricIdx >= 0) {
      setTimeout(() => {
        try {
          this.lyricScroller.scrollToIndex(this.activeLyricIdx, true, ScrollAlign.CENTER)
        } catch {
          // Ignore scroll race while list mounts.
        }
      }, 60)
    }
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

  private async openPlaylist(summary: PlaylistSummary): Promise<void> {
    const token = ++this.playlistReqId
    this.playlistLoading = true
    this.playlistError = ''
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
      this.activePlaylist = detail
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

  private closePlaylist(): void {
    this.playlistReqId++
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 250, 28)
    }, () => {
      this.activePlaylist = null
      this.playlistLoading = false
      this.playlistError = ''
    })
  }

  private async runSearch(keyword?: string): Promise<void> {
    const target = (keyword !== undefined ? keyword : this.query).trim()
    if (!target) return
    this.query = target
    const token = ++this.searchId
    this.searching = true
    this.searchMessage = ''
    this.rememberQuery(target)
    try {
      const songs = await searchSongs(target)
      if (token !== this.searchId) return
      this.results = songs
      this.searchMessage = songs.length > 0 ? '' : '没有找到相关歌曲'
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

  private rememberQuery(term: string): void {
    const next: string[] = [term]
    for (let i = 0; i < this.recentQueries.length && next.length < 8; i++) {
      if (this.recentQueries[i] !== term) {
        next.push(this.recentQueries[i])
      }
    }
    this.recentQueries = next
  }

  private isLiked(songId: number): boolean {
    return this.likedIds.indexOf(songId) >= 0
  }

  private toggleLike(song: Song): void {
    const existingIdx = this.likedIds.indexOf(song.id)
    if (existingIdx >= 0) {
      const nextIds: number[] = []
      const nextSongs: Song[] = []
      for (let i = 0; i < this.likedIds.length; i++) {
        if (this.likedIds[i] !== song.id) nextIds.push(this.likedIds[i])
      }
      for (let i = 0; i < this.likedSongs.length; i++) {
        if (this.likedSongs[i].id !== song.id) nextSongs.push(this.likedSongs[i])
      }
      this.likedIds = nextIds
      this.likedSongs = nextSongs
      this.showBanner('已从我喜欢移除')
    } else {
      this.likedIds = [song.id, ...this.likedIds]
      this.likedSongs = [song, ...this.likedSongs]
      this.heartTrigger++
      this.showBanner('已加入我喜欢')
    }
  }

  private recordRecent(song: Song): void {
    const next: Song[] = [song]
    for (let i = 0; i < this.recentTracks.length && next.length < 40; i++) {
      if (this.recentTracks[i].id !== song.id) {
        next.push(this.recentTracks[i])
      }
    }
    this.recentTracks = next
  }

  private cyclePlayMode(): void {
    if (this.playMode === 'loop') {
      this.playMode = 'repeat'
      this.showBanner('已切换：单曲循环')
    } else if (this.playMode === 'repeat') {
      this.playMode = 'shuffle'
      this.showBanner('已切换：随机播放')
    } else {
      this.playMode = 'loop'
      this.showBanner('已切换：列表循环')
    }
  }

  private playFromList(songs: Song[], startIndex: number, shuffleStart: boolean = false): void {
    if (songs.length === 0) return
    const copy: Song[] = []
    for (let i = 0; i < songs.length; i++) {
      copy.push(songs[i])
    }
    this.queue = copy
    if (shuffleStart) {
      this.playMode = 'shuffle'
      const randomIdx = Math.floor(Math.random() * copy.length)
      this.playAt(randomIdx)
    } else {
      this.playAt(startIndex)
    }
  }

  private nextIndex(step: number): number {
    const count = this.queue.length
    if (count === 0) return -1
    if (count === 1) return 0
    if (this.playMode === 'shuffle') {
      let pick = Math.floor(Math.random() * count)
      if (pick === this.currentIndex) {
        pick = (pick + 1) % count
      }
      return pick
    }
    return (this.currentIndex + step + count) % count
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

  private syncLyricCursor(timeMs: number): void {
    if (!this.lyricsSynced || this.lyricLines.length === 0) return
    const nextIdx = activeLyricIndex(this.lyricLines, timeMs)
    if (nextIdx !== this.activeLyricIdx) {
      this.activeLyricIdx = nextIdx
      if (nextIdx >= 0 && (this.lyricsMode || this.wide)) {
        try {
          this.lyricScroller.scrollToIndex(nextIdx, true, ScrollAlign.CENTER)
        } catch {
          // Ignore if lyric list is not currently mounted.
        }
      }
    }
  }

  private async playAt(index: number): Promise<void> {
    if (index < 0 || index >= this.queue.length) return
    const token = ++this.playId
    const song = this.queue[index]
    this.currentIndex = index
    this.song = song
    this.playing = false
    this.elapsedMs = 0
    this.seekValue = 0
    this.seeking = false
    this.duration = Math.max(song.dt, 1)
    this.lyricLines = []
    this.plainLyric = ''
    this.lyricsSynced = false
    this.lyricsLoading = true
    this.activeLyricIdx = -1
    this.recordRecent(song)
    this.updateCoverTheme(song.al.picUrl)

    // Load lyrics in parallel without blocking playback startup.
    fetchLyrics(song.id).then((parsed) => {
      if (token !== this.playId) return
      this.lyricLines = parsed.lines
      this.plainLyric = parsed.plain
      this.lyricsSynced = parsed.synced
      this.lyricsLoading = false
      this.syncLyricCursor(this.elapsedMs)
    }).catch(() => {
      if (token === this.playId) {
        this.lyricLines = []
        this.plainLyric = '暂无歌词'
        this.lyricsSynced = false
        this.lyricsLoading = false
      }
    })

    const previous = this.player
    this.player = undefined
    const fail = (notice: string = '本曲暂不可播放，试试下一首'): void => {
      if (token !== this.playId) return
      this.playing = false
      this.showBanner(notice)
    }

    try {
      if (previous) await previous.release()
      const url = await songUrl(song.id)
      if (token !== this.playId) return
      if (!url) {
        fail('本曲暂无可播放音源（游客模式限制）')
        return
      }
      const player = await media.createAVPlayer()
      if (token !== this.playId) {
        await player.release()
        return
      }
      this.player = player
      player.on('error', () => {
        fail('播放遇到网络波动，请重试或切歌')
      })
      player.on('timeUpdate', (time: number) => {
        if (token !== this.playId) return
        this.elapsedMs = time
        if (!this.seeking) {
          this.seekValue = time
        }
        this.syncLyricCursor(time)
      })
      player.on('stateChange', (state: media.AVPlayerState) => {
        if (token !== this.playId) return
        const isNowPlaying = state === 'playing'
        if (isNowPlaying !== this.playing) {
          this.playing = isNowPlaying
          this.playTrigger++
        }
        if (state === 'initialized') {
          player.prepare().catch(() => fail())
        }
        if (state === 'prepared') {
          if (player.duration > 0) this.duration = player.duration
          player.play().catch(() => fail())
        }
        if (state === 'completed') {
          if (this.playMode === 'repeat') {
            player.seek(0)
            player.play().catch(() => fail())
          } else {
            const next = this.nextIndex(1)
            if (next >= 0) this.playAt(next)
          }
        }
      })
      player.url = url
    } catch {
      fail()
    }
  }

  private togglePlay(): void {
    const player = this.player
    if (player?.state === 'playing') {
      player.pause().catch(() => this.showBanner('暂停失败'))
    } else if (player?.state === 'paused' || player?.state === 'completed') {
      player.play().catch(() => this.showBanner('继续播放失败'))
    } else if (this.currentIndex >= 0) {
      this.playAt(this.currentIndex)
    }
  }

  private seekTo(ms: number): void {
    const clamped = Math.max(0, Math.min(Math.floor(ms), Math.max(this.duration, 1)))
    this.elapsedMs = clamped
    this.seekValue = clamped
    this.syncLyricCursor(clamped)
    if (this.player && (this.player.state === 'playing' || this.player.state === 'paused' || this.player.state === 'prepared' || this.player.state === 'completed')) {
      this.player.seek(clamped)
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

  private tabPillOffset(): number {
    const innerWidth = Math.max(0, this.dockWidth - 12)
    return (innerWidth / 3) * this.activeTab
  }

  private bottomListPadding(): number {
    const miniHeight = !this.wide && this.song !== null ? 74 : 0
    return this.safeBottom + 86 + miniHeight
  }

  @Builder
  trackRow(song: Song, index: number, list: Song[], showIndex: boolean) {
    Row({ space: 12 }) {
      if (showIndex) {
        if (this.song?.id === song.id) {
          Column() {
            SymbolGlyph($r('sys.symbol.waveform'))
              .fontSize(17)
              .fontColor([this.palette.accent])
          }
          .width(24)
          .alignItems(HorizontalAlign.Center)
        } else {
          Text(String(index + 1))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor('#8A8694')
            .width(24)
            .textAlign(TextAlign.Center)
        }
      }

      Stack({ alignContent: Alignment.Center }) {
        Image(mediaUrl(song.al.picUrl, 160))
          .width(50)
          .height(50)
          .borderRadius(10)
          .objectFit(ImageFit.Cover)
          .backgroundColor('#221E28')
        if (!showIndex && this.song?.id === song.id) {
          Column() {
            SymbolGlyph($r('sys.symbol.waveform'))
              .fontSize(20)
              .fontColor([this.palette.accent])
          }
          .width(50)
          .height(50)
          .borderRadius(10)
          .backgroundColor('#7A000000')
          .justifyContent(FlexAlign.Center)
        }
      }

      Column({ space: 4 }) {
        Text(song.name)
          .fontSize(15)
          .fontWeight(this.song?.id === song.id ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.song?.id === song.id ? this.palette.accent : '#F7F5FA')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(song.al.name ? `${artistText(song)} · ${song.al.name}` : artistText(song))
          .fontSize(12)
          .fontColor('#9B95A6')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (song.dt > 0) {
        Text(formatTime(song.dt))
          .fontSize(12)
          .fontColor('#7D7888')
      }

      Column() {
        SymbolGlyph(this.isLiked(song.id) ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
          .fontSize(19)
          .fontColor([this.isLiked(song.id) ? this.palette.accent : '#7A7586'])
      }
      .width(34)
      .height(34)
      .justifyContent(FlexAlign.Center)
      .borderRadius(17)
      .onClick(() => {
        this.toggleLike(song)
      })
    }
    .width('100%')
    .padding({ left: 10, right: 8, top: 7, bottom: 7 })
    .borderRadius(14)
    .backgroundColor(this.song?.id === song.id ? '#1AFFFFFF' : Color.Transparent)
    .onClick(() => {
      this.playFromList(list, index, false)
    })
  }

  @Builder
  playlistShelf(title: string, items: PlaylistSummary[]) {
    Column({ space: 12 }) {
      Text(title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
        .width('100%')
        .padding({ left: 16, right: 16 })

      Scroll() {
        Row({ space: 14 }) {
          ForEach(items, (item: PlaylistSummary) => {
            Column({ space: 8 }) {
              Stack({ alignContent: Alignment.TopEnd }) {
                Image(item.cover)
                  .width(146)
                  .height(146)
                  .borderRadius(16)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor('#211D27')
                  .shadow({ radius: 18, color: '#45000000', offsetY: 8 })

                if (item.playCount > 0) {
                  Row({ space: 3 }) {
                    SymbolGlyph($r('sys.symbol.play_fill'))
                      .fontSize(9)
                      .fontColor(['#FFFFFF'])
                    Text(formatPlayCount(item.playCount))
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                  }
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .margin({ top: 8, right: 8 })
                  .borderRadius(12)
                  .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THIN, { colorMode: ThemeColorMode.DARK })
                  .border({ width: 0.6, color: '#33FFFFFF' })
                }
              }

              Text(item.name)
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor('#F1EEF6')
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .lineHeight(18)
                .width(146)
            }
            .alignItems(HorizontalAlign.Start)
            .onClick(() => {
              this.openPlaylist(item)
            })
          }, (item: PlaylistSummary) => String(item.id))
        }
        .padding({ left: 16, right: 16 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
  }

  @Builder
  homeTab() {
    Scroll() {
      Column({ space: 22 }) {
        // Header: Greeting + brand badge
        Row({ space: 12 }) {
          Image($r('app.media.icon'))
            .width(34)
            .height(34)
            .borderRadius(10)
          Column({ space: 2 }) {
            Text(this.greetingText())
              .fontSize(26)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
            Text('油条音乐 · 发现好声音')
              .fontSize(12)
              .fontColor('#A8A2B3')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Column() {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(19)
              .fontColor(['#FFFFFF'])
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .justifyContent(FlexAlign.Center)
          .attributeModifier(new LiquidGlassModifier('#44262030', this.palette.lightColor, '#2EFFFFFF', 24, true, true))
          .onClick(() => {
            this.switchTab(1)
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.safeTop + 12 })

        // Spotify-style filter pills
        Scroll() {
          Row({ space: 8 }) {
            ForEach(HOME_FILTERS, (label: string, idx: number) => {
              Text(label)
                .fontSize(13)
                .fontWeight(this.homeFilter === idx ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.homeFilter === idx ? '#141018' : '#ECE8F3')
                .padding({ left: 15, right: 15, top: 8, bottom: 8 })
                .borderRadius(20)
                .backgroundColor(this.homeFilter === idx ? this.palette.accent : '#22FFFFFF')
                .border({ width: 0.7, color: this.homeFilter === idx ? Color.Transparent : '#26FFFFFF' })
                .onClick(() => {
                  this.getUIContext().animateTo({ curve: curves.interpolatingSpring(0, 1, 260, 26) }, () => {
                    this.homeFilter = idx
                  })
                })
            }, (label: string) => label)
          }
          .padding({ left: 16, right: 16 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)

        if (this.homeLoading) {
          Column({ space: 12 }) {
            LoadingProgress()
              .width(36)
              .height(36)
              .color(this.palette.accent)
            Text('正在加载精选歌单与榜单…')
              .fontSize(13)
              .fontColor('#A8A2B3')
          }
          .width('100%')
          .padding({ top: 48, bottom: 48 })
        } else if (this.homeError) {
          Column({ space: 14 }) {
            Text(this.homeError)
              .fontSize(14)
              .fontColor('#D4CEDE')
            Button('重新加载')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor('#141018')
              .backgroundColor(this.palette.accent)
              .borderRadius(20)
              .padding({ left: 22, right: 22, top: 8, bottom: 8 })
              .onClick(() => {
                this.loadHome()
              })
          }
          .width('100%')
          .padding({ top: 48, bottom: 48 })
        } else {
          // Spotify-style 2-column quick picks grid
          if (this.homeFilter === 0 && this.quickPicks().length > 0) {
            Grid() {
              ForEach(this.quickPicks(), (item: PlaylistSummary) => {
                GridItem() {
                  Row({ space: 10 }) {
                    Image(item.cover)
                      .width(56)
                      .height(56)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor('#231F2B')
                    Text(item.name)
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#F5F2FA')
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                      .padding({ right: 8 })
                  }
                  .width('100%')
                  .height(56)
                  .borderRadius(12)
                  .clip(true)
                  .backgroundColor('#21FFFFFF')
                  .border({ width: 0.7, color: '#22FFFFFF' })
                  .onClick(() => {
                    this.openPlaylist(item)
                  })
                }
              }, (item: PlaylistSummary) => 'qp-' + item.id)
            }
            .columnsTemplate('1fr 1fr')
            .columnsGap(10)
            .rowsGap(10)
            .width('100%')
            .height(Math.ceil(this.quickPicks().length / 2) * 66)
            .padding({ left: 16, right: 16 })
          }

          if ((this.homeFilter === 0 || this.homeFilter === 1) && this.recommendedPlaylists.length > 0) {
            this.playlistShelf('精选推荐歌单', this.recommendedPlaylists)
          }

          if ((this.homeFilter === 0 || this.homeFilter === 2) && this.topCharts.length > 0) {
            this.playlistShelf('官方热门榜单', this.topCharts)
          }

          if ((this.homeFilter === 0 || this.homeFilter === 3) && this.newSongs.length > 0) {
            Column({ space: 10 }) {
              Row() {
                Text('今日新歌速递')
                  .fontSize(20)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .layoutWeight(1)
                Text('播放全部')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette.accent)
                  .onClick(() => {
                    this.playFromList(this.newSongs, 0, false)
                  })
              }
              .width('100%')
              .padding({ left: 16, right: 16 })

              Column({ space: 2 }) {
                ForEach(this.newSongs, (song: Song, idx: number) => {
                  this.trackRow(song, idx, this.newSongs, false)
                }, (song: Song) => 'new-' + song.id)
              }
              .padding({ left: 8, right: 8 })
            }
            .width('100%')
          }
        }
      }
      .padding({ bottom: this.bottomListPadding() })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  playlistDetailView(detail: PlaylistDetail) {
    Scroll() {
      Column({ space: 16 }) {
        // Top navigation bar
        Row({ space: 12 }) {
          Column() {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(22)
              .fontColor(['#FFFFFF'])
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .justifyContent(FlexAlign.Center)
          .attributeModifier(new LiquidGlassModifier('#4A1C1924', this.palette.lightColor, '#30FFFFFF', 26, true, true))
          .onClick(() => {
            this.closePlaylist()
          })

          Text(detail.name)
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.safeTop + 10 })

        // Cover art & metadata hero
        Column({ space: 12 }) {
          Image(detail.cover)
            .width(196)
            .height(196)
            .borderRadius(18)
            .objectFit(ImageFit.Cover)
            .backgroundColor('#221E2A')
            .shadow({ radius: 32, color: '#80000000', offsetY: 14 })

          Text(detail.name)
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
            .maxLines(2)
            .padding({ left: 20, right: 20 })

          if (detail.description) {
            Text(detail.description)
              .fontSize(13)
              .fontColor('#B0AAB9')
              .textAlign(TextAlign.Center)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({ left: 24, right: 24 })
          }

          Row({ space: 12 }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(16)
                .fontColor(['#141018'])
              Text('播放全部')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor('#141018')
            }
            .height(42)
            .padding({ left: 22, right: 22 })
            .borderRadius(21)
            .backgroundColor(this.palette.accent)
            .shadow({ radius: 18, color: this.palette.lightColor, offsetY: 6 })
            .onClick(() => {
              this.playFromList(detail.tracks, 0, false)
            })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.shuffle'))
                .fontSize(16)
                .fontColor(['#FFFFFF'])
              Text('随机播放')
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
            }
            .height(42)
            .padding({ left: 20, right: 20 })
            .borderRadius(21)
            .attributeModifier(new LiquidGlassModifier('#4A231E2C', this.palette.lightColor, '#30FFFFFF', 24, true, true))
            .onClick(() => {
              this.playFromList(detail.tracks, 0, true)
            })
          }
          .padding({ top: 4 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)

        if (this.playlistLoading) {
          Column({ space: 10 }) {
            LoadingProgress().width(32).height(32).color(this.palette.accent)
            Text('正在加载歌单曲目…').fontSize(13).fontColor('#A8A2B3')
          }
          .width('100%')
          .padding({ top: 32, bottom: 32 })
        } else if (this.playlistError) {
          Text(this.playlistError)
            .fontSize(14)
            .fontColor('#C8C2D2')
            .padding({ top: 32 })
        } else {
          Column({ space: 2 }) {
            ForEach(detail.tracks, (song: Song, idx: number) => {
              this.trackRow(song, idx, detail.tracks, true)
            }, (song: Song) => 'pl-' + detail.id + '-' + song.id)
          }
          .padding({ left: 8, right: 8 })
        }
      }
      .padding({ bottom: this.bottomListPadding() })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  searchTab() {
    Column({ space: 14 }) {
      Text('搜索')
        .fontSize(28)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
        .width('100%')
        .padding({ left: 16, right: 16, top: this.safeTop + 12 })

      // Custom dark glass Spotify-inspired search pill
      Row() {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(19)
            .fontColor(['#C4BED0'])

          TextInput({ placeholder: '想听什么歌曲、艺人或专辑？', text: this.query })
            .layoutWeight(1)
            .fontSize(15)
            .fontColor('#FFFFFF')
            .placeholderColor('#8A8497')
            .caretColor(this.palette.accent)
            .backgroundColor(Color.Transparent)
            .enterKeyType(EnterKeyType.Search)
            .onChange((val: string) => {
              this.query = val
              if (!val.trim()) {
                this.results = []
                this.searchMessage = ''
              }
            })
            .onSubmit(() => {
              this.runSearch()
            })

          if (this.query.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(19)
              .fontColor(['#8E889C'])
              .onClick(() => {
                this.query = ''
                this.results = []
                this.searchMessage = ''
              })
          }

          Text('搜索')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor('#141018')
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .borderRadius(16)
            .backgroundColor(this.palette.accent)
            .onClick(() => {
              this.runSearch()
            })
        }
        .width('100%')
        .height(50)
        .padding({ left: 14, right: 8 })
        .borderRadius(25)
        .attributeModifier(new LiquidGlassModifier('#4F241F2D', this.palette.lightColor, '#2EFFFFFF', 26, true, true))
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      if (this.searching) {
        Column({ space: 12 }) {
          LoadingProgress().width(34).height(34).color(this.palette.accent)
          Text('正在搜索曲库…').fontSize(13).fontColor('#A8A2B3')
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.results.length > 0) {
        List({ space: 2 }) {
          ForEach(this.results, (song: Song, idx: number) => {
            ListItem() {
              this.trackRow(song, idx, this.results, false)
            }
          }, (song: Song) => 'sr-' + song.id)
        }
        .layoutWeight(1)
        .padding({ left: 8, right: 8, bottom: this.bottomListPadding() })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      } else {
        Scroll() {
          Column({ space: 20 }) {
            if (this.searchMessage) {
              Text(this.searchMessage)
                .fontSize(14)
                .fontColor('#D4CEDE')
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 12 })
            }

            // Recent search chips
            if (this.recentQueries.length > 0) {
              Column({ space: 10 }) {
                Text('大家在搜 / 最近搜索')
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .width('100%')
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.recentQueries, (term: string) => {
                    Text(term)
                      .fontSize(13)
                      .fontColor('#ECE8F3')
                      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                      .margin({ right: 8, bottom: 8 })
                      .borderRadius(18)
                      .backgroundColor('#1EFFFFFF')
                      .border({ width: 0.7, color: '#24FFFFFF' })
                      .onClick(() => {
                        this.runSearch(term)
                      })
                  }, (term: string) => 'rq-' + term)
                }
              }
              .width('100%')
              .padding({ left: 16, right: 16 })
            }

            // Spotify-style Browse All colorful category tiles
            Column({ space: 12 }) {
              Text('浏览全部风格')
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .width('100%')
                .padding({ left: 16, right: 16 })

              Grid() {
                ForEach(BROWSE_CATEGORIES, (cat: BrowseCategory) => {
                  GridItem() {
                    Stack({ alignContent: Alignment.BottomEnd }) {
                      SymbolGlyph($r('sys.symbol.opticaldisc'))
                        .fontSize(54)
                        .fontColor(['#2CFFFFFF'])
                        .rotate({ angle: 18 })
                        .translate({ x: 8, y: 8 })

                      Column({ space: 4 }) {
                        Text(cat.title)
                          .fontSize(17)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                        Text(cat.subtitle)
                          .fontSize(11)
                          .fontColor('#DCE5F5')
                          .maxLines(1)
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
                    .border({ width: 0.7, color: '#2AFFFFFF' })
                    .shadow({ radius: 14, color: '#45000000', offsetY: 6 })
                    .onClick(() => {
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
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  libraryTab() {
    Column({ space: 14 }) {
      Row() {
        Text('音乐库')
          .fontSize(28)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .layoutWeight(1)

        if (this.librarySegment === 2 && this.likedSongs.length > 0) {
          Text('播放红心')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.accent)
            .onClick(() => {
              this.playFromList(this.likedSongs, 0, false)
            })
        } else if (this.librarySegment === 1 && this.recentTracks.length > 0) {
          Text('播放最近')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette.accent)
            .onClick(() => {
              this.playFromList(this.recentTracks, 0, false)
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: this.safeTop + 12 })

      Row({ space: 8 }) {
        ForEach(
          [`播放队列 (${this.queue.length})`, `最近播放 (${this.recentTracks.length})`, `我喜欢 (${this.likedSongs.length})`],
          (label: string, idx: number) => {
            Text(label)
              .fontSize(13)
              .fontWeight(this.librarySegment === idx ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.librarySegment === idx ? '#141018' : '#ECE8F3')
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(20)
              .backgroundColor(this.librarySegment === idx ? this.palette.accent : '#20FFFFFF')
              .onClick(() => {
                this.getUIContext().animateTo({ curve: curves.interpolatingSpring(0, 1, 260, 26) }, () => {
                  this.librarySegment = idx
                })
              })
          },
          (label: string, idx: number) => 'seg-' + idx
        )
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      if (this.librarySegment === 0) {
        if (this.queue.length === 0) {
          this.emptyHint('播放队列为空', '去首页或搜索页点一首歌开始听吧')
        } else {
          List({ space: 2 }) {
            ForEach(this.queue, (song: Song, idx: number) => {
              ListItem() {
                this.trackRow(song, idx, this.queue, true)
              }
            }, (song: Song, idx: number) => 'q-' + idx + '-' + song.id)
          }
          .layoutWeight(1)
          .padding({ left: 8, right: 8, bottom: this.bottomListPadding() })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      } else if (this.librarySegment === 1) {
        if (this.recentTracks.length === 0) {
          this.emptyHint('还没有播放记录', '你听过的歌会自动出现在这里')
        } else {
          List({ space: 2 }) {
            ForEach(this.recentTracks, (song: Song, idx: number) => {
              ListItem() {
                this.trackRow(song, idx, this.recentTracks, false)
              }
            }, (song: Song) => 'rec-' + song.id)
          }
          .layoutWeight(1)
          .padding({ left: 8, right: 8, bottom: this.bottomListPadding() })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      } else {
        if (this.likedSongs.length === 0) {
          this.emptyHint('还没有喜欢的歌曲', '点击歌曲右侧的爱心即可收藏到本机列表')
        } else {
          List({ space: 2 }) {
            ForEach(this.likedSongs, (song: Song, idx: number) => {
              ListItem() {
                this.trackRow(song, idx, this.likedSongs, false)
              }
            }, (song: Song) => 'like-' + song.id)
          }
          .layoutWeight(1)
          .padding({ left: 8, right: 8, bottom: this.bottomListPadding() })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  emptyHint(title: string, subtitle: string) {
    Column({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.music_note_list'))
        .fontSize(42)
        .fontColor(['#55FFFFFF'])
      Text(title)
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor('#EAE6F2')
      Text(subtitle)
        .fontSize(13)
        .fontColor('#9A94A6')
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .padding({ bottom: 120 })
  }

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
            .backgroundColor('#25202E')
            .geometryTransition('player-cover')
            .shadow({ radius: 10, color: '#55000000', offsetY: 3 })

          Column({ space: 2 }) {
            Text(this.song.name)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(artistText(this.song))
              .fontSize(12)
              .fontColor('#CBC5D6')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column() {
            SymbolGlyph(this.isLiked(this.song.id) ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
              .fontSize(21)
              .fontColor([this.isLiked(this.song.id) ? this.palette.accent : '#E4E0EC'])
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
              .fontColor(['#FFFFFF'])
              .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.playTrigger)
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .backgroundColor('#24FFFFFF')
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.togglePlay()
          })

          Column() {
            SymbolGlyph($r('sys.symbol.forward_end_fill'))
              .fontSize(19)
              .fontColor(['#E4E0EC'])
          }
          .width(34)
          .height(34)
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            const next = this.nextIndex(1)
            if (next >= 0) this.playAt(next)
          })
        }
        .width('100%')
        .height(62)
        .padding({ left: 10, right: 10 })
        .onClick(() => {
          this.setExpanded(true)
        })

        // Hairline dynamic progress indicator along bottom edge
        Row() {
          Row()
            .width(`${Math.round(this.progressRatio() * 1000) / 10}%`)
            .height(2.5)
            .borderRadius(2)
            .backgroundColor(this.palette.accent)
        }
        .width('100%')
        .height(2.5)
        .backgroundColor('#1EFFFFFF')
        .padding({ left: 14, right: 14 })
      }
      .width('100%')
      .height(62)
      .borderRadius(20)
      .clip(true)
      .attributeModifier(new LiquidGlassModifier(this.palette.glassTint, this.palette.lightColor, '#3EFFFFFF', 40, true, true))
      .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 20 })))
    }
  }

  @Builder
  floatingGlassDock() {
    Stack({ alignContent: Alignment.Start }) {
      // Elastic spring sliding liquid-glass selection capsule
      Row()
        .width(`${100 / TABS.length}%`)
        .height(50)
        .borderRadius(25)
        .backgroundColor('#28FFFFFF')
        .border({ width: 0.8, color: '#38FFFFFF' })
        .shadow({ radius: 14, color: this.palette.lightColor, offsetY: 2 })
        .translate({ x: this.tabPillOffset() })

      Row() {
        ForEach(TABS, (tab: TabItem) => {
          Column({ space: 3 }) {
            SymbolGlyph(this.activeTab === tab.index ? tab.activeIcon : tab.icon)
              .fontSize(21)
              .fontColor([this.activeTab === tab.index ? this.palette.accent : '#CFC9DA'])
              .symbolEffect(
                new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
                this.activeTab === tab.index ? this.tabPulse : -1
              )
            Text(tab.label)
              .fontSize(10)
              .fontWeight(this.activeTab === tab.index ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.activeTab === tab.index ? '#FFFFFF' : '#B5AFC1')
          }
          .layoutWeight(1)
          .height(50)
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            this.switchTab(tab.index)
          })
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
    .attributeModifier(new LiquidGlassModifier(this.palette.dockTint, this.palette.lightColor, '#3CFFFFFF', 44, true, true))
    .onAreaChange((_: Area, area: Area) => {
      const measured = Number(area.width)
      if (measured > 0) this.dockWidth = measured
    })
  }

  @Builder
  nowPlayingStage(isSplitPane: boolean) {
    Stack({ alignContent: Alignment.Bottom }) {
      // Cover-tinted atmospheric backdrop (never blurs lyric text!)
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 170,
          colors: [[this.palette.glowTop, 0], [this.palette.glowMid, 0.48], ['#0A090E', 1]]
        })

      if (this.song) {
        Image(mediaUrl(this.song.al.picUrl, 240))
          .width('100%')
          .height('60%')
          .objectFit(ImageFit.Cover)
          .opacity(0.24)
          .blur(64)
          .position({ x: 0, y: 0 })
      }

      Column({ space: 14 }) {
        // Top bar: collapse + liquid glass mode switcher + queue
        Row() {
          if (!isSplitPane) {
            Column() {
              SymbolGlyph($r('sys.symbol.chevron_down'))
                .fontSize(22)
                .fontColor(['#FFFFFF'])
            }
            .width(38)
            .height(38)
            .borderRadius(19)
            .justifyContent(FlexAlign.Center)
            .attributeModifier(new LiquidGlassModifier('#421E1A28', this.palette.lightColor, '#30FFFFFF', 24, true, true))
            .onClick(() => {
              this.setExpanded(false)
            })
          } else {
            Row().width(38).height(38)
          }

          Blank()

          // Segmented liquid-glass toggle: 封面 / 歌词
          Row({ space: 4 }) {
            Text('封面')
              .fontSize(13)
              .fontWeight(!this.lyricsMode ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(!this.lyricsMode ? '#141018' : '#E7E3EF')
              .padding({ left: 16, right: 16, top: 6, bottom: 6 })
              .borderRadius(16)
              .backgroundColor(!this.lyricsMode ? '#FFFFFF' : Color.Transparent)
              .onClick(() => {
                this.setLyricsMode(false)
              })

            Text('歌词')
              .fontSize(13)
              .fontWeight(this.lyricsMode ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.lyricsMode ? '#141018' : '#E7E3EF')
              .padding({ left: 16, right: 16, top: 6, bottom: 6 })
              .borderRadius(16)
              .backgroundColor(this.lyricsMode ? '#FFFFFF' : Color.Transparent)
              .onClick(() => {
                this.setLyricsMode(true)
              })
          }
          .padding(4)
          .borderRadius(20)
          .attributeModifier(new LiquidGlassModifier('#451F1A28', this.palette.lightColor, '#32FFFFFF', 28, true, true))

          Blank()

          Column() {
            SymbolGlyph($r('sys.symbol.list_bullet'))
              .fontSize(20)
              .fontColor(['#FFFFFF'])
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .justifyContent(FlexAlign.Center)
          .attributeModifier(new LiquidGlassModifier('#421E1A28', this.palette.lightColor, '#30FFFFFF', 24, true, true))
          .onClick(() => {
            this.openQueueSheet()
          })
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
          if (!this.lyricsMode) {
            // Cover Stage
            Column({ space: 18 }) {
              Column() {
                Image(mediaUrl(this.song.al.picUrl, 640))
                  .width(isSplitPane ? 260 : 300)
                  .height(isSplitPane ? 260 : 300)
                  .borderRadius(24)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor('#221D2A')
                  .geometryTransition('player-cover')
                  .scale({ x: this.playing ? 1 : 0.91, y: this.playing ? 1 : 0.91 })
                  .animation({ curve: curves.interpolatingSpring(0, 1, 180, 22) })
                  .shadow({ radius: 42, color: '#90000000', offsetY: 18 })
                  .onClick(() => {
                    this.setLyricsMode(true)
                  })
              }
              .layoutWeight(1)
              .justifyContent(FlexAlign.Center)

              // Song title + artist + heart
              Row({ space: 12 }) {
                Column({ space: 4 }) {
                  Text(this.song.name)
                    .fontSize(23)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.song.al.name ? `${artistText(this.song)} · ${this.song.al.name}` : artistText(this.song))
                    .fontSize(14)
                    .fontColor('#CBC5D6')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Column() {
                  SymbolGlyph(this.isLiked(this.song.id) ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                    .fontSize(25)
                    .fontColor([this.isLiked(this.song.id) ? this.palette.accent : '#ECE8F3'])
                    .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.heartTrigger)
                }
                .width(44)
                .height(44)
                .borderRadius(22)
                .justifyContent(FlexAlign.Center)
                .attributeModifier(new LiquidGlassModifier('#38221D2B', this.palette.lightColor, '#2AFFFFFF', 22, true, true))
                .onClick(() => {
                  if (this.song) this.toggleLike(this.song)
                })
              }
              .width('100%')
              .padding({ left: 24, right: 24 })

              // Live synchronized lyric preview capsule
              Column() {
                Column({ space: 3 }) {
                  Text(this.currentLyricPreview())
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#F6F3FB')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (this.currentLyricTranslation()) {
                    Text(this.currentLyricTranslation())
                      .fontSize(12)
                      .fontColor(this.palette.accent)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                .borderRadius(16)
                .alignItems(HorizontalAlign.Start)
                .attributeModifier(new LiquidGlassModifier('#3D201B29', this.palette.lightColor, '#28FFFFFF', 24, true, true))
                .onClick(() => {
                  this.setLyricsMode(true)
                })
              }
              .width('100%')
              .padding({ left: 24, right: 24 })
            }
            .layoutWeight(1)
            .width('100%')
          } else {
            // Synchronized Lyrics Stage (crisp legible typography, tap-to-seek)
            Column({ space: 12 }) {
              Row({ space: 12 }) {
                Image(mediaUrl(this.song.al.picUrl, 160))
                  .width(44)
                  .height(44)
                  .borderRadius(10)
                  .objectFit(ImageFit.Cover)
                  .geometryTransition('player-cover')
                Column({ space: 2 }) {
                  Text(this.song.name)
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(artistText(this.song))
                    .fontSize(12)
                    .fontColor('#CBC5D6')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 24, right: 24 })

              if (this.lyricsLoading) {
                Column({ space: 10 }) {
                  LoadingProgress().width(32).height(32).color(this.palette.accent)
                  Text('正在同步歌词…').fontSize(14).fontColor('#CFC9DA')
                }
                .layoutWeight(1)
                .width('100%')
                .justifyContent(FlexAlign.Center)
              } else if (this.lyricsSynced && this.lyricLines.length > 0) {
                List({ space: 20, scroller: this.lyricScroller }) {
                  ForEach(this.lyricLines, (line: LyricLine, idx: number) => {
                    ListItem() {
                      Column({ space: 6 }) {
                        Text(line.text)
                          .fontSize(idx === this.activeLyricIdx ? 24 : 18)
                          .fontWeight(idx === this.activeLyricIdx ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(idx === this.activeLyricIdx ? '#FFFFFF' : '#78FFFFFF')
                          .lineHeight(idx === this.activeLyricIdx ? 33 : 26)
                          .width('100%')
                          .animation({ duration: 240, curve: Curve.EaseOut })
                        if (line.translation) {
                          Text(line.translation)
                            .fontSize(idx === this.activeLyricIdx ? 15 : 13)
                            .fontColor(idx === this.activeLyricIdx ? this.palette.accent : '#58FFFFFF')
                            .lineHeight(22)
                            .width('100%')
                            .animation({ duration: 240, curve: Curve.EaseOut })
                        }
                      }
                      .width('100%')
                      .padding({ left: 24, right: 24, top: 4, bottom: 4 })
                      .alignItems(HorizontalAlign.Start)
                      .onClick(() => {
                        this.seekTo(line.timeMs)
                      })
                    }
                  }, (line: LyricLine, idx: number) => 'ly-' + idx + '-' + line.timeMs)
                }
                .layoutWeight(1)
                .width('100%')
                .scrollBar(BarState.Off)
                .edgeEffect(EdgeEffect.Spring)
                .contentStartOffset(72)
                .contentEndOffset(110)
              } else {
                Scroll() {
                  Text(this.plainLyric || '暂无歌词')
                    .fontSize(18)
                    .fontColor('#EAE6F2')
                    .lineHeight(34)
                    .width('100%')
                    .padding({ left: 24, right: 24, top: 24, bottom: 48 })
                }
                .layoutWeight(1)
                .width('100%')
                .scrollBar(BarState.Off)
              }
            }
            .layoutWeight(1)
            .width('100%')
          }

          // Progress slider & timestamps
          Column({ space: 4 }) {
            Slider({
              value: this.seeking ? this.seekValue : this.elapsedMs,
              min: 0,
              max: Math.max(this.duration, 1),
              style: SliderStyle.OutSet
            })
              .trackColor('#30FFFFFF')
              .selectedColor(this.palette.accent)
              .blockColor('#FFFFFF')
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
              Text(formatTime(this.seeking ? this.seekValue : this.elapsedMs))
                .fontSize(11)
                .fontColor('#B8B2C4')
              Blank()
              Text(formatTime(this.duration))
                .fontSize(11)
                .fontColor('#B8B2C4')
            }
            .width('100%')
            .padding({ left: 6, right: 6 })
          }
          .width('100%')
          .padding({ left: 20, right: 20 })

          // Transport controls row
          Row() {
            Column() {
              SymbolGlyph(
                this.playMode === 'repeat'
                  ? $r('sys.symbol.repeat_1')
                  : this.playMode === 'shuffle'
                    ? $r('sys.symbol.shuffle')
                    : $r('sys.symbol.repeat')
              )
                .fontSize(22)
                .fontColor([this.playMode === 'loop' ? '#C4BED0' : this.palette.accent])
            }
            .width(44)
            .height(44)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.cyclePlayMode()
            })

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.backward_end_fill'))
                .fontSize(29)
                .fontColor(['#FFFFFF'])
            }
            .width(52)
            .height(52)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              const prev = this.nextIndex(-1)
              if (prev >= 0) this.playAt(prev)
            })

            Blank()

            Column() {
              SymbolGlyph(this.playing ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                .fontSize(30)
                .fontColor(['#141018'])
                .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.playTrigger)
            }
            .width(68)
            .height(68)
            .borderRadius(34)
            .backgroundColor('#FFFFFF')
            .shadow({ radius: 24, color: this.palette.lightColor, offsetY: 8 })
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.togglePlay()
            })

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.forward_end_fill'))
                .fontSize(29)
                .fontColor(['#FFFFFF'])
            }
            .width(52)
            .height(52)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              const next = this.nextIndex(1)
              if (next >= 0) this.playAt(next)
            })

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.lyrics_square'))
                .fontSize(22)
                .fontColor([this.lyricsMode ? this.palette.accent : '#C4BED0'])
            }
            .width(44)
            .height(44)
            .justifyContent(FlexAlign.Center)
            .onClick(() => {
              this.setLyricsMode(!this.lyricsMode)
            })
          }
          .width('100%')
          .padding({ left: 24, right: 24, bottom: isSplitPane ? 24 : this.safeBottom + 18 })
        } else {
          Column({ space: 12 }) {
            SymbolGlyph($r('sys.symbol.opticaldisc'))
              .fontSize(52)
              .fontColor(['#45FFFFFF'])
            Text('选择一首喜欢的歌')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor('#EAE6F2')
            Text('播放后会随封面自动提取液态玻璃配色')
              .fontSize(13)
              .fontColor('#A39DB0')
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        }
      }
      .width('100%')
      .height('100%')

      // Liquid-glass queue sheet drawer
      if (this.queueSheetOpen) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#75000000')
          .onClick(() => {
            this.closeQueueSheet()
          })

        Column({ space: 12 }) {
          Row() {
            Text(`播放队列 · ${this.queue.length} 首`)
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .layoutWeight(1)
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(20)
              .fontColor(['#D8D2E2'])
              .onClick(() => {
                this.closeQueueSheet()
              })
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 16 })

          List({ space: 2 }) {
            ForEach(this.queue, (song: Song, idx: number) => {
              ListItem() {
                this.trackRow(song, idx, this.queue, true)
              }
            }, (song: Song, idx: number) => 'drawer-' + idx + '-' + song.id)
          }
          .layoutWeight(1)
          .padding({ left: 8, right: 8, bottom: this.safeBottom + 12 })
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .height('62%')
        .borderRadius({ topLeft: 28, topRight: 28 })
        .clip(true)
        .attributeModifier(new LiquidGlassModifier(this.palette.dockTint, this.palette.lightColor, '#3EFFFFFF', 46, false, false))
        .transition(TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY))
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  mainBrowser() {
    Stack({ alignContent: Alignment.Bottom }) {
      // Dynamic ambient top glow matching cover art
      Column()
        .width('100%')
        .height(340)
        .linearGradient({
          angle: 180,
          colors: [[this.palette.glowTop, 0], [this.palette.glowMid, 0.45], ['#000B0A0E', 1]]
        })
        .position({ x: 0, y: 0 })

      // Active content tab or playlist detail
      Column() {
        if (this.activeTab === 0 && this.activePlaylist !== null) {
          this.playlistDetailView(this.activePlaylist)
        } else if (this.activeTab === 0) {
          this.homeTab()
        } else if (this.activeTab === 1) {
          this.searchTab()
        } else {
          this.libraryTab()
        }
      }
      .width('100%')
      .height('100%')

      // Floating liquid-glass chrome stack (Mini-Player + Navigation Dock)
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
          .border({ width: { left: 0.8 }, color: '#20FFFFFF' })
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

      // Floating glass feedback toast
      if (this.statusBanner) {
        Text(this.statusBanner)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .padding({ left: 16, right: 16, top: 9, bottom: 9 })
          .borderRadius(20)
          .margin({ top: this.safeTop + 10 })
          .attributeModifier(new LiquidGlassModifier('#7A1A1522', this.palette.lightColor, '#3CFFFFFF', 30, false, true))
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -12 })))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#0B0A0E')
    .onAreaChange((_: Area, area: Area) => {
      this.wide = Number(area.width) >= 720
    })
  }
}
