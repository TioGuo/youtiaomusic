import { media } from '@kit.MediaKit'
import { Artist, lyrics, mediaUrl, searchSongs, Song, songUrl } from '../Catalog'

@Entry
@Component
struct Index {
  @State private query: string = ''
  @State private results: Song[] = []
  @State private song: Song | null = null
  @State private text: string = ''
  @State private message: string = '搜索歌曲或艺人'
  @State private playing: boolean = false
  @State private elapsedMs: number = 0
  @State private duration: number = 0
  @State private wide: boolean = false
  @State private expanded: boolean = false
  private queue: Song[] = []
  private index: number = 0
  private searchId: number = 0
  private playId: number = 0
  private player?: media.AVPlayer

  aboutToDisappear(): void {
    this.searchId++
    this.playId++
    this.player?.release().catch(() => {})
  }

  private async search(): Promise<void> {
    const query = this.query.trim()
    if (!query) return
    const token = ++this.searchId
    this.message = '正在搜索…'
    try {
      const songs = await searchSongs(query)
      if (token !== this.searchId) return
      this.results = songs
      this.message = songs.length ? '' : '没有相关歌曲'
    } catch {
      if (token === this.searchId) this.message = '搜索失败，请检查网络后重试'
    }
  }

  private async play(index: number): Promise<void> {
    if (index < 0 || index >= this.queue.length) return
    const token = ++this.playId
    const song = this.queue[index]
    this.index = index
    this.song = song
    this.playing = false
    this.text = '正在加载歌词…'
    this.elapsedMs = 0
    this.duration = song.dt
    const previous = this.player
    this.player = undefined
    const fail = (): void => {
      if (token !== this.playId) return
      this.message = '本曲暂不可播放，请切换歌曲'
      this.playing = false
      this.text = this.message
    }
    this.message = ''
    try {
      if (previous) await previous.release()
      const url = await songUrl(song.id)
      if (token !== this.playId) return
      if (!url) { fail(); return }
      const player = await media.createAVPlayer()
      if (token !== this.playId) { await player.release(); return }
      this.player = player
      player.on('error', fail)
      player.on('timeUpdate', (time: number) => {
        if (token === this.playId) this.elapsedMs = time
      })
      player.on('stateChange', (state: media.AVPlayerState) => {
        if (token !== this.playId) return
        this.playing = state === 'playing'
        if (state === 'initialized') player.prepare().catch(fail)
        if (state === 'prepared') {
          this.duration = player.duration
          player.play().catch(fail)
        }
        if (state === 'completed') this.play(index + 1)
      })
      player.url = url
      const content = await lyrics(song.id).catch((): string => '')
      if (token === this.playId) this.text = content || '暂无歌词'
    } catch {
      fail()
    }
  }

  private toggle(): void {
    const player = this.player
    if (player?.state === 'playing') player.pause().catch(() => { this.message = '暂停失败' })
    else if (player?.state === 'paused' || player?.state === 'completed') player.play().catch(() => { this.message = '播放失败' })
    else this.play(this.index)
  }

  @Builder
  library() {
    Column({ space: 12 }) {
      Text('油条音乐').fontSize(27).fontWeight(FontWeight.Bold).fontColor(Color.White).width('100%')
      Search({ placeholder: '搜索歌曲、艺人', value: this.query })
        .searchButton('搜索').fontColor(Color.White).backgroundColor('#302832')
        .onChange((value: string) => { this.query = value })
        .onSubmit(() => { this.search() })
      if (this.message) {
        Text(this.message).fontColor('#dcbec6')
      }
      List({ space: 4 }) {
        ForEach(this.results, (song: Song, i: number) => {
          ListItem() {
            Row({ space: 12 }) {
              Image(mediaUrl(song.al.picUrl)).width(46).height(46).borderRadius(8)
              Column({ space: 4 }) {
                Text(song.name).maxLines(1).fontColor(song.id === this.song?.id ? '#ff9ead' : Color.White)
                Text(song.ar.map((a: Artist) => a.name).join('、')).maxLines(1).fontSize(13).fontColor('#bdb7c2')
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.padding(7).width('100%').onClick(() => {
              this.queue = this.results
              this.play(i)
            })
          }
        }, (song: Song) => song.id.toString())
      }.layoutWeight(1)
    }.layoutWeight(1).height('100%').padding(16)
  }

  @Builder
  nowPlaying() {
    Column({ space: 12 }) {
      if (this.song) {
        if (this.wide || this.expanded) {
          Image(mediaUrl(this.song.al.picUrl)).width(124).height(124).borderRadius(14)
          Scroll() {
            Text(this.text).fontSize(18).fontColor('#ffe6eb').lineHeight(32).textAlign(TextAlign.Center)
          }.layoutWeight(1)
        }
        Text(this.song.name).fontColor(Color.White).fontWeight(FontWeight.Bold).maxLines(1)
          .onClick(() => { this.expanded = !this.expanded })
        Slider({ value: this.elapsedMs, min: 0, max: Math.max(this.duration, 1) })
          .selectedColor('#ff9ead').onChange((value: number, mode: SliderChangeMode) => {
            if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) this.player?.seek(Math.floor(value))
          })
        Row({ space: 10 }) {
          Button('上一首').backgroundColor('#41353e').onClick(() => { this.play(this.index - 1) })
          Button(this.playing ? '暂停' : '播放').fontColor('#251520').backgroundColor('#ff9ead')
            .onClick(() => { this.toggle() })
          Button('下一首').backgroundColor('#41353e').onClick(() => { this.play(this.index + 1) })
          if (!this.wide) {
            Button(this.expanded ? '收起' : '歌词').backgroundColor('#41353e')
              .onClick(() => { this.expanded = !this.expanded })
          }
        }
      } else {
        Text('选择一首歌开始播放').fontColor('#dcbec6')
      }
    }.height(this.wide || this.expanded ? '100%' : 148).padding(16).width('100%').backgroundColor('#241d26').borderRadius(18)
  }

  build() {
    Column() {
      if (this.wide) {
        Row() {
          this.library()
          Column() { this.nowPlaying() }.layoutWeight(1).height('100%').justifyContent(FlexAlign.Center)
        }.layoutWeight(1)
      } else {
        if (!this.expanded) { this.library() }
        if (this.song) { this.nowPlaying() }
      }
    }.width('100%').height('100%').backgroundColor('#151218')
      .onAreaChange((_: Area, area: Area) => { this.wide = Number(area.width) >= 720 })
  }
}
