import { curves } from '@kit.ArkUI'
import { webview } from '@kit.ArkWeb'
import {
  AccountInfo,
  AudioQuality,
  formatSize,
  LyricSourcePref,
  PlaylistSummary,
  QUALITY_OPTIONS,
  qualityLabel,
  QualityOption,
  Song
} from '../Catalog'
import { ThemeMode } from '../Storage'
import { StemModelState } from '../StemModelStore'
import { SyncDiscoveredHostDto, SyncPeerDto, SyncRoomStateDto } from '../SyncClient'
import { DARK_THEME_COLORS, ThemeColors } from '../ThemeTokens'
import {
  FADE_OPTIONS,
  FadeOption,
  SLEEP_OPTIONS,
  SleepOption,
  SPEED_OPTIONS,
  SpeedOption,
  THEME_OPTIONS,
  ThemeOption
} from '../UiModels'

function qualitySubtitle(key: AudioQuality): string {
  if (key === 'standard') return '128 kbps · 流畅省流'
  if (key === 'exhigh') return '320 kbps · 极高立体声'
  if (key === 'lossless') return 'FLAC · CD 级无损'
  return 'Hi-Res · 高解析度母带'
}

@Component
export struct QrLoginSheet {
  @Prop loginTab: number = 0
  @Prop phoneInput: string = ''
  @Prop captchaInput: string = ''
  @Prop smsCooldown: number = 0
  @Prop loginBusy: boolean = false
  @Prop qrUrl: string = ''
  @Prop qrStatusText: string = ''
  @Prop qrExpired: boolean = false
  @Prop cookieInput: string = ''
  @Prop loginError: string = ''
  @Prop accent: string = '#FF9EAE'
  @Prop sheetTint: string = '#EB16131D'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  webController: webview.WebviewController = new webview.WebviewController()
  onClose: () => void = () => {}
  onSwitchTab: (tab: number) => void = () => {}
  onPhoneChange: (val: string) => void = () => {}
  onCaptchaChange: (val: string) => void = () => {}
  onCookieChange: (val: string) => void = () => {}
  onRequestSms: () => void = () => {}
  onSubmitSms: () => void = () => {}
  onSyncWebCookies: (manual: boolean) => void = () => {}
  onStartQr: () => void = () => {}
  onSubmitCookie: () => void = () => {}

  @Builder
  private loginTabButton(label: string, idx: number) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.loginTab === idx ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.loginTab === idx ? this.colors.onAccent : this.colors.textBody)
      .layoutWeight(1)
      .height(34)
      .textAlign(TextAlign.Center)
      .borderRadius(14)
      .backgroundColor(this.loginTab === idx ? this.accent : this.colors.surfaceCard)
      .onClick(() => { this.onSwitchTab(idx) })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors.scrimHeavy)
        .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
        .onClick(() => { this.onClose() })

      Column({ space: 14 }) {
        Row() {
          Text('登录网易云音乐')
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor([this.colors.textSecondary])
            .onClick(() => { this.onClose() })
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
              .fontColor(this.colors.textPrimary)
              .placeholderColor(this.colors.textFaint)
              .backgroundColor(this.colors.borderSubtle)
              .borderRadius(14)
              .height(46)
              .padding({ left: 14, right: 14 })
              .onChange((val: string) => { this.onPhoneChange(val) })

            Row({ space: 8 }) {
              TextInput({ placeholder: '短信验证码', text: this.captchaInput })
                .type(InputType.Number)
                .fontSize(15)
                .fontColor(this.colors.textPrimary)
                .placeholderColor(this.colors.textFaint)
                .backgroundColor(this.colors.borderSubtle)
                .borderRadius(14)
                .height(46)
                .padding({ left: 14, right: 14 })
                .layoutWeight(1)
                .onChange((val: string) => { this.onCaptchaChange(val) })

              Text(this.smsCooldown > 0 ? `${this.smsCooldown}s` : '获取验证码')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.smsCooldown > 0 ? this.colors.textMuted : this.colors.onAccent)
                .height(46)
                .padding({ left: 14, right: 14 })
                .textAlign(TextAlign.Center)
                .borderRadius(14)
                .backgroundColor(this.smsCooldown > 0 ? this.colors.surfaceElevated : this.accent)
                .onClick(() => { this.onRequestSms() })
            }
            .width('100%')

            Button(this.loginBusy ? '正在登录…' : '验证码登录')
              .width('100%')
              .height(46)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.onAccent)
              .backgroundColor(this.accent)
              .borderRadius(16)
              .onClick(() => { this.onSubmitSms() })

            Text('若遇风控滑块验证，可切到「网页」直接完成官方登录')
              .fontSize(11)
              .fontColor(this.colors.textMuted)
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
                this.onSyncWebCookies(false)
              })

            Button('我已完成登录 · 同步账号')
              .width('100%')
              .height(42)
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.onAccent)
              .backgroundColor(this.accent)
              .borderRadius(14)
              .onClick(() => { this.onSyncWebCookies(true) })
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
                LoadingProgress().width(42).height(42).color(this.accent)
              }
            }
            .width(214)
            .height(214)
            .borderRadius(20)
            .backgroundColor('#FFFFFF')
            .justifyContent(FlexAlign.Center)

            Text(this.qrStatusText)
              .fontSize(13)
              .fontColor(this.colors.textBody)
              .textAlign(TextAlign.Center)

            Button(this.qrExpired ? '刷新二维码' : '重新生成')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.onAccent)
              .backgroundColor(this.accent)
              .borderRadius(18)
              .padding({ left: 22, right: 22, top: 7, bottom: 7 })
              .onClick(() => { this.onStartQr() })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        } else {
          Column({ space: 12 }) {
            TextArea({ placeholder: '粘贴 MUSIC_U 值或完整网易云 Cookie（可在桌面版账号页一键复制）', text: this.cookieInput })
              .fontSize(13)
              .fontColor(this.colors.textPrimary)
              .placeholderColor(this.colors.textFaint)
              .backgroundColor(this.colors.borderSubtle)
              .borderRadius(14)
              .height(110)
              .padding(12)
              .onChange((val: string) => { this.onCookieChange(val) })

            Button(this.loginBusy ? '正在验证…' : '导入并登录')
              .width('100%')
              .height(46)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.onAccent)
              .backgroundColor(this.accent)
              .borderRadius(16)
              .onClick(() => { this.onSubmitCookie() })
          }
          .width('100%')
        }

        if (this.loginError) {
          Text(this.loginError)
            .fontSize(12)
            .fontColor(this.colors.statusDanger)
            .textAlign(TextAlign.Center)
            .width('100%')
        }
      }
      .width('90%')
      .constraintSize({ maxWidth: 380 })
      .padding(20)
      .borderRadius(28)
      .clip(true)
      .backgroundColor(this.sheetTint)
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode })
      .border({ width: 0.9, color: this.colors.borderStrong })
      .shadow({ radius: 36, color: this.colors.scrimMedium, offsetY: 12 })
      .transition(
        TransitionEffect.asymmetric(
          TransitionEffect.scale({ x: 0.92, y: 0.92 })
            .combine(TransitionEffect.OPACITY)
            .animation({ curve: curves.interpolatingSpring(0, 1, 260, 26) }),
          TransitionEffect.scale({ x: 0.94, y: 0.94 })
            .combine(TransitionEffect.OPACITY)
            .animation({ duration: 180, curve: Curve.EaseIn })
        )
      )
    }
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
  }
}

