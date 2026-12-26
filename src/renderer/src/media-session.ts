import { useEffect, useRef, type RefObject } from 'react'
import type { Track } from '../../shared/music'
import { sizedCoverUrl } from '../../shared/cover-color'

export type PlayerStatus = 'idle' | 'loading' | 'playing' | 'paused' | 'error'

interface MediaControls {
  selected: Track | undefined
  status: PlayerStatus
  audio: HTMLAudioElement
  position: number
  duration: number
  shouldPlay: RefObject<boolean>
  canNext: boolean
  canPrevious: boolean
  toggle: () => void
  seek: (seconds: number) => void
  move: (direction: -1 | 1) => void
}

export function useMediaSession({
  selected, status, audio, position, duration, shouldPlay, canNext, canPrevious, toggle, seek, move,
}: MediaControls) {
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

  const controls = useRef({ toggle, seek, move, shouldPlay })
  controls.current = { toggle, seek, move, shouldPlay }

  useEffect(() => {
    const session = navigator.mediaSession
    if (!session) return
    const bind = (action: MediaSessionAction, handler: MediaSessionActionHandler | null) => {
      try { session.setActionHandler(action, handler) } catch { /* 部分平台不支持全部动作。 */ }
    }
    bind('play', () => { if (!controls.current.shouldPlay.current) controls.current.toggle() })
    bind('pause', () => { if (controls.current.shouldPlay.current) controls.current.toggle() })
    bind('stop', () => { if (controls.current.shouldPlay.current) controls.current.toggle() })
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
}
