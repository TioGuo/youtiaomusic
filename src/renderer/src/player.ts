import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { audioQualities, type AudioQuality, type Stream, type Track } from '../../shared/music'
import { sizedCoverUrl } from '../../shared/cover-color'
import { errorText } from './view-helpers'
import {
  adjacentTrack, appendQueue, createLatestRequest, emptyQueue, extendQueue, moveQueue, playbackModes,
  queueOrder, queueSections, reconcileShuffle, recordPlay, removeUpcoming, replaceQueue, replayQueue, type PlaybackMode, type Queue,
} from './player-logic'

type PlayerStatus = 'idle' | 'loading' | 'playing' | 'paused' | 'error'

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

function readRecent(key: string): Track[] {
  try {
    const items = JSON.parse(localStorage.getItem(key) ?? '[]')
    if (!Array.isArray(items)) return []
    return items.slice(0, 100).filter(track => typeof track?.id === 'string' && typeof track.title === 'string'
      && typeof track.album === 'string' && Number.isFinite(track.durationMs)
      && (track.cover === null || typeof track.cover === 'string') && Array.isArray(track.artists)
      && track.artists.every((artist: unknown) => !!artist && typeof artist === 'object'
        && 'name' in artist && typeof artist.name === 'string'))
  } catch { return [] }
}