@Component
export struct SettingsSheet {
  @Prop account: AccountInfo | null = null
  @Prop themeMode: ThemeMode = 'system'
  @Prop playQuality: AudioQuality = 'exhigh'
  @Prop downloadQuality: AudioQuality = 'lossless'
  @Prop lyricSourcePref: LyricSourcePref = 'auto'
  @Prop showTranslation: boolean = true
  @Prop showRomanization: boolean = false
  @Prop autoMix: boolean = false
  @Prop autoSmartOrder: boolean = false
  @Prop loudnessNorm: boolean = false
  @Prop scrobbleEnabled: boolean = false
  @Prop mixWebReady: boolean = false
  @Prop mixState: string = 'idle'
  @Prop mixProgress: number = 0
  @Prop mixStatusText: string = ''
  @Prop stemNativeAvailable: boolean = false
  @Prop stemModelState: StemModelState = 'missing'
  @Prop stemModelReceived: number = 0
  @Prop stemModelTotal: number = 29704436
  @Prop fadeWindow: number = 2
  @Prop playbackSpeed: number = 1.0
  @Prop sleepMode: string = 'off'
  @Prop sleepBadge: string = ''
  @Prop lyricCacheSizeBytes: number = 0
  @Prop downloadsBytes: number = 0
  @Prop safeBottom: number = 20
  @Prop safeLeft: number = 0
  @Prop safeRight: number = 0
  @Prop isLandscapePhone: boolean = false
  @Prop accent: string = '#FF9EAE'
  @Prop sheetTint: string = '#EB16131D'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onClose: () => void = () => {}
  onLogout: () => void = () => {}
  onOpenLogin: () => void = () => {}
  onSetThemeMode: (mode: ThemeMode) => void = () => {}
  onSetPlayQuality: (q: AudioQuality) => void = () => {}
  onSetDownloadQuality: (q: AudioQuality) => void = () => {}
  onSetLyricSourcePref: (pref: LyricSourcePref) => void = () => {}
  onToggleTranslation: () => void = () => {}
  onToggleRomanization: () => void = () => {}
  onToggleAutoMix: (enabled: boolean) => void = () => {}
  onToggleAutoSmartOrder: (enabled: boolean) => void = () => {}
  onToggleLoudnessNorm: (enabled: boolean) => void = () => {}
  onToggleScrobble: (enabled: boolean) => void = () => {}
  onDownloadStemModel: () => void = () => {}
  onDeleteStemModel: () => void = () => {}
  onSetFadeSeconds: (sec: number) => void = () => {}
  onSetPlaybackSpeed: (rate: number) => void = () => {}
  onSetSleepTimer: (key: string) => void = () => {}
  onClearLyricCache: () => void = () => {}

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors.scrimHeavy)
        .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
        .onClick(() => { this.onClose() })

      Column() {
        Row() {
          Text('设置与账号')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor([this.colors.textSecondary])
            .onClick(() => { this.onClose() })
        }
        .width('100%')
        .padding({
          left: this.isLandscapePhone ? Math.max(20, this.safeLeft + 12) : 20,
          right: this.isLandscapePhone ? Math.max(20, this.safeRight + 12) : 20,
          top: this.isLandscapePhone ? 14 : 20,
          bottom: 12
        })

        Scroll() {
          Column({ space: 18 }) {
            Row({ space: 12 }) {
              if (this.account && this.account.avatar) {
                Image(this.account.avatar).width(46).height(46).borderRadius(23).objectFit(ImageFit.Cover)
              } else {
                Column() {
                  SymbolGlyph($r('sys.symbol.person_crop_circle_fill_1')).fontSize(30).fontColor([this.accent])
                }
                .width(46)
                .height(46)
                .borderRadius(23)
                .backgroundColor(this.colors.borderSubtle)
                .justifyContent(FlexAlign.Center)
              }
              Column({ space: 2 }) {
                Text(this.account ? this.account.nickname : '未登录（游客模式）')
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.colors.textPrimary)
                Text(this.account ? '会话已加密保存在本机' : '扫码登录以同步每日推荐、歌单和红心')
                  .fontSize(12)
                  .fontColor(this.colors.textMuted)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text(this.account ? '退出' : '登录')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.account ? this.colors.statusDanger : this.colors.onAccent)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .borderRadius(16)
                .backgroundColor(this.account ? this.colors.statusDangerBg : this.accent)
                .onClick(() => {
                  if (this.account) {
                    this.onLogout()
                  } else {
                    this.onOpenLogin()
                  }
                })
            }
            .width('100%')
            .padding(14)
            .borderRadius(18)
            .backgroundColor(this.colors.surfaceCard)

            Column({ space: 8 }) {
              Text('外观主题').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody).width('100%')
              Row({ space: 8 }) {
                ForEach(THEME_OPTIONS, (opt: ThemeOption) => {
                  Text(opt.label)
                    .fontSize(12)
                    .fontWeight(this.themeMode === opt.key ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.themeMode === opt.key ? this.colors.onAccent : this.colors.textBody)
                    .layoutWeight(1)
                    .height(34)
                    .textAlign(TextAlign.Center)
                    .borderRadius(14)
                    .backgroundColor(this.themeMode === opt.key ? this.accent : this.colors.surfaceCard)
                    .onClick(() => { this.onSetThemeMode(opt.key) })
                }, (opt: ThemeOption) => 'tm-' + opt.key)
              }
              .width('100%')
            }

            Column({ space: 8 }) {
              Text('默认播放音质').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody).width('100%')
              Row({ space: 8 }) {
                ForEach(QUALITY_OPTIONS, (opt: QualityOption) => {
                  Text(opt.label)
                    .fontSize(12)
                    .fontWeight(this.playQuality === opt.key ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.playQuality === opt.key ? this.colors.onAccent : this.colors.textBody)
                    .layoutWeight(1)
                    .height(34)
                    .textAlign(TextAlign.Center)
                    .borderRadius(14)
                    .backgroundColor(this.playQuality === opt.key ? this.accent : this.colors.surfaceCard)
                    .onClick(() => { this.onSetPlayQuality(opt.key) })
                }, (opt: QualityOption) => 'pq-' + opt.key)
              }
              .width('100%')
            }

            Column({ space: 8 }) {
              Text('默认下载音质').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody).width('100%')
              Row({ space: 8 }) {
                ForEach(QUALITY_OPTIONS, (opt: QualityOption) => {
                  Text(opt.label)
                    .fontSize(12)
                    .fontWeight(this.downloadQuality === opt.key ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.downloadQuality === opt.key ? this.colors.onAccent : this.colors.textBody)
                    .layoutWeight(1)
                    .height(34)
                    .textAlign(TextAlign.Center)
                    .borderRadius(14)
                    .backgroundColor(this.downloadQuality === opt.key ? this.accent : this.colors.surfaceCard)
                    .onClick(() => { this.onSetDownloadQuality(opt.key) })
                }, (opt: QualityOption) => 'dq-' + opt.key)
              }
              .width('100%')
            }

            Column({ space: 8 }) {
              Text('歌词显示').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody).width('100%')
              Row({ space: 8 }) {
                Text(this.showTranslation ? '显示译文：开' : '显示译文：关')
                  .fontSize(12)
                  .fontColor(this.showTranslation ? this.colors.onAccent : this.colors.textBody)
                  .layoutWeight(1)
                  .height(34)
                  .textAlign(TextAlign.Center)
                  .borderRadius(14)
                  .backgroundColor(this.showTranslation ? this.accent : this.colors.surfaceCard)
                  .onClick(() => { this.onToggleTranslation() })
                Text(this.showRomanization ? '显示罗马音：开' : '显示罗马音：关')
                  .fontSize(12)
                  .fontColor(this.showRomanization ? this.colors.onAccent : this.colors.textBody)
                  .layoutWeight(1)
                  .height(34)
                  .textAlign(TextAlign.Center)
                  .borderRadius(14)
                  .backgroundColor(this.showRomanization ? this.accent : this.colors.surfaceCard)
                  .onClick(() => { this.onToggleRomanization() })
              }
              .width('100%')
            }

            Column({ space: 10 }) {
              Row() {
                Column({ space: 2 }) {
                  Text('AutoMix 智能衔接').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody)
                  Text(
                    this.autoMix
                      ? (this.mixStatusText || (this.mixWebReady ? '等待播至曲尾前 26 秒自动预取并分析下首' : '正在初始化本地节拍引擎…'))
                      : '在本机分析曲尾与下首开头，自动切歌时对齐重拍'
                  )
                    .fontSize(11)
                    .fontColor(this.colors.textMuted)
                    .maxLines(2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.autoMix }).selectedColor(this.accent)
                  .onChange((enabled: boolean) => { this.onToggleAutoMix(enabled) })
              }.width('100%')

              Row() {
                Column({ space: 2 }) {
                  Text('自动顺滑排歌').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody)
                  Text('切歌或完成节拍分析后，按 BPM 与 Camelot 调性自动顺滑重排待播队列')
                    .fontSize(11)
                    .fontColor(this.colors.textMuted)
                    .maxLines(2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.autoSmartOrder }).selectedColor(this.accent)
                  .onChange((enabled: boolean) => { this.onToggleAutoSmartOrder(enabled) })
              }.width('100%')

              Row() {
                Column({ space: 2 }) {
                  Row({ space: 6 }) {
                    Text('音量均衡').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody)
                    Text('Beta')
                      .fontSize(10)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.accent)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(this.colors.surfaceCard)
                  }
                  Text('自动调节不同歌曲之间的音量差异')
                    .fontSize(11)
                    .fontColor(this.colors.textMuted)
                    .maxLines(2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.loudnessNorm }).selectedColor(this.accent)
                  .onChange((enabled: boolean) => { this.onToggleLoudnessNorm(enabled) })
              }.width('100%')

              Row() {
                Column({ space: 2 }) {
                  Row({ space: 6 }) {
                    Text('听歌打卡').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody)
                    Text('Beta')
                      .fontSize(10)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.accent)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(this.colors.surfaceCard)
                  }
                  Text('按实际收听时长同步 NCM 播放记录（标准协议）')
                    .fontSize(11)
                    .fontColor(this.colors.textMuted)
                    .maxLines(2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: this.scrobbleEnabled }).selectedColor(this.accent)
                  .onChange((enabled: boolean) => { this.onToggleScrobble(enabled) })
              }.width('100%')

              if (this.autoMix) {
                Column({ space: 8 }) {
                  Row({ space: 6 }) {
                    SymbolGlyph(this.mixWebReady ? $r('sys.symbol.checkmark_circle_fill_1') : $r('sys.symbol.waveform'))
                      .fontSize(14)
                      .fontColor([this.mixWebReady ? this.colors.statusSuccess : this.accent])
                    Text('本地节拍引擎')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.colors.textPrimary)
                    Blank()
                    Text(
                      this.mixState === 'mixing'
                        ? '混音衔接中'
                        : this.mixState === 'ready'
                          ? '下首已就位'
                          : this.mixState === 'preparing'
                            ? `预取分析 ${Math.round(this.mixProgress)}%`
                            : this.mixWebReady
                              ? '已就位 · 本地内置'
                              : '初始化中…'
                    )
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(
                        this.mixState === 'ready' || this.mixState === 'mixing' || this.mixWebReady
                          ? this.colors.statusSuccess
                          : this.accent
                      )
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.mixState === 'preparing' || this.mixState === 'ready' || this.mixState === 'mixing') {
                    Progress({
                      value: this.mixState === 'preparing' ? Math.max(4, Math.min(99, this.mixProgress)) : 100,
                      total: 100,
                      type: ProgressType.Linear
                    })
                      .width('100%')
                      .height(4)
                      .color(this.mixState === 'ready' || this.mixState === 'mixing' ? this.colors.statusSuccess : this.accent)
                      .backgroundColor(this.colors.surfaceElevated)
                  } else if (!this.mixWebReady) {
                    Progress({ value: 35, total: 100, type: ProgressType.Linear })
                      .width('100%')
                      .height(4)
                      .color(this.accent)
                      .backgroundColor(this.colors.surfaceElevated)
                  }
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                .borderRadius(14)
                .backgroundColor(this.colors.surfaceCard)
                .border({ width: 0.7, color: this.colors.borderSubtle })
              }

              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  SymbolGlyph(
                    this.stemModelState === 'ready'
                      ? $r('sys.symbol.checkmark_circle_fill_1')
                      : $r('sys.symbol.waveform')
                  )
                    .fontSize(14)
                    .fontColor([this.stemModelState === 'ready' ? this.colors.statusSuccess : this.accent])
                  Column({ space: 2 }) {
                    Text('Stem 人声分离模型（可选）')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.colors.textPrimary)
                    Text(
                      !this.stemNativeAvailable
                        ? '当前安装包未启用原生 ARM64 推理引擎'
                        : this.stemModelState === 'downloading'
                          ? `下载中 ${Math.round((this.stemModelReceived / Math.max(1, this.stemModelTotal)) * 100)}% · ${(this.stemModelReceived / 1048576).toFixed(1)} / ${(this.stemModelTotal / 1048576).toFixed(1)} MB`
                          : this.stemModelState === 'verifying'
                            ? '正在校验 SHA-256…'
                            : this.stemModelState === 'ready'
                              ? `已下载 · ${(this.stemModelTotal / 1048576).toFixed(1)} MB · 切歌前自动分离人声`
                              : this.stemModelState === 'failed'
                                ? '下载或校验失败，可点右侧重试'
                                : `约 ${(this.stemModelTotal / 1048576).toFixed(1)} MB · 鸿蒙原生 ARM64 加速推理`
                    )
                      .fontSize(11)
                      .fontColor(this.stemModelState === 'ready' ? this.colors.statusSuccess : this.colors.textMuted)
                      .maxLines(2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.stemNativeAvailable && (this.stemModelState === 'missing' || this.stemModelState === 'failed')) {
                    Text(this.stemModelState === 'failed' ? '重试' : '下载')
                      .fontSize(12)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.colors.onAccent)
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                      .borderRadius(12)
                      .backgroundColor(this.accent)
                      .onClick(() => { this.onDownloadStemModel() })
                  } else if (this.stemNativeAvailable && this.stemModelState === 'ready') {
                    Text('删除')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors.statusDanger)
                      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                      .borderRadius(12)
                      .backgroundColor(this.colors.statusDangerBg)
                      .onClick(() => { this.onDeleteStemModel() })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.stemModelState === 'downloading' || this.stemModelState === 'verifying') {
                  Progress({
                    value: this.stemModelState === 'verifying'
                      ? 100
                      : Math.max(2, Math.min(99, Math.round((this.stemModelReceived / Math.max(1, this.stemModelTotal)) * 100))),
                    total: 100,
                    type: ProgressType.Linear
                  })
                    .width('100%')
                    .height(4)
                    .color(this.accent)
                    .backgroundColor(this.colors.surfaceElevated)
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(14)
              .backgroundColor(this.colors.surfaceCard)
              .border({ width: 0.7, color: this.colors.borderSubtle })

              Text('平滑淡入淡出').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody).width('100%')
              Row({ space: 6 }) {
                ForEach(FADE_OPTIONS, (opt: FadeOption) => {
                  Text(opt.label)
                    .fontSize(12)
                    .fontWeight(this.fadeWindow === opt.sec ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.fadeWindow === opt.sec ? this.colors.onAccent : this.colors.textBody)
                    .layoutWeight(1)
                    .height(34)
                    .textAlign(TextAlign.Center)
                    .borderRadius(12)
                    .backgroundColor(this.fadeWindow === opt.sec ? this.accent : this.colors.surfaceCard)
                    .onClick(() => { this.onSetFadeSeconds(opt.sec) })
                }, (opt: FadeOption) => 'fd-' + opt.sec)
              }
              .width('100%')
            }

            Column({ space: 8 }) {
              Text('播放倍速').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody).width('100%')
              Row({ space: 6 }) {
                ForEach(SPEED_OPTIONS, (opt: SpeedOption) => {
                  Text(opt.label)
                    .fontSize(12)
                    .fontWeight(this.playbackSpeed === opt.rate ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.playbackSpeed === opt.rate ? this.colors.onAccent : this.colors.textBody)
                    .layoutWeight(1)
                    .height(34)
                    .textAlign(TextAlign.Center)
                    .borderRadius(12)
                    .backgroundColor(this.playbackSpeed === opt.rate ? this.accent : this.colors.surfaceCard)
                    .onClick(() => { this.onSetPlaybackSpeed(opt.rate) })
                }, (opt: SpeedOption) => 'sp-' + opt.rate)
              }
              .width('100%')
            }

            Column({ space: 8 }) {
              Row() {
                Text('定时关闭').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody).layoutWeight(1)
                if (this.sleepBadge.length > 0) {
                  Text(this.sleepBadge)
                    .fontSize(12)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.accent)
                }
              }
              .width('100%')
              Row({ space: 6 }) {
                ForEach(SLEEP_OPTIONS, (opt: SleepOption) => {
                  Text(opt.label)
                    .fontSize(12)
                    .fontWeight(this.sleepMode === opt.key ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.sleepMode === opt.key ? this.colors.onAccent : this.colors.textBody)
                    .layoutWeight(1)
                    .height(34)
                    .textAlign(TextAlign.Center)
                    .borderRadius(12)
                    .backgroundColor(this.sleepMode === opt.key ? this.accent : this.colors.surfaceCard)
                    .onClick(() => { this.onSetSleepTimer(opt.key) })
                }, (opt: SleepOption) => 'slp-' + opt.key)
              }
              .width('100%')
            }

            Row({ space: 12 }) {
              Column({ space: 3 }) {
                Text('本地缓存').fontSize(14).fontWeight(FontWeight.Bold).fontColor(this.colors.textBody)
                Text(`歌词缓存 ${formatSize(this.lyricCacheSizeBytes) || '0 MB'} · 离线音频 ${formatSize(this.downloadsBytes) || '0 MB'}`)
                  .fontSize(12)
                  .fontColor(this.colors.textMuted)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Text('清理歌词')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.colors.textPrimary)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .borderRadius(14)
                .backgroundColor(this.colors.surfaceElevated)
                .onClick(() => { this.onClearLyricCache() })
            }
            .width('100%')
            .padding(14)
            .borderRadius(16)
            .backgroundColor(this.colors.surfaceSubtle)
          }
          .padding({
            left: this.isLandscapePhone ? Math.max(20, this.safeLeft + 12) : 20,
            right: this.isLandscapePhone ? Math.max(20, this.safeRight + 12) : 20,
            top: 4,
            bottom: Math.max(40, this.safeBottom + 32)
          })
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height(this.isLandscapePhone ? '88%' : '80%')
      .borderRadius({ topLeft: 28, topRight: 28 })
      .clip(true)
      .backgroundColor(this.sheetTint)
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode })
      .border({ width: 0.9, color: this.colors.borderStrong })
      .shadow({ radius: 36, color: this.colors.scrimMedium, offsetY: -8 })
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
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.OPACITY.animation({ duration: 240, curve: Curve.EaseOut }))
  }
}

