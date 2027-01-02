import { useEffect, useState } from 'react'
import { AudioLines, CheckCircle2, Copy, Download, FolderOpen, X } from 'lucide-react'
import { diagnostics } from '../../shared/diagnostics'
import { audioQualities, scrobbleModes, type AudioQuality, type BeatModelStatus, type ScrobbleMode, type UpdateInfo } from '../../shared/music'
import type { useDownloads } from './downloads'
import { ModalDialog } from './modal-dialog'
import type { Player } from './player'
import { MAX_FADE_SECONDS, MIN_FADE_SECONDS } from './player-logic'
import { themePreferences, type ThemePreference } from './theme'
import { errorText } from './view-helpers'

const qualityOrder = Object.keys(audioQualities) as AudioQuality[]
const themeOrder = Object.keys(themePreferences) as ThemePreference[]

function megabytes(bytes: number) {
  return (bytes / 1_000_000).toFixed(1)
}

function ModelDownloadCard({ title, hint, getStatus, onStatus, triggerDownload }: {
  title: string
  hint?: string
  getStatus: () => Promise<BeatModelStatus>
  onStatus: (listener: (status: BeatModelStatus) => void) => () => void
  triggerDownload: () => Promise<void>
}) {
  const [status, setStatus] = useState<BeatModelStatus>()
  const [error, setError] = useState(false)
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    let awaitingSnapshot = true
    const unsubscribe = onStatus(next => {
      awaitingSnapshot = false
      setError(false)
      setStatus(next)
    })
    void getStatus().then(
      next => { if (awaitingSnapshot) setStatus(next) },
      () => { if (awaitingSnapshot) setError(true) },
    )
    return () => { awaitingSnapshot = false; unsubscribe() }
  }, [getStatus, onStatus])

  async function download() {
    setBusy(true)
    setError(false)
    try {
      if (error) setStatus(await getStatus())
      else await triggerDownload()
    } catch { setError(true) }
    finally { setBusy(false) }
  }

  const state = status?.state
  const downloading = state === 'downloading'
  const percent = status ? Math.floor(status.received * 100 / status.total) : 0
  const failed = error || state === 'failed'
  let text = '正在检查…'
  if (error) text = '无法读取模型状态'
  else if (status) {
    const size = megabytes(status.total) + ' MB'
    if (downloading) text = '下载中 ' + percent + '% · ' + megabytes(status.received) + ' / ' + size
    else if (state === 'verifying') text = '正在校验文件…'
    else if (state === 'ready') text = '已下载 · ' + size
    else if (failed) text = '下载或校验失败'
    else text = status.received ? '已缓存 ' + megabytes(status.received) + ' / ' + size : (hint ? `${hint} · ${size}` : '未下载 · ' + size)
  }
  return (
    <div className="beat-model">
      <div className="beat-model-row">
        <strong><AudioLines size={15} />{title}</strong>
        <span role="status" className={state === 'ready' ? 'model-ready' : undefined}>
          {state === 'ready' && <CheckCircle2 size={14} />}{text}
        </span>
        {(state === 'missing' || failed) &&
          <button type="button" onClick={download} disabled={busy}>
            <Download size={13} />{failed ? '重试' : status?.received ? '继续下载' : '下载'}
          </button>}
      </div>
      {downloading && <progress aria-label={title + '下载进度'} value={percent} max={100} />}
    </div>
  )
}

function BeatModelDownload() {
  return (
    <>
      <ModelDownloadCard
        title="Beat This! 节拍模型"
        getStatus={window.music.beatModelStatus}
        onStatus={window.music.onBeatModelStatus}
        triggerDownload={window.music.downloadBeatModels}
      />
      <ModelDownloadCard
        title="Stem AI 人声增强模型"
        hint="可选 · 已内置四轨分轨，下载后叠加 AI 人声分离"
        getStatus={window.music.stemModelStatus}
        onStatus={window.music.onStemModelStatus}
        triggerDownload={window.music.downloadStemModels}
      />
    </>
  )
}

function QualitySegment({ label, value, onChange }: {
  label: string
  value: AudioQuality
  onChange: (next: AudioQuality) => void
}) {
  return (
    <div className="settings-segment" role="group" aria-label={label}>
      {qualityOrder.map(option => (
        <button key={option} type="button" aria-pressed={option === value} onClick={() => onChange(option)}>
          {audioQualities[option]}
        </button>
      ))}
    </div>
  )
}

