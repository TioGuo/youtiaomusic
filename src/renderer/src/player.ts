import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { audioQualities, type AudioQuality, type Stream, type Track } from '../../shared/music'
import { useMediaSession, type PlayerStatus } from './media-session'
import { useStreamPreload } from './stream-preload'
import { readAutoMix, useAutoMix } from './use-auto-mix'
import { useRecentTracks } from './recent-tracks'
import { errorText } from './view-helpers'
import {
  adjacentTrack, appendQueue, clampFadeSeconds, createLatestRequest, DEFAULT_FADE_SECONDS, easeFade,
  effectivePlaybackMode, emptyQueue, endFadeFactor, extendQueue, moveQueue, pauseFadeDurationMs, playbackModes,
  queueOrder, queueSections, reconcileShuffle, recordPlay, removeUpcoming, replaceQueue, replayQueue, shuffleItems,
  startTrackIndex, type PlaybackMode, type Queue,
} from './player-logic'

function readVolume(): number {
  try {
    const raw = localStorage.getItem('youtiao-volume')
    const value = raw === null ? 0.72 : Number(raw)
    return Number.isFinite(value) ? Math.max(0, Math.min(1, value)) : 0.72
  } catch {
    return 0.72
  }
}

function readMode(): PlaybackMode {
  try {
    const mode = localStorage.getItem('youtiao-playback-mode')
    if (mode && Object.hasOwn(playbackModes, mode)) return mode as PlaybackMode
  } catch { /* The default works without storage. */ }
  return 'sequential'
}

function readQuality(): AudioQuality {
  try {
    const value = localStorage.getItem('youtiao-audio-quality')
    if (value && Object.hasOwn(audioQualities, value)) return value as AudioQuality
  } catch { /* The default works without storage. */ }
  return 'standard'
}

function readFadeEnabled(): boolean {
  try {
    return localStorage.getItem('youtiao-fade-enabled') !== 'false'
  } catch {
    return true
  }
}

function readFadeSeconds(): number {
  try {
    const raw = localStorage.getItem('youtiao-fade-seconds')
    return raw === null ? DEFAULT_FADE_SECONDS : clampFadeSeconds(Number(raw))
  } catch {
    return DEFAULT_FADE_SECONDS
  }
}

function bounds(audio: HTMLAudioElement, stream: Stream | null, fallback: number) {
  const duration = Number.isFinite(audio.duration) ? audio.duration : fallback
  if (!stream?.trial) return { start: 0, end: Math.max(0, duration) }

  const trialLength = stream.trial.endSeconds - stream.trial.startSeconds
  // 网易云有时返回已裁剪的试听文件，有时提供整首文件及允许试听的时间段。
  if (Number.isFinite(audio.duration) && duration <= trialLength + 1) {
    return { start: 0, end: Math.min(duration, trialLength) }
  }
  const start = stream.trial.startSeconds
  return { start, end: Math.max(start, Math.min(duration || stream.trial.endSeconds, stream.trial.endSeconds)) }
}