@Component
export struct CreatePlaylistSheet {
  @Prop name: string = ''
  @Prop isPrivate: boolean = false
  @Prop busy: boolean = false
  @Prop accent: string = '#FF9EAE'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onNameChange: (val: string) => void = () => {}
  onPrivateChange: (val: boolean) => void = () => {}
  onClose: () => void = () => {}
  onSubmit: () => void = () => {}

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors.scrimHeavy)
        .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
        .onClick(() => { this.onClose() })

      Column({ space: 14 }) {
        Row() {
          Text('新建歌单')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(20)
            .fontColor([this.colors.textMuted])
            .onClick(() => { this.onClose() })
        }
        .width('100%')

        TextInput({ text: this.name, placeholder: '输入歌单名称（最多 40 字）' })
          .placeholderColor(this.colors.textFaint)
          .fontColor(this.colors.textPrimary)
          .caretColor(this.accent)
          .height(44)
          .width('100%')
          .padding({ left: 14, right: 14 })
          .borderRadius(12)
          .backgroundColor(this.colors.surfaceCard)
          .maxLength(40)
          .onChange((val: string) => { this.onNameChange(val) })
          .onSubmit(() => { this.onSubmit() })

        Row() {
          Text('设为隐私歌单')
            .fontSize(14)
            .fontColor(this.colors.textBody)
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.isPrivate })
            .selectedColor(this.accent)
            .onChange((isOn: boolean) => { this.onPrivateChange(isOn) })
        }
        .width('100%')

        Row({ space: 10 }) {
          Text('取消')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors.textSecondary)
            .layoutWeight(1)
            .height(42)
            .textAlign(TextAlign.Center)
            .borderRadius(21)
            .backgroundColor(this.colors.surfaceCard)
            .onClick(() => { this.onClose() })

          Text(this.busy ? '创建中…' : '创建')
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.onAccent)
            .layoutWeight(1)
            .height(42)
            .textAlign(TextAlign.Center)
            .borderRadius(21)
            .backgroundColor(this.accent)
            .onClick(() => { this.onSubmit() })
        }
        .width('100%')
      }
      .width('86%')
      .constraintSize({ maxWidth: 360 })
      .padding(20)
      .borderRadius(24)
      .backgroundColor(this.colors.bgModal)
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode })
      .border({ width: 0.9, color: this.colors.borderStrong })
      .shadow({ radius: 40, color: this.colors.scrimMedium, offsetY: 16 })
      .transition(
        TransitionEffect.asymmetric(
          TransitionEffect.scale({ x: 0.92, y: 0.92 })
            .combine(TransitionEffect.OPACITY)
            .animation({ curve: curves.interpolatingSpring(0, 1, 260, 26) }),
          TransitionEffect.scale({ x: 0.94, y: 0.94 })
            .combine(TransitionEffect.OPACITY)
            .animation({ duration: 180, curve: Curve.EaseIn })
        )
      )
    }
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
  }
}

