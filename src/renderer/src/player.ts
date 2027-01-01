import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { diagnostics } from '../../shared/diagnostics'
import { findPersonalFmChannel, type AudioQuality, type PersonalFmChannel, type ScrobbleMode, type Stream, type Track } from '../../shared/music'
import { useMediaSession, type PlayerStatus } from './media-session'
import { getMixFeature } from './mix-features'
import { createPlayProgress } from './play-progress'
import { useStreamPreload } from './stream-preload'
import { readAutoMix, useAutoMix } from './use-auto-mix'
import { useAudioFade } from './use-audio-fade'
import { useRecentTracks } from './recent-tracks'
import { errorText } from './view-helpers'
import {
  adjacentTrack, appendQueue, createLatestRequest, effectivePlaybackMode, emptyQueue, endFadeFactor,
  extendQueue, moveQueue, pauseFadeDurationMs, queueOrder, queueSections, reconcileShuffle, removeUpcoming,
  reorderUpcomingQueue, replaceQueue, replayQueue, shuffleItems, smartReorderUpcoming, startTrackIndex,
  type PlaybackMode, type Queue,
} from './player-logic'
import {
  readAutoSmartOrder, readLoudnessNorm, readMode, readQuality, readScrobbleEnabled, readScrobbleMode,
  saveAutoMix, saveAutoSmartOrder, saveLoudnessNorm, saveMode, saveQuality, saveScrobbleEnabled, saveScrobbleMode, streamBounds,
} from './player-prefs'

interface ScrobbleRound {
  id: string
  title: string
  artist: string
  durationSec: number
  quality: AudioQuality
  sourceType: 'playlist' | 'album' | 'fm' | 'song'
  accountId: string
  mode: ScrobbleMode
  started: boolean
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
  const [fmRequests] = useState(createLatestRequest)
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
  const [autoMix, setAutoMixState] = useState(readAutoMix)
  const autoMixRef = useRef(autoMix)
  autoMixRef.current = autoMix
  const [loudnessNorm, setLoudnessNormState] = useState(readLoudnessNorm)
  const [scrobbleEnabled, setScrobbleEnabledState] = useState(readScrobbleEnabled)
  const scrobbleEnabledRef = useRef(scrobbleEnabled)
  scrobbleEnabledRef.current = scrobbleEnabled
  const [scrobbleMode, setScrobbleModeState] = useState<ScrobbleMode>(readScrobbleMode)
  const scrobbleModeRef = useRef(scrobbleMode)
  scrobbleModeRef.current = scrobbleMode
  const accountIdRef = useRef(accountId)
  accountIdRef.current = accountId
  const scrobbleRoundRef = useRef<ScrobbleRound | null>(null)
  const [scrobbleProgress] = useState(() => createPlayProgress<ScrobbleRound>({
    onSettle(round, playedMs) {
      const playedSec = Math.round(playedMs / 1000)
      if (!round.started || playedSec <= 0) return
      if (!scrobbleEnabledRef.current || !round.accountId || round.accountId !== accountIdRef.current) return
      void window.music.scrobble({
        id: round.id,
        title: round.title,
        artist: round.artist,
        durationSec: round.durationSec,
        playedSec,
        action: 'play',
        mode: round.mode,
        quality: round.quality,
        sourceType: round.sourceType,
      }).catch(reason => {
        diagnostics.record('scrobble', 'scrobble settle failed', reason)
      })
    },
  }))
  const [autoSmartOrder, setAutoSmartOrderState] = useState(readAutoSmartOrder)
  const autoSmartOrderRef = useRef(autoSmartOrder)
  autoSmartOrderRef.current = autoSmartOrder
  const [quality, setQuality] = useState(readQuality)
  const requestedQuality = useRef(quality)
  const [actualQuality, setActualQuality] = useState<AudioQuality | null>(null)
  const [mode, setMode] = useState(readMode)
  const currentMode = useRef(mode)
  const [heartbeat, setHeartbeat] = useState(false)
  const [heartbeatLoading, setHeartbeatLoading] = useState(false)
  const isHeartbeat = useRef(false)
  const [fmActive, setFmActive] = useState(false)
  const [fmLoading, setFmLoading] = useState(false)
  const [fmChannel, setFmChannel] = useState<PersonalFmChannel>(() => {
    try {
      return findPersonalFmChannel(localStorage.getItem('youtiao:fm-channel') ?? undefined)
    } catch {
      return findPersonalFmChannel()
    }
  })
  const isFm = useRef(false)
  const fmChannelRef = useRef(fmChannel)
  fmChannelRef.current = fmChannel
  const fmRefillInFlight = useRef(false)
  const shuffle = useRef<number[]>([])
  const activeMode = effectivePlaybackMode(mode, heartbeat, fmActive)
  const order = useMemo(() => queueOrder(queue, !heartbeat && !fmActive && mode === 'shuffle' ? shuffle.current : null), [queue, mode, heartbeat, fmActive])
  const sections = useMemo(() => queueSections(order, queue.index), [order, queue.index])

