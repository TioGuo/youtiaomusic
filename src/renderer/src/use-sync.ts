import { useCallback, useEffect, useRef, useState } from 'react'
import type { Track } from '../../shared/music'
import {
  emptySyncStatus,
  estimateRoomPositionMs,
  type SyncCommand,
  type SyncHostStartOptions,
  type SyncJoinOptions,
  type SyncPlayMode,
  type SyncRoomState,
  type SyncStatus,
  type SyncTrack,
} from '../../shared/sync'
import type { Player } from './player'

const RELAY_STORAGE_KEY = 'youtiao-sync-relay-url'

function trackToSync(track: Track): SyncTrack {
  return {
    id: track.id,
    title: track.title,
    artists: track.artists.map(a => a.name).join(' / '),
    album: track.album,
    cover: track.cover,
    durationMs: track.durationMs,
  }
}

function syncToTrack(track: SyncTrack): Track {
  return {
    id: track.id,
    title: track.title,
    artists: track.artists
      .split(/\s*\/\s*/)
      .filter(Boolean)
      .map(name => ({ id: null, name })),
    album: track.album,
    cover: track.cover,
    durationMs: track.durationMs,
  }
}

export function loadSavedRelayUrl(): string {
  try {
    return localStorage.getItem(RELAY_STORAGE_KEY) || ''
  } catch {
    return ''
  }
}

export function saveRelayUrl(url: string) {
  try {
    const clean = url.trim()
    if (clean) localStorage.setItem(RELAY_STORAGE_KEY, clean)
    else localStorage.removeItem(RELAY_STORAGE_KEY)
  } catch { /* ignore */ }
}