@Component
export struct PlaylistPickerSheet {
  @Prop song: Song | null = null
  @Prop batch: Song[] = []
  @Prop playlists: PlaylistSummary[] = []
  @Prop safeBottom: number = 20
  @Prop safeLeft: number = 0
  @Prop safeRight: number = 0
  @Prop isLandscapePhone: boolean = false
  @Prop accent: string = '#FF9EAE'
  @Prop sheetTint: string = '#EB16131D'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onClose: () => void = () => {}
  onCreateNew: () => void = () => {}
  onPickPlaylist: (pl: PlaylistSummary) => void = () => {}

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors.scrimHeavy)
        .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
        .onClick(() => { this.onClose() })

      Column({ space: 12 }) {
        Column()
          .width(40)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.colors.surfaceStrong)
          .margin({ top: 10 })

        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text('添加到歌单')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
            Text(this.batch.length > 0 ? `已选 ${this.batch.length} 首歌曲` : (this.song?.name ?? ''))
              .fontSize(12)
              .fontColor(this.colors.textMuted)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('+ 新建')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors.onAccent)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(14)
            .backgroundColor(this.accent)
            .onClick(() => { this.onCreateNew() })

          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(20)
            .fontColor([this.colors.textMuted])
            .onClick(() => { this.onClose() })
        }
        .width('100%')
        .padding({
          left: this.isLandscapePhone ? Math.max(20, this.safeLeft + 12) : 20,
          right: this.isLandscapePhone ? Math.max(20, this.safeRight + 12) : 20
        })

        Scroll() {
          Column({ space: 8 }) {
            if (this.playlists.length === 0) {
              Text('还没有自建歌单，点右上角「+ 新建」创建一个')
                .fontSize(13)
                .fontColor(this.colors.textMuted)
                .padding({ top: 24, bottom: 24 })
            } else {
              ForEach(this.playlists, (pl: PlaylistSummary) => {
                Row({ space: 12 }) {
                  Image(pl.cover)
                    .width(48)
                    .height(48)
                    .borderRadius(10)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(this.colors.surfaceSolid)
                  Column({ space: 2 }) {
                    Text(pl.name)
                      .fontSize(15)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.colors.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(pl.subtitle)
                      .fontSize(12)
                      .fontColor(this.colors.textMuted)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.plus_circle'))
                    .fontSize(20)
                    .fontColor([this.accent])
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .borderRadius(14)
                .backgroundColor(this.colors.surfaceCard)
                .onClick(() => { this.onPickPlaylist(pl) })
              }, (pl: PlaylistSummary) => 'pick-' + pl.id)
            }
          }
          .width('100%')
          .padding({
            left: this.isLandscapePhone ? Math.max(16, this.safeLeft + 10) : 16,
            right: this.isLandscapePhone ? Math.max(16, this.safeRight + 10) : 16,
            bottom: this.safeBottom + 24
          })
        }
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .constraintSize({ maxHeight: this.isLandscapePhone ? '88%' : '68%' })
      .borderRadius({ topLeft: 28, topRight: 28 })
      .clip(true)
      .backgroundColor(this.sheetTint)
      .backgroundBlurStyle(BlurStyle.BACKGROUND_THICK, { colorMode: this.blurMode })
      .border({ width: 0.9, color: this.colors.borderStrong })
      .shadow({ radius: 36, color: this.colors.scrimMedium, offsetY: -8 })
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
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.OPACITY.animation({ duration: 240, curve: Curve.EaseOut }))
  }
}

