import { useEffect, useRef, useState } from 'react'
import type { Stream } from '../../shared/music'
import { MixEngine } from './mix-engine'
import { recordMixFeature } from './mix-features'
import { prepareMix, separateFourStems } from './mix-preparation'

const labels = { beatmatch: '保音调对拍', bridge: '回声扫频衔接', crossfade: '等功率交叉淡化' }

export function readAutoMix() {
  try { return localStorage.getItem('youtiao-auto-mix') === 'true' } catch { return false }
}

interface Options {
  enabled: boolean
  loudnessNorm: boolean
  audio: HTMLAudioElement
  current: Stream | null
  next: Stream | null
  currentTrackId?: string
  nextTrackId?: string
  duration: number
  nextDuration: number
  fade: number
  accountId?: string
  onFeaturesRecorded?: () => void
  advance: (stream: Stream, position: number) => boolean
}

export function useAutoMix({
  enabled, loudnessNorm, audio, current, next, currentTrackId, nextTrackId, duration, nextDuration, fade, accountId,
  onFeaturesRecorded, advance,
}: Options) {
  const [message, setMessage] = useState('')
  const [mixing, setMixing] = useState(false)
  const engine = useRef<MixEngine | null>(null)
  const onAdvance = useRef(advance)
  onAdvance.current = advance
  const onFeatures = useRef(onFeaturesRecorded)
  onFeatures.current = onFeaturesRecorded

  useEffect(() => {
    if (!enabled) engine.current?.cancel()
    if (!enabled && !loudnessNorm) {
      engine.current?.setLoudnessEnabled(false)
      return
    }
    try {
      engine.current ??= new MixEngine(audio)
      engine.current.setLoudnessEnabled(loudnessNorm)
      if (loudnessNorm && engine.current.context.state === 'suspended') {
        void engine.current.context.resume().catch(() => {})
      }
    } catch {
      if (enabled) setMessage('当前设备无法启用混音')
    }
  }, [audio, enabled, loudnessNorm])

  useEffect(() => {
    void current?.url
    engine.current?.resetLoudness(current?.gainDb, current?.peak)
  }, [current?.url, current?.gainDb, current?.peak])
  useEffect(() => () => engine.current?.close(), [])
  useEffect(() => {
    void accountId
    return () => engine.current?.cancel()
  }, [accountId])
  useEffect(() => {
    void accountId
    setMessage('')
    const mixer = engine.current
    if (enabled && !mixer) {
      setMessage('当前设备无法启用混音')
      return
    }
    // The prepared buffers belong to the stream pair. Waiting, seeking and pausing
    // only interrupt the live schedule, and must not restart model inference.
    if (!enabled || !mixer || !current || current.trial || !next || next.trial
      || duration < 50 || nextDuration < 50) return
    const controller = new AbortController()
    const { signal } = controller
    let timer: ReturnType<typeof setInterval> | undefined
    const prepare = async () => {
      setMessage('正在分析节拍…')
      mixer.setVolume(audio.muted ? 0 : audio.volume)
      await mixer.context.resume()
      const mix = await prepareMix(mixer.context, current.url, duration, next.url, nextDuration, fade, signal)
      if (signal.aborted) return
      recordMixFeature(currentTrackId, mix.outFeature)
      recordMixFeature(nextTrackId, mix.inFeature)
      onFeatures.current?.()
      const basePrefix = mix.ai ? 'Beat This!' : '本地分析'
      setMessage(`${basePrefix} · ${labels[mix.plan.kind]}`)
      timer = setInterval(() => {
        if (audio.currentSrc !== current.url || audio.paused || mixer.active) return
        mixer.schedule(mix, seconds => !signal.aborted && onAdvance.current(next, seconds), setMixing)
      }, 200)
      // Stage 2 (progressive): decompose outgoing & incoming overlaps into 4 independent stems
      // (drums / bass / vocals / other), upgrading to AI vocal separation when the ONNX model is cached.
      if (!mixer.active) {
        void separateFourStems(mixer.context, mix, signal).then(mode => {
          if (mode && !signal.aborted) {
            const tag = mode === 'ai-4stem' ? 'AI 四轨分轨' : '四轨分轨'
            setMessage(`${basePrefix} + ${tag} · ${labels[mix.plan.kind]}`)
          }
        }).catch(() => {})
      }
    }
    void prepare().catch(() => {
      if (!signal.aborted) setMessage('本次切歌将使用淡入淡出')
    })
    return () => {
      controller.abort()
      clearInterval(timer)
      // An accepted transition owns the buffers after the queue has advanced.
      if (engine.current?.position === undefined) engine.current?.cancel()
    }
  }, [audio, enabled, current, next, currentTrackId, nextTrackId, duration, nextDuration, fade, accountId])

  return { engine, mixing, mixMessage: message }
}