export function usePlayer(accountId?: string) {
  const [audio] = useState(() => {
    const element = new Audio()
    element.crossOrigin = 'anonymous'
    return element
  })
  const [requests] = useState(createLatestRequest)
  const [playlistRequests] = useState(createLatestRequest)
  const [heartbeatRequests] = useState(createLatestRequest)
  const [queueError, setQueueError] = useState('')
  const pendingTracks = useRef<string[]>([])
  const [queue, setQueue] = useState(emptyQueue)
  const [playlistTitle, setPlaylistTitle] = useState<string>()
  const currentQueue = useRef(queue)
  const { recent, forget, record } = useRecentTracks(accountId)
  const currentStream = useRef<Stream | null>(null)
  const shouldPlay = useRef(false)
  const retryAvailable = useRef(false)
  const pendingSeek = useRef<number | null>(null)
  const reachedEnd = useRef(false)
  const [status, setStatus] = useState<PlayerStatus>('idle')
  const [error, setError] = useState('')
  const [trial, setTrial] = useState<Stream['trial']>(null)
  const [position, setPosition] = useState(0)
  const [duration, setDuration] = useState(0)
  const [volume, setVolume] = useState(readVolume)
  const [muted, setMuted] = useState(false)
  const [autoMix, setAutoMixState] = useState(readAutoMix)
  const [fadePreference, setFadePreference] = useState(readFadeEnabled)
  const fadeEnabled = autoMix || fadePreference
  const [fadeSeconds, setFadeSecondsState] = useState(readFadeSeconds)
  const volumeRef = useRef(volume)
  const mutedRef = useRef(muted)
  const fadeEnabledRef = useRef(fadeEnabled)
  const fadeSecondsRef = useRef(fadeSeconds)
  const rampGain = useRef(1)
  const tailGain = useRef(1)
  const fadeFrame = useRef<number | null>(null)
  const pendingFadeInMs = useRef(0)
  const [quality, setQuality] = useState(readQuality)
  const requestedQuality = useRef(quality)
  const [actualQuality, setActualQuality] = useState<AudioQuality | null>(null)
  const [mode, setMode] = useState(readMode)
  const currentMode = useRef(mode)
  const [heartbeat, setHeartbeat] = useState(false)
  const [heartbeatLoading, setHeartbeatLoading] = useState(false)
  const isHeartbeat = useRef(false)
  const shuffle = useRef<number[]>([])
  const activeMode = effectivePlaybackMode(mode, heartbeat)
  const order = useMemo(() => queueOrder(queue, !heartbeat && mode === 'shuffle' ? shuffle.current : null), [queue, mode, heartbeat])
  const sections = useMemo(() => queueSections(order, queue.index), [order, queue.index])
  const readLyricTime = useCallback(() => {
    const mixed = engine.current?.position
    if (mixed !== undefined) return mixed * 1000
    const stream = currentStream.current
    if (!stream || !audio.readyState || audio.currentSrc !== stream.url) return null
    if (!stream.trial) return audio.currentTime * 1000
    const active = currentQueue.current
    const durationMs = active.entries[active.index]?.track.durationMs ?? 0
    const { start, end } = bounds(audio, stream, durationMs / 1000)
    return (Math.max(0, Math.min(audio.currentTime, end) - start) + stream.trial.startSeconds) * 1000
  }, [audio])

  function setHeartbeatMode(active: boolean) {
    if (active === isHeartbeat.current) return
    isHeartbeat.current = active
    if (!active && currentMode.current === 'shuffle') {
      shuffle.current = reconcileShuffle(currentQueue.current, [])
    }
    setHeartbeat(active)
  }

  function updateQueue(next: Queue) {
    if (!isHeartbeat.current && currentMode.current === 'shuffle') shuffle.current = reconcileShuffle(next, shuffle.current)
    currentQueue.current = next
    setQueue(next)
  }

  function changeMode(next: PlaybackMode) {
    if (isHeartbeat.current || next === currentMode.current) return
    currentMode.current = next
    shuffle.current = next === 'shuffle' ? reconcileShuffle(currentQueue.current, []) : []
    setMode(next)
    try { localStorage.setItem('youtiao-playback-mode', next) } catch { /* Playback remains available. */ }
  }

  const currentEffectiveMode = () => effectivePlaybackMode(currentMode.current, isHeartbeat.current)
  const ordered = (queue: Queue) => queueOrder(queue, !isHeartbeat.current && currentMode.current === 'shuffle' ? shuffle.current : null)

  const applyAudioVolume = useCallback(() => {
    const level = mutedRef.current ? 0 : Math.max(0, Math.min(1, volumeRef.current * rampGain.current * tailGain.current))
    audio.volume = level
    audio.muted = mutedRef.current
    engine.current?.setVolume(level)
  }, [audio])

  const cancelFade = useCallback(() => {
    if (fadeFrame.current !== null) {
      cancelAnimationFrame(fadeFrame.current)
      fadeFrame.current = null
    }
  }, [])

  const animateRamp = useCallback((from: number, to: number, durationMs: number, onDone?: () => void) => {
    cancelFade()
    if (!fadeEnabledRef.current || durationMs <= 0) {
      rampGain.current = to
      applyAudioVolume()
      onDone?.()
      return
    }
    rampGain.current = from
    applyAudioVolume()
    const startedAt = performance.now()
    const step = (now: number) => {
      const progress = Math.max(0, Math.min(1, (now - startedAt) / durationMs))
      rampGain.current = from + (to - from) * easeFade(progress)
      applyAudioVolume()
      if (progress < 1) {
        fadeFrame.current = requestAnimationFrame(step)
      } else {
        fadeFrame.current = null
        rampGain.current = to
        applyAudioVolume()
        onDone?.()
      }
    }
    fadeFrame.current = requestAnimationFrame(step)
  }, [applyAudioVolume, cancelFade])

  useEffect(() => {
    fadeEnabledRef.current = fadeEnabled
    if (!fadeEnabled) {
      cancelFade()
      if (!shouldPlay.current) audio.pause()
      pendingFadeInMs.current = 0
      rampGain.current = 1
      tailGain.current = 1
      applyAudioVolume()
    }
  }, [audio, fadeEnabled, cancelFade, applyAudioVolume])

  function setFadeEnabled(next: boolean) {
    if (autoMix) return
    setFadePreference(next)
    try { localStorage.setItem('youtiao-fade-enabled', String(next)) } catch { /* Playback remains available. */ }
  }

  function setFadeSeconds(next: number) {
    const clamped = clampFadeSeconds(next)
    fadeSecondsRef.current = clamped
    setFadeSecondsState(clamped)
    try { localStorage.setItem('youtiao-fade-seconds', String(clamped)) } catch { /* Playback remains available. */ }
  }

  function stopWith(message: string) {
    engine.current?.cancel()
    cancelFade()
    pendingFadeInMs.current = 0
    rampGain.current = 1
    tailGain.current = 1
    applyAudioVolume()
    shouldPlay.current = false
    audio.pause()
    setError(message)
    setStatus('error')
  }

  function playAudio(isCurrent: () => boolean) {
    if (!shouldPlay.current) {
      setStatus('paused')
      return
    }
    if (engine.current?.context.state === 'suspended') void engine.current.context.resume()
    void audio.play().catch(reason => {
      if (!isCurrent() || !shouldPlay.current) return
      if (reason instanceof DOMException && reason.name === 'AbortError') return
      if (reason instanceof DOMException && reason.name === 'NotAllowedError') {
        shouldPlay.current = false
        setStatus('paused')
        return
      }
      recover()
    })
  }

  async function load(track: Track, resumeAt = 0, isRetry = false, autoplay = true, mixed?: Stream) {
    if (!mixed) engine.current?.cancel()
    const isCurrent = requests.start()
    cancelFade()
    tailGain.current = 1
    if (!mixed && autoplay && fadeEnabledRef.current) {
      rampGain.current = 0
      pendingFadeInMs.current = isRetry ? pauseFadeDurationMs(fadeSecondsRef.current) : fadeSecondsRef.current * 1000
    } else {
      rampGain.current = 1
      pendingFadeInMs.current = 0
    }
    applyAudioVolume()
    currentStream.current = null
    pendingSeek.current = null
    reachedEnd.current = false
    audio.pause()
    audio.removeAttribute('src')
    audio.load()
    retryAvailable.current = !isRetry
    shouldPlay.current = autoplay
    setActualQuality(null)
    setTrial(null)
    setError('')
    setPosition(resumeAt)
    setDuration(track.durationMs / 1000)
    setStatus('loading')
    try {
      const cached = mixed ?? (isRetry ? null : takePreloaded(track.id, requestedQuality.current))
      const stream = cached ?? await window.music.stream(track.id, requestedQuality.current)
      if (!isCurrent()) return
      if (!stream) {
        stopWith('该曲目暂不可播放，可以切到下一首。')
        return
      }
      currentStream.current = stream
      setActualQuality(stream.quality)
      // 元数据到达后再换算进度，试听源和完整源的起点可能不同。
      pendingSeek.current = resumeAt
      setTrial(stream.trial)
      if (stream.trial) setDuration(stream.trial.endSeconds - stream.trial.startSeconds)
      audio.src = stream.url
      playAudio(isCurrent)
    } catch (reason) {
      if (isCurrent()) stopWith(errorText(reason))
    }
  }

  function recover() {
    const track = currentQueue.current.entries[currentQueue.current.index]?.track
    const stream = currentStream.current
    if (!track || !stream) return
    if (!retryAvailable.current) {
      currentStream.current = null
      stopWith('音频连接已中断，可以重试或切到下一首。')
      return
    }
    const range = bounds(audio, stream, track.durationMs / 1000)
    const time = pendingSeek.current ?? Math.max(0, audio.currentTime - range.start)
    retryAvailable.current = false
    void load(track, time, true, shouldPlay.current)
  }

  function changeQuality(next: AudioQuality) {
    if (next === requestedQuality.current) return
    requestedQuality.current = next
    setQuality(next)
    try { localStorage.setItem('youtiao-audio-quality', next) } catch { /* Playback remains available. */ }
    const active = currentQueue.current
    const track = active.entries[active.index]?.track
    if (track) void load(track, position, false, shouldPlay.current)
  }

  function select(index: number) {
    const next = moveQueue(currentQueue.current, index)
    const entry = next.entries[index]
    if (!entry) return
    updateQueue(next)
    void load(entry.track)
  }

  function finish() {
    // 试听触达终点时可能同时收到 timeupdate 和 ended，队列每首只推进一次。
    if (reachedEnd.current) return
    reachedEnd.current = true
    const active = currentQueue.current
    const next = adjacentTrack(active, currentEffectiveMode(), ordered(active), 1, true)
    if (next >= 0) select(next)
    else {
      shouldPlay.current = false
      audio.pause()
      setStatus('paused')
    }
  }

  useEffect(() => {
    const activeTrack = () => currentQueue.current.entries[currentQueue.current.index]?.track
    const currentMedia = () => currentStream.current !== null && audio.currentSrc === currentStream.current.url

    const onTime = () => {
      if (!currentMedia()) return
      const range = bounds(audio, currentStream.current, (activeTrack()?.durationMs ?? 0) / 1000)
      setPosition(engine.current?.position ?? Math.max(0, Math.min(range.end, audio.currentTime) - range.start))
      const span = Math.max(0, range.end - range.start)
      if (!engine.current?.active && fadeEnabledRef.current && shouldPlay.current && span > 1) {
        const endFade = Math.min(fadeSecondsRef.current, span * 0.35)
        tailGain.current = endFadeFactor(range.end - audio.currentTime, endFade)
        applyAudioVolume()
      } else if (tailGain.current !== 1) {
        tailGain.current = 1
        applyAudioVolume()
      }
      if (shouldPlay.current && currentStream.current?.trial && range.end > range.start && audio.currentTime >= range.end) finish()
    }
    const onMetadata = () => {
      if (!currentMedia()) return
      const range = bounds(audio, currentStream.current, (activeTrack()?.durationMs ?? 0) / 1000)
      setDuration(Math.max(0, range.end - range.start))
      if (pendingSeek.current !== null) {
        const seconds = Math.max(0, Math.min(range.end - range.start, engine.current?.position ?? pendingSeek.current))
        pendingSeek.current = null
        audio.currentTime = range.start + seconds
        setPosition(seconds)
      }
    }
    const onPlaying = () => {
      if (!currentMedia()) return
      if (!shouldPlay.current) audio.pause()
      else {
        setStatus('playing')
        const track = activeTrack()
        if (pendingFadeInMs.current > 0) {
          const requestedMs = pendingFadeInMs.current
          pendingFadeInMs.current = 0
          const range = bounds(audio, currentStream.current, (track?.durationMs ?? 0) / 1000)
          const spanMs = Math.max(0, (range.end - range.start) * 1000)
          const fadeMs = spanMs > 0 ? Math.min(requestedMs, Math.max(200, spanMs * 0.4)) : requestedMs
          animateRamp(0, 1, fadeMs)
        }
        // 仅在媒体真正开始播放后记录，跳过请求失败或快速切走的曲目。
        if (track) record(track)
      }
    }
    const onWaiting = () => {
      if (currentMedia() && shouldPlay.current) setStatus('loading')
    }
    const onEnd = () => { if (currentMedia()) finish() }
    const onError = () => { if (currentMedia()) recover() }
    const listeners = {
      loadedmetadata: onMetadata, durationchange: onMetadata, timeupdate: onTime,
      playing: onPlaying, waiting: onWaiting, ended: onEnd, error: onError,
    }
    for (const [event, listener] of Object.entries(listeners)) audio.addEventListener(event, listener)
    return () => {
      for (const [event, listener] of Object.entries(listeners)) audio.removeEventListener(event, listener)
      requests.invalidate()
      playlistRequests.invalidate()
      heartbeatRequests.invalidate()
      cancelFade()
      audio.pause()
    }
  }, [animateRamp, applyAudioVolume, audio, cancelFade, requests, playlistRequests, heartbeatRequests, record])

  useEffect(() => {
    heartbeatRequests.invalidate()
    setHeartbeatLoading(false)
    if (!accountId && isHeartbeat.current) setHeartbeatMode(false)
  }, [accountId, heartbeatRequests])

  useEffect(() => {
    volumeRef.current = volume
    mutedRef.current = muted
    applyAudioVolume()
    try { localStorage.setItem('youtiao-volume', String(volume)) } catch { /* Playback remains available. */ }
  }, [applyAudioVolume, muted, volume])

  function seek(seconds: number) {
    if (!currentStream.current || audio.readyState === 0) return
    engine.current?.cancel()
    const range = bounds(audio, currentStream.current, duration)
    const target = Math.max(0, Math.min(range.end - range.start, seconds))
    reachedEnd.current = false
    tailGain.current = 1
    applyAudioVolume()
    audio.currentTime = range.start + target
    setPosition(target)
  }

  function toggle() {
    const active = currentQueue.current
    const entry = active.entries[active.index]
    if (!entry) {
      select(adjacentTrack(active, currentEffectiveMode(), ordered(active), 1))
      return
    }
    if (shouldPlay.current && status !== 'error') {
      engine.current?.cancel()
      shouldPlay.current = false
      pendingFadeInMs.current = 0
      setStatus('paused')
      if (fadeEnabledRef.current && !audio.paused && !mutedRef.current) {
        animateRamp(rampGain.current, 0, pauseFadeDurationMs(fadeSecondsRef.current), () => {
          if (!shouldPlay.current) audio.pause()
        })
      } else {
        cancelFade()
        audio.pause()
      }
    } else if (currentStream.current && status !== 'error') {
      shouldPlay.current = true
      if (reachedEnd.current || audio.ended) seek(0)
      if (!audio.paused) {
        setStatus('playing')
        animateRamp(rampGain.current, 1, pauseFadeDurationMs(fadeSecondsRef.current))
      } else {
        if (fadeEnabledRef.current) {
          rampGain.current = 0
          pendingFadeInMs.current = pauseFadeDurationMs(fadeSecondsRef.current)
          applyAudioVolume()
        } else {
          rampGain.current = 1
          pendingFadeInMs.current = 0
          applyAudioVolume()
        }
        playAudio(requests.start())
      }
    } else {
      void load(entry.track)
    }
  }

  async function completePlaylist() {
    const isCurrent = playlistRequests.start()
    setQueueError('')
    try {
      while (isCurrent() && pendingTracks.current.length) {
        const tracks = await window.music.playlistTracks(pendingTracks.current.slice(0, 100))
        if (!isCurrent()) return
        pendingTracks.current = pendingTracks.current.slice(100)
        updateQueue(extendQueue(currentQueue.current, tracks))
      }
    } catch {
      if (isCurrent()) setQueueError('后续曲目加载失败。')
    }
  }

  const move = useCallback((direction: -1 | 1) => {
    const active = currentQueue.current
    select(adjacentTrack(active, currentEffectiveMode(), ordered(active), direction))
  }, [])

  const selected = queue.entries[queue.index]?.track
  const manualNextIndex = adjacentTrack(queue, activeMode, order, 1)
  const autoNextIndex = adjacentTrack(queue, activeMode, order, 1, true)
  const autoNext = queue.entries[autoNextIndex]?.track
  const manualNext = queue.entries[manualNextIndex]?.track
  const upNext = autoNext && autoNext.id !== selected?.id ? autoNext
    : manualNext && manualNext.id !== selected?.id ? manualNext : undefined
  const canNext = manualNextIndex >= 0
  const canPrevious = adjacentTrack(queue, activeMode, order, -1) >= 0

  const { takePreloaded, nextStream } = useStreamPreload(upNext?.id, status === 'playing', quality, accountId, autoMix)
  const { engine, mixing, mixMessage } = useAutoMix({
    enabled: autoMix, audio, current: currentStream.current, duration, accountId,
    next: autoNext && autoNext.id !== selected?.id ? nextStream : null,
    nextDuration: (autoNext?.durationMs ?? 0) / 1000,
    fade: fadeSeconds,
    advance(stream, seconds) {
      const active = currentQueue.current
      const index = adjacentTrack(active, currentEffectiveMode(), ordered(active), 1, true)
      const entry = active.entries[index]
      if (!shouldPlay.current || !entry || entry.track.id !== autoNext?.id
        || takePreloaded(entry.track.id, requestedQuality.current) !== stream) return false
      updateQueue(moveQueue(active, index))
      void load(entry.track, seconds, false, true, stream)
      return true
    },
  })
  useMediaSession({
    selected, status, audio, position, duration, shouldPlay, canNext, canPrevious, toggle, seek, move,
  })

  return {
    queue,
    recent,
    forget,
    replay(track: Track) {
      const active = currentQueue.current
      const next = replayQueue(active, track)
      if (!isHeartbeat.current && currentMode.current === 'shuffle' && next.nextKey !== active.nextKey) {
        const currentKey = active.entries[active.index]?.key
        shuffle.current.splice(shuffle.current.indexOf(currentKey) + 1, 0, active.nextKey)
      }
      updateQueue(next)
      void load(next.entries[next.index].track)
    },
    ...sections,
    mode,
    heartbeat,
    heartbeatLoading,
    changeMode,
    async startHeartbeat(seedTrackId?: string) {
      const isCurrent = heartbeatRequests.start()
      setHeartbeatLoading(true)
      try {
        const tracks = await window.music.heartbeatTracks(seedTrackId)
        if (!isCurrent()) return false
        playlistRequests.invalidate()
        pendingTracks.current = []
        setPlaylistTitle('心动模式')
        setQueueError('')
        setHeartbeatMode(true)
        updateQueue(replaceQueue(currentQueue.current, tracks, 0))
        void load(tracks[0])
        return true
      } finally {
        if (isCurrent()) setHeartbeatLoading(false)
      }
    },
    exitHeartbeat() {
      heartbeatRequests.invalidate()
      setHeartbeatLoading(false)
      setHeartbeatMode(false)
    },
    queueError,
    retryQueue: () => { void completePlaylist() },
    selected,
    upNext,
    playlistTitle: queue.entries[queue.index]?.fromHistory ? '最近播放'
      : queue.index >= 0 && queue.index < queue.sourceEnd ? playlistTitle : undefined,
    status,
    error,
    trial,
    position,
    readLyricTime,
    duration,
    volume,
    muted,
    autoMix,
    setAutoMix(value: boolean) {
      setAutoMixState(value)
      try { localStorage.setItem('youtiao-auto-mix', String(value)) } catch { /* Session only. */ }
    },
    mixing,
    mixMessage,
    fadeEnabled,
    fadeSeconds,
    setFadeEnabled,
    setFadeSeconds,
    quality,
    actualQuality,
    changeQuality,
    setVolume,
    toggleMute: () => setMuted(value => !value),
    toggle,
    seek,
    canNext,
    canPrevious,
    next: () => move(1),
    previous: () => move(-1),
    playList(tracks: Track[], index: number | undefined, remainingIds: string[] = [], title?: string) {
      const currentTrackId = currentQueue.current.entries[currentQueue.current.index]?.track.id
      const avoidIndex = index === undefined && currentTrackId
        ? tracks.findIndex(track => track.id === currentTrackId)
        : -1
      const startIndex = index ?? startTrackIndex(tracks.length, currentMode.current, Math.random, avoidIndex)
      if (!tracks[startIndex]) return
      heartbeatRequests.invalidate()
      setHeartbeatLoading(false)
      playlistRequests.invalidate()
      pendingTracks.current = currentMode.current === 'shuffle' ? shuffleItems(remainingIds) : remainingIds
      setPlaylistTitle(title)
      setQueueError('')
      setHeartbeatMode(false)
      updateQueue(replaceQueue(currentQueue.current, tracks, startIndex))
      void load(tracks[startIndex])
      if (pendingTracks.current.length) void completePlaylist()
    },
    enqueue: (track: Track | Track[]) => updateQueue(appendQueue(currentQueue.current, track)),
    remove: (key: number) => {
      const active = currentQueue.current
      updateQueue(removeUpcoming(active, key, ordered(active)))
    },
    select,
  }
}

export type Player = ReturnType<typeof usePlayer>