@Component
export struct QualityPickerSheet {
  @Prop playQuality: AudioQuality = 'exhigh'
  @Prop actualQuality: AudioQuality = 'exhigh'
  @Prop isLocalPlayback: boolean = false
  @Prop safeBottom: number = 20
  @Prop accent: string = '#FF9EAE'
  @Prop sheetTint: string = '#EB16131D'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  onClose: () => void = () => {}
  onSelect: (q: AudioQuality) => void = () => {}

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors.scrimMedium)
        .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
        .onClick(() => { this.onClose() })

      Column({ space: 10 }) {
        Column()
          .width(36)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.colors.surfaceStrong)
          .margin({ top: 8 })

        Row() {
          Column({ space: 2 }) {
            Text('选择播放音质')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
            Text(this.isLocalPlayback ? `当前正在播放本地离线音频（${qualityLabel(this.actualQuality)}）` : `当前流媒体：${qualityLabel(this.actualQuality)}`)
              .fontSize(12)
              .fontColor(this.colors.textMuted)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(18)
            .fontColor([this.colors.textMuted])
            .onClick(() => { this.onClose() })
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
                  .fontColor(this.playQuality === opt.key ? this.accent : this.colors.textPrimary)
                Text(qualitySubtitle(opt.key))
                  .fontSize(12)
                  .fontColor(this.colors.textMuted)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.playQuality === opt.key) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(18)
                  .fontColor([this.accent])
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12, bottom: 12 })
            .borderRadius(14)
            .backgroundColor(this.playQuality === opt.key ? this.colors.surfaceElevated : this.colors.surfaceSubtle)
            .onClick(() => { this.onSelect(opt.key) })
          }, (opt: QualityOption) => 'qpick-' + opt.key)
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: this.safeBottom + 18 })
      }
      .width('100%')
      .constraintSize({ maxWidth: 440 })
      .borderRadius({ topLeft: 26, topRight: 26 })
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
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.OPACITY.animation({ duration: 240, curve: Curve.EaseOut }))
  }
}

interface RecognizeSourceOption {
  key: string
  sub: string
  icon: Resource
}

const RECOGNIZE_SOURCES: RecognizeSourceOption[] = [
  { key: '系统声音', sub: '内录识别', icon: $r('sys.symbol.speaker_wave_2_fill') },
  { key: '麦克风', sub: '环境听歌', icon: $r('sys.symbol.mic_fill') },
  { key: '本地文件', sub: '音频文件', icon: $r('sys.symbol.music_fill') }
]

@Component
export struct RecognizeSheet {
  @Prop busy: boolean = false
  @Prop statusText: string = ''
  @Prop safeBottom: number = 20
  @Prop accent: string = '#FF9EAE'
  @Prop sheetTint: string = '#EB16131D'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  @State private pulseUp: boolean = false
  private pulseTimer: number = -1
  onIdentify: (source: string) => void = () => {}
  onClose: () => void = () => {}

  aboutToAppear(): void {
    this.pulseTimer = setInterval(() => {
      if (this.busy) {
        this.pulseUp = !this.pulseUp
      } else if (this.pulseUp) {
        this.pulseUp = false
      }
    }, 850)
  }

  aboutToDisappear(): void {
    if (this.pulseTimer >= 0) {
      clearInterval(this.pulseTimer)
      this.pulseTimer = -1
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors.scrimMedium)
        .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
        .onClick(() => { this.onClose() })

      Column({ space: 18 }) {
        Column()
          .width(38)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.colors.surfaceStrong)
          .margin({ top: 10 })

        Row() {
          Column({ space: 2 }) {
            Text('听歌识曲')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
            Text('设备端提取声纹，仅上传指纹匹配')
              .fontSize(12)
              .fontColor(this.colors.textMuted)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Column() {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(16)
              .fontColor([this.colors.textMuted])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.colors.surfaceSubtle)
          .onClick(() => { this.onClose() })
        }
        .width('100%')
        .padding({ left: 22, right: 20 })

        Column({ space: 14 }) {
          Stack({ alignContent: Alignment.Center }) {
            Column()
              .width(108)
              .height(108)
              .borderRadius(54)
              .backgroundColor(this.accent)
              .opacity(this.busy ? (this.pulseUp ? 0.08 : 0.24) : 0.1)
              .scale({
                x: this.busy ? (this.pulseUp ? 1.2 : 0.94) : 1,
                y: this.busy ? (this.pulseUp ? 1.2 : 0.94) : 1
              })
              .animation({ duration: 820, curve: Curve.EaseInOut })

            Column() {
              if (this.busy) {
                LoadingProgress().width(34).height(34).color(this.colors.onAccent)
              } else {
                SymbolGlyph($r('sys.symbol.waveform'))
                  .fontSize(32)
                  .fontColor([this.colors.onAccent])
              }
            }
            .width(76)
            .height(76)
            .borderRadius(38)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(this.accent)
            .shadow({ radius: this.busy ? 28 : 18, color: this.accent, offsetY: 4 })
            .onClick(() => {
              if (!this.busy) this.onIdentify('系统声音')
            })
          }
          .width(128)
          .height(128)

          Text(this.statusText || '选择下方音源开始识别，或点音波直接内录')
            .fontSize(13)
            .fontWeight(this.busy ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.busy ? this.colors.textPrimary : this.colors.textSecondary)
            .textAlign(TextAlign.Center)
            .padding({ left: 20, right: 20 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)

        if (this.busy) {
          Row() {
            Text('停止识别')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.statusDanger)
              .width('100%')
              .height(44)
              .textAlign(TextAlign.Center)
              .borderRadius(22)
              .backgroundColor(this.colors.statusDangerBg)
              .onClick(() => { this.onClose() })
          }
          .width('100%')
          .padding({ left: 20, right: 20, bottom: this.safeBottom + 20 })
        } else {
          Row({ space: 10 }) {
            ForEach(RECOGNIZE_SOURCES, (item: RecognizeSourceOption) => {
              Column({ space: 8 }) {
                Column() {
                  SymbolGlyph(item.icon)
                    .fontSize(20)
                    .fontColor([this.accent])
                }
                .width(42)
                .height(42)
                .borderRadius(21)
                .justifyContent(FlexAlign.Center)
                .backgroundColor(this.colors.surfaceElevated)

                Column({ space: 2 }) {
                  Text(item.key)
                    .fontSize(13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.colors.textPrimary)
                  Text(item.sub)
                    .fontSize(11)
                    .fontColor(this.colors.textMuted)
                }
                .alignItems(HorizontalAlign.Center)
              }
              .layoutWeight(1)
              .padding({ top: 14, bottom: 14, left: 6, right: 6 })
              .borderRadius(18)
              .backgroundColor(this.colors.surfaceSubtle)
              .border({ width: 0.7, color: this.colors.borderSubtle })
              .onClick(() => { this.onIdentify(item.key) })
            }, (item: RecognizeSourceOption) => 'rec-' + item.key)
          }
          .width('100%')
          .padding({ left: 18, right: 18, bottom: this.safeBottom + 20 })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 440 })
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
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.OPACITY.animation({ duration: 240, curve: Curve.EaseOut }))
  }
}