  const mixEngineRef = useRef<{ current: { position?: number; active?: boolean; cancel: () => void; setVolume: (level: number) => void } | null }>({ current: null })
  const playbackHandlersRef = useRef({
    finish: () => {},
    recover: () => {},
    move: (_direction: -1 | 1) => {},
  })

  const fade = useAudioFade({
    audio,
    autoMix,
    shouldPlay,
    onVolumeChange: level => mixEngineRef.current.current?.setVolume(level),
  })

  const readLyricTime = useCallback(() => {
    const mixer = mixEngineRef.current.current
    const mixed = mixer?.position
    if (mixed !== undefined) return mixed * 1000
    const stream = currentStream.current
    if (!stream || !audio.readyState || audio.currentSrc !== stream.url) return null
    if (!stream.trial) return audio.currentTime * 1000
    const active = currentQueue.current
    const durationMs = active.entries[active.index]?.track.durationMs ?? 0
    const { start, end } = streamBounds(audio, stream, durationMs / 1000)
    return (Math.max(0, Math.min(audio.currentTime, end) - start) + stream.trial.startSeconds) * 1000
  }, [audio])

  const setHeartbeatMode = useCallback((active: boolean) => {
    if (active === isHeartbeat.current) return
    isHeartbeat.current = active
    if (!active && !isFm.current && currentMode.current === 'shuffle') {
      shuffle.current = reconcileShuffle(currentQueue.current, [])
    }
    setHeartbeat(active)
  }, [])

  const setFmMode = useCallback((active: boolean) => {
    if (active === isFm.current) return
    isFm.current = active
    if (!active && !isHeartbeat.current && currentMode.current === 'shuffle') {
      shuffle.current = reconcileShuffle(currentQueue.current, [])
    }
    setFmActive(active)
  }, [])

  function updateQueue(next: Queue) {
    if (!isHeartbeat.current && !isFm.current && currentMode.current === 'shuffle') shuffle.current = reconcileShuffle(next, shuffle.current)
    currentQueue.current = next
    setQueue(next)
  }

  function applySmartReorder(active: Queue, preserveImmediateNext = false): number {
    if (isHeartbeat.current || isFm.current || currentMode.current === 'repeat' || active.index < 0) return 0
    const { earlier: prevIndices, upcoming: harmonized, knownCount, changed } = smartReorderUpcoming(
      active,
      ordered(active),
      getMixFeature,
      preserveImmediateNext,
    )
    if (changed) {
      if (currentMode.current === 'shuffle') {
        const nextKeys = [...prevIndices, active.index, ...harmonized]
          .map(idx => active.entries[idx]?.key)
          .filter((key): key is number => key !== undefined)
        shuffle.current = nextKeys
        setQueue({ ...active })
      } else {
        updateQueue(reorderUpcomingQueue(active, harmonized))
      }
    }
    return knownCount
  }

