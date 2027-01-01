import { webview } from '@kit.ArkWeb'
import {
  AccountInfo,
  Artist,
  artistText,
  DownloadedItem,
  findFmChannel,
  FM_CHANNELS,
  FmChannelOption,
  mediaUrl,
  PlaylistDetail,
  PlaylistSummary,
  SearchKind,
  Song
} from '../Catalog'
import { DARK_THEME_COLORS, ThemeColors } from '../ThemeTokens'
import { SongListDataSource } from '../UiModels'
import { ExplicitBadgeView, LibraryPlaylistRowView, PlaylistShelfView, TrackRowView } from './TrackComponents'

@Component
export struct HomeTabView {
  @Prop greeting: string = '你好'
  @Prop account: AccountInfo | null = null
  @Prop query: string = ''
  @Prop searchKind: SearchKind = 'tracks'
  @Prop searching: boolean = false
  @Prop searchMessage: string = ''
  @Prop songResults: Song[] = []
  @Prop artistResults: Artist[] = []
  @Prop playlistResults: PlaylistSummary[] = []
  @Prop recognizeOpen: boolean = false
  @Prop recognizeBusy: boolean = false
  @Prop recognizeText: string = ''
  @Prop dailySongs: Song[] = []
  @Prop heartbeatActive: boolean = false
  @Prop fmActive: boolean = false
  @Prop fmLoading: boolean = false
  @Prop fmChannelId: string = 'default'
  @Prop homeLoading: boolean = false
  @Prop homeError: string = ''
  @Prop recommendedPlaylists: PlaylistSummary[] = []
  @Prop topCharts: PlaylistSummary[] = []
  @Prop newSongs: Song[] = []
  @Prop currentSongId: number = -1
  @Prop likedIds: number[] = []
  @Prop downloadIds: number[] = []
  @Prop safeTop: number = 38
  @Prop safeLeft: number = 0
  @Prop safeRight: number = 0
  @Prop isLandscapePhone: boolean = false
  @Prop syncConnected: boolean = false
  @Prop bottomPad: number = 140
  @Prop accent: string = '#FF9EAE'
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  fingerprintController: webview.WebviewController = new webview.WebviewController()
  onOpenSync: () => void = () => {}
  onOpenSettings: () => void = () => {}
  onOpenLogin: () => void = () => {}
  onQueryChange: (val: string) => void = () => {}
  onRunSearch: () => void = () => {}
  onClearSearch: () => void = () => {}
  onSelectSearchKind: (kind: SearchKind) => void = () => {}
  onToggleRecognize: () => void = () => {}
  onIdentify: (source: string) => void = () => {}
  onCancelRecognize: () => void = () => {}
  onOpenDaily: () => void = () => {}
  onStartHeartbeat: () => void = () => {}
  onSelectFmChannel: (channelId: string) => void = () => {}
  onTrashFm: () => void = () => {}
  onReloadHome: () => void = () => {}
  onOpenPlaylist: (pl: PlaylistSummary) => void = () => {}
  onOpenArtist: (id: number, name: string, cover: string) => void = () => {}
  onPlayList: (songs: Song[], index: number, shuffle: boolean) => void = () => {}
  onEnqueue: (song: Song) => void = () => {}
  onToggleLike: (song: Song) => void = () => {}

  private hLeft(): number {
    return this.isLandscapePhone ? Math.max(20, this.safeLeft + 10) : 20
  }

  private hRight(): number {
    return this.isLandscapePhone ? Math.max(20, this.safeRight + 10) : 20
  }

  private evenIndexes(count: number): number[] {
    const out: number[] = []
    for (let i = 0; i < count; i += 2) out.push(i)
    return out
  }

