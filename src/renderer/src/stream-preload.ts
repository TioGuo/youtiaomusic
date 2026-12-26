import { useCallback, useEffect, useRef, useState } from 'react'
import type { AudioQuality, Stream } from '../../shared/music'

interface Preloaded {
  trackId: string
  quality: AudioQuality
  accountId: string | undefined
  stream: Stream
  fetchedAt: number
}

function matches(entry: Preloaded | null, id: string, quality: AudioQuality, accountId?: string): entry is Preloaded {
  return !!entry && entry.trackId === id && entry.quality === quality && entry.accountId === accountId
    && Date.now() - entry.fetchedAt < 10 * 60_000
}

export function useStreamPreload(
  nextId: string | undefined, playing: boolean, quality: AudioQuality, accountId?: string, autoMix = false,
) {
  const [standby] = useState(() => {
    const element = new Audio()
    element.crossOrigin = 'anonymous'
    element.preload = 'auto'
    element.muted = true
    return element
  })
  const preloaded = useRef<Preloaded | null>(null)
  const [ready, setReady] = useState<Preloaded | null>(null)
  const activeAccount = useRef(accountId)
  activeAccount.current = accountId

  const clear = useCallback(() => {
    preloaded.current = null
    setReady(null)
    standby.removeAttribute('src')
    standby.load()
  }, [standby])

  useEffect(() => {
    void accountId
    return clear
  }, [clear, accountId])

  useEffect(() => {
    if (!playing || !nextId || matches(preloaded.current, nextId, quality, accountId)) return
    let active = true
    // 当前歌曲稳定播放后再预取下一首音源并预热媒体缓冲，避免快速切歌时浪费请求。
    const timer = setTimeout(() => {
      void window.music.stream(nextId, quality).then(stream => {
        if (!active || !stream) return
        preloaded.current = { trackId: nextId, quality, accountId, stream, fetchedAt: Date.now() }
        setReady(preloaded.current)
        if (!autoMix) {
          standby.src = stream.url
          standby.load()
        }
      }).catch(() => {})
    }, 3000)
    return () => {
      active = false
      clearTimeout(timer)
    }
  }, [accountId, quality, standby, playing, nextId, autoMix])

  // 音频事件只绑定一次，读取缓存时必须使用最新账号和请求音质。
  const takePreloaded = useCallback((id: string, requested: AudioQuality) => {
    const entry = preloaded.current
    if (!matches(entry, id, requested, activeAccount.current)) return null
    clear()
    return entry.stream
  }, [clear])
  const nextStream = nextId && matches(ready, nextId, quality, accountId) ? ready.stream : null
  return { takePreloaded, nextStream }
}