@Component
export struct SyncSheet {
  @Prop role: string = 'off'
  @Prop localHostReady: boolean = false
  @Prop connected: boolean = false
  @Prop connecting: boolean = false
  @Prop localTrackTitle: string = ''
  @Prop hostName: string = ''
  @Prop activeRemoteUrl: string = ''
  @Prop hostUrl: string = ''
  @Prop hostRoomCode: string = ''
  @Prop hostShareLink: string = ''
  @Prop hostAllowLanQuick: boolean = true
  @Prop localAccountTag: string = ''
  @Prop peers: SyncPeerDto[] = []
  @Prop targetInput: string = ''
  @Prop codeInput: string = ''
  @Prop listenTogether: boolean = false
  @Prop rttMs: number = 0
  @Prop errorText: string = ''
  @Prop discovered: SyncDiscoveredHostDto[] = []
  @Prop remoteState: SyncRoomStateDto | null = null
  @Prop safeBottom: number = 20
  @Prop safeLeft: number = 0
  @Prop safeRight: number = 0
  @Prop isLandscapePhone: boolean = false
  @Prop accent: string = '#FF9EAE'
  @Prop sheetTint: string = '#EB16131D'
  @Prop blurMode: ThemeColorMode = ThemeColorMode.DARK
  @Prop colors: ThemeColors = DARK_THEME_COLORS
  @State private showAdvanced: boolean = false
  onClose: () => void = () => {}
  onRefreshDiscovery: () => void = () => {}
  onPickThisDevice: () => void = () => {}
  onSwitchToDevice: (host: SyncDiscoveredHostDto) => void = () => {}
  onPullDevice: (host: SyncDiscoveredHostDto) => void = () => {}
  onToggleDiscoverable: (enabled: boolean) => void = () => {}
  onToggleLanQuick: (enabled: boolean) => void = () => {}
  onCopyShareLink: () => void = () => {}
  onTargetChange: (val: string) => void = () => {}
  onCodeChange: (val: string) => void = () => {}
  onToggleListenTogether: (enabled: boolean) => void = () => {}
  onScanQr: () => void = () => {}
  onConnect: () => void = () => {}
  onLeaveKeepPlaying: () => void = () => {}
  onDisconnect: () => void = () => {}

  private hLeft(): number {
    return this.isLandscapePhone ? Math.max(20, this.safeLeft + 12) : 20
  }

  private hRight(): number {
    return this.isLandscapePhone ? Math.max(20, this.safeRight + 12) : 20
  }

  private isRemoteActive(): boolean {
    return this.role === 'client' && (this.connected || this.connecting)
  }

  private isSameAccount(host: SyncDiscoveredHostDto): boolean {
    return this.localAccountTag.length > 0 && (host.accountTag ?? '') === this.localAccountTag
  }

  private isConnectedPeer(host: SyncDiscoveredHostDto): boolean {
    if (this.isRemoteActive()) return false
    for (let i = 0; i < this.peers.length; i++) {
      if ((this.peers[i].hostUrl ?? '') === host.wsUrl) return true
    }
    return false
  }

  private allRemoteDevices(): SyncDiscoveredHostDto[] {
    const out: SyncDiscoveredHostDto[] = []
    const seen = new Set<string>()
    for (let i = 0; i < this.discovered.length; i++) {
      const h = this.discovered[i]
      if (h.wsUrl !== this.hostUrl && !seen.has(h.wsUrl)) {
        seen.add(h.wsUrl)
        out.push(h)
      }
    }
    for (let i = 0; i < this.peers.length; i++) {
      const p = this.peers[i]
      const url = p.hostUrl ?? ''
      if (url.length > 0 && url !== this.hostUrl && !seen.has(url)) {
        seen.add(url)
        out.push({
          hostId: 'peer-' + p.id,
          hostName: p.name,
          platform: p.platform,
          address: url,
          port: 41826,
          wsUrl: url,
          quickToken: p.quickToken ?? '',
          trackTitle: p.listenTogether ? '一起听中' : '已连接',
          playing: false,
          lastSeenMs: Date.now()
        })
      }
    }
    if (this.isRemoteActive() && this.activeRemoteUrl.length > 0 && this.activeRemoteUrl !== this.hostUrl && !seen.has(this.activeRemoteUrl)) {
      out.push({
        hostId: 'active-remote',
        hostName: this.hostName || this.activeRemoteUrl,
        platform: 'desktop',
        address: this.activeRemoteUrl,
        port: 41826,
        wsUrl: this.activeRemoteUrl,
        quickToken: this.codeInput,
        trackTitle: this.remoteState && this.remoteState.track ? this.remoteState.track.title : '',
        playing: this.remoteState ? this.remoteState.playing : false,
        lastSeenMs: Date.now()
      })
    }
    return out
  }

  private platformLabel(platform: string): string {
    if (platform === 'harmony') return '鸿蒙'
    if (platform === 'android') return 'Android'
    if (platform === 'ios') return 'iOS'
    return '桌面端'
  }

  private formattedCode(): string {
    if (this.hostRoomCode.length === 6) {
      return `${this.hostRoomCode.slice(0, 3)} ${this.hostRoomCode.slice(3)}`
    }
    return this.hostRoomCode
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors.scrimHeavy)
        .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
        .onClick(() => { this.onClose() })