export function usePlayer(accountId?: string) {
  const [audio] = useState(() => new Audio())
  const [standby] = useState(() => {
    const element = new Audio()
    element.preload = 'auto'
    element.muted = true
    return element
  })
  const preloaded = useRef<{
    trackId: string
    quality: AudioQuality
    accountId: string | undefined
    stream: Stream
    fetchedAt: number
  } | null>(null)
  const activeAccount = useRef(accountId)
  activeAccount.current = accountId
  const [requests] = useState(createLatestRequest)
  const [playlistRequests] = useState(createLatestRequest)
  const [queueError, setQueueError] = useState('')
  const pendingTracks = useRef<string[]>([])
  const [queue, setQueue] = useState(emptyQueue)
  const [playlistTitle, setPlaylistTitle] = useState<string>()
  const currentQueue = useRef(queue)
  const historyKey = 'youtiao-recent-' + (accountId ?? 'guest')
  const [history, setHistory] = useState(() => ({ key: historyKey, tracks: readRecent(historyKey) }))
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
  const [quality, setQuality] = useState(readQuality)
  const requestedQuality = useRef(quality)
  const [actualQuality, setActualQuality] = useState<AudioQuality | null>(null)
  const [mode, setMode] = useState(readMode)
  const currentMode = useRef(mode)
  const shuffle = useRef<number[]>([])
  const order = useMemo(() => queueOrder(queue, mode === 'shuffle' ? shuffle.current : null), [queue, mode])
  const sections = useMemo(() => queueSections(order, queue.index), [order, queue.index])
  useEffect(() => {
    if (history.key !== historyKey) {
      setHistory({ key: historyKey, tracks: readRecent(historyKey) })
      return
    }
    try { localStorage.setItem(historyKey, JSON.stringify(history.tracks)) } catch { /* 存储不可用时保留本次记录。 */ }
  }, [history, historyKey])
  const readLyricTime = useCallback(() => {
    const stream = currentStream.current
    if (!stream || !audio.readyState || audio.currentSrc !== stream.url) return null
    if (!stream.trial) return audio.currentTime * 1000
    const active = currentQueue.current
    const durationMs = active.entries[active.index]?.track.durationMs ?? 0
    const { start, end } = bounds(audio, stream, durationMs / 1000)
    return (Math.max(0, Math.min(audio.currentTime, end) - start) + stream.trial.startSeconds) * 1000
  }, [audio])

  function updateQueue(next: Queue) {
    if (currentMode.current === 'shuffle') shuffle.current = reconcileShuffle(next, shuffle.current)
    currentQueue.current = next
    setQueue(next)
  }

  function changeMode(next: PlaybackMode) {
    if (next === currentMode.current) return
    currentMode.current = next
    shuffle.current = next === 'shuffle' ? reconcileShuffle(currentQueue.current, []) : []
    setMode(next)
    try { localStorage.setItem('youtiao-playback-mode', next) } catch { /* Playback remains available. */ }
  }

  const ordered = (queue: Queue) => queueOrder(queue, currentMode.current === 'shuffle' ? shuffle.current : null)

  function stopWith(message: string) {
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

  async function load(track: Track, resumeAt = 0, isRetry = false, autoplay = true) {
    const isCurrent = requests.start()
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
      const cached = !isRetry && preloaded.current
        && preloaded.current.trackId === track.id
        && preloaded.current.quality === requestedQuality.current
        && preloaded.current.accountId === activeAccount.current
        && Date.now() - preloaded.current.fetchedAt < 10 * 60_000
        ? preloaded.current.stream : null
      if (cached) {
        preloaded.current = null
        standby.removeAttribute('src')
        standby.load()
      }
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
    const next = adjacentTrack(active, currentMode.current, ordered(active), 1, true)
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
      setPosition(Math.max(0, Math.min(range.end, audio.currentTime) - range.start))
      if (shouldPlay.current && currentStream.current?.trial && range.end > range.start && audio.currentTime >= range.end) finish()
    }
    const onMetadata = () => {
      if (!currentMedia()) return
      const range = bounds(audio, currentStream.current, (activeTrack()?.durationMs ?? 0) / 1000)
      setDuration(Math.max(0, range.end - range.start))
      if (pendingSeek.current !== null) {
        const seconds = Math.max(0, Math.min(range.end - range.start, pendingSeek.current))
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
        // 仅在媒体真正开始播放后记录，跳过请求失败或快速切走的曲目。
        const track = activeTrack()
        if (track) setHistory(previous => {
          const tracks = recordPlay(previous.tracks, track)
          return tracks === previous.tracks ? previous : { ...previous, tracks }
        })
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
      audio.pause()
      standby.removeAttribute('src')
      standby.load()
    }
  }, [audio, standby, requests, playlistRequests])

  useEffect(() => {
    audio.volume = volume
    audio.muted = muted
    try { localStorage.setItem('youtiao-volume', String(volume)) } catch { /* Playback remains available. */ }
  }, [audio, muted, volume])

  function seek(seconds: number) {
    if (!currentStream.current || audio.readyState === 0) return
    const range = bounds(audio, currentStream.current, duration)
    const target = Math.max(0, Math.min(range.end - range.start, seconds))
    reachedEnd.current = false
    audio.currentTime = range.start + target
    setPosition(target)
  }

  function toggle() {
    const active = currentQueue.current
    const entry = active.entries[active.index]
    if (!entry) {
      select(adjacentTrack(active, currentMode.current, ordered(active), 1))
      return
    }
    if (shouldPlay.current && status !== 'error') {
      shouldPlay.current = false
      audio.pause()
      setStatus('paused')
    } else if (currentStream.current && status !== 'error') {
      shouldPlay.current = true
      if (reachedEnd.current || audio.ended) seek(0)
      playAudio(requests.start())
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
    select(adjacentTrack(active, currentMode.current, ordered(active), direction))
  }, [])

  const selected = queue.entries[queue.index]?.track
  const manualNextIndex = adjacentTrack(queue, mode, order, 1)
  const autoNextIndex = adjacentTrack(queue, mode, order, 1, true)
  const autoNext = queue.entries[autoNextIndex]?.track
  const manualNext = queue.entries[manualNextIndex]?.track
  const upNext = autoNext && autoNext.id !== selected?.id ? autoNext
    : manualNext && manualNext.id !== selected?.id ? manualNext : undefined
  const canNext = manualNextIndex >= 0
  const canPrevious = adjacentTrack(queue, mode, order, -1) >= 0

  useEffect(() => {
    const nextId = upNext?.id
    if (status !== 'playing' || !nextId) return
    const current = preloaded.current
    if (current && current.trackId === nextId && current.quality === quality
      && current.accountId === accountId && Date.now() - current.fetchedAt < 10 * 60_000) {
      return
    }
    let active = true
    // 当前歌曲稳定播放后再预取下一首音源并预热媒体缓冲，避免快速切歌时浪费请求。
    const timer = setTimeout(() => {
      void window.music.stream(nextId, quality).then(stream => {
        if (!active || !stream) return
        preloaded.current = { trackId: nextId, quality, accountId, stream, fetchedAt: Date.now() }
        standby.src = stream.url
        standby.load()
      }).catch(() => {})
    }, 3000)
    return () => {
      active = false
      clearTimeout(timer)
    }
  }, [accountId, quality, standby, status, upNext?.id])

  useEffect(() => {
    if (typeof MediaMetadata === 'undefined' || !navigator.mediaSession) return
    if (!selected) {
      navigator.mediaSession.metadata = null
      return
    }
    const artwork = selected.cover
      ? ([128, 320, 640] as const).flatMap(size => {
          const src = sizedCoverUrl(selected.cover, size)
          return src ? [{ src, sizes: `${size}x${size}` }] : []
        })
      : []
    navigator.mediaSession.metadata = new MediaMetadata({
      title: selected.title,
      artist: selected.artists.map(artist => artist.name).join('、') || '未知艺人',
      album: selected.album,
      artwork,
    })
  }, [selected])

  useEffect(() => {
    const session = navigator.mediaSession
    if (!session) return
    session.playbackState = status === 'playing' || status === 'loading'
      ? 'playing' : status === 'paused' ? 'paused' : 'none'
  }, [status])

  useEffect(() => {
    const session = navigator.mediaSession
    if (!session?.setPositionState) return
    try {
      if (selected && duration > 0 && status !== 'idle' && status !== 'error') {
        session.setPositionState({
          duration,
          playbackRate: audio.playbackRate || 1,
          position: Math.max(0, Math.min(duration, position)),
        })
      } else {
        session.setPositionState()
      }
    } catch { /* 忽略边界时刻的时长抖动。 */ }
  }, [audio, duration, position, selected, status])

  const controls = useRef({ toggle, seek, move })
  controls.current = { toggle, seek, move }

  useEffect(() => {
    const session = navigator.mediaSession
    if (!session) return
    const bind = (action: MediaSessionAction, handler: MediaSessionActionHandler | null) => {
      try { session.setActionHandler(action, handler) } catch { /* 部分平台不支持全部动作。 */ }
    }
    bind('play', () => { if (!shouldPlay.current) controls.current.toggle() })
    bind('pause', () => { if (shouldPlay.current) controls.current.toggle() })
    bind('stop', () => { if (shouldPlay.current) controls.current.toggle() })
    bind('previoustrack', canPrevious ? () => controls.current.move(-1) : null)
    bind('nexttrack', canNext ? () => controls.current.move(1) : null)
    bind('seekto', details => {
      if (typeof details.seekTime === 'number') controls.current.seek(details.seekTime)
    })
    return () => {
      for (const action of ['play', 'pause', 'stop', 'previoustrack', 'nexttrack', 'seekto'] as MediaSessionAction[]) {
        bind(action, null)
      }
    }
  }, [canNext, canPrevious])

  return {
    queue,
    recent: history.key === historyKey ? history.tracks : [],
    forget(id: string) {
      setHistory(previous => ({ ...previous, tracks: previous.tracks.filter(track => track.id !== id) }))
    },
    replay(track: Track) {
      const active = currentQueue.current
      const next = replayQueue(active, track)
      if (currentMode.current === 'shuffle' && next.nextKey !== active.nextKey) {
        const currentKey = active.entries[active.index]?.key
        shuffle.current.splice(shuffle.current.indexOf(currentKey) + 1, 0, active.nextKey)
      }
      updateQueue(next)
      void load(next.entries[next.index].track)
    },
    ...sections,
    mode,
    changeMode,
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
    playList(tracks: Track[], index: number, remainingIds: string[] = [], title?: string) {
      if (!tracks[index]) return
      playlistRequests.invalidate()
      pendingTracks.current = remainingIds
      setPlaylistTitle(title)
      setQueueError('')
      updateQueue(replaceQueue(currentQueue.current, tracks, index))
      void load(tracks[index])
      if (remainingIds.length) void completePlaylist()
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
