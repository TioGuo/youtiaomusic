import {
  ArtistDetail,
  artistText,
  mediaUrl,
  PlaylistSummary,
  Song
} from '../Catalog'
import { DARK_THEME_COLORS, ThemeColors } from '../ThemeTokens'

@Component
export struct ExplicitBadgeView {
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  @Prop compact: boolean = true

  build() {
    Text('E')
      .fontSize(this.compact ? 9.5 : 10.5)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.colors.bgPrimary)
      .textAlign(TextAlign.Center)
      .width(this.compact ? 14 : 16)
      .height(this.compact ? 14 : 16)
      .borderRadius(this.compact ? 3.5 : 4)
      .backgroundColor(this.colors.textMuted)
      .flexShrink(0)
  }
}

@Component
export struct TrackRowView {
  @Prop song: Song = { id: 0, name: '', ar: [], al: { name: '', picUrl: '' }, dt: 0 }
  @Prop index: number = 0
  @Prop showIndex: boolean = false
  @Prop active: boolean = false
  @Prop liked: boolean = false
  @Prop downloaded: boolean = false
  @Prop accent: string = '#FF9EAE'
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onPlay: () => void = () => {}
  onEnqueue: () => void = () => {}
  onToggleLike: () => void = () => {}

  build() {
    Row({ space: 10 }) {
      if (this.showIndex) {
        if (this.active) {
          Column() {
            SymbolGlyph($r('sys.symbol.waveform'))
              .fontSize(17)
              .fontColor([this.accent])
          }
          .width(36)
          .alignItems(HorizontalAlign.Center)
        } else {
          Text(String(this.index + 1))
            .fontSize(12)
            .minFontSize(10)
            .maxFontSize(12)
            .maxLines(1)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors.textFaint)
            .width(36)
            .textAlign(TextAlign.Center)
        }
      }

      Stack({ alignContent: Alignment.Center }) {
        Image(mediaUrl(this.song.al.picUrl, 160))
          .width(48)
          .height(48)
          .borderRadius(10)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.colors.surfaceSolid)
        if (!this.showIndex && this.active) {
          Column() {
            SymbolGlyph($r('sys.symbol.waveform'))
              .fontSize(20)
              .fontColor([this.accent])
          }
          .width(48)
          .height(48)
          .borderRadius(10)
          .backgroundColor(this.colors.shadowColor)
          .justifyContent(FlexAlign.Center)
        }
      }

      Column({ space: 3 }) {
        Row({ space: 5 }) {
          Text(this.song.name)
            .fontSize(15)
            .fontWeight(this.active ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.active ? this.accent : this.colors.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (this.downloaded) {
            SymbolGlyph($r('sys.symbol.checkmark_circle_fill_1'))
              .fontSize(13)
              .fontColor([this.colors.statusSuccess])
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 5 }) {
          if (this.song.explicit === true) {
            ExplicitBadgeView({ colors: this.colors, compact: true })
          }
          Text(this.song.al.name ? `${artistText(this.song)} · ${this.song.al.name}` : artistText(this.song))
            .fontSize(12)
            .fontColor(this.colors.textMuted)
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
        SymbolGlyph($r('sys.symbol.plus_circle'))
          .fontSize(18)
          .fontColor([this.colors.textFaint])
      }
      .width(30)
      .height(34)
      .justifyContent(FlexAlign.Center)
      .onClick(() => { this.onEnqueue() })

      Column() {
        SymbolGlyph(this.liked ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
          .fontSize(19)
          .fontColor([this.liked ? this.accent : this.colors.textFaint])
      }
      .width(32)
      .height(34)
      .justifyContent(FlexAlign.Center)
      .onClick(() => { this.onToggleLike() })
    }
    .width('100%')
    .padding({ left: 10, right: 6, top: 7, bottom: 7 })
    .borderRadius(14)
    .backgroundColor(this.active ? this.colors.surfaceCard : Color.Transparent)
    .onClick(() => { this.onPlay() })
  }
}

@Component
export struct PlaylistShelfView {
  @Prop title: string = ''
  @Prop items: PlaylistSummary[] = []
  @Prop compact: boolean = false
  @Prop padLeft: number = 20
  @Prop padRight: number = 20
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onOpenPlaylist: (pl: PlaylistSummary) => void = () => {}

  build() {
    Column({ space: this.compact ? 10 : 12 }) {
      Text(this.title)
        .fontSize(this.compact ? 17 : 19)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.colors.textPrimary)
        .width('100%')
        .padding({ left: this.padLeft, right: this.padRight })

      Scroll() {
        Row({ space: this.compact ? 12 : 14 }) {
          ForEach(this.items, (item: PlaylistSummary) => {
            Column({ space: this.compact ? 6 : 8 }) {
              Image(item.cover)
                .width(this.compact ? 116 : 142)
                .height(this.compact ? 116 : 142)
                .borderRadius(this.compact ? 12 : 14)
                .objectFit(ImageFit.Cover)
                .backgroundColor(this.colors.surfaceSolid)

              Text(item.name)
                .fontSize(this.compact ? 12 : 13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors.textBody)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .lineHeight(this.compact ? 16 : 18)
                .width(this.compact ? 116 : 142)
            }
            .alignItems(HorizontalAlign.Start)
            .onClick(() => { this.onOpenPlaylist(item) })
          }, (item: PlaylistSummary) => String(item.id))
        }
        .padding({ left: this.padLeft, right: this.padRight })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
  }
}

@Component
export struct LibraryPlaylistRowView {
  @Prop playlist: PlaylistSummary = { id: 0, name: '', cover: '', subtitle: '', playCount: 0 }
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onOpen: (pl: PlaylistSummary) => void = () => {}