export function useSync(player: Player, notify: (message: string) => void) {
  const [status, setStatus] = useState<SyncStatus>(emptySyncStatus)
  const revision = useRef(0)
  const playerRef = useRef(player)
  playerRef.current = player
  const notifyRef = useRef(notify)
  notifyRef.current = notify
  const lastRemoteTrackId = useRef<string>('')
  const pendingSeekMs = useRef<number | null>(null)

  useEffect(() => {
    let active = true
    const offStatus = window.music.onSyncStatus(next => {
      if (active) setStatus(next)
    })
    const offCmd = window.music.onSyncCommand((cmd, peer) => {
      const p = playerRef.current
      switch (cmd.action) {
        case 'play':
          if (p.status !== 'playing') p.toggle()
          break
        case 'pause':
          if (p.status === 'playing') p.toggle()
          break
        case 'toggle':
          p.toggle()
          break
        case 'next':
          p.next()
          break
        case 'prev':
          p.previous()
          break
        case 'seek':
          if (typeof cmd.positionMs === 'number' && Number.isFinite(cmd.positionMs)) {
            p.seek(Math.max(0, cmd.positionMs / 1000))
          }
          break
        case 'playIndex':
          if (typeof cmd.index === 'number' && cmd.index >= 0 && cmd.index < p.queue.entries.length) {
            p.select(cmd.index)
          }
          break
        case 'playTracks':
          if (Array.isArray(cmd.tracks) && cmd.tracks.length > 0) {
            p.playList(cmd.tracks.map(syncToTrack), cmd.index ?? 0, [], `来自 ${peer.name}`)
          }
          break
        case 'enqueue':
          if (cmd.track) p.enqueue(syncToTrack(cmd.track))
          break
        case 'setMode':
          if (cmd.mode) p.changeMode(cmd.mode)
          break
        case 'setVolume':
          if (typeof cmd.volume === 'number' && Number.isFinite(cmd.volume)) {
            p.setVolume(Math.max(0, Math.min(1, cmd.volume)))
          }
          break
      }
    })
    void window.music.syncStatus().then(next => {
      if (active) setStatus(next)
    }).catch(() => {})
    return () => {
      active = false
      offStatus()
      offCmd()
    }
  }, [])

  const buildHostSnapshot = useCallback((): SyncRoomState => {
    const p = playerRef.current
    const entries = p.queue.entries
    const curIdx = p.queue.index
    const windowStart = Math.max(0, curIdx - 15)
    const slice = entries.slice(windowStart, windowStart + 80)
    const mappedIdx = curIdx >= 0 ? Math.max(0, curIdx - windowStart) : -1
    const lyricTime = p.readLyricTime()
    const posSeconds = typeof lyricTime === 'number' && Number.isFinite(lyricTime) ? lyricTime : p.position
    return {
      revision: ++revision.current,
      hostId: '',
      hostName: status.hostName || '油条音乐桌面端',
      playing: p.status === 'playing',
      track: p.selected ? trackToSync(p.selected) : null,
      queue: slice.map(e => trackToSync(e.track)),
      currentIndex: mappedIdx,
      positionMs: Math.max(0, Math.round(posSeconds * 1000)),
      positionAtMs: Date.now(),
      playMode: p.mode as SyncPlayMode,
      volume: p.volume,
    }
  }, [status.hostName])

  // Broadcast state whenever key playback fields change while hosting.
  useEffect(() => {
    if (status.role !== 'host') return
    void window.music.syncPublishState(buildHostSnapshot()).catch(() => {})
  }, [
    status.role,
    player.selected?.id,
    player.status,
    player.queue.index,
    player.queue.entries.length,
    player.mode,
    player.volume,
    buildHostSnapshot,
  ])

  // Periodic heartbeat while hosting so clients stay tightly aligned even after seeks.
  useEffect(() => {
    if (status.role !== 'host') return
    const timer = window.setInterval(() => {
      void window.music.syncPublishState(buildHostSnapshot()).catch(() => {})
    }, 1800)
    return () => window.clearInterval(timer)
  }, [status.role, buildHostSnapshot])

  // Listen-together local playback sync when Desktop is acting as a Client.
  useEffect(() => {
    if (status.role !== 'client' || !status.connected || !status.listenTogether || !status.remoteState) {
      lastRemoteTrackId.current = ''
      return
    }
    const remote = status.remoteState
    if (!remote.track) return
    const p = playerRef.current
    const expectedMs = estimateRoomPositionMs(remote, Date.now(), status.clockOffsetMs)

    if (p.selected?.id !== remote.track.id) {
      lastRemoteTrackId.current = remote.track.id
      pendingSeekMs.current = expectedMs
      const list = remote.queue.length > 0 ? remote.queue.map(syncToTrack) : [syncToTrack(remote.track)]
      const idx = Math.max(0, Math.min(list.length - 1, remote.currentIndex))
      p.playList(list, idx, [], `一起听 · ${remote.hostName}`)
      return
    }

    if (pendingSeekMs.current !== null && p.duration > 0) {
      const target = pendingSeekMs.current
      pendingSeekMs.current = null
      p.seek(target / 1000)
    } else if (remote.playing && p.status === 'playing') {
      const curSec = p.readLyricTime() ?? p.position
      const localMs = Math.round(curSec * 1000)
      if (Math.abs(expectedMs - localMs) > 650) {
        p.seek(expectedMs / 1000)
      }
    }

    if (remote.playing && p.status === 'paused') {
      p.toggle()
    } else if (!remote.playing && p.status === 'playing') {
      p.toggle()
    }
  }, [status.role, status.connected, status.listenTogether, status.remoteState, status.clockOffsetMs, player.selected?.id, player.duration, player.status])

  const startHost = useCallback(async (options?: SyncHostStartOptions) => {
    if (options?.relayUrl !== undefined) saveRelayUrl(options.relayUrl)
    const next = await window.music.syncStartHost(options)
    setStatus(next)
    void window.music.syncPublishState(buildHostSnapshot()).catch(() => {})
    notifyRef.current(`已开启多端协同 · 配对码 ${next.roomCode}`)
    return next
  }, [buildHostSnapshot])

  const join = useCallback(async (options: SyncJoinOptions) => {
    const next = await window.music.syncJoin(options)
    setStatus(next)
    return next
  }, [])

  const stop = useCallback(async () => {
    const next = await window.music.syncStop()
    setStatus(next)
    notifyRef.current('已断开多端协同')
    return next
  }, [])

  const sendCommand = useCallback(async (cmd: SyncCommand) => {
    return window.music.syncSendCommand(cmd)
  }, [])

  const setListenTogether = useCallback(async (enabled: boolean) => {
    const next = await window.music.syncSetListenTogether(enabled)
    setStatus(next)
    if (!enabled && playerRef.current.status === 'playing') {
      playerRef.current.toggle()
    }
    notifyRef.current(enabled ? '已开启本机同步出声（一起听）' : '已切换为纯遥控模式')
    return next
  }, [])

  const takeOverLocally = useCallback(async (pauseHost: boolean) => {
    const remote = status.remoteState
    const offset = status.clockOffsetMs
    if (pauseHost) {
      await window.music.syncSendCommand({ action: 'pause' }).catch(() => false)
    }
    const next = await window.music.syncStop()
    setStatus(next)
    if (remote?.track) {
      const targetMs = estimateRoomPositionMs(remote, Date.now(), offset)
      const list = remote.queue.length > 0 ? remote.queue.map(syncToTrack) : [syncToTrack(remote.track)]
      const idx = Math.max(0, Math.min(list.length - 1, remote.currentIndex))
      const p = playerRef.current
      if (p.selected?.id === remote.track.id) {
        p.seek(targetMs / 1000)
        if (p.status !== 'playing') p.toggle()
      } else {
        p.playList(list, idx, [], `接力自 ${remote.hostName}`)
        window.setTimeout(() => {
          playerRef.current.seek(targetMs / 1000)
        }, 700)
      }
      notifyRef.current(pauseHost ? '已接力到本机继续播放' : '已退出协同，本机独立续播')
    }
  }, [status.remoteState, status.clockOffsetMs])

  return {
    status,
    startHost,
    join,
    stop,
    sendCommand,
    setListenTogether,
    handoffToLocal: () => takeOverLocally(true),
    leaveKeepPlaying: () => takeOverLocally(false),
  }
}

export type SyncController = ReturnType<typeof useSync>