  @Builder
  private accountAction() {
    Row({ space: 8 }) {
      Column() {
        SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
          .fontSize(17)
          .fontColor([this.syncConnected ? this.colors.onAccent : this.accent])
      }
      .width(34)
      .height(34)
      .borderRadius(17)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.syncConnected ? this.accent : this.colors.surfaceCard)
      .onClick(() => { this.onOpenSync() })

      if (this.account) {
        if (this.account.avatar) {
          Image(this.account.avatar)
            .width(34)
            .height(34)
            .borderRadius(17)
            .objectFit(ImageFit.Cover)
            .onClick(() => { this.onOpenSettings() })
        } else {
          Column() {
            SymbolGlyph($r('sys.symbol.gearshape'))
              .fontSize(18)
              .fontColor([this.colors.textBody])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.colors.surfaceCard)
          .onClick(() => { this.onOpenSettings() })
        }
      } else {
        Text('登录')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors.onAccent)
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .borderRadius(16)
          .backgroundColor(this.accent)
          .onClick(() => { this.onOpenLogin() })
      }
    }
  }

  @Builder
  private searchBar(compact: boolean) {
    Row({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(compact ? 16 : 17)
        .fontColor([this.colors.textMuted])
      TextInput({ text: this.query, placeholder: '搜索歌曲、歌手或歌单' })
        .placeholderColor(this.colors.textFaint)
        .fontColor(this.colors.textPrimary)
        .fontSize(compact ? 13 : 14)
        .caretColor(this.accent)
        .backgroundColor(Color.Transparent)
        .layoutWeight(1)
        .height(compact ? 36 : 40)
        .padding(0)
        .enterKeyType(EnterKeyType.Search)
        .onChange((val: string) => { this.onQueryChange(val) })
        .onSubmit(() => { this.onRunSearch() })
      Column() {
        SymbolGlyph($r('sys.symbol.waveform'))
          .fontSize(compact ? 16 : 17)
          .fontColor([this.recognizeOpen ? this.colors.onAccent : this.accent])
      }
      .width(28)
      .height(28)
      .borderRadius(14)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.recognizeOpen ? this.accent : Color.Transparent)
      .onClick(() => { this.onToggleRecognize() })
      if (this.query.length > 0) {
        SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
          .fontSize(16)
          .fontColor([this.colors.textFaint])
          .onClick(() => { this.onClearSearch() })
      }
    }
    .width('100%')
    .height(compact ? 38 : 42)
    .padding({ left: 14, right: 10 })
    .borderRadius(compact ? 19 : 21)
    .backgroundColor(this.colors.surfaceSubtle)
  }

  @Builder
  private searchKindChip(label: string, kind: SearchKind) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.searchKind === kind ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.searchKind === kind ? this.colors.onAccent : this.colors.textBody)
      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
      .borderRadius(16)
      .backgroundColor(this.searchKind === kind ? this.accent : this.colors.surfaceCard)
      .onClick(() => { this.onSelectSearchKind(kind) })
  }

  build() {
    Scroll() {
      Column({ space: this.isLandscapePhone ? 14 : 20 }) {
        if (this.isLandscapePhone) {
          Row({ space: 14 }) {
            Text(this.greeting)
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)

            Column() {
              this.searchBar(true)
            }
            .layoutWeight(1)
            .constraintSize({ maxWidth: 420 })

            Blank()

            this.accountAction()
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ left: this.hLeft(), right: this.hRight(), top: Math.max(10, this.safeTop > 0 ? 8 : 10) })
        } else {
          Row({ space: 12 }) {
            Text(this.greeting)
              .fontSize(28)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
              .layoutWeight(1)

            this.accountAction()
          }
          .width('100%')
          .padding({ left: 20, right: 20, top: this.safeTop + 14 })

          Column() {
            this.searchBar(false)
          }
          .width('100%')
          .padding({ left: 20, right: 20 })
        }

        if (this.query.trim().length > 0) {
          Column({ space: 12 }) {
            Row({ space: 8 }) {
              this.searchKindChip('歌曲', 'tracks')
              this.searchKindChip('歌手', 'artists')
              this.searchKindChip('歌单', 'playlists')
            }
            .width('100%')
            .padding({ left: this.hLeft(), right: this.hRight() })

            if (this.searching) {
              Column({ space: 10 }) {
                LoadingProgress().width(30).height(30).color(this.accent)
                Text('搜索中…').fontSize(13).fontColor(this.colors.textMuted)
              }
              .width('100%')
              .padding({ top: 36, bottom: 36 })
            } else if (this.searchMessage) {
              Text(this.searchMessage)
                .fontSize(13)
                .fontColor(this.colors.textMuted)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 32, bottom: 32 })
            } else if (this.searchKind === 'tracks' && this.songResults.length > 0) {
              if (this.isLandscapePhone) {
                Column({ space: 4 }) {
                  ForEach(this.evenIndexes(this.songResults.length), (pairIdx: number) => {
                    Row({ space: 10 }) {
                      Column() {
                        TrackRowView({
                          song: this.songResults[pairIdx],
                          index: pairIdx,
                          showIndex: false,
                          active: this.currentSongId === this.songResults[pairIdx].id,
                          liked: this.likedIds.indexOf(this.songResults[pairIdx].id) >= 0,
                          downloaded: this.downloadIds.indexOf(this.songResults[pairIdx].id) >= 0,
                          accent: this.accent,
                          colors: this.colors,
                          onPlay: () => { this.onPlayList(this.songResults, pairIdx, false) },
                          onEnqueue: () => { this.onEnqueue(this.songResults[pairIdx]) },
                          onToggleLike: () => { this.onToggleLike(this.songResults[pairIdx]) }
                        })
                      }.layoutWeight(1)
                      if (pairIdx + 1 < this.songResults.length) {
                        Column() {
                          TrackRowView({
                            song: this.songResults[pairIdx + 1],
                            index: pairIdx + 1,
                            showIndex: false,
                            active: this.currentSongId === this.songResults[pairIdx + 1].id,
                            liked: this.likedIds.indexOf(this.songResults[pairIdx + 1].id) >= 0,
                            downloaded: this.downloadIds.indexOf(this.songResults[pairIdx + 1].id) >= 0,
                            accent: this.accent,
                            colors: this.colors,
                            onPlay: () => { this.onPlayList(this.songResults, pairIdx + 1, false) },
                            onEnqueue: () => { this.onEnqueue(this.songResults[pairIdx + 1]) },
                            onToggleLike: () => { this.onToggleLike(this.songResults[pairIdx + 1]) }
                          })
                        }.layoutWeight(1)
                      } else {
                        Column().layoutWeight(1)
                      }
                    }
                    .width('100%')
                  }, (pairIdx: number) => 'hsp-' + pairIdx + '-' + this.songResults[pairIdx].id)
                }
                .padding({ left: Math.max(10, this.hLeft() - 10), right: Math.max(10, this.hRight() - 10) })
              } else {
                Column({ space: 2 }) {
                  ForEach(this.songResults, (song: Song, idx: number) => {
                    TrackRowView({
                      song: song,
                      index: idx,
                      showIndex: false,
                      active: this.currentSongId === song.id,
                      liked: this.likedIds.indexOf(song.id) >= 0,
                      downloaded: this.downloadIds.indexOf(song.id) >= 0,
                      accent: this.accent,
                      colors: this.colors,
                      onPlay: () => { this.onPlayList(this.songResults, idx, false) },
                      onEnqueue: () => { this.onEnqueue(song) },
                      onToggleLike: () => { this.onToggleLike(song) }
                    })
                  }, (song: Song) => 'hs-' + song.id)
                }
                .padding({ left: 10, right: 10 })
              }
            } else if (this.searchKind === 'artists' && this.artistResults.length > 0) {
              Column({ space: 6 }) {
                ForEach(this.artistResults, (artist: Artist) => {
                  Row({ space: 12 }) {
                    Image(artist.cover ?? '')
                      .width(48)
                      .height(48)
                      .borderRadius(24)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(this.colors.surfaceSolid)
                    Text(artist.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors.textPrimary)
                      .maxLines(1)
                      .layoutWeight(1)
                    SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.colors.textFaint])
                  }
                  .width('100%')
                  .padding({ left: 20, right: 20, top: 6, bottom: 6 })
                  .onClick(() => {
                    if (artist.id) this.onOpenArtist(artist.id, artist.name, artist.cover ?? '')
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
                      .backgroundColor(this.colors.surfaceSolid)
                    Column({ space: 2 }) {
                      Text(pl.name)
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.colors.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(pl.subtitle)
                        .fontSize(12)
                        .fontColor(this.colors.textMuted)
                        .maxLines(1)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.colors.textFaint])
                  }
                  .width('100%')
                  .padding({ left: 20, right: 20, top: 6, bottom: 6 })
                  .onClick(() => { this.onOpenPlaylist(pl) })
                }, (pl: PlaylistSummary) => 'hp-' + pl.id)
              }
            } else {
              Text('按回车键开始搜索')
                .fontSize(13)
                .fontColor(this.colors.textFaint)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 32, bottom: 32 })
            }
          }
          .width('100%')
        } else {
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
                    .fontColor([this.accent])
                }
                .width(44)
                .height(44)
                .borderRadius(10)
                .backgroundColor(this.colors.surfaceCard)
                .justifyContent(FlexAlign.Center)
              }
              Column({ space: 2 }) {
                Text(this.account ? '每日推荐' : '登录网易云')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.colors.textPrimary)
                  .maxLines(1)
                Text(this.account ? `${this.dailySongs.length} 首专属日推` : '同步歌单与红心')
                  .fontSize(11)
                  .fontColor(this.colors.textMuted)
                  .maxLines(1)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .layoutWeight(this.isLandscapePhone ? 3 : 1)
            .height(this.isLandscapePhone ? 54 : 62)
            .padding({ left: 10, right: 12 })
            .borderRadius(16)
            .backgroundColor(this.colors.surfaceSubtle)
            .border({ width: 0.7, color: this.colors.borderSubtle })
            .onClick(() => {
              if (this.account) {
                this.onOpenDaily()
              } else {
                this.onOpenLogin()
              }
            })

            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.waveform_path_ecg_heart'))
                .fontSize(20)
                .fontColor([this.heartbeatActive ? this.colors.onAccent : this.accent])
              Text(this.isLandscapePhone ? '心动模式' : '心动')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.heartbeatActive ? this.colors.onAccent : this.colors.textPrimary)
            }
            .layoutWeight(this.isLandscapePhone ? 2 : 0)
            .justifyContent(FlexAlign.Center)
            .height(this.isLandscapePhone ? 54 : 62)
            .padding({ left: 16, right: 18 })
            .borderRadius(16)
            .backgroundColor(this.heartbeatActive ? this.accent : this.colors.surfaceSubtle)
            .border({ width: 0.7, color: this.heartbeatActive ? Color.Transparent : this.colors.borderSubtle })
            .onClick(() => { this.onStartHeartbeat() })
          }
          .width('100%')
          .padding({ left: this.hLeft(), right: this.hRight() })

          Column() {
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
                  .fontSize(16)
                  .fontColor([this.fmActive ? this.accent : this.colors.textSecondary])
                Text('私人 FM')
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.colors.textPrimary)
                Text(this.fmActive ? `· ${findFmChannel(this.fmChannelId).label}` : findFmChannel(this.fmChannelId).description)
                  .fontSize(11)
                  .fontColor(this.fmActive ? this.accent : this.colors.textMuted)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                if (this.fmActive) {
                  Text('不喜欢')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.colors.textSecondary)
                    .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                    .borderRadius(12)
                    .backgroundColor(this.colors.surfaceCard)
                    .onClick(() => { this.onTrashFm() })
                }
                Text(this.fmLoading ? '加载中…' : (this.fmActive ? '换一批' : '收听'))
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.fmActive ? this.colors.onAccent : this.accent)
                  .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                  .borderRadius(12)
                  .backgroundColor(this.fmActive ? this.accent : this.colors.surfaceCard)
                  .onClick(() => { this.onSelectFmChannel(this.fmChannelId) })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Scroll() {
                Row({ space: 8 }) {
                  ForEach(FM_CHANNELS, (channel: FmChannelOption) => {
                    Text(channel.label)
                      .fontSize(12)
                      .fontWeight(this.fmChannelId === channel.id && this.fmActive ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.fmChannelId === channel.id && this.fmActive ? this.colors.onAccent : this.colors.textBody)
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                      .borderRadius(14)
                      .backgroundColor(this.fmChannelId === channel.id && this.fmActive ? this.accent : this.colors.surfaceCard)
                      .border({
                        width: 0.7,
                        color: this.fmChannelId === channel.id && !this.fmActive ? this.accent : Color.Transparent
                      })
                      .onClick(() => { this.onSelectFmChannel(channel.id) })
                  }, (channel: FmChannelOption) => 'fm-' + channel.id)
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(16)
            .backgroundColor(this.colors.surfaceSubtle)
            .border({ width: 0.7, color: this.fmActive ? this.accent : this.colors.borderSubtle })
          }
          .width('100%')
          .padding({ left: this.hLeft(), right: this.hRight() })

          if (this.homeLoading) {
            Column({ space: 12 }) {
              LoadingProgress().width(32).height(32).color(this.accent)
              Text('正在加载…').fontSize(13).fontColor(this.colors.textFaint)
            }
            .width('100%')
            .padding({ top: 44, bottom: 44 })
          } else if (this.homeError) {
            Column({ space: 14 }) {
              Text(this.homeError).fontSize(14).fontColor(this.colors.textSecondary)
              Button('重试')
                .fontSize(13)
                .fontColor(this.colors.onAccent)
                .backgroundColor(this.accent)
                .borderRadius(18)
                .padding({ left: 22, right: 22, top: 8, bottom: 8 })
                .onClick(() => { this.onReloadHome() })
            }
            .width('100%')
            .padding({ top: 44, bottom: 44 })
          } else {
            if (this.recommendedPlaylists.length > 0) {
              PlaylistShelfView({
                title: '推荐歌单',
                items: this.recommendedPlaylists,
                compact: this.isLandscapePhone,
                padLeft: this.hLeft(),
                padRight: this.hRight(),
                colors: this.colors,
                onOpenPlaylist: (pl: PlaylistSummary) => { this.onOpenPlaylist(pl) }
              })
            }

            if (this.topCharts.length > 0) {
              PlaylistShelfView({
                title: '热门榜单',
                items: this.topCharts,
                compact: this.isLandscapePhone,
                padLeft: this.hLeft(),
                padRight: this.hRight(),
                colors: this.colors,
                onOpenPlaylist: (pl: PlaylistSummary) => { this.onOpenPlaylist(pl) }
              })
            }

            if (this.newSongs.length > 0) {
              Column({ space: 10 }) {
                Row() {
                  Text('新歌推荐')
                    .fontSize(this.isLandscapePhone ? 17 : 19)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.colors.textPrimary)
                    .layoutWeight(1)
                  Text('播放全部')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.accent)
                    .onClick(() => { this.onPlayList(this.newSongs, 0, false) })
                }
                .width('100%')
                .padding({ left: this.hLeft(), right: this.hRight() })

                if (this.isLandscapePhone) {
                  Column({ space: 4 }) {
                    ForEach(this.evenIndexes(Math.min(8, this.newSongs.length)), (pairIdx: number) => {
                      Row({ space: 10 }) {
                        Column() {
                          TrackRowView({
                            song: this.newSongs[pairIdx],
                            index: pairIdx,
                            showIndex: false,
                            active: this.currentSongId === this.newSongs[pairIdx].id,
                            liked: this.likedIds.indexOf(this.newSongs[pairIdx].id) >= 0,
                            downloaded: this.downloadIds.indexOf(this.newSongs[pairIdx].id) >= 0,
                            accent: this.accent,
                            colors: this.colors,
                            onPlay: () => { this.onPlayList(this.newSongs, pairIdx, false) },
                            onEnqueue: () => { this.onEnqueue(this.newSongs[pairIdx]) },
                            onToggleLike: () => { this.onToggleLike(this.newSongs[pairIdx]) }
                          })
                        }.layoutWeight(1)
                        if (pairIdx + 1 < Math.min(8, this.newSongs.length)) {
                          Column() {
                            TrackRowView({
                              song: this.newSongs[pairIdx + 1],
                              index: pairIdx + 1,
                              showIndex: false,
                              active: this.currentSongId === this.newSongs[pairIdx + 1].id,
                              liked: this.likedIds.indexOf(this.newSongs[pairIdx + 1].id) >= 0,
                              downloaded: this.downloadIds.indexOf(this.newSongs[pairIdx + 1].id) >= 0,
                              accent: this.accent,
                              colors: this.colors,
                              onPlay: () => { this.onPlayList(this.newSongs, pairIdx + 1, false) },
                              onEnqueue: () => { this.onEnqueue(this.newSongs[pairIdx + 1]) },
                              onToggleLike: () => { this.onToggleLike(this.newSongs[pairIdx + 1]) }
                            })
                          }.layoutWeight(1)
                        } else {
                          Column().layoutWeight(1)
                        }
                      }
                      .width('100%')
                    }, (pairIdx: number) => 'newp-' + pairIdx + '-' + this.newSongs[pairIdx].id)
                  }
                  .padding({ left: Math.max(10, this.hLeft() - 10), right: Math.max(10, this.hRight() - 10) })
                } else {
                  Column({ space: 2 }) {
                    ForEach(this.newSongs.slice(0, 8), (song: Song, idx: number) => {
                      TrackRowView({
                        song: song,
                        index: idx,
                        showIndex: false,
                        active: this.currentSongId === song.id,
                        liked: this.likedIds.indexOf(song.id) >= 0,
                        downloaded: this.downloadIds.indexOf(song.id) >= 0,
                        accent: this.accent,
                        colors: this.colors,
                        onPlay: () => { this.onPlayList(this.newSongs, idx, false) },
                        onEnqueue: () => { this.onEnqueue(song) },
                        onToggleLike: () => { this.onToggleLike(song) }
                      })
                    }, (song: Song) => 'new-' + song.id)
                  }
                  .padding({ left: 10, right: 10 })
                }
              }
              .width('100%')
            }
          }
        }
      }
      .padding({ bottom: this.bottomPad })
    }
    .align(Alignment.Top)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}

