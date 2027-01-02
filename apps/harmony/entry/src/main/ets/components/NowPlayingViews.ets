import { ColorMetrics, curves } from '@kit.ArkUI'
import {
  Artist,
  artistText,
  AudioQuality,
  findFmChannel,
  FM_CHANNELS,
  FmChannelOption,
  formatTime,
  LyricLine,
  LyricSourcePref,
  LyricWord,
  mediaUrl,
  qualityLabel,
  Song
} from '../Catalog'
import { DARK_THEME_COLORS, ThemeColors } from '../ThemeTokens'
import { PlayMode, SongListDataSource } from '../UiModels'
import { ExplicitBadgeView, TrackRowView } from './TrackComponents'

function clampUnit(value: number): number {
  if (value <= 0) return 0
  if (value >= 1) return 1
  return value
}

function computeWordProgress(smoothElapsedMs: number, word: LyricWord): number {
  const dur = Math.max(word.endMs - word.startMs, 140)
  return clampUnit((smoothElapsedMs - word.startMs) / dur)
}

interface InterludeWindow {
  startMs: number
  endMs: number
}

function postInterludeWindow(line: LyricLine, nextLineTimeMs: number): InterludeWindow | null {
  if (nextLineTimeMs <= line.timeMs) return null
  const hasRealEnd = line.words.length > 0 || (line.endMs > line.timeMs && line.endMs < nextLineTimeMs - 300)
  let singEndMs: number
  if (hasRealEnd) {
    const lastWordEnd = line.words.length > 0 ? line.words[line.words.length - 1].endMs : line.endMs
    singEndMs = Math.max(line.endMs, lastWordEnd)
  } else {
    singEndMs = line.timeMs + Math.min(5200, Math.max(2200, line.text.length * 250))
  }
  const gapMs = nextLineTimeMs - singEndMs
  if (gapMs < 3000) return null
  const startMs = singEndMs + 200
  const endMs = nextLineTimeMs - 380
  if (endMs - startMs < 1200) return null
  return { startMs: startMs, endMs: endMs }
}

@Component
struct InterludeDotsView {
  @Prop progress: number = -1
  @Prop isLandscapePhone: boolean = false
  @Prop right: boolean = false
  @Prop accent: string = '#FF9EAE'
  @Prop dotColor: string = '#FFFFFF'
  @Prop glowColor: string = '#33FFFFFF'

  private dotFill(dotIndex: number): number {
    if (this.progress < 0) return 0
    return clampUnit((this.progress - dotIndex / 3) * 3)
  }

  private dotScale(fill: number): number {
    return 0.85 + 0.22 * fill + 0.14 * Math.sin(fill * Math.PI)
  }

  private dotLiftY(fill: number): number {
    return fill > 0 ? (-3.2 * Math.sin(fill * Math.PI) - 1.0 * fill) : 0
  }

  build() {
    Row({ space: 10 }) {
      ForEach([0, 1, 2], (dotIdx: number) => {
        Column()
          .width(this.isLandscapePhone ? 8 : 9)
          .height(this.isLandscapePhone ? 8 : 9)
          .borderRadius(5)
          .backgroundColor(this.dotColor)
          .opacity(0.22 + 0.78 * this.dotFill(dotIdx))
          .translate({ y: this.dotLiftY(this.dotFill(dotIdx)) })
          .scale({
            x: this.dotScale(this.dotFill(dotIdx)),
            y: this.dotScale(this.dotFill(dotIdx))
          })
          .shadow(
            this.dotFill(dotIdx) > 0.02
              ? {
                  radius: 10 * Math.sin(this.dotFill(dotIdx) * Math.PI) + 4 * this.dotFill(dotIdx),
                  color: this.dotFill(dotIdx) < 0.96 ? this.accent : this.glowColor,
                  offsetX: 0,
                  offsetY: 0
                }
              : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
          )
      }, (dotIdx: number) => 'dot-' + dotIdx)
    }
    .width('100%')
    .justifyContent(this.right ? FlexAlign.End : FlexAlign.Start)
    .alignItems(VerticalAlign.Center)
    .padding({ left: 4, right: 4, top: 6, bottom: 4 })
    .height(this.progress >= 0 ? 38 : 0)
    .opacity(this.progress >= 0 ? 1 : 0)
    .scale({
      x: this.progress >= 0 ? 1 : 0.65,
      y: this.progress >= 0 ? 1 : 0.65,
      centerX: this.right ? '100%' : '0%'
    })
    .clip(this.progress < 0)
    .animation({ duration: 200, curve: Curve.EaseOut })
  }
}

@Component
export struct LyricRowView {
  @Prop line: LyricLine = { timeMs: 0, endMs: 0, text: '', translation: '', romanization: '', agent: 'v1', words: [] }
  @Prop index: number = 0
  @Prop activeIndex: number = -1
  @Prop nextLineTimeMs: number = -1
  @Prop smoothElapsedMs: number = 0
  @Prop isLandscapePhone: boolean = false
  @Prop showTranslation: boolean = true
  @Prop showRomanization: boolean = false
  @Prop accent: string = '#FF9EAE'
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onSeek: (timeMs: number) => void = () => {}

  private wp(word: LyricWord): number {
    return computeWordProgress(this.smoothElapsedMs, word)
  }

  private introProgress(): number {
    if (this.index !== 0 || this.activeIndex !== -1 || this.line.timeMs < 3000) return -1
    const startMs = 300
    const endMs = this.line.timeMs - 380
    if (endMs - startMs < 1200) return -1
    if (this.smoothElapsedMs < startMs || this.smoothElapsedMs >= endMs) return -1
    return clampUnit((this.smoothElapsedMs - startMs) / Math.max(endMs - startMs, 1))
  }

  private postProgress(): number {
    if (this.index !== this.activeIndex || this.nextLineTimeMs <= 0) return -1
    const win = postInterludeWindow(this.line, this.nextLineTimeMs)
    if (!win) return -1
    if (this.smoothElapsedMs < win.startMs || this.smoothElapsedMs >= win.endMs) return -1
    return clampUnit((this.smoothElapsedMs - win.startMs) / Math.max(win.endMs - win.startMs, 1))
  }