  build() {
    Row({ space: 12 }) {
      Image(this.playlist.cover)
        .width(56)
        .height(56)
        .borderRadius(12)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.colors.surfaceSolid)
      Column({ space: 3 }) {
        Text(this.playlist.name)
          .fontSize(15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.playlist.subtitle)
          .fontSize(12)
          .fontColor(this.colors.textMuted)
          .maxLines(1)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(18).fontColor([this.colors.textFaint])
    }
    .width('100%')
    .padding({ left: 4, right: 4, top: 6, bottom: 6 })
    .borderRadius(12)
    .onClick(() => { this.onOpen(this.playlist) })
  }
}

@Component
export struct ArtistDetailView {
  @Prop artist: ArtistDetail | null = null
  @Prop loading: boolean = false
  @Prop errorText: string = ''
  @Prop currentSongId: number = -1
  @Prop likedIds: number[] = []
  @Prop downloadIds: number[] = []
  @Prop safeTop: number = 38
  @Prop safeLeft: number = 0
  @Prop safeRight: number = 0
  @Prop isLandscapePhone: boolean = false
  @Prop bottomPad: number = 140
  @Prop accent: string = '#FF9EAE'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onClose: () => void = () => {}
  onPlayList: (songs: Song[], index: number, shuffle: boolean) => void = () => {}
  onEnqueue: (song: Song) => void = () => {}
  onToggleLike: (song: Song) => void = () => {}

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Row({ space: 12 }) {
          Column() {
            SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(22).fontColor([this.colors.textPrimary])
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.colors.bgGlassDock)
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
          .border({ width: 0.8, color: this.colors.borderStrong })
          .onClick(() => { this.onClose() })

          Text(this.artist?.name ?? '')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.textPrimary)
            .maxLines(1)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({
          left: this.isLandscapePhone ? Math.max(16, this.safeLeft + 10) : 16,
          right: this.isLandscapePhone ? Math.max(16, this.safeRight + 10) : 16,
          top: this.isLandscapePhone ? Math.max(10, this.safeTop > 0 ? 8 : 10) : this.safeTop + 10
        })

        Column({ space: 12 }) {
          Image(this.artist?.cover ?? '')
            .width(140)
            .height(140)
            .borderRadius(70)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.colors.surfaceSolid)
            .shadow({ radius: 28, color: this.colors.shadowColor, offsetY: 10 })

          Text(this.artist?.name ?? '')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.textPrimary)

          if ((this.artist?.description ?? '').length > 0) {
            Text(this.artist?.description ?? '')
              .fontSize(12)
              .fontColor(this.colors.textMuted)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
          }

          Row({ space: 12 }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.play_fill')).fontSize(16).fontColor([this.colors.onAccent])
              Text('播放热门单曲').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.onAccent)
            }
            .height(42)
            .padding({ left: 22, right: 22 })
            .borderRadius(21)
            .backgroundColor(this.accent)
            .onClick(() => { this.onPlayList(this.artist?.songs ?? [], 0, false) })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.shuffle')).fontSize(16).fontColor([this.colors.textPrimary])
              Text('随机').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.colors.textPrimary)
            }
            .height(42)
            .padding({ left: 18, right: 18 })
            .borderRadius(21)
            .backgroundColor(this.colors.bgGlassCard)
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
            .border({ width: 0.8, color: this.colors.borderStrong })
            .onClick(() => { this.onPlayList(this.artist?.songs ?? [], 0, true) })
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)

        if (this.loading) {
          Column({ space: 10 }) {
            LoadingProgress().width(32).height(32).color(this.accent)
            Text('正在加载艺人作品…').fontSize(13).fontColor(this.colors.textMuted)
          }
          .width('100%')
          .padding({ top: 32, bottom: 32 })
        } else if (this.errorText) {
          Text(this.errorText).fontSize(14).fontColor(this.colors.textSecondary).padding({ top: 32 })
        } else {
          Column({ space: 2 }) {
            ForEach(this.artist?.songs ?? [], (song: Song, idx: number) => {
              TrackRowView({
                song: song,
                index: idx,
                showIndex: true,
                active: this.currentSongId === song.id,
                liked: this.likedIds.indexOf(song.id) >= 0,
                downloaded: this.downloadIds.indexOf(song.id) >= 0,
                accent: this.accent,
                colors: this.colors,
                onPlay: () => { this.onPlayList(this.artist?.songs ?? [], idx, false) },
                onEnqueue: () => { this.onEnqueue(song) },
                onToggleLike: () => { this.onToggleLike(song) }
              })
            }, (song: Song) => 'art-' + (this.artist?.id ?? 0) + '-' + song.id)
          }
          .padding({
            left: this.isLandscapePhone ? Math.max(8, this.safeLeft + 6) : 8,
            right: this.isLandscapePhone ? Math.max(8, this.safeRight + 6) : 8
          })
        }
      }
      .width('100%')
      .padding({ bottom: this.bottomPad })
    }
    .align(Alignment.Top)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