@Component
export struct LibraryTabView {
  @Prop account: AccountInfo | null = null
  @Prop likedPlaylist: PlaylistSummary | null = null
  @Prop likedSongsCount: number = 0
  @Prop heartbeatActive: boolean = false
  @Prop recentCount: number = 0
  @Prop downloadsCount: number = 0
  @Prop createdPlaylists: PlaylistSummary[] = []
  @Prop savedPlaylists: PlaylistSummary[] = []
  @Prop safeTop: number = 38
  @Prop safeLeft: number = 0
  @Prop safeRight: number = 0
  @Prop isLandscapePhone: boolean = false
  @Prop bottomPad: number = 140
  @Prop accent: string = '#FF9EAE'
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onOpenLogin: () => void = () => {}
  onOpenCreatePlaylist: () => void = () => {}
  onOpenSettings: () => void = () => {}
  onStartHeartbeat: () => void = () => {}
  onOpenLiked: () => void = () => {}
  onOpenRecent: () => void = () => {}
  onOpenDownloads: () => void = () => {}
  onOpenPlaylist: (pl: PlaylistSummary) => void = () => {}

  private hLeft(): number {
    return this.isLandscapePhone ? Math.max(20, this.safeLeft + 10) : 20
  }

  private hRight(): number {
    return this.isLandscapePhone ? Math.max(20, this.safeRight + 10) : 20
  }

