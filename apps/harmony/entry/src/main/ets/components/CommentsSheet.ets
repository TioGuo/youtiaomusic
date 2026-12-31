import { fetchComments, likeComment, postComment, SongComment } from '../Catalog'
import { DARK_THEME_COLORS, ThemeColors } from '../ThemeTokens'

@Component
export struct CommentsSheet {
  @Prop songId: number = 0
  @Prop title: string = ''
  @Prop safeBottom: number = 20
  @Prop signedIn: boolean = false
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  @Prop accent: string = ''
  onClose: () => void = () => {}
  @State private hot: SongComment[] = []
  @State private latest: SongComment[] = []
  @State private showLatest: boolean = false
  @State private total: number = 0
  @State private next: number = -1
  @State private retry: number = -1
  @State private busy: boolean = false
  @State private draft: string = ''
  @State private reply: SongComment | null = null
  @State private message: string = ''
  private list: Scroller = new Scroller()

  aboutToAppear(): void {
    this.load(0)
  }

  private async load(offset: number): Promise<void> {
    this.busy = true
    this.retry = -1
    try {
      const page = await fetchComments(this.songId, offset)
      this.total = page.total
      this.next = page.next
      if (offset === 0) {
        this.hot = page.hot
        this.latest = page.latest
        if (!page.hot.length) this.showLatest = true
        this.list.scrollEdge(Edge.Top)
      } else {
        const ids = new Set<number>(this.latest.map((item: SongComment) => item.id))
        const more = page.latest.filter((item: SongComment) => !ids.has(item.id))
        if (!more.length) this.next = -1
        this.latest = this.latest.concat(more)
      }
    } catch {
      this.retry = offset
    } finally {
      this.busy = false
    }
  }

  private async toggleLike(row: SongComment): Promise<void> {
    if (this.busy || !this.signedIn) return
    this.busy = true
    this.message = ''
    try {
      await likeComment(this.songId, row.id, !row.liked)
      const updated: SongComment = {
        id: row.id, author: row.author, avatar: row.avatar, date: row.date, quote: row.quote,
        text: row.text, liked: !row.liked, likes: Math.max(0, row.likes + (row.liked ? -1 : 1))
      }
      this.hot = this.hot.map((item: SongComment) => item.id === row.id ? updated : item)
      this.latest = this.latest.map((item: SongComment) => item.id === row.id ? updated : item)
    } catch {
      this.message = '点赞失败，请检查登录状态或稍后重试'
    } finally {
      this.busy = false
    }
  }

  private async send(): Promise<void> {
    if (this.busy || !this.draft.trim() || !this.signedIn) return
    this.busy = true
    try {
      await postComment(this.songId, this.draft, this.reply?.id || 0)
      this.reply = null
      this.draft = ''
      this.message = '已发送，审核通过后可见'
      this.showLatest = true
      await this.load(0)
    } catch {
      this.message = '发送失败，请检查登录状态或评论内容'
    } finally {
      this.busy = false
    }
  }

  @Builder
  private tab(label: string, latest: boolean) {
    Text(label).height(44).constraintSize({ minWidth: 44 }).fontSize(15).fontWeight(FontWeight.Bold)
      .fontColor(this.showLatest === latest ? this.accent : this.colors.textSecondary)
      .onClick(() => {
        this.showLatest = latest
        this.list.scrollEdge(Edge.Top)
      })
  }