  build() {
    Column({ space: 5 }) {
      if (this.index === 0 && this.line.timeMs >= 3000) {
        InterludeDotsView({
          progress: this.introProgress(),
          isLandscapePhone: this.isLandscapePhone,
          right: this.line.agent === 'v2',
          accent: this.accent,
          dotColor: this.colors.textPrimary,
          glowColor: this.colors.surfaceStrong
        })
      }

      if (this.index === this.activeIndex && this.line.words.length > 0) {
        Flex({
          wrap: FlexWrap.Wrap,
          justifyContent: this.line.agent === 'v2' ? FlexAlign.End : FlexAlign.Start,
          alignItems: ItemAlign.Baseline
        }) {
          ForEach(this.line.words, (word: LyricWord) => {
            Text(word.text)
              .fontSize(this.line.isBackground ? (this.isLandscapePhone ? 15 : 17) : (this.isLandscapePhone ? 20 : 23))
              .fontWeight(this.line.isBackground ? FontWeight.Medium : FontWeight.Bold)
              .fontColor(this.line.isBackground ? this.colors.textSecondary : this.colors.textPrimary)
              .lineHeight(this.line.isBackground ? (this.isLandscapePhone ? 22 : 25) : (this.isLandscapePhone ? 32 : 36))
              .padding({ top: 3, bottom: 2 })
              .opacity(0.36 + 0.64 * this.wp(word))
              .translate({
                y: this.wp(word) > 0
                  ? (-3.2 * Math.sin(this.wp(word) * Math.PI) - 1.0 * this.wp(word))
                  : 0
              })
              .scale({
                x: 1 + 0.045 * Math.sin(this.wp(word) * Math.PI),
                y: 1 + 0.045 * Math.sin(this.wp(word) * Math.PI)
              })
              .textShadow(
                this.wp(word) > 0.02
                  ? {
                      radius: 12 * Math.sin(this.wp(word) * Math.PI) + 4 * this.wp(word),
                      color: this.wp(word) < 0.96 ? this.accent : this.colors.surfaceStrong,
                      offsetX: 0,
                      offsetY: 0
                    }
                  : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
              )
          }, (word: LyricWord, wi: number) => 'w-' + this.index + '-' + wi + '-' + word.startMs)
        }
        .width('100%')
        .padding({ top: 6, bottom: 4, left: 2, right: 2 })
        .clip(false)
      } else {
        Text(this.line.text)
          .fontSize(this.line.isBackground ? (this.isLandscapePhone ? 15 : 17) : (this.isLandscapePhone ? 20 : 23))
          .fontWeight(this.line.isBackground ? FontWeight.Medium : FontWeight.Bold)
          .fontColor(this.index === this.activeIndex
            ? (this.line.isBackground ? this.colors.textSecondary : this.colors.textPrimary)
            : this.colors.textLyricInactive)
          .lineHeight(this.line.isBackground ? (this.isLandscapePhone ? 22 : 25) : (this.isLandscapePhone ? 32 : 36))
          .padding({ top: this.line.isBackground ? 1 : 3, bottom: 2 })
          .width('100%')
          .textAlign(this.line.agent === 'v2' ? TextAlign.End : TextAlign.Start)
          .textShadow(
            this.index === this.activeIndex
              ? { radius: 8, color: this.colors.borderStrong, offsetX: 0, offsetY: 0 }
              : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 }
          )
      }

      if (this.showRomanization && this.line.romanization) {
        Text(this.line.romanization)
          .fontSize(12)
          .fontColor(this.index === this.activeIndex ? this.colors.textSecondary : this.colors.textLyricSubtle)
          .lineHeight(18)
          .width('100%')
          .textAlign(this.line.agent === 'v2' ? TextAlign.End : TextAlign.Start)
      }

      if (this.showTranslation && this.line.translation) {
        Text(this.line.translation)
          .fontSize(14)
          .fontColor(this.index === this.activeIndex ? this.accent : this.colors.textLyricSubtle)
          .lineHeight(21)
          .width('100%')
          .textAlign(this.line.agent === 'v2' ? TextAlign.End : TextAlign.Start)
      }

      if (this.nextLineTimeMs > 0 && postInterludeWindow(this.line, this.nextLineTimeMs) !== null) {
        InterludeDotsView({
          progress: this.postProgress(),
          isLandscapePhone: this.isLandscapePhone,
          right: this.line.agent === 'v2',
          accent: this.accent,
          dotColor: this.colors.textPrimary,
          glowColor: this.colors.surfaceStrong
        })
      }
    }
    .width('100%')
    .padding({
      left: this.isLandscapePhone ? 18 : 26,
      right: this.isLandscapePhone ? 18 : 26,
      top: this.line.isBackground ? 2 : 10,
      bottom: this.line.isBackground ? 6 : 8
    })
    .clip(false)
    .opacity(
      this.index === this.activeIndex
        ? 1
        : (this.activeIndex >= 0 && Math.abs(this.index - this.activeIndex) === 1 ? 0.56 : 0.34)
    )
    .scale({
      x: this.index === this.activeIndex ? 1.0 : 0.85,
      y: this.index === this.activeIndex ? 1.0 : 0.85,
      centerX: this.line.agent === 'v2' ? '100%' : '0%'
    })
    .animation({ curve: curves.interpolatingSpring(0, 1, 130, 20) })
    .onClick(() => { this.onSeek(this.line.timeMs) })
  }
}

@Component
export struct NowPlayingStageView {
  @Prop isSplitPane: boolean = false
  @Prop isLandscapePhone: boolean = false
  @Prop song: Song | null = null
  @Prop @Watch('onDynamicCoverChanged') dynamicCoverUrl: string = ''
  @Prop @Watch('onPlayingChanged') playing: boolean = false
  @Prop playTrigger: number = -1
  @Prop heartTrigger: number = -1
  @Prop liked: boolean = false
  @Prop downloaded: boolean = false
  @Prop downloading: boolean = false
  @Prop likedIds: number[] = []
  @Prop downloadIds: number[] = []
  @Prop isLocalPlayback: boolean = false
  @Prop isTrialStream: boolean = false
  @Prop actualQuality: AudioQuality = 'exhigh'
  @Prop heartbeatActive: boolean = false
  @Prop fmActive: boolean = false
  @Prop fmLoading: boolean = false
  @Prop fmChannelId: string = 'default'
  @Prop playMode: PlayMode = 'loop'
  @Prop mixing: boolean = false
  @Prop seeking: boolean = false
  @Prop seekValue: number = 0
  @Prop elapsedMs: number = 0
  @Prop smoothElapsedMs: number = 0
  @Prop duration: number = 1
  @Prop lyricsMode: boolean = false
  @Prop lyricsLoading: boolean = false
  @Prop lyricsSynced: boolean = false
  @Prop lyricLines: LyricLine[] = []
  @Prop plainLyric: string = ''
  @Prop activeLyricIdx: number = -1
  @Prop lyricViewportHeight: number = 420
  @Prop lyricSourcePref: LyricSourcePref = 'auto'
  @Prop activeLyricSource: 'amll' | 'netease' = 'netease'
  @Prop showTranslation: boolean = true
  @Prop showRomanization: boolean = false
  @Prop lyricPreview: string = ''
  @Prop lyricTranslation: string = ''
  @Prop queueSheetOpen: boolean = false
  @Prop autoSmartOrder: boolean = false
  @Prop queue: Song[] = []
  @Prop currentIndex: number = -1
  @Prop sleepBadge: string = ''
  @Prop safeTop: number = 38
  @Prop safeBottom: number = 20
  @Prop safeLeft: number = 0
  @Prop safeRight: number = 0
  @Prop syncRemoteName: string = ''
  @Prop syncPeersCount: number = 0
  @Prop accent: string = '#FF9EAE'
  @Prop glowTop: string = '#3A1A2C'
  @Prop glowMid: string = '#1C0E18'
  @Prop lightColor: string = '#44FF9EAE'
  @Prop sheetTint: string = '#EB16131D'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  @State private coverBoxSize: number = 240
  @State private dynamicCoverFailedUrl: string = ''
  @State private dynamicCoverReadyUrl: string = ''
  @State private dynamicCoverPreparedUrl: string = ''
  private dynamicCoverReadyTimer: number = -1
  private dynamicCoverPauseTimer: number = -1
  private dynamicCoverController: VideoController = new VideoController()
  lyricScroller: ListScroller = new ListScroller()
  playerPageSwiper: SwiperController = new SwiperController()
  queueDataSource: SongListDataSource = new SongListDataSource()
  onCollapse: () => void = () => {}
  onSetLyricsMode: (open: boolean) => void = () => {}
  onSwiperAnimationStart: (targetIdx: number) => void = () => {}
  onSwiperChange: (idx: number) => void = () => {}
  onToggleLyricSource: () => void = () => {}
  onToggleTranslation: () => void = () => {}
  onToggleRomanization: () => void = () => {}
  onLyricViewportChange: (height: number) => void = () => {}
  @State private artistPickerOpen: boolean = false
  @State private fmPickerOpen: boolean = false

  onLyricAppear: () => void = () => {}
  onManualScrollTouch: () => void = () => {}
  onSeekLyric: (timeMs: number) => void = () => {}
  onOpenArtist: (id: number, name: string) => void = () => {}
  onToggleLike: (song: Song) => void = () => {}
  onOpenPlaylistPicker: (song: Song) => void = () => {}
  onDownload: (song: Song) => void = () => {}
  onOpenQuality: () => void = () => {}
  onSliderChange: (value: number, mode: SliderChangeMode) => void = () => {}
  onCyclePlayMode: () => void = () => {}
  onSelectFmChannel: (channelId: string) => void = () => {}
  onTrashFm: () => void = () => {}
  onStepTrack: (delta: number) => void = () => {}
  onTogglePlay: () => void = () => {}
  onOpenQueue: () => void = () => {}
  onCloseQueue: () => void = () => {}
  onOpenComments: () => void = () => {}
  onOpenDevices: () => void = () => {}
  onOpenSettings: () => void = () => {}
  onClearUpcoming: () => void = () => {}
  onToggleAutoSmartOrder: () => void = () => {}
  onPlayFromQueue: (index: number) => void = () => {}
  onEnqueueSong: (song: Song) => void = () => {}
  onRemoveQueueAt: (index: number) => void = () => {}

