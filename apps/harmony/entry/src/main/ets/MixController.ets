import { audio } from '@kit.AudioKit'
import { fileIo } from '@kit.CoreFileKit'
import { media } from '@kit.MediaKit'
import { webview } from '@kit.ArkWeb'
import { beatGrid, computeBridgeRate, computeMixGains, MixDeck, MobileMixPlan, planMobileMix, renderHarmonyFourStemBridgeWav } from './AutoMix'
import { AudioQuality, DownloadedItem, resolveStream, Song } from './Catalog'
import { diagnostics } from './Diagnostics'
import { LocalStore } from './Storage'
import { PlayMode } from './UiModels'

export interface MixHostBridge {
  getPlayer: () => media.AVPlayer | undefined
  getQueue: () => Song[]
  getCurrentIndex: () => number
  getDuration: () => number
  getPlayQuality: () => AudioQuality
  getPlaybackSpeed: () => number
  speedToEnum: (speed: number) => media.PlaybackSpeed
  getAutoMix: () => boolean
  getFadeSeconds: () => number
  getTargetVolume?: () => number
  getTargetVolumeForGainDb?: (gainDb?: number) => number
  getSleepMode: () => string
  getPlayMode: () => PlayMode
  getMixWeb: () => webview.WebviewController
  getMixSource: () => string
  getStemModelPath?: () => string
  getStore: () => LocalStore
  findDownload: (songId: number) => DownloadedItem | null
  nextIndex: (step: number, automatic: boolean) => number
  onStateUpdate: (state: string, progress: number, statusText: string, mixing: boolean) => void
  onFeaturesRecorded?: (outSongId: number, inSongId: number, plan: MobileMixPlan) => void
  onPromote: (index: number, seekMs: number, deck: MixDeck) => void
}

export class MixController {
  private mixId: number = 0
  private mixTimer: number = -1
  private mixAttempt: boolean = false
  private sessionActivation?: Promise<boolean>
  private deck?: MixDeck
  private host: MixHostBridge

  constructor(host: MixHostBridge) {
    this.host = host
  }

  hasAttempted(): boolean {
    return this.mixAttempt
  }

  promoteActiveIfPlaying(): boolean {
    if (this.deck && this.deck.player.state === 'playing' && this.host.getQueue()[this.deck.index]?.id === this.deck.id) {
      this.promote(this.deck)
      return true
    }
    return false
  }

  fadeWindow(): number {
    const fade = this.host.getFadeSeconds()
    return this.host.getAutoMix() && !fade ? 4 : fade
  }

  private async activateSession(): Promise<boolean> {
    try {
      const manager = audio.getAudioManager().getSessionManager()
      const strategy: audio.AudioSessionStrategy = {
        concurrencyMode: audio.AudioConcurrencyMode.CONCURRENCY_MIX_WITH_OTHERS
      }
      await manager.activateAudioSession(strategy)
      return true
    } catch (err) {
      diagnostics.record('automix', 'activateAudioSession failed', err)
      return false
    }
  }

  private async releaseSession(): Promise<void> {
    const activation = this.sessionActivation
    this.sessionActivation = undefined
    if (!activation) return
    try {
      const activated = await activation
      if (!activated || this.sessionActivation) return
      const manager = audio.getAudioManager().getSessionManager()
      if (manager.isAudioSessionActivated()) await manager.deactivateAudioSession()
    } catch (err) {
      diagnostics.record('automix', 'deactivateAudioSession failed', err)
    }
  }