  function changeMode(next: PlaybackMode) {
    if (isHeartbeat.current || isFm.current || next === currentMode.current) return
    currentMode.current = next
    shuffle.current = next === 'shuffle' ? reconcileShuffle(currentQueue.current, []) : []
    setMode(next)
    saveMode(next)
    if (autoSmartOrderRef.current && next !== 'repeat') {
      applySmartReorder(currentQueue.current, autoMixRef.current)
    }
  }

  const currentEffectiveMode = () => effectivePlaybackMode(currentMode.current, isHeartbeat.current, isFm.current)
  const ordered = (q: Queue) => queueOrder(q, !isHeartbeat.current && !isFm.current && currentMode.current === 'shuffle' ? shuffle.current : null)

  function ensureFmQueue() {
    if (!isFm.current || fmRefillInFlight.current) return
    const active = currentQueue.current
    const remaining = active.entries.length - 1 - active.index
    if (remaining > 2) return
    const channel = fmChannelRef.current
    fmRefillInFlight.current = true
    void window.music.personalFmTracks(channel.mode, channel.subMode).then(fetched => {
      if (!isFm.current || fmChannelRef.current.id !== channel.id) return
      const latest = currentQueue.current
      const recentIds = new Set(latest.entries.slice(-30).map(e => e.track.id))
      const fresh = fetched.filter(track => !recentIds.has(track.id))
      const toAppend = fresh.length ? fresh : fetched
      if (toAppend.length) updateQueue(extendQueue(latest, toAppend))
    }).catch(reason => {
      diagnostics.record('player', 'Personal FM refill failed', reason)
    }).finally(() => {
      fmRefillInFlight.current = false
    })
  }

  function stopWith(message: string) {
    engine.current?.cancel()
    fade.resetFade()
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
      diagnostics.record('player', 'audio.play failed', reason)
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
    if (!isRetry) {
      const round: ScrobbleRound = {
        id: track.id,
        title: track.title,
        artist: track.artists.map(a => a.name).join(' / '),
        durationSec: Math.max(1, Math.round(track.durationMs / 1000)),
        quality: requestedQuality.current,
        sourceType: isFm.current ? 'fm' : 'playlist',
        accountId: accountIdRef.current ?? '',
        mode: scrobbleModeRef.current,
        started: false,
      }
      scrobbleRoundRef.current = round
      scrobbleProgress.load(round.durationSec, round, false)
    }
    fade.cancelFade()
    fade.tailGain.current = 1
    if (!mixed && autoplay && fade.fadeEnabledRef.current) {
      fade.rampGain.current = 0
      fade.pendingFadeInMs.current = isRetry
        ? pauseFadeDurationMs(fade.fadeSecondsRef.current)
        : fade.fadeSecondsRef.current * 1000
    } else {
      fade.rampGain.current = 1
      fade.pendingFadeInMs.current = 0
    }
    fade.applyAudioVolume()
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
      diagnostics.record('player', 'stream load failed', reason)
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
    const range = streamBounds(audio, stream, track.durationMs / 1000)
    const time = pendingSeek.current ?? Math.max(0, audio.currentTime - range.start)
    retryAvailable.current = false
    void load(track, time, true, shouldPlay.current)
  }

  function changeQuality(next: AudioQuality) {
    if (next === requestedQuality.current) return
    requestedQuality.current = next
    setQuality(next)
    saveQuality(next)
    const active = currentQueue.current
    const track = active.entries[active.index]?.track
    if (track) void load(track, position, false, shouldPlay.current)
  }

  function select(index: number) {
    const next = moveQueue(currentQueue.current, index)
    const entry = next.entries[index]
    if (!entry) return
    updateQueue(next)
    if (autoSmartOrderRef.current) applySmartReorder(currentQueue.current, false)
    void load(entry.track)
    if (isFm.current) ensureFmQueue()
  }