  private resolvedSongArtists(): Artist[] {
    if (!this.song) return []
    const out: Artist[] = []
    const seen: Set<string> = new Set()
    for (let i = 0; i < this.song.ar.length; i++) {
      const item = this.song.ar[i]
      const cleanName = item.name ? item.name.trim() : ''
      if (!cleanName) continue
      const aid = item.id ?? 0
      const key = aid > 0 ? String(aid) : cleanName
      if (seen.has(key)) continue
      seen.add(key)
      out.push({ id: aid, name: cleanName })
    }
    if (out.length === 0) {
      const parts = artistText(this.song).split('/').map((s: string) => s.trim()).filter((s: string) => s.length > 0 && s !== '未知艺人')
      for (let i = 0; i < parts.length; i++) {
        out.push({ id: 0, name: parts[i] })
      }
    }
    return out
  }

  aboutToDisappear(): void {
    this.clearDynamicCoverTimers()
  }

  private clearDynamicCoverTimers(): void {
    if (this.dynamicCoverReadyTimer !== -1) {
      clearTimeout(this.dynamicCoverReadyTimer)
      this.dynamicCoverReadyTimer = -1
    }
    if (this.dynamicCoverPauseTimer !== -1) {
      clearTimeout(this.dynamicCoverPauseTimer)
      this.dynamicCoverPauseTimer = -1
    }
  }

  private onDynamicCoverChanged(): void {
    this.clearDynamicCoverTimers()
    this.dynamicCoverFailedUrl = ''
    this.dynamicCoverReadyUrl = ''
    this.dynamicCoverPreparedUrl = ''
  }

  private onPlayingChanged(): void {
    if (this.dynamicCoverUrl.length === 0 || this.dynamicCoverFailedUrl === this.dynamicCoverUrl) return
    if (this.playing) {
      if (this.dynamicCoverPauseTimer !== -1) {
        clearTimeout(this.dynamicCoverPauseTimer)
        this.dynamicCoverPauseTimer = -1
      }
      if (this.dynamicCoverPreparedUrl === this.dynamicCoverUrl || this.dynamicCoverReadyUrl === this.dynamicCoverUrl) {
        this.dynamicCoverController.start()
      }
    } else {
      if (this.dynamicCoverReadyTimer !== -1) {
        clearTimeout(this.dynamicCoverReadyTimer)
        this.dynamicCoverReadyTimer = -1
      }
      if (this.dynamicCoverPauseTimer !== -1) {
        clearTimeout(this.dynamicCoverPauseTimer)
      }
      this.dynamicCoverPauseTimer = setTimeout(() => {
        this.dynamicCoverPauseTimer = -1
        if (!this.playing) {
          this.dynamicCoverController.pause()
        }
      }, 380)
    }
  }

  private openArtistCredit(artist: Artist, collapseInLandscape: boolean): void {
    this.setArtistPickerOpen(false)
    if (collapseInLandscape || !this.isSplitPane) {
      this.onCollapse()
    }
    this.onOpenArtist(artist.id ?? 0, artist.name)
  }