  build() {
    Scroll() {
      Column({ space: this.isLandscapePhone ? 14 : 20 }) {
        Row({ space: 12 }) {
          Text('音乐库')
            .fontSize(this.isLandscapePhone ? 22 : 28)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.textPrimary)
            .layoutWeight(1)

          if (!this.account) {
            Text('登录')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.onAccent)
              .padding({ left: 14, right: 14, top: 7, bottom: 7 })
              .borderRadius(16)
              .backgroundColor(this.accent)
              .onClick(() => { this.onOpenLogin() })
          } else {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(14)
                .fontColor([this.colors.textBody])
              Text('新建')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors.textBody)
            }
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .borderRadius(16)
            .backgroundColor(this.colors.surfaceCard)
            .onClick(() => { this.onOpenCreatePlaylist() })

            if (this.account.avatar) {
              Image(this.account.avatar)
                .width(34)
                .height(34)
                .borderRadius(17)
                .objectFit(ImageFit.Cover)
                .onClick(() => { this.onOpenSettings() })
            }
          }
        }
        .width('100%')
        .padding({
          left: this.hLeft(),
          right: this.hRight(),
          top: this.isLandscapePhone ? Math.max(10, this.safeTop > 0 ? 8 : 10) : this.safeTop + 14
        })

        Column({ space: 12 }) {
          Row({ space: 12 }) {
            Stack({ alignContent: Alignment.Center }) {
              if (this.likedPlaylist !== null && this.likedPlaylist.cover) {
                Image(this.likedPlaylist.cover)
                  .width(56)
                  .height(56)
                  .borderRadius(12)
                  .objectFit(ImageFit.Cover)
                Column()
                  .width(56)
                  .height(56)
                  .borderRadius(12)
                  .backgroundColor(this.colors.scrimLight)
              } else {
                Column()
                  .width(56)
                  .height(56)
                  .borderRadius(12)
                  .linearGradient({
                    angle: 135,
                    colors: [[this.accent, 0], [this.colors.brandAccentFallback, 1]]
                  })
              }
              SymbolGlyph($r('sys.symbol.heart_fill')).fontSize(22).fontColor(['#FFFFFF'])
            }

            Column({ space: 3 }) {
              Text('我喜欢的音乐')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.colors.textPrimary)
              Text(this.likedPlaylist !== null ? this.likedPlaylist.subtitle : `${this.likedSongsCount} 首本机红心`)
                .fontSize(12)
                .fontColor(this.colors.textMuted)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.waveform_path_ecg_heart'))
                .fontSize(15)
                .fontColor([this.heartbeatActive ? this.colors.onAccent : this.accent])
              Text('心动')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.heartbeatActive ? this.colors.onAccent : this.colors.textPrimary)
            }
            .padding({ left: 11, right: 11, top: 6, bottom: 6 })
            .borderRadius(14)
            .backgroundColor(this.heartbeatActive ? this.accent : this.colors.surfaceCard)
            .onClick(() => { this.onStartHeartbeat() })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(16)
          .backgroundColor(this.colors.surfaceSubtle)
          .onClick(() => { this.onOpenLiked() })

          Row({ space: 10 }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.worldclock_fill_1')).fontSize(15).fontColor([this.accent])
              Text(`最近播放 · ${this.recentCount}`).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.colors.textBody)
            }
            .layoutWeight(1)
            .height(40)
            .justifyContent(FlexAlign.Center)
            .borderRadius(12)
            .backgroundColor(this.colors.surfaceSubtle)
            .onClick(() => { this.onOpenRecent() })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.download')).fontSize(15).fontColor([this.colors.statusSuccess])
              Text(`离线下载 · ${this.downloadsCount}`).fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.colors.textBody)
            }
            .layoutWeight(1)
            .height(40)
            .justifyContent(FlexAlign.Center)
            .borderRadius(12)
            .backgroundColor(this.colors.surfaceSubtle)
            .onClick(() => { this.onOpenDownloads() })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: this.hLeft(), right: this.hRight() })

        if (this.createdPlaylists.length > 0) {
          Column({ space: 6 }) {
            Text(`创建的歌单 (${this.createdPlaylists.length})`)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textMuted)
              .width('100%')
              .padding({ left: 4, bottom: 2 })
            ForEach(this.createdPlaylists, (pl: PlaylistSummary) => {
              LibraryPlaylistRowView({
                playlist: pl,
                colors: this.colors,
                onOpen: (target: PlaylistSummary) => { this.onOpenPlaylist(target) }
              })
            }, (pl: PlaylistSummary) => 'cpl-' + pl.id)
          }
          .width('100%')
          .padding({ left: Math.max(16, this.hLeft() - 4), right: Math.max(16, this.hRight() - 4) })
        }

        if (this.savedPlaylists.length > 0) {
          Column({ space: 6 }) {
            Text(`收藏的歌单 (${this.savedPlaylists.length})`)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textMuted)
              .width('100%')
              .padding({ left: 4, bottom: 2 })
            ForEach(this.savedPlaylists, (pl: PlaylistSummary) => {
              LibraryPlaylistRowView({
                playlist: pl,
                colors: this.colors,
                onOpen: (target: PlaylistSummary) => { this.onOpenPlaylist(target) }
              })
            }, (pl: PlaylistSummary) => 'spl-' + pl.id)
          }
          .width('100%')
          .padding({ left: Math.max(16, this.hLeft() - 4), right: Math.max(16, this.hRight() - 4) })
        }

        if (!this.account) {
          Column({ space: 10 }) {
            Text('登录网易云音乐同步个人歌单')
              .fontSize(13)
              .fontColor(this.colors.textMuted)
            Button('立即登录')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.onAccent)
              .backgroundColor(this.accent)
              .borderRadius(18)
              .padding({ left: 22, right: 22, top: 8, bottom: 8 })
              .onClick(() => { this.onOpenLogin() })
          }
          .width('100%')
          .padding({ top: 12, bottom: 12 })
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