  cancel(restoreVolume: boolean = true): void {
    const hadMix = this.deck !== undefined || this.mixTimer >= 0 || this.sessionActivation !== undefined
    this.mixId++
    this.mixAttempt = false
    this.host.onStateUpdate('idle', 0, '', false)
    if (this.mixTimer >= 0) clearInterval(this.mixTimer)
    this.mixTimer = -1
    const next = this.deck
    this.deck = undefined
    if (next) {
      this.releaseStemDeck(next)
      const store = this.host.getStore()
      next.player.release().catch((err: Object) => {
        diagnostics.record('automix', 'release mix deck failed', err)
      }).finally(() => {
        store.closeFd(next.fd)
      })
    }
    this.releaseSession()
    if (restoreVolume && hadMix) {
      const current = this.host.getPlayer()
      if (current) {
        const target = this.host.getTargetVolume ? this.host.getTargetVolume() : 1
        try { current.setVolume(target) } catch (err) {
          diagnostics.record('automix', 'restore player volume failed', err)
        }
      }
    }
  }

  private releaseStemDeck(next: MixDeck): void {
    const sp = next.stemPlayer
    const sfd = next.stemFd
    const swav = next.stemWavPath
    next.stemPlayer = undefined
    next.stemFd = -1
    next.stemWavPath = ''
    next.stemActive = false
    next.stemIsBridge = false
    next.stemAi = false
    const store = this.host.getStore()
    if (sp) {
      sp.release().catch(() => {}).finally(() => {
        store.closeFd(sfd)
        if (swav) {
          try { if (fileIo.accessSync(swav)) fileIo.unlinkSync(swav) } catch {}
        }
      })
    } else {
      store.closeFd(sfd)
      if (swav) {
        try { if (fileIo.accessSync(swav)) fileIo.unlinkSync(swav) } catch {}
      }
    }
  }

  private async prepareStemTrack(
    next: MixDeck,
    plan: MobileMixPlan,
    modelPath: string,
    baseLabel: string,
    active: () => boolean
  ): Promise<void> {
    const store = this.host.getStore()
    const cacheDir = store.getCacheDir() || store.getFilesDir()
    if (!cacheDir) return
    const wavPath = `${cacheDir}/stem4_bridge_${this.mixId}.wav`
    const statsJson = await renderHarmonyFourStemBridgeWav(this.host.getMixWeb(), plan, modelPath, wavPath, active)
    if (!statsJson || !active() || this.deck !== next || next.window > 0) {
      try { if (fileIo.accessSync(wavPath)) fileIo.unlinkSync(wavPath) } catch {}
      return
    }
    diagnostics.record('automix', `Harmony 4-Stem bridge ready: ${statsJson}`)
    const usedAi = statsJson.indexOf('"ai":true') >= 0
    const opened = store.openLocalFdUrl(wavPath)
    if (!opened) {
      try { if (fileIo.accessSync(wavPath)) fileIo.unlinkSync(wavPath) } catch {}
      return
    }
    const sp = await media.createAVPlayer()
    if (!active() || this.deck !== next || next.window > 0) {
      sp.release().catch(() => {}).finally(() => {
        store.closeFd(opened.fd)
        try { if (fileIo.accessSync(wavPath)) fileIo.unlinkSync(wavPath) } catch {}
      })
      return
    }
    next.stemPlayer = sp
    next.stemFd = opened.fd
    next.stemWavPath = wavPath
    next.stemIsBridge = true
    next.stemAi = usedAi
    sp.on('error', () => {
      if (this.deck === next) this.releaseStemDeck(next)
    })
    sp.on('stateChange', (state: media.AVPlayerState) => {
      if (!active() || this.deck !== next) return
      if (state === 'initialized') {
        sp.audioRendererInfo = { usage: audio.StreamUsage.STREAM_USAGE_MUSIC, rendererFlags: 0 }
        sp.prepare().catch(() => {
          if (this.deck === next) this.releaseStemDeck(next)
        })
      } else if (state === 'prepared') {
        sp.setVolume(0)
        if (next.window === 0) {
          const prefix = next.stemAi ? 'AI 四轨分轨' : '四轨分轨'
          this.host.onStateUpdate('ready', 100, `已就位 · ${prefix} + ${baseLabel}`, false)
        }
      }
    })
    sp.url = opened.url
  }