  private setArtistPickerOpen(open: boolean): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 240, 26)
    }, () => {
      this.artistPickerOpen = open
    })
  }

  private setFmPickerOpen(open: boolean): void {
    this.getUIContext().animateTo({
      curve: curves.interpolatingSpring(0, 1, 240, 26)
    }, () => {
      this.fmPickerOpen = open
    })
  }

  private handleArtistTap(collapseInLandscape: boolean): void {
    const list = this.resolvedSongArtists()
    if (list.length === 0) return
    if (list.length === 1) {
      this.openArtistCredit(list[0], collapseInLandscape)
      return
    }
    this.setArtistPickerOpen(true)
  }

  @Builder
  private playModeIcon(compact: boolean) {
    if (this.fmActive) {
      SymbolGlyph($r('sys.symbol.hand_thumbsdown'))
        .fontSize(compact ? 19 : 22)
        .fontColor([compact ? this.colors.textMuted : this.colors.textSecondary])
    } else if (this.heartbeatActive) {
      Stack() {
        Image($r('app.media.heartbeat'))
          .width(compact ? 18 : 21).height(compact ? 18 : 21)
          .fillColor(ColorMetrics.resourceColor(this.colors.textPrimary)
            .blendColor(ColorMetrics.resourceColor(this.lightColor)).color)
          .accessibilityText('心动模式')
      }
      .width(compact ? 32 : 36).height(compact ? 32 : 36)
      .borderRadius(18)
      .backgroundColor(this.lightColor)
    } else {
      SymbolGlyph(
        this.playMode === 'sequential' ? $r('sys.symbol.order_play')
          : this.playMode === 'repeat' ? $r('sys.symbol.repeat_1')
            : this.playMode === 'shuffle' ? $r('sys.symbol.shuffle') : $r('sys.symbol.repeat')
      )
        .fontSize(compact ? 19 : 22)
        .fontColor([this.playMode === 'loop' ? (compact ? this.colors.textMuted : this.colors.textSecondary) : this.accent])
    }
  }

  @Builder
  private fmChannelPill(compact: boolean) {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.radio'))
        .fontSize(compact ? 14 : 15)
        .fontColor([this.accent])
        .offset({ y: -1 })
      Text(this.fmLoading ? '切换中…' : findFmChannel(this.fmChannelId).label)
        .fontSize(compact ? 11 : 12)
        .lineHeight(compact ? 14 : 15)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors.textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .offset({ y: 0.5 })
      SymbolGlyph($r('sys.symbol.chevron_down'))
        .fontSize(compact ? 10 : 11)
        .fontColor([this.colors.textSecondary])
    }
    .height(compact ? 32 : 36)
    .padding({ left: compact ? 10 : 11, right: compact ? 8 : 9 })
    .borderRadius(compact ? 16 : 18)
    .backgroundColor(this.colors.bgGlassCard)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
    .border({ width: 0.8, color: this.colors.borderStrong })
    .alignItems(VerticalAlign.Center)
    .onClick(() => { this.setFmPickerOpen(true) })
  }

  @Builder
  private commentButton() {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.ellipsis_message')).fontSize(20).fontColor([this.colors.textBody])
      Text('评论').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.colors.textBody)
    }
    .width('46%')
    .constraintSize({ minWidth: 112, maxWidth: 184 })
    .height(48)
    .justifyContent(FlexAlign.Center)
    .borderRadius(24)
    .backgroundColor(this.colors.surfaceSubtle)
    .border({ width: 0.8, color: this.colors.borderSubtle })
    .accessibilityGroup(true)
    .accessibilityText('歌曲评论')
    .onClick(() => { this.onOpenComments() })
  }

  @Builder
  private bottomActions() {
    Row() {
      Column() {
        SymbolGlyph($r('sys.symbol.folder_badge_plus')).fontSize(21).fontColor([this.colors.textSecondary])
      }
      .width(48).height(48).justifyContent(FlexAlign.Center)
      .accessibilityText('收藏到歌单')
      .onClick(() => { if (this.song) this.onOpenPlaylistPicker(this.song) })

      Blank()
      this.commentButton()
      Blank()

      Column() {
        if (this.downloading) {
          LoadingProgress().width(20).height(20).color(this.accent)
        } else {
          SymbolGlyph(this.downloaded ? $r('sys.symbol.checkmark_circle_fill_1') : $r('sys.symbol.download'))
            .fontSize(21)
            .fontColor([this.downloaded ? this.colors.statusSuccess : this.colors.textSecondary])
        }
      }
      .width(48).height(48).justifyContent(FlexAlign.Center)
      .accessibilityText(this.downloading ? '正在下载' : (this.downloaded ? '已下载' : '下载歌曲'))
      .onClick(() => { if (this.song && !this.downloading) this.onDownload(this.song) })
    }
    .width('100%')
    .padding({ left: 22, right: 22, bottom: this.isSplitPane ? 16 : this.safeBottom + 12 })
  }

  @Builder
  private landscapeContent() {
    if (this.song) {
      Row({ space: 16 }) {
        // Left Column (46%): Collapse + Vertically Centered Cover & Controls
        Column() {
          Row() {
            Column() {
              SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(20).fontColor([this.colors.textSecondary])
            }
            .width(34)
            .height(34)
            .justifyContent(FlexAlign.Center)
            .onClick(() => { this.onCollapse() })
            Blank()
            if (this.fmActive) {
              Row({ space: 6 }) {
                this.fmChannelPill(true)
              }
              .margin({ right: 6 })
            }
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
                .fontSize(17)
                .fontColor([(this.syncRemoteName.length > 0 || this.syncPeersCount > 0) ? this.colors.statusSuccess : this.colors.textSecondary])
              if (this.syncRemoteName.length > 0) {
                Text(this.syncRemoteName)
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.colors.statusSuccess)
                  .maxLines(1)
                  .constraintSize({ maxWidth: 96 })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .height(32)
            .padding({ left: 10, right: 10 })
            .borderRadius(16)
            .backgroundColor(this.syncRemoteName.length > 0 ? this.colors.surfaceCard : Color.Transparent)
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.onOpenDevices() })
          }
          .width('100%')

          Column({ space: 14 }) {
            Row({ space: 14 }) {
              Image(mediaUrl(this.song.al.picUrl, 480))
                .width(114)
                .height(114)
                .borderRadius(16)
                .objectFit(ImageFit.Cover)
                .backgroundColor(this.colors.surfaceSolid)
                .scale({ x: this.playing ? 1 : 0.94, y: this.playing ? 1 : 0.94 })
                .animation({ curve: curves.interpolatingSpring(0, 1, 180, 22) })
                .shadow({ radius: 26, color: this.colors.shadowColor, offsetY: 10 })

              Column({ space: 5 }) {
                Row({ space: 6 }) {
                  Text(this.song.name)
                    .fontSize(18)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.colors.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.MARQUEE })
                    .flexShrink(1)
                  if (this.song.explicit === true) {
                    ExplicitBadgeView({ colors: this.colors, compact: false })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Row({ space: 6 }) {
                  Text(artistText(this.song))
                    .fontSize(13)
                    .fontColor(this.colors.textSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .flexShrink(1)
                    .onClick(() => {
                      this.handleArtistTap(true)
                    })
                  if (this.heartbeatActive) {
                    Text('心动')
                      .fontSize(10)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.colors.onAccent)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(8)
                      .backgroundColor(this.accent)
                      .flexShrink(0)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Row({ space: 12 }) {
                  SymbolGlyph(this.liked ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                    .fontSize(19)
                    .fontColor([this.liked ? this.accent : this.colors.textSecondary])
                    .onClick(() => { if (this.song) this.onToggleLike(this.song) })

                  SymbolGlyph($r('sys.symbol.folder_badge_plus'))
                    .fontSize(18)
                    .fontColor([this.colors.textSecondary])
                    .onClick(() => { if (this.song) this.onOpenPlaylistPicker(this.song) })

                  if (this.downloading) {
                    LoadingProgress().width(16).height(16).color(this.accent)
                  } else {
                    SymbolGlyph(this.downloaded ? $r('sys.symbol.checkmark_circle_fill_1') : $r('sys.symbol.download'))
                      .fontSize(18)
                      .fontColor([this.downloaded ? this.colors.statusSuccess : this.colors.textSecondary])
                      .onClick(() => { if (this.song) this.onDownload(this.song) })
                  }

                  Text((this.isLocalPlayback ? `本地 · ${qualityLabel(this.actualQuality)}` : qualityLabel(this.actualQuality)) + ' ▾')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.accent)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(10)
                    .backgroundColor(this.colors.surfaceCard)
                    .onClick(() => { this.onOpenQuality() })
                }
                .padding({ top: 4 })
                .alignItems(VerticalAlign.Center)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Column({ space: 2 }) {
              if (this.mixing) {
                Text('AutoMix').fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.accent)
              }
              Stack({ alignContent: Alignment.Center }) {
                if (this.mixing) {
                  Row() {
                    Row()
                      .layoutWeight(1)
                      .height(3)
                      .borderRadius(2)
                      .backgroundColor(this.accent)
                      .shadow({ radius: 12, color: this.accent, offsetX: 0, offsetY: 0 })
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10 })
                  .hitTestBehavior(HitTestMode.None)
                  .transition(TransitionEffect.OPACITY.animation({ duration: 280, curve: Curve.EaseInOut }))
                }
                Slider({
                  value: this.seeking ? this.seekValue : this.elapsedMs,
                  min: 0,
                  max: Math.max(this.duration, 1),
                  style: SliderStyle.OutSet
                })
                  .trackColor(this.colors.surfaceElevated)
                  .selectedColor(this.mixing ? this.accent : this.colors.textPrimary)
                  .blockColor(this.colors.textPrimary)
                  .trackThickness(3)
                  .onChange((value: number, mode: SliderChangeMode) => { this.onSliderChange(value, mode) })
              }
              .width('100%')
              Row() {
                Text(formatTime(this.seeking ? this.seekValue : this.elapsedMs)).fontSize(10).fontColor(this.colors.textMuted)
                Blank()
                Text(formatTime(this.duration)).fontSize(10).fontColor(this.colors.textMuted)
              }
              .width('100%')
              .padding({ left: 4, right: 4 })
            }
            .width('100%')

            Row() {
              Column() {
                this.playModeIcon(true)
              }
              .width(36).height(36).justifyContent(FlexAlign.Center)
              .accessibilityText(this.fmActive ? '不喜欢' : '切换播放方式')
              .onClick(() => {
                if (this.fmActive) this.onTrashFm()
                else this.onCyclePlayMode()
              })

              Blank()

              Column() {
                SymbolGlyph($r('sys.symbol.backward_end_fill')).fontSize(24).fontColor([this.colors.textPrimary])
              }
              .width(42).height(42).justifyContent(FlexAlign.Center)
              .onClick(() => { this.onStepTrack(-1) })

              Blank()

              Column() {
                SymbolGlyph(this.playing ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                  .fontSize(24)
                  .fontColor([this.colors.onAccent])
                  .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.playTrigger)
              }
              .width(50).height(50).borderRadius(25).backgroundColor(this.colors.textPrimary).justifyContent(FlexAlign.Center)
              .onClick(() => { this.onTogglePlay() })

              Blank()

              Column() {
                SymbolGlyph($r('sys.symbol.forward_end_fill')).fontSize(24).fontColor([this.colors.textPrimary])
              }
              .width(42).height(42).justifyContent(FlexAlign.Center)
              .onClick(() => { this.onStepTrack(1) })

              Blank()

              Column() {
                SymbolGlyph($r('sys.symbol.list_bullet'))
                  .fontSize(19)
                  .fontColor([this.queueSheetOpen ? this.accent : this.colors.textMuted])
              }
              .width(36).height(36).justifyContent(FlexAlign.Center)
              .onClick(() => { this.onOpenQueue() })
            }
            .width('100%')
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        }
        .width('46%')
        .height('100%')

        // Right Column (54%): Live Centered Lyrics
        Column({ space: 4 }) {
          Row({ space: 10 }) {
            Blank()

            Text('译')
              .fontSize(12)
              .fontWeight(this.showTranslation ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.showTranslation ? this.accent : this.colors.textFaint)
              .padding({ left: 6, right: 6, top: 4, bottom: 4 })
              .onClick(() => { this.onToggleTranslation() })
            Text('音')
              .fontSize(12)
              .fontWeight(this.showRomanization ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.showRomanization ? this.accent : this.colors.textFaint)
              .padding({ left: 6, right: 6, top: 4, bottom: 4 })
              .onClick(() => { this.onToggleRomanization() })
          }
          .width('100%')
          .padding({ left: 8, right: 8 })

          if (this.lyricsLoading) {
            Column({ space: 8 }) {
              LoadingProgress().width(24).height(24).color(this.accent)
              Text('正在加载歌词…').fontSize(12).fontColor(this.colors.textMuted)
            }
            .layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
          } else if (this.lyricsSynced && this.lyricLines.length > 0) {
            Stack() {
              List({ space: 14, scroller: this.lyricScroller }) {
                ForEach(this.lyricLines, (line: LyricLine, idx: number) => {
                  ListItem() {
                    LyricRowView({
                      line: line,
                      index: idx,
                      activeIndex: this.activeLyricIdx,
                      nextLineTimeMs: idx + 1 < this.lyricLines.length ? this.lyricLines[idx + 1].timeMs : -1,
                      smoothElapsedMs: (idx === this.activeLyricIdx || (this.activeLyricIdx === -1 && idx === 0)) ? this.smoothElapsedMs : 0,
                      isLandscapePhone: true,
                      showTranslation: this.showTranslation,
                      showRomanization: this.showRomanization,
                      accent: this.accent,
                      colors: this.colors,
                      onSeek: (timeMs: number) => { this.onSeekLyric(timeMs) }
                    })
                  }
                  .clip(false)
                }, (line: LyricLine, idx: number) => 'lly-' + idx + '-' + line.timeMs)
              }
              .width('100%')
              .height('100%')
              .cachedCount(8)
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
              .contentStartOffset(Math.max(100, Math.round(this.lyricViewportHeight * 0.40)))
              .contentEndOffset(Math.max(120, Math.round(this.lyricViewportHeight * 0.45)))
              .onAreaChange((_: Area, area: Area) => {
                const h = Number(area.height)
                if (h > 80 && Math.abs(h - this.lyricViewportHeight) > 6) {
                  this.onLyricViewportChange(h)
                }
              })
              .onAppear(() => { this.onLyricAppear() })
              .onTouch((event: TouchEvent) => {
                if (event.type === TouchType.Move) {
                  this.onManualScrollTouch()
                }
              })

              Column()
                .width('100%')
                .height('100%')
                .hitTestBehavior(HitTestMode.None)
                .linearGradient({
                  angle: 180,
                  colors: [
                    ['#00000000', 0],
                    ['#FF000000', 0.14],
                    ['#FF000000', 0.84],
                    ['#00000000', 1]
                  ]
                })
                .blendMode(BlendMode.DST_IN, BlendApplyType.OFFSCREEN)
            }
            .layoutWeight(1)
            .width('100%')
            .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
          } else {
            Scroll() {
              Text(this.plainLyric || '暂无歌词')
                .fontSize(16)
                .fontColor(this.colors.textSecondary)
                .lineHeight(28)
                .width('100%')
                .padding({ left: 16, right: 16, top: 20, bottom: 24 })
            }
            .align(Alignment.Top)
            .layoutWeight(1)
            .width('100%')
            .scrollBar(BarState.Off)
          }
          this.commentButton()
        }
        .width('54%')
        .height('100%')
      }
      .width('100%')
      .height('100%')
      .padding({
        left: Math.max(20, this.safeLeft + 10),
        right: Math.max(20, this.safeRight + 10),
        top: Math.max(10, this.safeTop > 0 ? 8 : 10),
        bottom: Math.max(10, this.safeBottom)
      })
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 180,
          colors: [[this.glowTop, 0], [this.glowMid, 0.52], [this.colors.bgSecondary, 1]]
        })

      if (this.isLandscapePhone && !this.isSplitPane && this.song !== null) {
        this.landscapeContent()
      } else {
        Column({ space: 12 }) {
          Row() {
            if (!this.isSplitPane) {
              Column() {
                SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(22).fontColor([this.colors.textPrimary])
              }
              .width(38)
              .height(38)
              .borderRadius(19)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(this.colors.bgGlassCard)
              .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
              .border({ width: 0.8, color: this.colors.borderStrong })
              .onClick(() => { this.onCollapse() })
            } else {
              Row().width(38).height(38)
            }

            Blank()

            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Start }) {
                Column()
                  .width(this.fmActive ? 46 : 58)
                  .height(28)
                  .borderRadius(14)
                  .backgroundColor(this.colors.textPrimary)
                  .shadow({ radius: 10, color: this.colors.scrimLight, offsetY: 2 })
                  .translate({ x: this.lyricsMode ? (this.fmActive ? 46 : 58) : 0 })
                  .animation({ curve: curves.interpolatingSpring(0, 1, 260, 26) })

                Row() {
                  Text('封面')
                    .fontSize(this.fmActive ? 12 : 13)
                    .fontWeight(!this.lyricsMode ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(!this.lyricsMode ? this.colors.onAccent : this.colors.textBody)
                    .width(this.fmActive ? 46 : 58)
                    .height(28)
                    .textAlign(TextAlign.Center)
                    .animation({ duration: 200, curve: Curve.EaseInOut })
                    .onClick(() => { this.onSetLyricsMode(false) })

                  Text('歌词')
                    .fontSize(this.fmActive ? 12 : 13)
                    .fontWeight(this.lyricsMode ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.lyricsMode ? this.colors.onAccent : this.colors.textBody)
                    .width(this.fmActive ? 46 : 58)
                    .height(28)
                    .textAlign(TextAlign.Center)
                    .animation({ duration: 200, curve: Curve.EaseInOut })
                    .onClick(() => { this.onSetLyricsMode(true) })
                }
              }
              .width(this.fmActive ? 100 : 124)
              .height(36)
              .padding(4)
              .borderRadius(18)
              .backgroundColor(this.colors.bgGlassCard)
              .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
              .border({ width: 0.8, color: this.colors.borderStrong })

              if (this.fmActive) {
                this.fmChannelPill(false)
              }
            }
            .alignItems(VerticalAlign.Center)

            Blank()

            Column() {
              SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
                .fontSize(19)
                .fontColor([(this.syncRemoteName.length > 0 || this.syncPeersCount > 0) ? this.colors.statusSuccess : this.colors.textBody])
            }
            .width(38)
            .height(38)
            .borderRadius(19)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(this.colors.bgGlassPill)
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
            .border({
              width: 0.8,
              color: (this.syncRemoteName.length > 0 || this.syncPeersCount > 0) ? this.colors.statusSuccess : this.colors.borderStrong
            })
            .onClick(() => { this.onOpenDevices() })
          }
          .width('100%')
          .padding({ left: this.fmActive ? 16 : 20, right: this.fmActive ? 16 : 20, top: this.isSplitPane ? 18 : this.safeTop + 12 })
          .gesture(
            PanGesture({ direction: PanDirection.Down, distance: 24 })
              .onActionEnd((event: GestureEvent) => {
                if (!this.isSplitPane && event.offsetY > 48) {
                  this.onCollapse()
                }
              })
          )

          if (this.song) {
            Swiper(this.playerPageSwiper) {
              Column({ space: 10 }) {
                Column() {
                  Stack() {
                    Stack() {
                      Image(mediaUrl(this.song.al.picUrl, 640))
                        .width('100%')
                        .height('100%')
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(this.colors.surfaceSolid)
                      if (this.dynamicCoverUrl.length > 0 && this.dynamicCoverFailedUrl !== this.dynamicCoverUrl) {
                        ForEach([this.dynamicCoverUrl], (videoSrc: string) => {
                          Video({
                            src: videoSrc,
                            previewUri: mediaUrl(this.song!.al.picUrl, 640),
                            controller: this.dynamicCoverController
                          })
                            .width('100%')
                            .height('100%')
                            .objectFit(ImageFit.Cover)
                            .muted(true)
                            .autoPlay(this.playing)
                            .loop(true)
                            .controls(false)
                            .opacity(this.playing && this.dynamicCoverReadyUrl === videoSrc ? 1 : 0)
                            .animation({ duration: 360, curve: Curve.EaseInOut })
                            .onPrepared(() => {
                              this.dynamicCoverPreparedUrl = videoSrc
                              if (this.playing) {
                                this.dynamicCoverController.start()
                              }
                            })
                            .onStart(() => {
                              if (this.dynamicCoverReadyUrl === videoSrc) return
                              if (this.dynamicCoverReadyTimer !== -1) {
                                clearTimeout(this.dynamicCoverReadyTimer)
                              }
                              this.dynamicCoverReadyTimer = setTimeout(() => {
                                this.dynamicCoverReadyTimer = -1
                                if (this.dynamicCoverUrl === videoSrc && this.dynamicCoverFailedUrl !== videoSrc && this.playing) {
                                  this.dynamicCoverReadyUrl = videoSrc
                                }
                              }, 320)
                            })
                            .onError(() => {
                              this.clearDynamicCoverTimers()
                              this.dynamicCoverPreparedUrl = ''
                              this.dynamicCoverReadyUrl = ''
                              this.dynamicCoverFailedUrl = videoSrc
                            })
                        }, (videoSrc: string) => videoSrc)
                      }
                    }
                    .width('100%')
                    .height('100%')
                    .borderRadius(Math.min(24, Math.max(12, Math.round(this.coverBoxSize * 0.1))))
                    .clip(true)
                  }
                  .width(this.coverBoxSize)
                  .height(this.coverBoxSize)
                  .borderRadius(Math.min(24, Math.max(12, Math.round(this.coverBoxSize * 0.1))))
                  .scale({ x: this.playing ? 1 : 0.91, y: this.playing ? 1 : 0.91 })
                  .animation({ curve: curves.interpolatingSpring(0, 1, 180, 22) })
                  .shadow({ radius: 36, color: this.colors.scrimMedium, offsetY: 14 })
                  .onClick(() => { this.onSetLyricsMode(true) })
                }
                .layoutWeight(1)
                .width('100%')
                .clip(true)
                .justifyContent(FlexAlign.Center)
                .onAreaChange((_: Area, area: Area) => {
                  const maxCap = this.isSplitPane ? 250 : 288
                  const avail = Math.min(Number(area.width) - 48, Number(area.height) - 16, maxCap)
                  const next = Math.max(88, Math.floor(avail))
                  if (next > 0 && Math.abs(next - this.coverBoxSize) > 2) {
                    this.coverBoxSize = next
                  }
                })

                Row({ space: 8 }) {
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(this.song.name)
                        .fontSize(22)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.colors.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.MARQUEE })
                        .flexShrink(1)
                      if (this.song.explicit === true) {
                        ExplicitBadgeView({ colors: this.colors, compact: false })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                    Row({ space: 6 }) {
                      Text(artistText(this.song))
                        .fontSize(14)
                        .fontColor(this.colors.textSecondary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .flexShrink(1)
                        .onClick(() => {
                          this.handleArtistTap(false)
                        })
                      if (this.heartbeatActive) {
                        Text('心动')
                          .fontSize(10)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.colors.onAccent)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(8)
                          .backgroundColor(this.accent)
                          .flexShrink(0)
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  .layoutWeight(1)
                  .clip(true)
                  .alignItems(HorizontalAlign.Start)

                  Column() {
                    SymbolGlyph(this.liked ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                      .fontSize(22)
                      .fontColor([this.liked ? this.accent : this.colors.textBody])
                      .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.heartTrigger)
                  }
                  .width(38)
                  .height(38)
                  .borderRadius(19)
                  .justifyContent(FlexAlign.Center)
                  .backgroundColor(this.colors.bgGlassPill)
                  .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
                  .border({ width: 0.8, color: this.colors.borderStrong })
                  .onClick(() => { if (this.song) this.onToggleLike(this.song) })
                }
                .width('100%')
                .padding({ left: 24, right: 24 })

                Column({ space: 8 }) {
                  Row({ space: 8 }) {
                    Text((this.isLocalPlayback ? `本地 · ${qualityLabel(this.actualQuality)}` : qualityLabel(this.actualQuality)) + ' ▾')
                      .fontSize(11)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.accent)
                      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                      .borderRadius(12)
                      .backgroundColor(this.colors.surfaceElevated)
                      .onClick(() => { this.onOpenQuality() })

                    if (this.syncRemoteName.length > 0) {
                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
                          .fontSize(12)
                          .fontColor([this.colors.statusSuccess])
                        Text(`正在 ${this.syncRemoteName} 播放 ▾`)
                          .fontSize(11)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.colors.statusSuccess)
                          .maxLines(1)
                          .constraintSize({ maxWidth: 160 })
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                      .borderRadius(12)
                      .backgroundColor(this.colors.surfaceElevated)
                      .alignItems(VerticalAlign.Center)
                      .onClick(() => { this.onOpenDevices() })
                    }

                    if (this.isTrialStream) {
                      Text('试听片段')
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.colors.statusWarning)
                        .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                        .borderRadius(12)
                        .backgroundColor(this.colors.statusWarningBg)
                    }
                  }
                  .width('100%')

                  Column({ space: 3 }) {
                    Text(this.lyricPreview)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (this.lyricTranslation) {
                      Text(this.lyricTranslation)
                        .fontSize(12)
                        .fontColor(this.accent)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                  .borderRadius(16)
                  .alignItems(HorizontalAlign.Start)
                  .backgroundColor(this.colors.bgGlassCard)
                  .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
                  .border({ width: 0.8, color: this.colors.borderStrong })
                  .onClick(() => { this.onSetLyricsMode(true) })
                }
                .width('100%')
                .padding({ left: 24, right: 24 })
              }
              .width('100%')
              .height('100%')

              Column({ space: 10 }) {
                Row({ space: 10 }) {
                  Image(mediaUrl(this.song.al.picUrl, 160))
                    .width(42)
                    .height(42)
                    .borderRadius(10)
                    .objectFit(ImageFit.Cover)
                    .onClick(() => { this.onSetLyricsMode(false) })
                  Column({ space: 2 }) {
                    Row({ space: 5 }) {
                      Text(this.song.name)
                        .fontSize(15)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.colors.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.MARQUEE })
                        .flexShrink(1)
                        .onClick(() => { this.onSetLyricsMode(false) })
                      if (this.song.explicit === true) {
                        ExplicitBadgeView({ colors: this.colors, compact: true })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                    Text(artistText(this.song))
                      .fontSize(12)
                      .fontColor(this.colors.textSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .onClick(() => { this.handleArtistTap(false) })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Row({ space: 6 }) {
                    Text('译')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.showTranslation ? this.colors.onAccent : this.colors.textSecondary)
                      .width(28)
                      .height(26)
                      .textAlign(TextAlign.Center)
                      .borderRadius(12)
                      .backgroundColor(this.showTranslation ? this.accent : this.colors.surfaceElevated)
                      .onClick(() => { this.onToggleTranslation() })

                    Text('音')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.showRomanization ? this.colors.onAccent : this.colors.textSecondary)
                      .width(28)
                      .height(26)
                      .textAlign(TextAlign.Center)
                      .borderRadius(12)
                      .backgroundColor(this.showRomanization ? this.accent : this.colors.surfaceElevated)
                      .onClick(() => { this.onToggleRomanization() })
                  }
                }
                .width('100%')
                .padding({ left: 20, right: 20 })

                if (this.lyricsLoading) {
                  Column({ space: 10 }) {
                    LoadingProgress().width(32).height(32).color(this.accent)
                    Text('正在加载歌词…').fontSize(13).fontColor(this.colors.textSecondary)
                  }
                  .layoutWeight(1)
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                } else if (this.lyricsSynced && this.lyricLines.length > 0) {
                  Stack() {
                    List({ space: 18, scroller: this.lyricScroller }) {
                      ForEach(this.lyricLines, (line: LyricLine, idx: number) => {
                        ListItem() {
                          LyricRowView({
                            line: line,
                            index: idx,
                            activeIndex: this.activeLyricIdx,
                            nextLineTimeMs: idx + 1 < this.lyricLines.length ? this.lyricLines[idx + 1].timeMs : -1,
                            smoothElapsedMs: (idx === this.activeLyricIdx || (this.activeLyricIdx === -1 && idx === 0)) ? this.smoothElapsedMs : 0,
                            isLandscapePhone: false,
                            showTranslation: this.showTranslation,
                            showRomanization: this.showRomanization,
                            accent: this.accent,
                            colors: this.colors,
                            onSeek: (timeMs: number) => { this.onSeekLyric(timeMs) }
                          })
                        }
                        .clip(false)
                      }, (line: LyricLine, idx: number) => 'ly-' + idx + '-' + line.timeMs)
                    }
                    .width('100%')
                    .height('100%')
                    .cachedCount(8)
                    .scrollBar(BarState.Off)
                    .edgeEffect(EdgeEffect.Spring)
                    .contentStartOffset(Math.max(160, Math.round(this.lyricViewportHeight * 0.40)))
                    .contentEndOffset(Math.max(180, Math.round(this.lyricViewportHeight * 0.46)))
                    .onAreaChange((_: Area, area: Area) => {
                      const h = Number(area.height)
                      if (h > 80 && Math.abs(h - this.lyricViewportHeight) > 6) {
                        this.onLyricViewportChange(h)
                      }
                    })
                    .onAppear(() => { this.onLyricAppear() })
                    .onTouch((event: TouchEvent) => {
                      if (event.type === TouchType.Move) {
                        this.onManualScrollTouch()
                      }
                    })

                    Column()
                      .width('100%')
                      .height('100%')
                      .hitTestBehavior(HitTestMode.None)
                      .linearGradient({
                        angle: 180,
                        colors: [
                          ['#00000000', 0],
                          ['#FF000000', 0.14],
                          ['#FF000000', 0.84],
                          ['#00000000', 1]
                        ]
                      })
                      .blendMode(BlendMode.DST_IN, BlendApplyType.OFFSCREEN)
                  }
                  .layoutWeight(1)
                  .width('100%')
                  .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
                } else {
                  Scroll() {
                    Text(this.plainLyric || '暂无歌词')
                      .fontSize(18)
                      .fontColor(this.colors.textBody)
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
            .onAnimationStart((_: number, targetIdx: number) => { this.onSwiperAnimationStart(targetIdx) })
            .onChange((idx: number) => { this.onSwiperChange(idx) })
            .layoutWeight(1)
            .width('100%')

            Column({ space: 4 }) {
              if (this.mixing) {
                Text('AutoMix').fontSize(12).fontWeight(FontWeight.Bold).fontColor(this.accent)
              }
              Stack({ alignContent: Alignment.Center }) {
                if (this.mixing) {
                  Row() {
                    Row()
                      .layoutWeight(1)
                      .height(4)
                      .borderRadius(2)
                      .backgroundColor(this.accent)
                      .shadow({ radius: 14, color: this.accent, offsetX: 0, offsetY: 0 })
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10 })
                  .hitTestBehavior(HitTestMode.None)
                  .transition(TransitionEffect.OPACITY.animation({ duration: 280, curve: Curve.EaseInOut }))
                }
                Slider({
                  value: this.seeking ? this.seekValue : this.elapsedMs,
                  min: 0,
                  max: Math.max(this.duration, 1),
                  style: SliderStyle.OutSet
                })
                  .trackColor(this.colors.borderStrong)
                  .selectedColor(this.accent)
                  .blockColor(this.colors.textPrimary)
                  .trackThickness(4)
                  .onChange((value: number, mode: SliderChangeMode) => { this.onSliderChange(value, mode) })
              }
              .width('100%')

              Row() {
                Text(formatTime(this.seeking ? this.seekValue : this.elapsedMs)).fontSize(11).fontColor(this.colors.textSecondary)
                Blank()
                Text(formatTime(this.duration)).fontSize(11).fontColor(this.colors.textSecondary)
              }
              .width('100%')
              .padding({ left: 6, right: 6 })
            }
            .width('100%')
            .padding({ left: 20, right: 20 })

            Row() {
              Column() {
                this.playModeIcon(false)
              }
              .width(44)
              .height(44)
              .justifyContent(FlexAlign.Center)
              .accessibilityText(this.fmActive ? '不喜欢' : '切换播放方式')
              .onClick(() => {
                if (this.fmActive) this.onTrashFm()
                else this.onCyclePlayMode()
              })

              Blank()

              Column() {
                SymbolGlyph($r('sys.symbol.backward_end_fill')).fontSize(29).fontColor([this.colors.textPrimary])
              }
              .width(52)
              .height(52)
              .justifyContent(FlexAlign.Center)
              .onClick(() => { this.onStepTrack(-1) })

              Blank()

              Column() {
                SymbolGlyph(this.playing ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                  .fontSize(30)
                  .fontColor([this.colors.onAccent])
                  .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.playTrigger)
              }
              .width(68)
              .height(68)
              .borderRadius(34)
              .backgroundColor(this.colors.textPrimary)
              .shadow({ radius: 24, color: this.lightColor, offsetY: 8 })
              .justifyContent(FlexAlign.Center)
              .onClick(() => { this.onTogglePlay() })

              Blank()

              Column() {
                SymbolGlyph($r('sys.symbol.forward_end_fill')).fontSize(29).fontColor([this.colors.textPrimary])
              }
              .width(52)
              .height(52)
              .justifyContent(FlexAlign.Center)
              .onClick(() => { this.onStepTrack(1) })

              Blank()

              Column() {
                SymbolGlyph($r('sys.symbol.list_bullet'))
                  .fontSize(22)
                  .fontColor([this.queueSheetOpen ? this.accent : this.colors.textSecondary])
              }
              .width(44)
              .height(44)
              .justifyContent(FlexAlign.Center)
              .onClick(() => { this.onOpenQueue() })
            }
            .width('100%')
            .padding({ left: 24, right: 24 })

            this.bottomActions()
          } else {
            Column({ space: 12 }) {
              SymbolGlyph($r('sys.symbol.opticaldisc')).fontSize(52).fontColor([this.colors.surfaceStrong])
              Text('选择一首喜欢的歌').fontSize(18).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody)
              Text('播放后会随封面自动提取液态玻璃配色').fontSize(13).fontColor(this.colors.textMuted)
            }
            .layoutWeight(1)
            .width('100%')
            .justifyContent(FlexAlign.Center)
          }
        }
        .width('100%')
        .height('100%')
      }

      if (this.queueSheetOpen) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.colors.scrimHeavy)
          .onClick(() => { this.onCloseQueue() })

        Column({ space: 12 }) {
          Row({ space: 10 }) {
            Text(`播放队列 · ${this.queue.length} 首`)
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
              .layoutWeight(1)
            if (this.sleepBadge.length > 0) {
              Text(this.sleepBadge)
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.accent)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(10)
                .backgroundColor(this.colors.surfaceCard)
                .onClick(() => { this.onOpenSettings() })
            }
            if (!this.heartbeatActive && (this.queue.length > 2 || this.autoSmartOrder)) {
              Text(this.autoSmartOrder ? '自动顺滑' : '顺滑排歌')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.autoSmartOrder ? this.colors.onAccent : this.accent)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(10)
                .backgroundColor(this.autoSmartOrder ? this.accent : this.colors.surfaceCard)
                .onClick(() => { this.onToggleAutoSmartOrder() })
            }
            if (this.queue.length > 1) {
              Text('清空待播')
                .fontSize(12)
                .fontColor(this.colors.textMuted)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(10)
                .backgroundColor(this.colors.surfaceCard)
                .onClick(() => { this.onClearUpcoming() })
            }
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor([this.colors.textSecondary])
              .onClick(() => { this.onCloseQueue() })
          }
          .width('100%')
          .padding({
            left: this.isLandscapePhone ? Math.max(18, this.safeLeft + 10) : 18,
            right: this.isLandscapePhone ? Math.max(18, this.safeRight + 10) : 18,
            top: 16
          })

          List({ space: 2 }) {
            LazyForEach(this.queueDataSource, (song: Song, idx: number) => {
              ListItem() {
                Row({ space: 8 }) {
                  Row() {
                    TrackRowView({
                      song: song,
                      index: idx,
                      showIndex: true,
                      active: this.song?.id === song.id,
                      liked: this.likedIds.indexOf(song.id) >= 0,
                      downloaded: this.downloadIds.indexOf(song.id) >= 0,
                      accent: this.accent,
                      colors: this.colors,
                      onPlay: () => { this.onPlayFromQueue(idx) },
                      onEnqueue: () => { this.onEnqueueSong(song) },
                      onToggleLike: () => { this.onToggleLike(song) }
                    })
                  }.layoutWeight(1)
                  if (idx !== this.currentIndex) {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(14)
                      .fontColor([this.colors.textFaint])
                      .padding(8)
                      .onClick(() => { this.onRemoveQueueAt(idx) })
                  }
                }
                .width('100%')
              }
            }, (song: Song, idx: number) => 'drawer-' + idx + '-' + song.id)
          }
          .layoutWeight(1)
          .cachedCount(6)
          .padding({
            left: this.isLandscapePhone ? Math.max(8, this.safeLeft + 6) : 8,
            right: this.isLandscapePhone ? Math.max(8, this.safeRight + 6) : 8,
            bottom: this.safeBottom + 12
          })
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .height('62%')
        .borderRadius({ topLeft: 28, topRight: 28 })
        .clip(true)
        .backgroundColor(this.sheetTint)
        .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode })
        .border({ width: 0.9, color: this.colors.borderStrong })
        .shadow({ radius: 34, color: this.colors.scrimMedium, offsetY: -8 })
        .transition(TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY))
      }

      if (this.artistPickerOpen && this.song) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.colors.scrimMedium)
          .onClick(() => { this.setArtistPickerOpen(false) })
          .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))

        Column({ space: 10 }) {
          Row() {
            Text('选择歌手')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
              .layoutWeight(1)
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(18)
              .fontColor([this.colors.textSecondary])
              .padding(6)
              .onClick(() => { this.setArtistPickerOpen(false) })
          }
          .width('100%')
          .padding({
            left: this.isLandscapePhone ? Math.max(20, this.safeLeft + 14) : 20,
            right: this.isLandscapePhone ? Math.max(16, this.safeRight + 10) : 16,
            top: 18
          })

          List({ space: 6 }) {
            ForEach(this.resolvedSongArtists(), (artist: Artist, idx: number) => {
              ListItem() {
                Row({ space: 12 }) {
                  Column() {
                    SymbolGlyph($r('sys.symbol.person_fill'))
                      .fontSize(17)
                      .fontColor([this.accent])
                  }
                  .width(38)
                  .height(38)
                  .borderRadius(19)
                  .backgroundColor(this.colors.surfaceElevated)
                  .justifyContent(FlexAlign.Center)

                  Text(artist.name)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.colors.textPrimary)
                    .layoutWeight(1)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })

                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([this.colors.textFaint])
                }
                .width('100%')
                .padding({ left: 12, right: 14, top: 10, bottom: 10 })
                .borderRadius(14)
                .backgroundColor(this.colors.surfaceCard)
                .onClick(() => {
                  this.openArtistCredit(artist, this.isLandscapePhone)
                })
              }
            }, (artist: Artist, idx: number) => 'artist-pick-' + idx + '-' + artist.id + '-' + artist.name)
          }
          .width('100%')
          .constraintSize({ maxHeight: 320 })
          .padding({
            left: this.isLandscapePhone ? Math.max(16, this.safeLeft + 12) : 16,
            right: this.isLandscapePhone ? Math.max(16, this.safeRight + 12) : 16,
            bottom: this.safeBottom + 16
          })
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .borderRadius({ topLeft: 28, topRight: 28 })
        .clip(true)
        .backgroundColor(this.sheetTint)
        .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode })
        .border({ width: 0.9, color: this.colors.borderStrong })
        .shadow({ radius: 34, color: this.colors.scrimMedium, offsetY: -8 })
        .transition(TransitionEffect.move(TransitionEdge.BOTTOM).combine(TransitionEffect.OPACITY))
      }

      if (this.fmPickerOpen && this.fmActive) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(this.colors.scrimMedium)
          .onClick(() => { this.setFmPickerOpen(false) })
          .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))

        Column({ space: 12 }) {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.radio'))
              .fontSize(18)
              .fontColor([this.accent])
            Text('私人 FM 模式与场景')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
              .layoutWeight(1)
            Text('换一批')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.accent)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(12)
              .backgroundColor(this.colors.surfaceCard)
              .onClick(() => {
                this.setFmPickerOpen(false)
                this.onSelectFmChannel(this.fmChannelId)
              })
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(18)
              .fontColor([this.colors.textSecondary])
              .padding(6)
              .onClick(() => { this.setFmPickerOpen(false) })
          }
          .width('100%')
          .padding({
            left: this.isLandscapePhone ? Math.max(20, this.safeLeft + 14) : 20,
            right: this.isLandscapePhone ? Math.max(16, this.safeRight + 10) : 16,
            top: 18
          })

          List({ space: 8 }) {
            ForEach(FM_CHANNELS, (channel: FmChannelOption) => {
              ListItem() {
                Row({ space: 12 }) {
                  Column({ space: 2 }) {
                    Text(channel.label)
                      .fontSize(15)
                      .fontWeight(this.fmChannelId === channel.id ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.fmChannelId === channel.id ? this.accent : this.colors.textPrimary)
                    Text(channel.description)
                      .fontSize(12)
                      .fontColor(this.colors.textMuted)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.fmChannelId === channel.id) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(18)
                      .fontColor([this.accent])
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .borderRadius(14)
                .backgroundColor(this.fmChannelId === channel.id ? this.colors.surfaceElevated : this.colors.surfaceCard)
                .border({ width: 0.8, color: this.fmChannelId === channel.id ? this.accent : Color.Transparent })
                .onClick(() => {
                  this.setFmPickerOpen(false)
                  this.onSelectFmChannel(channel.id)
                })
              }
            }, (channel: FmChannelOption) => 'fm-sheet-' + channel.id)
          }
          .width('100%')
          .constraintSize({ maxHeight: 360 })
          .padding({
            left: this.isLandscapePhone ? Math.max(16, this.safeLeft + 12) : 16,
            right: this.isLandscapePhone ? Math.max(16, this.safeRight + 12) : 16,
            bottom: this.safeBottom + 16
          })
          .scrollBar(BarState.Off)
        }
        .width('100%')
        .borderRadius({ topLeft: 28, topRight: 28 })
        .clip(true)
        .backgroundColor(this.sheetTint)
        .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode })
        .border({ width: 0.9, color: this.colors.borderStrong })
        .shadow({ radius: 34, color: this.colors.scrimMedium, offsetY: -8 })
        .transition(
          TransitionEffect.asymmetric(
            TransitionEffect.move(TransitionEdge.BOTTOM)
              .combine(TransitionEffect.OPACITY)
              .animation({ curve: curves.interpolatingSpring(0, 1, 240, 26) }),
            TransitionEffect.move(TransitionEdge.BOTTOM)
              .combine(TransitionEffect.OPACITY)
              .animation({ duration: 220, curve: Curve.EaseIn })
          )
        )
      }
    }
    .width('100%')
    .height('100%')
  }
}