  @Builder
  private comment(row: SongComment) {
    Row({ space: 12 }) {
      Image(row.avatar).width(36).height(36).borderRadius(18).backgroundColor(this.colors.surfaceCard)
      Column({ space: 8 }) {
        Text(row.author).fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textPrimary)
        Text(row.text).fontSize(15).lineHeight(22).fontColor(this.colors.textBody).copyOption(CopyOptions.LocalDevice)
        if (row.quote) {
          Text(row.quote).fontSize(13).fontColor(this.colors.textSecondary)
            .padding(10).width('100%').backgroundColor(this.colors.surfaceCard).borderRadius(8)
        }
        Row({ space: 12 }) {
          Text(row.date).fontSize(12).fontColor(this.colors.textMuted).layoutWeight(1).maxLines(1)
          if (this.signedIn) {
            Text('回复').fontSize(13).fontColor(this.colors.textSecondary)
              .width(48).height(44).textAlign(TextAlign.Center)
              .onClick(() => { if (!this.busy) this.reply = row })
          }
          Row({ space: 6 }) {
            SymbolGlyph(row.liked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
              .fontSize(18)
              .fontColor([row.liked ? this.accent : this.colors.textSecondary])
            Text(String(row.likes)).fontSize(13).fontColor(row.liked ? this.accent : this.colors.textSecondary)
          }
          .height(44).constraintSize({ minWidth: 52 }).justifyContent(FlexAlign.End)
          .accessibilityGroup(true)
          .accessibilityText((this.signedIn ? (row.liked ? '取消点赞，' : '点赞，') : '') + row.likes + ' 个赞')
          .onClick(() => { this.toggleLike(row) })
        }.width('100%')
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
    }.width('100%').alignItems(VerticalAlign.Top).padding({ top: 14, bottom: 8 })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor(this.colors.scrimMedium)
        .onClick(() => this.onClose())
        .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
      Column() {
        Row({ space: 4 }) {
          Text('评论 ' + this.total).margin({ right: 6 }).fontWeight(FontWeight.Bold).fontSize(18).fontColor(this.colors.textPrimary)
          Text(this.title).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontSize(13).fontColor(this.colors.textMuted).layoutWeight(1)
          Column() {
            SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(18).fontColor([this.colors.textSecondary])
          }
          .width(44).height(44).justifyContent(FlexAlign.Center).accessibilityText('刷新评论')
          .onClick(() => { if (!this.busy) this.load(0) })
          Column() {
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(18).fontColor([this.colors.textSecondary])
          }
          .width(44).height(44).justifyContent(FlexAlign.Center).accessibilityText('关闭评论')
          .onClick(() => this.onClose())
        }.width('100%')
        Row({ space: 24 }) {
          if (this.hot.length) { this.tab('热门', false) }
          this.tab('最新', true)
        }.width('100%')
        List({ scroller: this.list }) {
          ForEach(this.showLatest ? this.latest : this.hot, (row: SongComment) => {
            ListItem() { this.comment(row) }
          }, (row: SongComment) => row.id + ':' + row.liked + ':' + row.likes + ':' + row.text)
          ListItem() {
            Row() {
              if (this.busy) {
                LoadingProgress().width(24).height(24).color(this.accent)
              } else if (this.retry >= 0) {
                Text('加载失败，点击重试').fontColor(this.accent).onClick(() => { this.load(this.retry) })
              } else if (this.showLatest && this.next >= 0) {
                Text('加载更多').fontColor(this.accent).onClick(() => { this.load(this.next) })
              } else if (!this.latest.length && !this.hot.length) {
                Text('还没有评论').fontColor(this.colors.textMuted)
              }
            }.width('100%').height(48).justifyContent(FlexAlign.Center)
          }
        }.layoutWeight(1).width('100%').divider({ strokeWidth: 0.5, color: this.colors.borderSubtle })
        if (this.message) {
          Text(this.message).fontSize(12).fontColor(this.colors.textSecondary).padding(6)
        }
        if (this.signedIn) {
          if (this.reply) {
            Text('回复 @' + this.reply.author + '  ×').fontSize(13).fontColor(this.accent)
              .padding(8).onClick(() => { if (!this.busy) this.reply = null })
          }
          Row({ space: 14 }) {
            TextInput({ text: this.draft, placeholder: '写评论…' }).layoutWeight(1)
              .fontColor(this.colors.textPrimary).backgroundColor(this.colors.surfaceElevated)
              .maxLength(140).enabled(!this.busy).onChange((text: string) => { this.draft = text })
            Text('发送').width(44).height(44).textAlign(TextAlign.Center)
              .fontColor(!this.busy && this.draft.trim() ? this.accent : this.colors.textMuted)
              .fontWeight(FontWeight.Bold).onClick(() => { this.send() })
          }.width('100%').padding({ top: 8 })
        } else {
          Text('登录后可发表、回复和点赞').fontColor(this.colors.textMuted).fontSize(13).padding(12)
        }
      }
      .width('100%').constraintSize({ maxWidth: 620 }).height('85%')
      .padding({ left: 20, right: 20, top: 12, bottom: this.safeBottom + 14 })
      .backgroundColor(this.colors.bgSecondary).borderRadius({ topLeft: 24, topRight: 24 })
      .transition(
        TransitionEffect.asymmetric(
          TransitionEffect.move(TransitionEdge.BOTTOM)
            .combine(TransitionEffect.OPACITY)
            .animation({ duration: 280, curve: Curve.EaseOut }),
          TransitionEffect.move(TransitionEdge.BOTTOM)
            .combine(TransitionEffect.OPACITY)
            .animation({ duration: 180, curve: Curve.EaseIn })
        )
      )
    }.width('100%').height('100%')
  }
}