export function SettingsDialog({ player, downloads, theme, setTheme, notify, close, dynamicCover, setDynamicCover, sponsorEnabled, setSponsorEnabled, updateInfo, checkingUpdate, checkForUpdates, openUpdate }: {
  player: Player
  downloads: ReturnType<typeof useDownloads>
  theme: ThemePreference
  setTheme: (next: ThemePreference) => void
  notify: (message: string) => void
  close: () => void
  dynamicCover: boolean
  setDynamicCover: (enabled: boolean) => void
  sponsorEnabled: boolean
  setSponsorEnabled: (enabled: boolean) => void
  updateInfo: UpdateInfo | null
  checkingUpdate: boolean
  checkForUpdates: () => void
  openUpdate: (url: string) => void
}) {
  const percentage = ((player.fadeSeconds - MIN_FADE_SECONDS) / (MAX_FADE_SECONDS - MIN_FADE_SECONDS)) * 100
  const [backgroundPlayback, setBackgroundPlayback] = useState(true)

  useEffect(() => {
    let active = true
    void window.music.getBackgroundPlayback().then(val => {
      if (active) setBackgroundPlayback(val)
    }).catch(() => {})
    return () => { active = false }
  }, [])

  function toggleBackgroundPlayback() {
    const next = !backgroundPlayback
    setBackgroundPlayback(next)
    void window.music.setBackgroundPlayback(next).then(saved => {
      setBackgroundPlayback(saved)
      notify(saved ? '已开启后台播放（关闭窗口时最小化到托盘）' : '已关闭后台播放（关闭窗口直接退出）')
    }).catch(() => {})
  }

  return (
    <ModalDialog heading="settings-heading" className="settings-dialog" close={close}>
      <div className="dialog-content settings-body">
        <button type="button" className="icon-button modal-close" onClick={close} aria-label="关闭窗口">
          <X size={20} />
        </button>
        <h2 id="settings-heading">设置</h2>

        <section className="settings-group" aria-labelledby="settings-appearance">
          <h3 id="settings-appearance">外观</h3>
          <div className="settings-row settings-stack">
            <div className="settings-copy">
              <strong>主题模式</strong>
              <span>默认跟随 Windows 系统浅色 / 深色自动切换</span>
            </div>
            <div className="settings-segment settings-segment-3" role="group" aria-label="主题模式">
              {themeOrder.map(option => (
                <button key={option} type="button" aria-pressed={option === theme} onClick={() => setTheme(option)}>
                  {themePreferences[option]}
                </button>
              ))}
            </div>
          </div>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>动态封面</strong>
              <span>登录后优先播放网易云动态封面，没有动态资源时回退静态封面</span>
            </div>
            <button type="button" role="switch" className={'settings-switch' + (dynamicCover ? ' is-on' : '')}
              aria-label="动态封面" aria-checked={dynamicCover} onClick={() => setDynamicCover(!dynamicCover)}>
              <span />
            </button>
          </div>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>显示求赞助入口</strong>
              <span>在侧栏显示项目赞助入口，关闭后只会隐藏入口，不影响播放</span>
            </div>
            <button type="button" role="switch" className={'settings-switch' + (sponsorEnabled ? ' is-on' : '')}
              aria-label="显示求赞助入口" aria-checked={sponsorEnabled}
              onClick={() => setSponsorEnabled(!sponsorEnabled)}>
              <span />
            </button>
          </div>
        </section>

        <section className="settings-group" aria-labelledby="settings-playback">
          <h3 id="settings-playback">播放</h3>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>后台播放（关闭窗口最小化到托盘）</strong>
              <span>关闭主窗口后保持音乐播放与多端协同在线，可在右下角托盘图标还原或退出</span>
            </div>
            <button type="button" role="switch" className={'settings-switch' + (backgroundPlayback ? ' is-on' : '')}
              aria-label="后台播放" aria-checked={backgroundPlayback}
              onClick={toggleBackgroundPlayback}>
              <span />
            </button>
          </div>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>AutoMix 智能衔接</strong>
              <span>{player.mixMessage || '在本机分析节拍，自动切歌时对齐重拍'}</span>
            </div>
            <button type="button" role="switch" className={'settings-switch' + (player.autoMix ? ' is-on' : '')}
              aria-label="AutoMix 智能衔接" aria-checked={player.autoMix}
              onClick={() => player.setAutoMix(!player.autoMix)}>
              <span />
            </button>
          </div>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>音量均衡</strong>
              <span>自动调节不同歌曲之间的音量差异</span>
            </div>
            <button type="button" role="switch" className={'settings-switch' + (player.loudnessNorm ? ' is-on' : '')}
              aria-label="音量均衡" aria-checked={player.loudnessNorm}
              onClick={() => player.setLoudnessNorm(!player.loudnessNorm)}>
              <span />
            </button>
          </div>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>自动顺滑排歌</strong>
              <span>播放歌单、切歌或完成节拍分析后，按 BPM 与调性自动重排待播队列</span>
            </div>
            <button type="button" role="switch" className={'settings-switch' + (player.autoSmartOrder ? ' is-on' : '')}
              aria-label="自动顺滑排歌" aria-checked={player.autoSmartOrder}
              onClick={() => player.setAutoSmartOrder(!player.autoSmartOrder)}>
              <span />
            </button>
          </div>
          <BeatModelDownload />
          <div className="settings-row">
            <div className="settings-copy">
              <strong>淡入淡出</strong>
              <span id="fade-description">{player.autoMix
                ? '已随 AutoMix 开启，无法混音时自动使用淡入淡出'
                : '切歌、暂停与继续播放时平滑过渡音量'}</span>
            </div>
            <button type="button" role="switch" className={'settings-switch' + (player.fadeEnabled ? ' is-on' : '')}
              aria-label="淡入淡出" aria-checked={player.fadeEnabled} aria-describedby="fade-description"
              disabled={player.autoMix}
              onClick={() => player.setFadeEnabled(!player.fadeEnabled)}>
              <span />
            </button>
          </div>
          <div className={'settings-row settings-slider-row' + (player.fadeEnabled ? '' : ' is-disabled')}>
            <div className="settings-copy">
              <strong>淡入淡出时长</strong>
              <span>切歌渐入与曲尾渐出的持续时间</span>
            </div>
            <div className="settings-slider">
              <input type="range" className="range" aria-label="淡入淡出时长"
                min={MIN_FADE_SECONDS} max={MAX_FADE_SECONDS} step={0.5}
                value={player.fadeSeconds} disabled={!player.fadeEnabled}
                onChange={event => player.setFadeSeconds(Number(event.currentTarget.value))}
                style={{ background: 'linear-gradient(to right, var(--accent) ' + percentage + '%, var(--range) ' + percentage + '%)' }} />
              <output>{player.fadeSeconds.toFixed(1)} 秒</output>
            </div>
          </div>
          <div className="settings-row settings-stack">
            <div className="settings-copy">
              <strong>播放音质</strong>
              <span>实际返回音质取决于账号与曲目授权</span>
            </div>
            <QualitySegment label="播放音质" value={player.quality} onChange={player.changeQuality} />
          </div>
        </section>

        <section className="settings-group" aria-labelledby="settings-scrobble">
          <h3 id="settings-scrobble">听歌打卡</h3>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>启用听歌打卡</strong>
              <span>按实际收听时长同步 NCM 播放记录</span>
            </div>
            <button type="button" role="switch" className={'settings-switch' + (player.scrobbleEnabled ? ' is-on' : '')}
              aria-label="启用听歌打卡" aria-checked={player.scrobbleEnabled}
              onClick={() => player.setScrobbleEnabled(!player.scrobbleEnabled)}>
              <span />
            </button>
          </div>
          <div className={'settings-row' + (player.scrobbleEnabled ? '' : ' is-disabled')}>
            <div className="settings-copy">
              <strong>NCM 听歌打卡方式</strong>
              <span>选择同步播放记录时使用的上报协议</span>
            </div>
            <select
              className="settings-select"
              aria-label="NCM 听歌打卡方式"
              value={player.scrobbleMode}
              disabled={!player.scrobbleEnabled}
              onChange={event => player.setScrobbleMode(event.currentTarget.value as ScrobbleMode)}
            >
              {(Object.keys(scrobbleModes) as ScrobbleMode[]).map(mode => (
                <option key={mode} value={mode}>{scrobbleModes[mode]}</option>
              ))}
            </select>
          </div>
        </section>

        <section className="settings-group" aria-labelledby="settings-download">
          <h3 id="settings-download">下载</h3>
          <div className="settings-row settings-stack">
            <div className="settings-copy">
              <strong>默认下载音质</strong>
              <span>下载歌曲时默认高亮此音质</span>
            </div>
            <QualitySegment label="默认下载音质" value={downloads.quality} onChange={downloads.setQuality} />
          </div>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>下载目录</strong>
              <span>系统「下载 › 油条音乐」文件夹</span>
            </div>
            <button type="button" className="button secondary small"
              onClick={() => void window.music.openDownloads().catch(reason => notify(errorText(reason)))}>
              <FolderOpen size={15} /> 打开目录
            </button>
          </div>
        </section>

        <section className="settings-group" aria-labelledby="settings-shortcuts">
          <h3 id="settings-shortcuts">快捷键与诊断</h3>
          <div className="settings-shortcuts">
            <span><kbd>Ctrl</kbd> + <kbd>K</kbd> 搜索</span>
            <span><kbd>Space</kbd> 播放 / 暂停</span>
            <span><kbd>Esc</kbd> 关闭歌词或弹窗</span>
          </div>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>诊断日志</strong>
              <span>复制近期播放与网络异常记录，便于排查问题</span>
            </div>
            <button type="button" className="button secondary small"
              onClick={() => void navigator.clipboard.writeText(diagnostics.exportText())
                .then(() => notify('已复制诊断日志'))
                .catch(reason => notify(errorText(reason)))}>
              <Copy size={14} /> 复制日志
            </button>
          </div>
        </section>
        <section className="settings-group" aria-labelledby="settings-update">
          <h3 id="settings-update">更新</h3>
          <div className="settings-row">
            <div className="settings-copy">
              <strong>{updateInfo ? `发现 v${updateInfo.latestVersion}` : '自动检查更新'}</strong>
              <span>{updateInfo ? updateInfo.releaseName : '启动后自动检查，每 6 小时检查一次'}</span>
            </div>
            <button type="button" className="button secondary small" disabled={checkingUpdate}
              onClick={checkForUpdates}>{checkingUpdate ? '检查中…' : '立即检查'}</button>
          </div>
          {updateInfo && <button type="button" className="button primary small update-open-button"
            onClick={() => openUpdate(updateInfo.releaseUrl)}>打开发布页</button>}
        </section>
      </div>
    </ModalDialog>
  )
}