@Component
export struct PlaylistDetailView {
  @Prop playlist: PlaylistDetail | null = null
  @Prop loading: boolean = false
  @Prop errorText: string = ''
  @Prop isCreated: boolean = false
  @Prop selectMode: boolean = false
  @Prop filterText: string = ''
  @Prop selectedTrackIds: number[] = []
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
  dataSource: SongListDataSource = new SongListDataSource()
  onClose: () => void = () => {}
  onToggleSelectMode: () => void = () => {}
  onDeletePlaylist: () => void = () => {}
  onPlayList: (songs: Song[], index: number, shuffle: boolean) => void = () => {}
  onFilterChange: (val: string) => void = () => {}
  onClearFilter: () => void = () => {}
  onToggleSelectAll: () => void = () => {}
  onBatchEnqueue: () => void = () => {}
  onBatchAddPlaylist: () => void = () => {}
  onBatchDownload: () => void = () => {}
  onBatchRemove: () => void = () => {}
  onToggleTrackSelection: (songId: number) => void = () => {}
  onEnqueue: (song: Song) => void = () => {}
  onToggleLike: (song: Song) => void = () => {}
  onExportDownload: (song: Song) => void = () => {}
  onRemoveSong: (song: Song) => void = () => {}

  private hLeft(): number {
    return this.isLandscapePhone ? Math.max(16, this.safeLeft + 10) : 16
  }