  async prepare(): Promise<void> {
    this.mixAttempt = true
    const token = ++this.mixId
    const active = (): boolean => token === this.mixId
    const index = this.host.nextIndex(1, true)
    const curIdx = this.host.getCurrentIndex()
    if (index < 0 || index === curIdx) return
    const queue = this.host.getQueue()
    const song = queue[index]
    if (!song) return
    if (song.dt > 0 && song.dt < 30000) {
      this.host.onStateUpdate('fallback', 0, '下首曲目短于 30 秒（将使用常规淡入淡出）', false)
      return
    }
    this.host.onStateUpdate('preparing', 6, `正在预取《${song.name}》音源…`, false)
    const local = this.host.findDownload(song.id)
    const playQuality = this.host.getPlayQuality()
    const stream = local ? null : await resolveStream(song.id, playQuality)
    if (!active()) return
    if (!local && (!stream || stream.isTrial)) {
      this.host.onStateUpdate('fallback', 0, '下首为试听或无授权音源（将使用常规淡入淡出）', false)
      return
    }
    this.host.onStateUpdate('preparing', 12, '正在初始化副轨播放器…', false)
    const player = await media.createAVPlayer()
    if (!active()) {
      await player.release()
      return
    }
    const next = new MixDeck(index, song.id, player, local?.quality ?? stream?.quality ?? playQuality)
    this.deck = next
    if (local) {
      const opened = this.host.getStore().openLocalFdUrl(local.filePath)
      if (!opened) {
        this.cancel()
        this.mixAttempt = true
        return
      }
      next.url = opened.url
      next.fd = opened.fd
    } else if (stream) {
      next.url = stream.url
      next.gainDb = stream.gainDb ?? 0
    }
    const abort = (): void => {
      if (active()) {
        this.cancel()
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
        this.mixTimer = setInterval(() => { this.tick(next) }, 32)
      } else if (state === 'paused' || state === 'completed') {
        abort()
      }
    })
    player.url = next.url
    const duration = this.host.getDuration()
    const outDurSec = Math.max(30, duration / 1000)
    const inDurSec = song.dt > 0 ? Math.max(30, song.dt / 1000) : 180
    const mixWeb = this.host.getMixWeb()
    const mixSource = this.host.getMixSource()
    const plan = await planMobileMix(
      mixWeb,
      mixSource,
      outDurSec,
      local?.filePath ?? next.url,
      inDurSec,
      this.fadeWindow(),
      active,
      (percent: number, stage: string) => {
        if (!active() || next.window > 0) return
        this.host.onStateUpdate('preparing', percent, stage, false)
      }
    )
    if (!active() || next.window > 0) return
    if (plan) {
      next.plan = plan
      const curSong = queue[curIdx]
      if (curSong && this.host.onFeaturesRecorded) {
        this.host.onFeaturesRecorded(curSong.id, song.id, plan)
      }
      next.rate = computeBridgeRate(plan.outPlaybackRate, 0)
      const bpmLabel = plan.bpmOut > 0 && plan.bpmIn > 0
        ? `（${Math.round(plan.bpmOut)} → ${Math.round(plan.bpmIn)} BPM）`
        : ''
      const label = plan.kind === 'beatmatch'
        ? `已就位 · 保音调对拍${bpmLabel}`
        : plan.kind === 'bridge'
          ? `已就位 · 桥接变速${bpmLabel}`
          : '已就位 · 等功率交叉淡化'
      this.host.onStateUpdate('ready', 100, label, false)
      if (player.state === 'prepared' && plan.inStartMs > 250 && !next.inSeekApplied) {
        next.inSeekApplied = true
        try { player.seek(plan.inStartMs) } catch (err) {
          diagnostics.record('automix', 'pre-seek mix deck failed', err)
        }
      }
      const stemModelPath = this.host.getStemModelPath ? this.host.getStemModelPath() : ''
      if (next.window === 0) {
        const shortLabel = plan.kind === 'beatmatch'
          ? `保音调对拍${bpmLabel}`
          : plan.kind === 'bridge'
            ? `桥接变速${bpmLabel}`
            : '等功率交叉淡化'
        this.prepareStemTrack(next, plan, stemModelPath, shortLabel, active).catch((err: Object) => {
          diagnostics.record('automix', 'prepareStemTrack failed', err)
        })
      }
      return
    }
    this.host.onStateUpdate('preparing', 86, '正在尝试基础节拍对齐…', false)
    const a = await beatGrid(mixWeb, mixSource, active)
    if (!active() || next.window > 0) return
    if (a.length !== 2) {
      this.host.onStateUpdate('ready', 100, '已就位 · 双轨等功率交叉淡化', false)
      return
    }
    const b = await beatGrid(mixWeb, local?.filePath ?? next.url, active)
    if (!active() || next.window > 0) return
    if (b.length === 2) {
      const ratio = b[0] / a[0]
      if (ratio >= 0.94 && ratio <= 1.06) {
        next.rate = ratio
        next.shift = (duration - this.fadeWindow() * 1000 - a[1] + b[1] / ratio) % a[0]
        this.host.onStateUpdate('ready', 100, '已就位 · 本地节拍对拍', false)
        return
      }
    }
    this.host.onStateUpdate('ready', 100, '已就位 · 双轨等功率交叉淡化', false)
  }

  private tick(next: MixDeck): void {
    const current = this.host.getPlayer()
    if (this.deck !== next) return
    const queue = this.host.getQueue()
    const bridgeRunning = next.stemActive && next.stemIsBridge
    if (!current || (!bridgeRunning && current.state !== 'playing') || queue[next.index]?.id !== next.id ||
      this.host.getSleepMode() === 'track' || this.host.getPlayMode() === 'repeat') {
      this.cancel()
      return
    }
    const duration = this.host.getDuration()
    const nowMs = current.currentTime
    const left = duration - nowMs
    const plan = next.plan
    const p = next.player
    const playbackSpeed = this.host.getPlaybackSpeed()
    if (plan && plan.inStartMs > 250 && !next.inSeekApplied && p.state === 'prepared') {
      next.inSeekApplied = true
      try { p.seek(plan.inStartMs) } catch (err) {
        diagnostics.record('automix', 'tick pre-seek failed', err)
      }
    }
    const shouldStart = plan
      ? (nowMs >= plan.outStartMs || left <= this.fadeWindow() * 1000)
      : (left <= this.fadeWindow() * 1000 + next.shift)
    if (next.window === 0) {
      if (!shouldStart || left < 700) return
      const hasBridge = !!(next.stemPlayer && next.stemPlayer.state === 'prepared' && next.stemIsBridge)
      next.window = plan ? (hasBridge ? Math.min(plan.durationMs, 14000) : Math.min(plan.durationMs, left)) : left
      next.startAtOutMs = nowMs
      this.sessionActivation = this.activateSession()
      if (hasBridge && next.stemPlayer) {
        next.stemActive = true
        next.lastAppliedRate = 1
        const inTarget = this.host.getTargetVolumeForGainDb ? this.host.getTargetVolumeForGainDb(next.gainDb) : 1
        try { p.setPlaybackRate(playbackSpeed) } catch {
          try { p.setSpeed(this.host.speedToEnum(playbackSpeed)) } catch {}
        }
        try { next.stemPlayer.setPlaybackRate(playbackSpeed) } catch {
          try { next.stemPlayer.setSpeed(this.host.speedToEnum(playbackSpeed)) } catch {}
        }
        try { p.setVolume(0) } catch {}
        try { next.stemPlayer.setVolume(inTarget) } catch {}
        next.stemPlayer.play().catch(() => {
          next.stemActive = false
        })
        try { current.setVolume(0) } catch {}
      } else {
        const initRate = plan ? computeBridgeRate(plan.outPlaybackRate, 0) : next.rate
        next.lastAppliedRate = initRate
        try { p.setPlaybackRate(playbackSpeed * initRate) } catch {
          try { p.setSpeed(this.host.speedToEnum(playbackSpeed)) } catch (err) {
            diagnostics.record('automix', 'set mix deck speed failed', err)
          }
        }
      }
      p.play().catch((err: Object) => {
        diagnostics.record('automix', 'start mix deck play failed', err)
        if (this.deck === next) this.cancel()
      })
      return
    }
    if (p.state !== 'playing') return
    if (next.stemActive && next.stemIsBridge && next.stemPlayer) {
      const bridgeTime = next.stemPlayer.currentTime
      const elapsedMix = bridgeTime > 0 ? bridgeTime : Math.max(0, nowMs - next.startAtOutMs)
      const progress = Math.max(0, Math.min(1, elapsedMix / Math.max(next.window, 1)))
      if (progress > 0) {
        this.host.onStateUpdate('mixing', 100, next.stemAi ? '正在 AI 四轨分轨混音…' : '正在四轨分轨混音…', true)
      }
      const inTarget = this.host.getTargetVolumeForGainDb ? this.host.getTargetVolumeForGainDb(next.gainDb) : 1
      try {
        current.setVolume(0)
        if (progress < 0.94) {
          next.stemPlayer.setVolume(inTarget)
          p.setVolume(0)
        } else {
          const u = Math.max(0, Math.min(1, (progress - 0.94) / 0.06))
          next.stemPlayer.setVolume(inTarget * (1 - u))
          p.setVolume(inTarget * u)
        }
      } catch (err) {
        diagnostics.record('automix', 'apply 4-stem bridge gains failed', err)
        this.cancel()
        return
      }
      if (progress >= 0.995 || next.stemPlayer.state === 'completed') {
        try { p.setVolume(inTarget) } catch {}
        try { p.setPlaybackRate(playbackSpeed) } catch {}
        this.promote(next)
      }
      return
    }
    const progress = plan
      ? Math.max(0, Math.min(1, (nowMs - next.startAtOutMs) / Math.max(next.window, 1)))
      : Math.max(0, Math.min(1, 1 - left / Math.max(next.window, 1)))
    const phase = progress * Math.PI / 2
    if (progress > 0) {
      this.host.onStateUpdate('mixing', 100, '正在 AutoMix 混音衔接…', true)
    }
    if (plan && Math.abs(plan.outPlaybackRate - 1) > 0.004) {
      const targetRate = computeBridgeRate(plan.outPlaybackRate, progress)
      if (Math.abs(targetRate - next.lastAppliedRate) >= 0.008) {
        next.lastAppliedRate = targetRate
        try { p.setPlaybackRate(playbackSpeed * targetRate) } catch {}
      }
    }
    const gains = computeMixGains(plan ? plan.loudnessRatio : 1, progress)
    const outTarget = this.host.getTargetVolume ? this.host.getTargetVolume() : 1
    const inTarget = this.host.getTargetVolumeForGainDb ? this.host.getTargetVolumeForGainDb(next.gainDb) : 1
    try {
      const outVol = Math.max(0, Math.min(1, outTarget * gains.outGain * Math.cos(phase)))
      current.setVolume(outVol)
      p.setVolume(Math.max(0, Math.min(1, inTarget * gains.inGain * Math.sin(phase))))
    } catch (err) {
      diagnostics.record('automix', 'apply mix gains failed', err)
      this.cancel()
      return
    }
    if (progress >= 0.985 || left <= 150) {
      try { p.setPlaybackRate(playbackSpeed) } catch {}
      this.promote(next)
    }
  }

  private promote(next: MixDeck): void {
    this.deck = undefined
    this.releaseStemDeck(next)
    next.player.off('error')
    next.player.off('stateChange')
    this.host.onPromote(next.index, next.player.currentTime, next)
  }
}