  function finish() {
    // 试听触达终点时可能同时收到 timeupdate 和 ended，队列每首只推进一次。
    if (reachedEnd.current) return
    reachedEnd.current = true
    const active = currentQueue.current
    const next = adjacentTrack(active, currentEffectiveMode(), ordered(active), 1, true)
    if (next >= 0) select(next)
    else if (isFm.current) {
      const channel = fmChannelRef.current
      void window.music.personalFmTracks(channel.mode, channel.subMode).then(fetched => {
        if (!isFm.current || !fetched.length) return
        const latest = currentQueue.current
        const nextQueue = extendQueue(latest, fetched)
        const nextIdx = latest.entries.length
        updateQueue(moveQueue(nextQueue, nextIdx))
        void load(fetched[0])
      }).catch(() => {
        shouldPlay.current = false
        audio.pause()
        setStatus('paused')
      })
    } else {
      shouldPlay.current = false
      audio.pause()
      setStatus('paused')
    }
  }

  const { animateRamp, applyAudioVolume, cancelFade, fadeEnabledRef, fadeSecondsRef, pendingFadeInMs, tailGain } = fade

  useEffect(() => {
    const activeTrack = () => currentQueue.current.entries[currentQueue.current.index]?.track
    const currentMedia = () => currentStream.current !== null && audio.currentSrc === currentStream.current.url

    const onTime = () => {
      if (!currentMedia()) return
      const mixer = mixEngineRef.current.current
      const range = streamBounds(audio, currentStream.current, (activeTrack()?.durationMs ?? 0) / 1000)
      setPosition(mixer?.position ?? Math.max(0, Math.min(range.end, audio.currentTime) - range.start))
      const span = Math.max(0, range.end - range.start)
      if (!mixer?.active && fadeEnabledRef.current && shouldPlay.current && span > 1) {
        const endFade = Math.min(fadeSecondsRef.current, span * 0.35)
        tailGain.current = endFadeFactor(range.end - audio.currentTime, endFade)
        applyAudioVolume()
      } else if (tailGain.current !== 1) {
        tailGain.current = 1
        applyAudioVolume()
      }
      if (shouldPlay.current && currentStream.current?.trial && range.end > range.start && audio.currentTime >= range.end) {
        playbackHandlersRef.current.finish()
      }
    }
    const onMetadata = () => {
      if (!currentMedia()) return
      const mixer = mixEngineRef.current.current
      const range = streamBounds(audio, currentStream.current, (activeTrack()?.durationMs ?? 0) / 1000)
      setDuration(Math.max(0, range.end - range.start))
      if (pendingSeek.current !== null) {
        const seconds = Math.max(0, Math.min(range.end - range.start, mixer?.position ?? pendingSeek.current))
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
          const range = streamBounds(audio, currentStream.current, (track?.durationMs ?? 0) / 1000)
          const spanMs = Math.max(0, (range.end - range.start) * 1000)
          const fadeMs = spanMs > 0 ? Math.min(requestedMs, Math.max(200, spanMs * 0.4)) : requestedMs
          animateRamp(0, 1, fadeMs)
        }
        // 仅在媒体真正开始播放后记录，跳过请求失败或快速切走的曲目。
        if (track) record(track)
        const round = scrobbleRoundRef.current
        if (round && round.id === track?.id) {
          if (!round.started && scrobbleEnabledRef.current && round.accountId && round.accountId === accountIdRef.current) {
            round.started = true
            if (round.mode === 'legacy') {
              void window.music.scrobble({
                id: round.id,
                title: round.title,
                artist: round.artist,
                durationSec: round.durationSec,
                playedSec: 0,
                action: 'startPlay',
                mode: 'legacy',
                quality: round.quality,
                sourceType: round.sourceType,
              }).catch(reason => {
                diagnostics.record('scrobble', 'scrobble startPlay failed', reason)
              })
            }
          }
          scrobbleProgress.setPlaying(true)
        }
      }
    }
    const onPause = () => {
      if (currentMedia()) scrobbleProgress.setPlaying(false)
    }
    const onWaiting = () => {
      if (currentMedia()) {
        scrobbleProgress.setPlaying(false)
        if (shouldPlay.current) setStatus('loading')
      }
    }
    const onEnd = () => {
      if (currentMedia()) {
        scrobbleProgress.setPlaying(false)
        playbackHandlersRef.current.finish()
      }
    }
    const onError = () => {
      if (currentMedia()) {
        scrobbleProgress.setPlaying(false)
        playbackHandlersRef.current.recover()
      }
    }
    const listeners = {
      loadedmetadata: onMetadata, durationchange: onMetadata, timeupdate: onTime,
      playing: onPlaying, pause: onPause, waiting: onWaiting, ended: onEnd, error: onError,
    }
    for (const [event, listener] of Object.entries(listeners)) audio.addEventListener(event, listener)
    return () => {
      for (const [event, listener] of Object.entries(listeners)) audio.removeEventListener(event, listener)
      scrobbleProgress.end()
      requests.invalidate()
      playlistRequests.invalidate()
      heartbeatRequests.invalidate()
      fmRequests.invalidate()
      cancelFade()
      audio.pause()
    }
  }, [animateRamp, applyAudioVolume, audio, cancelFade, fadeEnabledRef, fadeSecondsRef, fmRequests, heartbeatRequests, pendingFadeInMs, playlistRequests, record, requests, scrobbleProgress, tailGain])

  useEffect(() => {
    heartbeatRequests.invalidate()
    setHeartbeatLoading(false)
    if (!accountId && isHeartbeat.current) setHeartbeatMode(false)
  }, [accountId, heartbeatRequests, setHeartbeatMode])

  function seek(seconds: number) {
    if (!currentStream.current || audio.readyState === 0) return
    engine.current?.cancel()
    const range = streamBounds(audio, currentStream.current, duration)
    const target = Math.max(0, Math.min(range.end - range.start, seconds))
    reachedEnd.current = false
    fade.tailGain.current = 1
    fade.applyAudioVolume()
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
      fade.pendingFadeInMs.current = 0
      setStatus('paused')
      if (fade.fadeEnabledRef.current && !audio.paused && !fade.mutedRef.current) {
        fade.animateRamp(fade.rampGain.current, 0, pauseFadeDurationMs(fade.fadeSecondsRef.current), () => {
          if (!shouldPlay.current) audio.pause()
        })
      } else {
        fade.cancelFade()
        audio.pause()
      }
    } else if (currentStream.current && status !== 'error') {
      shouldPlay.current = true
      if (reachedEnd.current || audio.ended) seek(0)
      if (!audio.paused) {
        setStatus('playing')
        fade.animateRamp(fade.rampGain.current, 1, pauseFadeDurationMs(fade.fadeSecondsRef.current))
      } else {
        if (fade.fadeEnabledRef.current) {
          fade.rampGain.current = 0
          fade.pendingFadeInMs.current = pauseFadeDurationMs(fade.fadeSecondsRef.current)
          fade.applyAudioVolume()
        } else {
          fade.rampGain.current = 1
          fade.pendingFadeInMs.current = 0
          fade.applyAudioVolume()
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
        if (autoSmartOrderRef.current) applySmartReorder(currentQueue.current, autoMixRef.current)
      }
    } catch (reason) {
      diagnostics.record('queue', 'append page failed', reason)
      if (isCurrent()) setQueueError('后续曲目加载失败。')
    }
  }

  playbackHandlersRef.current = {
    finish,
    recover,
    move: direction => {
      const active = currentQueue.current
      select(adjacentTrack(active, currentEffectiveMode(), ordered(active), direction))
    },
  }

  const move = useCallback((direction: -1 | 1) => {
    playbackHandlersRef.current.move(direction)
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
    enabled: autoMix, loudnessNorm, audio, current: currentStream.current, duration, accountId,
    currentTrackId: selected?.id,
    nextTrackId: autoNext?.id,
    next: autoNext && autoNext.id !== selected?.id ? nextStream : null,
    nextDuration: (autoNext?.durationMs ?? 0) / 1000,
    fade: fade.fadeSeconds,
    onFeaturesRecorded() {
      if (autoSmartOrderRef.current) applySmartReorder(currentQueue.current, true)
    },
    advance(stream, seconds) {
      const active = currentQueue.current
      const index = adjacentTrack(active, currentEffectiveMode(), ordered(active), 1, true)
      const entry = active.entries[index]
      if (!shouldPlay.current || !entry || entry.track.id !== autoNext?.id
        || takePreloaded(entry.track.id, requestedQuality.current) !== stream) return false
      updateQueue(moveQueue(active, index))
      void load(entry.track, seconds, false, true, stream)
      if (isFm.current) ensureFmQueue()
      return true
    },
  })
  mixEngineRef.current = engine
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
      if (!isHeartbeat.current && !isFm.current && currentMode.current === 'shuffle' && next.nextKey !== active.nextKey) {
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
    fmActive,
    fmLoading,
    fmChannel,
    changeMode,
    async startPersonalFm(channel?: PersonalFmChannel) {
      const chosen = channel ?? fmChannelRef.current
      fmChannelRef.current = chosen
      setFmChannel(chosen)
      try { localStorage.setItem('youtiao:fm-channel', chosen.id) } catch { /* ignore */ }
      const isCurrent = fmRequests.start()
      setFmLoading(true)
      try {
        const tracks = await window.music.personalFmTracks(chosen.mode, chosen.subMode)
        if (!isCurrent()) return false
        heartbeatRequests.invalidate()
        setHeartbeatLoading(false)
        setHeartbeatMode(false)
        playlistRequests.invalidate()
        pendingTracks.current = []
        setPlaylistTitle('私人 FM · ' + chosen.label)
        setQueueError('')
        setFmMode(true)
        updateQueue(replaceQueue(currentQueue.current, tracks, 0))
        void load(tracks[0])
        if (tracks.length <= 3) ensureFmQueue()
        return true
      } finally {
        if (isCurrent()) setFmLoading(false)
      }
    },
    async switchPersonalFmChannel(channel: PersonalFmChannel) {
      fmChannelRef.current = channel
      setFmChannel(channel)
      try { localStorage.setItem('youtiao:fm-channel', channel.id) } catch { /* ignore */ }
      const isCurrent = fmRequests.start()
      setFmLoading(true)
      try {
        const tracks = await window.music.personalFmTracks(channel.mode, channel.subMode)
        if (!isCurrent()) return false
        heartbeatRequests.invalidate()
        setHeartbeatLoading(false)
        setHeartbeatMode(false)
        playlistRequests.invalidate()
        pendingTracks.current = []
        setPlaylistTitle('私人 FM · ' + channel.label)
        setQueueError('')
        setFmMode(true)
        updateQueue(replaceQueue(currentQueue.current, tracks, 0))
        void load(tracks[0])
        if (tracks.length <= 3) ensureFmQueue()
        return true
      } finally {
        if (isCurrent()) setFmLoading(false)
      }
    },
    exitPersonalFm() {
      fmRequests.invalidate()
      setFmLoading(false)
      setFmMode(false)
    },
    async trashCurrentFmTrack() {
      const active = currentQueue.current
      const currentEntry = active.entries[active.index]
      if (!currentEntry) return false
      if (accountId) {
        void window.music.personalFmTrash(currentEntry.track.id).catch(reason => {
          diagnostics.record('player', 'Personal FM trash failed', reason)
        })
      }
      const nextIndex = adjacentTrack(active, currentEffectiveMode(), ordered(active), 1)
      if (nextIndex >= 0) {
        select(nextIndex)
        return true
      }
      const channel = fmChannelRef.current
      const fetched = await window.music.personalFmTracks(channel.mode, channel.subMode)
      if (!fetched.length) return false
      updateQueue(replaceQueue(currentQueue.current, fetched, 0))
      void load(fetched[0])
      return true
    },
    async startHeartbeat(seedTrackId?: string) {
      const isCurrent = heartbeatRequests.start()
      setHeartbeatLoading(true)
      try {
        const tracks = await window.music.heartbeatTracks(seedTrackId)
        if (!isCurrent()) return false
        fmRequests.invalidate()
        setFmLoading(false)
        setFmMode(false)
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
    volume: fade.volume,
    muted: fade.muted,
    autoMix,
    setAutoMix(value: boolean) {
      autoMixRef.current = value
      setAutoMixState(value)
      saveAutoMix(value)
    },
    loudnessNorm,
    setLoudnessNorm(value: boolean) {
      setLoudnessNormState(value)
      saveLoudnessNorm(value)
    },
    scrobbleEnabled,
    setScrobbleEnabled(value: boolean) {
      scrobbleEnabledRef.current = value
      setScrobbleEnabledState(value)
      saveScrobbleEnabled(value)
    },
    scrobbleMode,
    setScrobbleMode(value: ScrobbleMode) {
      scrobbleModeRef.current = value
      setScrobbleModeState(value)
      saveScrobbleMode(value)
    },
    autoSmartOrder,
    setAutoSmartOrder(value: boolean) {
      autoSmartOrderRef.current = value
      setAutoSmartOrderState(value)
      saveAutoSmartOrder(value)
      if (!value) return 0
      return applySmartReorder(currentQueue.current, Boolean(engine.current?.active))
    },
    mixing,
    mixMessage,
    fadeEnabled: fade.fadeEnabled,
    fadeSeconds: fade.fadeSeconds,
    setFadeEnabled: fade.setFadeEnabled,
    setFadeSeconds: fade.setFadeSeconds,
    quality,
    actualQuality,
    changeQuality,
    setVolume: fade.setVolume,
    toggleMute: fade.toggleMute,
    toggle,
    seek,
    canNext,
    canPrevious,
    next: () => move(1),
    previous: () => move(-1),
    playList(tracks: Track[], index: number | undefined, remainingIds: string[] = [], title?: string, resumeAt = 0) {
      const currentTrackId = currentQueue.current.entries[currentQueue.current.index]?.track.id
      const avoidIndex = index === undefined && currentTrackId
        ? tracks.findIndex(track => track.id === currentTrackId)
        : -1
      const startIndex = index ?? startTrackIndex(tracks.length, currentMode.current, Math.random, avoidIndex)
      if (!tracks[startIndex]) return
      heartbeatRequests.invalidate()
      setHeartbeatLoading(false)
      fmRequests.invalidate()
      setFmLoading(false)
      setFmMode(false)
      playlistRequests.invalidate()
      pendingTracks.current = currentMode.current === 'shuffle' ? shuffleItems(remainingIds) : remainingIds
      setPlaylistTitle(title)
      setQueueError('')
      setHeartbeatMode(false)
      updateQueue(replaceQueue(currentQueue.current, tracks, startIndex))
      if (autoSmartOrderRef.current) applySmartReorder(currentQueue.current, false)
      void load(tracks[startIndex], resumeAt)
      if (pendingTracks.current.length) void completePlaylist()
    },
    enqueue: (track: Track | Track[]) => updateQueue(appendQueue(currentQueue.current, track)),
    remove: (key: number) => {
      const active = currentQueue.current
      updateQueue(removeUpcoming(active, key, ordered(active)))
    },
    smartReorderQueue() {
      return applySmartReorder(currentQueue.current, Boolean(engine.current?.active))
    },
    select,
  }
}

export type Player = ReturnType<typeof usePlayer>