  private hRight(): number {
    return this.isLandscapePhone ? Math.max(16, this.safeRight + 10) : 16
  }

  build() {
    List({ space: 2 }) {
      ListItem() {
        Column({ space: 16 }) {
          Row({ space: 12 }) {
            Column() {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(22)
                .fontColor([this.colors.textPrimary])
            }
            .width(38)
            .height(38)
            .borderRadius(19)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(this.colors.bgGlassDock)
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
            .border({ width: 0.8, color: this.colors.borderStrong })
            .onClick(() => { this.onClose() })

            Text(this.playlist?.name ?? '')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if ((this.playlist?.tracks.length ?? 0) > 0) {
              Text(this.selectMode ? '完成' : '多选')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.selectMode ? this.colors.onAccent : this.colors.textBody)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .borderRadius(16)
                .backgroundColor(this.selectMode ? this.accent : this.colors.surfaceCard)
                .onClick(() => { this.onToggleSelectMode() })
            }

            if (this.isCreated && !this.selectMode) {
              Column() {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(19)
                  .fontColor([this.colors.statusDanger])
              }
              .width(38)
              .height(38)
              .borderRadius(19)
              .justifyContent(FlexAlign.Center)
              .backgroundColor(this.colors.bgGlassDock)
              .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
              .border({ width: 0.8, color: this.colors.borderStrong })
              .onClick(() => { this.onDeletePlaylist() })
            }
          }
          .width('100%')
          .padding({
            left: this.hLeft(),
            right: this.hRight(),
            top: this.isLandscapePhone ? Math.max(10, this.safeTop > 0 ? 8 : 10) : this.safeTop + 10
          })

          Column({ space: 12 }) {
            Image(this.playlist?.cover ?? '')
              .width(190)
              .height(190)
              .borderRadius(18)
              .objectFit(ImageFit.Cover)
              .backgroundColor(this.colors.surfaceSolid)
              .shadow({ radius: 32, color: this.colors.shadowColor, offsetY: 14 })

            Text(this.playlist?.name ?? '')
              .fontSize(22)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
              .textAlign(TextAlign.Center)
              .maxLines(2)
              .padding({ left: 20, right: 20 })

            if ((this.playlist?.description ?? '').length > 0) {
              Text(this.playlist?.description ?? '')
                .fontSize(13)
                .fontColor(this.colors.textMuted)
                .textAlign(TextAlign.Center)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .padding({ left: 24, right: 24 })
            }

            Row({ space: 12 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.play_fill')).fontSize(16).fontColor([this.colors.onAccent])
                Text('播放全部').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.onAccent)
              }
              .height(42)
              .padding({ left: 22, right: 22 })
              .borderRadius(21)
              .backgroundColor(this.accent)
              .onClick(() => { this.onPlayList(this.playlist?.tracks ?? [], 0, false) })

              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.shuffle')).fontSize(16).fontColor([this.colors.textPrimary])
                Text('随机播放').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.colors.textPrimary)
              }
              .height(42)
              .padding({ left: 20, right: 20 })
              .borderRadius(21)
              .backgroundColor(this.colors.bgGlassCard)
              .backgroundBlurStyle(BlurStyle.COMPONENT_THICK, { colorMode: this.blurMode })
              .border({ width: 0.8, color: this.colors.borderStrong })
              .onClick(() => { this.onPlayList(this.playlist?.tracks ?? [], 0, true) })
            }
            .padding({ top: 4 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)

          if (this.loading) {
            Column({ space: 10 }) {
              LoadingProgress().width(32).height(32).color(this.accent)
              Text('正在加载歌单曲目…').fontSize(13).fontColor(this.colors.textMuted)
            }
            .width('100%')
            .padding({ top: 32, bottom: 32 })
          } else if (this.errorText) {
            Text(this.errorText).fontSize(14).fontColor(this.colors.textSecondary).padding({ top: 32 })
          } else {
            if ((this.playlist?.tracks.length ?? 0) >= 6) {
              Column() {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(15).fontColor([this.colors.textMuted])
                  TextInput({ text: this.filterText, placeholder: `在 ${this.playlist?.tracks.length ?? 0} 首歌曲中筛选…` })
                    .placeholderColor(this.colors.textFaint)
                    .fontColor(this.colors.textPrimary)
                    .fontSize(13)
                    .caretColor(this.accent)
                    .backgroundColor(Color.Transparent)
                    .layoutWeight(1)
                    .height(36)
                    .padding(0)
                    .onChange((val: string) => { this.onFilterChange(val) })
                  if (this.filterText.length > 0) {
                    SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                      .fontSize(16)
                      .fontColor([this.colors.textFaint])
                      .onClick(() => { this.onClearFilter() })
                  }
                }
                .width('100%')
                .height(38)
                .padding({ left: 12, right: 12 })
                .borderRadius(19)
                .backgroundColor(this.colors.surfaceSubtle)
              }
              .width('100%')
              .padding({ left: this.hLeft(), right: this.hRight() })
            }

            if (this.selectMode) {
              Row({ space: 8 }) {
                Text(this.selectedTrackIds.length > 0 ? `已选 ${this.selectedTrackIds.length} 首` : '点击歌曲多选')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.colors.textPrimary)
                  .layoutWeight(1)

                Text('全选')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.accent)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.colors.surfaceCard)
                  .onClick(() => { this.onToggleSelectAll() })

                Text('下一首')
                  .fontSize(12)
                  .fontColor(this.colors.textPrimary)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.colors.borderSubtle)
                  .onClick(() => { this.onBatchEnqueue() })

