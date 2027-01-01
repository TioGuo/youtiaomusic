import { artistText, mediaUrl, Song } from '../Catalog'
import { DARK_THEME_COLORS, ThemeColors } from '../ThemeTokens'
import { TabItem } from '../UiModels'
import { ExplicitBadgeView } from './TrackComponents'

@Component
export struct FloatingMiniPlayerView {
  @Prop compact: boolean = false
  @Prop song: Song | null = null
  @Prop liked: boolean = false
  @Prop playing: boolean = false
  @Prop heartTrigger: number = -1
  @Prop playTrigger: number = -1
  @Prop progressRatio: number = 0
  @Prop accent: string = '#FF9EAE'
  @Prop glassTint: string = '#B8231E2C'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onToggleLike: (song: Song) => void = () => {}
  onTogglePlay: () => void = () => {}
  onNext: () => void = () => {}
  onExpand: () => void = () => {}

  build() {
    if (this.song) {
      Stack({ alignContent: Alignment.BottomStart }) {
        Row({ space: this.compact ? 9 : 11 }) {
          Image(mediaUrl(this.song.al.picUrl, 160))
            .width(this.compact ? 38 : 44)
            .height(this.compact ? 38 : 44)
            .borderRadius(this.compact ? 9 : 10)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.colors.surfaceSolid)
            .shadow({ radius: 10, color: this.colors.scrimLight, offsetY: 3 })

          Column({ space: 2 }) {
            Text(this.song.name)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
              .width('100%')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.MARQUEE })
            Row({ space: 5 }) {
              if (this.song.explicit === true) {
                ExplicitBadgeView({ colors: this.colors, compact: true })
              }
              Text(artistText(this.song))
                .fontSize(12)
                .fontColor(this.colors.textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Column() {
            SymbolGlyph(this.liked ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
              .fontSize(21)
              .fontColor([this.liked ? this.accent : this.colors.textBody])
              .symbolEffect(new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP), this.heartTrigger)
          }
          .width(36)
          .height(36)
          .justifyContent(FlexAlign.Center)
          .onClick(() => {
            if (this.song) this.onToggleLike(this.song)
          })

          Column() {
            SymbolGlyph(this.playing ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
              .fontSize(this.compact ? 20 : 22)
              .fontColor([this.colors.textPrimary])
              .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), this.playTrigger)
          }
          .width(this.compact ? 34 : 38)
          .height(this.compact ? 34 : 38)
          .borderRadius(this.compact ? 17 : 19)
          .backgroundColor(this.colors.surfaceElevated)
          .justifyContent(FlexAlign.Center)
          .onClick(() => { this.onTogglePlay() })

          Column() {
            SymbolGlyph($r('sys.symbol.forward_end_fill')).fontSize(19).fontColor([this.colors.textBody])
          }
          .width(34)
          .height(34)
          .justifyContent(FlexAlign.Center)
          .onClick(() => { this.onNext() })
        }
        .width('100%')
        .height(this.compact ? 54 : 62)
        .padding({ left: this.compact ? 9 : 10, right: this.compact ? 9 : 10 })
        .onClick(() => { this.onExpand() })

        Row() {
          Row()
            .width(`${Math.round(this.progressRatio * 1000) / 10}%`)
            .height(2.5)
            .borderRadius(2)
            .backgroundColor(this.accent)
        }
        .width('100%')
        .height(2.5)
        .backgroundColor(this.colors.surfaceCard)
        .padding({ left: 14, right: 14 })
      }
      .width('100%')
      .height(this.compact ? 54 : 62)
      .borderRadius(this.compact ? 27 : 20)
      .clip(true)
      .backgroundColor(this.glassTint)
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode, adaptiveColor: AdaptiveColor.AVERAGE })
      .border({ width: 0.9, color: this.colors.surfaceStrong })
      .shadow({ radius: 24, color: this.colors.shadowColor, offsetY: 8 })
      .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 20 })))
    }
  }
}

@Component
export struct FloatingGlassDockView {
  @Prop compact: boolean = false
  @Prop tabs: TabItem[] = []
  @Prop activeTab: number = 0
  @Prop tabPulse: number = -1
  @Prop pillWidth: number = 140
  @Prop pillOffset: number = 0
  @Prop accent: string = '#FF9EAE'
  @Prop dockTint: string = '#C4211D2B'
  @Prop lightColor: string = '#44FF9EAE'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onSwitchTab: (index: number) => void = () => {}
  onMeasureWidth: (width: number) => void = () => {}

  build() {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width(this.pillWidth)
        .height(this.compact ? 42 : 50)
        .borderRadius(this.compact ? 21 : 25)
        .backgroundColor(this.colors.surfaceElevated)
        .border({ width: 0.8, color: this.colors.borderStrong })
        .shadow({ radius: 12, color: this.lightColor, offsetY: 2 })
        .translate({ x: this.pillOffset })

      Row() {
        ForEach(this.tabs, (tab: TabItem) => {
          Column({ space: this.compact ? 2 : 3 }) {
            SymbolGlyph(this.activeTab === tab.index ? tab.activeIcon : tab.icon)
              .fontSize(this.compact ? 18 : 21)
              .fontColor([this.activeTab === tab.index ? this.accent : this.colors.textSecondary])
              .symbolEffect(
                new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
                this.activeTab === tab.index ? this.tabPulse : -1
              )
            Text(tab.label)
              .fontSize(10)
              .fontWeight(this.activeTab === tab.index ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.activeTab === tab.index ? this.colors.textPrimary : this.colors.textSecondary)
          }
          .layoutWeight(1)
          .height(this.compact ? 42 : 50)
          .justifyContent(FlexAlign.Center)
          .onClick(() => { this.onSwitchTab(tab.index) })
        }, (tab: TabItem) => String(tab.index))
      }
      .width('100%')
      .height(this.compact ? 42 : 50)
    }
    .width('100%')
    .height(this.compact ? 54 : 62)
    .padding({ left: 6, right: 6 })
    .borderRadius(this.compact ? 27 : 31)
    .clip(true)
    .backgroundColor(this.dockTint)
    .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode, adaptiveColor: AdaptiveColor.AVERAGE })
    .border({ width: 0.9, color: this.colors.borderStrong })
    .shadow({ radius: 28, color: this.colors.scrimMedium, offsetY: 10 })
    .onAreaChange((_: Area, area: Area) => {
      const measured = Number(area.width)
      if (measured > 0) this.onMeasureWidth(measured)
    })
  }
}