      Column() {
        Column()
          .width(38)
          .height(4)
          .borderRadius(2)
          .backgroundColor(this.colors.surfaceStrong)
          .margin({ top: 10 })

        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
            .fontSize(20)
            .fontColor([(this.isRemoteActive() || this.peers.length > 0) ? this.colors.statusSuccess : this.accent])
          Column({ space: 2 }) {
            Text('选择播放设备')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.textPrimary)
            Text(
              this.isRemoteActive()
                ? `当前主设备：${this.hostName || '其他设备'}${this.rttMs > 0 ? ' · ' + this.rttMs + 'ms' : ''}`
                : '当前主设备：此手机（本机）'
            )
              .fontSize(12)
              .fontColor(this.isRemoteActive() ? this.colors.statusSuccess : this.colors.textMuted)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.line_viewfinder'))
              .fontSize(15)
              .fontColor([this.colors.onAccent])
            Text('扫码')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors.onAccent)
          }
          .padding({ left: 11, right: 11, top: 6, bottom: 6 })
          .borderRadius(15)
          .backgroundColor(this.accent)
          .onClick(() => { this.onScanQr() })

          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(20)
            .fontColor([this.colors.textMuted])
            .onClick(() => { this.onClose() })
        }
        .width('100%')
        .padding({ left: this.hLeft(), right: this.hRight(), top: 12, bottom: 12 })

        Scroll() {
          Column({ space: 12 }) {
            // Unified Spotify-Connect Device List
            Column({ space: 8 }) {
              Row() {
                Text('可用设备（点击即可切换主设备）')
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.colors.textMuted)
                Blank()
                Text('刷新')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.accent)
                  .onClick(() => { this.onRefreshDiscovery() })
              }
              .width('100%')

              // Row 1: This Phone
              Row({ space: 10 }) {
                Column() {
                  SymbolGlyph($r('sys.symbol.speaker_wave_2_fill'))
                    .fontSize(18)
                    .fontColor([!this.isRemoteActive() ? this.colors.statusSuccess : this.colors.textSecondary])
                }
                .width(38)
                .height(38)
                .borderRadius(12)
                .justifyContent(FlexAlign.Center)
                .backgroundColor(this.colors.surfaceSubtle)

                Column({ space: 2 }) {
                  Text('此手机（本机）')
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(!this.isRemoteActive() ? this.colors.statusSuccess : this.colors.textPrimary)
                    .maxLines(1)
                  Text(
                    !this.isRemoteActive()
                      ? (this.localTrackTitle.length > 0 ? `正在播放：${this.localTrackTitle}` : '准备就绪')
                      : '点击将当前播放切回此手机'
                  )
                    .fontSize(11)
                    .fontColor(this.colors.textMuted)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(!this.isRemoteActive() ? '当前主设备' : '切回本机')
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(!this.isRemoteActive() ? this.colors.statusSuccess : this.colors.onAccent)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(12)
                  .backgroundColor(!this.isRemoteActive() ? this.colors.surfaceSubtle : this.accent)
              }
              .width('100%')
              .padding(12)
              .borderRadius(16)
              .backgroundColor(this.colors.surfaceCard)
              .border({
                width: !this.isRemoteActive() ? 1 : 0,
                color: !this.isRemoteActive() ? this.colors.statusSuccess : Color.Transparent
              })
              .onClick(() => { this.onPickThisDevice() })

              // Rows 2..N: All discovered LAN devices + connected peers + active remote host
              ForEach(this.allRemoteDevices(), (host: SyncDiscoveredHostDto) => {
                Column({ space: 8 }) {
                  Row({ space: 10 }) {
                    Column() {
                      SymbolGlyph($r('sys.symbol.wireless_projection'))
                        .fontSize(19)
                        .fontColor([
                          ((this.isRemoteActive() && this.activeRemoteUrl === host.wsUrl) || this.isConnectedPeer(host))
                            ? this.colors.statusSuccess
                            : this.accent
                        ])
                    }
                    .width(38)
                    .height(38)
                    .borderRadius(12)
                    .justifyContent(FlexAlign.Center)
                    .backgroundColor(this.colors.surfaceSubtle)

                    Column({ space: 2 }) {
                      Row({ space: 6 }) {
                        Text(host.hostName)
                          .fontSize(14)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(
                            ((this.isRemoteActive() && this.activeRemoteUrl === host.wsUrl) || this.isConnectedPeer(host))
                              ? this.colors.statusSuccess
                              : this.colors.textPrimary
                          )
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                        if (this.isSameAccount(host)) {
                          Text('同账号')
                            .fontSize(10)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.colors.textSecondary)
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .borderRadius(8)
                            .backgroundColor(this.colors.surfaceSubtle)
                            .flexShrink(0)
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      Text(`${this.platformLabel(host.platform)} · ${host.trackTitle ? '正在播：' + host.trackTitle : (this.isConnectedPeer(host) ? '已加入本机协同' : '同 Wi-Fi 待命')}`)
                        .fontSize(11)
                        .fontColor(this.colors.textMuted)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    if (this.isRemoteActive() && this.activeRemoteUrl === host.wsUrl) {
                      Text('当前主设备')
                        .fontSize(11)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.colors.statusSuccess)
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .borderRadius(12)
                        .backgroundColor(this.colors.surfaceSubtle)
                    } else if (this.isConnectedPeer(host)) {
                      Text('已协同')
                        .fontSize(11)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.colors.statusSuccess)
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .borderRadius(12)
                        .backgroundColor(this.colors.surfaceSubtle)
                    } else if (!this.isSameAccount(host)) {
                      Text(host.quickToken.length > 0 ? '设为主设备' : '输码连接')
                        .fontSize(11)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.colors.onAccent)
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .borderRadius(12)
                        .backgroundColor(this.accent)
                    }
                  }
                  .width('100%')

                  if (this.isSameAccount(host) && !(this.isRemoteActive() && this.activeRemoteUrl === host.wsUrl) && !this.isConnectedPeer(host)) {
                    Row({ space: 8 }) {
                      Text('拉入协同（本机主控）')
                        .layoutWeight(1)
                        .height(34)
                        .fontSize(12)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.colors.onAccent)
                        .textAlign(TextAlign.Center)
                        .borderRadius(11)
                        .backgroundColor(this.accent)
                        .onClick(() => {
                          this.onPullDevice(host)
                        })

                      Text(host.quickToken.length > 0 ? '设为主设备' : '输码连接')
                        .layoutWeight(1)
                        .height(34)
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.colors.textPrimary)
                        .textAlign(TextAlign.Center)
                        .borderRadius(11)
                        .backgroundColor(this.colors.surfaceElevated)
                        .onClick(() => {
                          if (host.quickToken.length === 0) {
                            this.showAdvanced = true
                          }
                          this.onSwitchToDevice(host)
                        })
                    }
                    .width('100%')
                  }
                }
                .width('100%')
                .padding(12)
                .borderRadius(16)
                .backgroundColor(this.colors.surfaceCard)
                .border({
                  width: ((this.isRemoteActive() && this.activeRemoteUrl === host.wsUrl) || this.isConnectedPeer(host)) ? 1 : 0,
                  color: ((this.isRemoteActive() && this.activeRemoteUrl === host.wsUrl) || this.isConnectedPeer(host)) ? this.colors.statusSuccess : Color.Transparent
                })
                .onClick(() => {
                  if (!this.isSameAccount(host) || this.isConnectedPeer(host)) {
                    if (host.quickToken.length === 0) {
                      this.showAdvanced = true
                    }
                    this.onSwitchToDevice(host)
                  }
                })
              }, (host: SyncDiscoveredHostDto) => 'sh-' + host.hostId)

              if (this.allRemoteDevices().length === 0) {
                Row({ space: 8 }) {
                  LoadingProgress().width(15).height(15).color(this.accent)
                  Text('同 Wi-Fi 下打开电脑端油条音乐会自动出现在这里，点一下即可切换主设备')
                    .fontSize(11)
                    .fontColor(this.colors.textMuted)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding(10)
                .borderRadius(14)
                .backgroundColor(this.colors.surfaceSubtle)
              }
            }
            .width('100%')

            // Active remote mode controls (Listen Together / Leave Keep Playing / Disconnect)
            if (this.isRemoteActive()) {
              Column({ space: 10 }) {
                Row({ space: 6 }) {
                  Text('仅主设备出声（遥控）')
                    .layoutWeight(1)
                    .height(36)
                    .fontSize(12)
                    .fontWeight(!this.listenTogether ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(!this.listenTogether ? this.colors.onAccent : this.colors.textSecondary)
                    .textAlign(TextAlign.Center)
                    .borderRadius(12)
                    .backgroundColor(!this.listenTogether ? this.accent : Color.Transparent)
                    .animation({ duration: 200, curve: Curve.EaseInOut })
                    .onClick(() => { if (this.listenTogether) this.onToggleListenTogether(false) })

                  Text('多端一起听（本机也出声）')
                    .layoutWeight(1)
                    .height(36)
                    .fontSize(12)
                    .fontWeight(this.listenTogether ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.listenTogether ? this.colors.onAccent : this.colors.textSecondary)
                    .textAlign(TextAlign.Center)
                    .borderRadius(12)
                    .backgroundColor(this.listenTogether ? this.accent : Color.Transparent)
                    .animation({ duration: 200, curve: Curve.EaseInOut })
                    .onClick(() => { if (!this.listenTogether) this.onToggleListenTogether(true) })
                }
                .width('100%')
                .padding(4)
                .borderRadius(15)
                .backgroundColor(this.colors.surfaceSubtle)

                Row({ space: 10 }) {
                  Button('退出并独立续播')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.colors.textPrimary)
                    .backgroundColor(this.colors.surfaceElevated)
                    .borderRadius(14)
                    .onClick(() => { this.onLeaveKeepPlaying() })

                  Button('断开连接')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.colors.statusDanger)
                    .backgroundColor(this.colors.statusDangerBg)
                    .borderRadius(14)
                    .onClick(() => { this.onDisconnect() })
                }
                .width('100%')
              }
              .width('100%')
              .padding(12)
              .borderRadius(16)
              .backgroundColor(this.colors.surfaceCard)
            } else if (this.peers.length > 0) {
              Column({ space: 6 }) {
                Text('正在协同的设备')
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.colors.textMuted)
                  .width('100%')
                ForEach(this.peers, (peer: SyncPeerDto) => {
                  Row({ space: 8 }) {
                    Text(peer.name)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors.textPrimary)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.platformLabel(peer.platform))
                      .fontSize(11)
                      .fontColor(this.colors.textMuted)
                    Text(peer.listenTogether ? '一起听' : '遥控中')
                      .fontSize(11)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(peer.listenTogether ? this.colors.onAccent : this.accent)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(10)
                      .backgroundColor(peer.listenTogether ? this.colors.statusSuccess : this.colors.surfaceSubtle)
                  }
                  .width('100%')
                  .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                  .borderRadius(12)
                  .backgroundColor(this.colors.surfaceCard)
                }, (peer: SyncPeerDto) => 'sp-' + peer.id)
              }
              .width('100%')
            }

            if (this.errorText.length > 0) {
              Text(this.errorText)
                .fontSize(12)
                .fontColor(this.colors.statusDanger)
                .width('100%')
            }

            Row() {
              Text('二维码配对 / 局域网设置')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors.textMuted)
              Blank()
              SymbolGlyph(this.showAdvanced ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                .fontSize(14)
                .fontColor([this.colors.textMuted])
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .borderRadius(14)
            .backgroundColor(this.colors.surfaceSubtle)
            .onClick(() => {
              this.getUIContext().animateTo({ curve: curves.interpolatingSpring(0, 1, 260, 28) }, () => {
                this.showAdvanced = !this.showAdvanced
              })
            })

            if (this.showAdvanced) {
              Column({ space: 10 }) {
                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text('允许同 Wi-Fi 设备发现本机')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors.textPrimary)
                    Text('开启后电脑端可直接看到并切换到此手机')
                      .fontSize(11)
                      .fontColor(this.colors.textMuted)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Toggle({ type: ToggleType.Switch, isOn: this.localHostReady })
                    .selectedColor(this.accent)
                    .onChange((enabled: boolean) => {
                      if (enabled !== this.localHostReady) this.onToggleDiscoverable(enabled)
                    })
                }
                .width('100%')

                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text('同 Wi-Fi 免输配对码一键切换')
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors.textPrimary)
                    Text('公共 Wi-Fi 可关闭此项，切入需 6 位配对码')
                      .fontSize(11)
                      .fontColor(this.colors.textMuted)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Toggle({ type: ToggleType.Switch, isOn: this.hostAllowLanQuick })
                    .selectedColor(this.accent)
                    .onChange((enabled: boolean) => { this.onToggleLanQuick(enabled) })
                }
                .width('100%')

                if (this.localHostReady && this.hostShareLink.length > 0) {
                  Row({ space: 12 }) {
                    Column() {
                      QRCode(this.hostShareLink)
                        .width(96)
                        .height(96)
                        .color('#111111')
                        .backgroundColor('#FFFFFF')
                    }
                    .padding(6)
                    .borderRadius(12)
                    .backgroundColor('#FFFFFF')

                    Column({ space: 5 }) {
                      Text('配对码（路由器隔离广播时用）')
                        .fontSize(11)
                        .fontColor(this.colors.textMuted)
                      Text(this.formattedCode())
                        .fontSize(20)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.accent)
                        .letterSpacing(3)
                      Text(this.hostUrl)
                        .fontSize(10)
                        .fontColor(this.colors.textFaint)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Button('复制配对口令')
                        .height(28)
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.colors.textPrimary)
                        .backgroundColor(this.colors.surfaceElevated)
                        .borderRadius(11)
                        .padding({ left: 10, right: 10 })
                        .onClick(() => { this.onCopyShareLink() })
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                  }
                  .width('100%')
                  .padding(10)
                  .borderRadius(14)
                  .backgroundColor(this.colors.surfaceSubtle)
                }

                TextInput({ placeholder: '局域网 IP:端口 / 粘贴配对口令', text: this.targetInput })
                  .fontSize(13)
                  .fontColor(this.colors.textPrimary)
                  .placeholderColor(this.colors.textFaint)
                  .backgroundColor(this.colors.borderSubtle)
                  .borderRadius(12)
                  .height(42)
                  .padding({ left: 12, right: 12 })
                  .onChange((val: string) => { this.onTargetChange(val) })

                Row({ space: 8 }) {
                  TextInput({ placeholder: '6 位配对码（口令已含可留空）', text: this.codeInput })
                    .layoutWeight(1)
                    .fontSize(13)
                    .fontColor(this.colors.textPrimary)
                    .placeholderColor(this.colors.textFaint)
                    .backgroundColor(this.colors.borderSubtle)
                    .borderRadius(12)
                    .height(42)
                    .padding({ left: 12, right: 12 })
                    .onChange((val: string) => { this.onCodeChange(val) })

                  Button('连接')
                    .height(42)
                    .fontSize(14)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.colors.onAccent)
                    .backgroundColor(this.accent)
                    .borderRadius(12)
                    .padding({ left: 18, right: 18 })
                    .onClick(() => { this.onConnect() })
                }
                .width('100%')
              }
              .width('100%')
              .padding(14)
              .borderRadius(16)
              .backgroundColor(this.colors.surfaceCard)
            }
          }
          .padding({ left: this.hLeft(), right: this.hRight(), top: 4, bottom: this.safeBottom + 24 })
        }
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .constraintSize({ maxHeight: this.isLandscapePhone ? '88%' : '82%' })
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
    .width('100%')
    .height('100%')
    .transition(TransitionEffect.OPACITY.animation({ duration: 240, curve: Curve.EaseOut }))
  }
}