                Text('加歌单')
                  .fontSize(12)
                  .fontColor(this.colors.textPrimary)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.colors.borderSubtle)
                  .onClick(() => { this.onBatchAddPlaylist() })

                Text('下载')
                  .fontSize(12)
                  .fontColor(this.colors.textPrimary)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(12)
                  .backgroundColor(this.colors.borderSubtle)
                  .onClick(() => { this.onBatchDownload() })

                if (this.isCreated || this.playlist?.id === -103) {
                  Text('移出')
                    .fontSize(12)
                    .fontColor(this.colors.statusDanger)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(12)
                    .backgroundColor(this.colors.statusDangerBg)
                    .onClick(() => { this.onBatchRemove() })
                }
              }
              .width('100%')
              .padding({ left: this.hLeft(), right: this.hRight(), top: 6, bottom: 6 })
            }
          }
        }
        .width('100%')
        .padding({ bottom: 8 })
      }

      if (!this.loading && !this.errorText) {
        LazyForEach(this.dataSource, (song: Song, idx: number) => {
          ListItem() {
            if (this.selectMode) {
              Row({ space: 10 }) {
                SymbolGlyph(this.selectedTrackIds.indexOf(song.id) >= 0 ? $r('sys.symbol.checkmark_circle_fill_1') : $r('sys.symbol.circle'))
                  .fontSize(21)
                  .fontColor([this.selectedTrackIds.indexOf(song.id) >= 0 ? this.accent : this.colors.textFaint])
                Image(mediaUrl(song.al.picUrl, 160))
                  .width(44)
                  .height(44)
                  .borderRadius(9)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(this.colors.surfaceSolid)
                Column({ space: 2 }) {
                  Text(song.name)
                    .fontSize(14)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.colors.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Row({ space: 5 }) {
                    if (song.explicit === true) {
                      ExplicitBadgeView({ colors: this.colors, compact: true })
                    }
                    Text(artistText(song))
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
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .borderRadius(12)
              .backgroundColor(this.selectedTrackIds.indexOf(song.id) >= 0 ? this.colors.surfaceCard : Color.Transparent)
              .onClick(() => { this.onToggleTrackSelection(song.id) })
            } else {
              Row({ space: 2 }) {
                Column() {
                  TrackRowView({
                    song: song,
                    index: idx,
                    showIndex: true,
                    active: this.currentSongId === song.id,
                    liked: this.likedIds.indexOf(song.id) >= 0,
                    downloaded: this.downloadIds.indexOf(song.id) >= 0,
                    accent: this.accent,
                    colors: this.colors,
                    onPlay: () => { this.onPlayList(this.dataSource.getDataList(), idx, false) },
                    onEnqueue: () => { this.onEnqueue(song) },
                    onToggleLike: () => { this.onToggleLike(song) }
                  })
                }
                .layoutWeight(1)
                if (this.playlist?.id === -103) {
                  Column() {
                    SymbolGlyph($r('sys.symbol.share'))
                      .fontSize(17)
                      .fontColor([this.accent])
                  }
                  .width(32)
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                  .onClick(() => { this.onExportDownload(song) })
                }
                if (this.isCreated || this.playlist?.id === -103) {
                  Column() {
                    SymbolGlyph($r('sys.symbol.minus_circle'))
                      .fontSize(18)
                      .fontColor([this.colors.statusDanger])
                  }
                  .width(32)
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                  .onClick(() => { this.onRemoveSong(song) })
                }
              }
              .width('100%')
            }
          }
          .padding({
            left: this.isLandscapePhone ? Math.max(8, this.safeLeft + 6) : 8,
            right: this.isLandscapePhone ? Math.max(8, this.safeRight + 6) : 8
          })
        }, (song: Song, idx: number) => 'pl-' + (this.playlist?.id ?? 0) + '-' + idx + '-' + song.id + '-' + (this.selectMode ? 's' : 'n'))
      }
    }
    .width('100%')
    .height('100%')
    .cachedCount(6)
    .contentEndOffset(this.bottomPad)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
