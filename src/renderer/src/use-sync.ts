import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { diagnostics } from '../../shared/diagnostics'
import { findPersonalFmChannel, type PersonalFmChannel, type Track } from '../../shared/music'
import {
  emptySyncStatus,
  estimateRoomPositionMs,
  syncQueueIndex,
  syncQueueStart,
  syncSelection,
  type SyncCommand,
  type SyncDiscoveredHost,
  type SyncHostStartOptions,
  type SyncJoinOptions,
  type SyncLikeEvent,
  type SyncPlayMode,
  type SyncRoomState,
  type SyncStatus,
  type SyncTrack,
} from '../../shared/sync'
import type { Player } from './player'
import { queueOrder, queueSections, type PlaybackMode, type Queue } from './player-logic'


function readPlayerPosMs(p: Player): number {
  const lyricMs = p.readLyricTime()
  if (typeof lyricMs === 'number' && Number.isFinite(lyricMs)) {
    return Math.max(0, Math.round(lyricMs))
  }
  return Math.max(0, Math.round(p.position * 1000))
}

function trackToSync(track: Track, fallbackDurationSec = 0): SyncTrack {
  const fallbackMs = fallbackDurationSec > 0 && Number.isFinite(fallbackDurationSec)
    ? Math.round(fallbackDurationSec * 1000)
    : 0
  return {
    id: track.id,
    title: track.title,
    artists: track.artists.map(a => a.name).join(' / '),
    album: track.album,
    cover: track.cover,
    durationMs: track.durationMs > 0 ? track.durationMs : fallbackMs,
    explicit: track.explicit === true,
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
    explicit: track.explicit === true,
  }
}

export interface SyncLikeBridge {
  isLiked: (id: string) => boolean
  hasAuthoritativeLikes: boolean
  revision: number
  applyRemoteLike: (id: string, liked: boolean, syncToCloud?: boolean) => void
}

export function useSync(player: Player, notify: (message: string) => void, likes?: SyncLikeBridge) {
  const [status, setStatus] = useState<SyncStatus>(emptySyncStatus)
  const [publishNonce, setPublishNonce] = useState(0)
  const requestHostPublish = useCallback(() => setPublishNonce(n => n + 1), [])
  const revision = useRef(0)
  const playerRef = useRef(player)
  playerRef.current = player
  const likesRef = useRef(likes)
  likesRef.current = likes
  const notifyRef = useRef(notify)
  notifyRef.current = notify
  const lastRemoteTrackId = useRef<string>('')
  const pendingSeekMs = useRef<number | null>(null)
  const lastBroadcastPosSec = useRef<number>(0)
  const lastBroadcastWall = useRef<number>(0)
  const likeSeqRef = useRef(0)
  const lastLikeEventRef = useRef<SyncLikeEvent | undefined>(undefined)
  const lastSeenRemoteLikeSeq = useRef(0)
  const lastSeenRemoteHostId = useRef('')
  const prevRemoteLikedTrack = useRef<{ trackId: string; liked?: boolean }>({ trackId: '' })
  const localLikeGuard = useRef<Map<string, number>>(new Map())
  const remoteStateRef = useRef<SyncRoomState | null>(null)
  remoteStateRef.current = status.remoteState
  const clockOffsetRef = useRef(0)
  clockOffsetRef.current = status.clockOffsetMs
  const prevRoleRef = useRef<SyncStatus['role']>('off')
  const manualClientExitRef = useRef(false)
  const [remoteTickMs, setRemoteTickMs] = useState(() => Date.now())

  const readRemoteLyricTime = useCallback(() => {
    const remote = remoteStateRef.current
    if (!remote) return 0
    return estimateRoomPositionMs(remote, Date.now(), clockOffsetRef.current)
  }, [])

  const buildHostSnapshot = useCallback((overridePosMs?: number): SyncRoomState => {
    const p = playerRef.current
    const lk = likesRef.current
    const entries = p.queue.entries
    const curIdx = p.queue.index
    const windowStart = syncQueueStart(curIdx)
    const slice = entries.slice(windowStart, windowStart + 80)
    const mappedIdx = curIdx >= 0 ? Math.max(0, curIdx - windowStart) : -1
    const posMs = typeof overridePosMs === 'number' && Number.isFinite(overridePosMs)
      ? Math.max(0, Math.round(overridePosMs))
      : readPlayerPosMs(p)
    lastBroadcastPosSec.current = posMs / 1000
    lastBroadcastWall.current = Date.now()
    const currentLiked = p.selected && lk?.hasAuthoritativeLikes ? lk.isLiked(p.selected.id) : undefined
    return {
      revision: ++revision.current,
      hostId: '',
      hostName: status.hostName || '油条音乐桌面端',
      playing: p.status === 'playing',
      track: p.selected ? trackToSync(p.selected, p.duration) : null,
      queue: slice.map(e => trackToSync(e.track, e.track.id === p.selected?.id ? p.duration : 0)),
      currentIndex: mappedIdx,
      positionMs: posMs,
      positionAtMs: Date.now(),
      playMode: p.mode as SyncPlayMode,
      heartbeat: p.heartbeat,
      fmActive: p.fmActive,
      fmChannelId: p.fmChannel.id,
      quality: p.actualQuality ?? p.quality,
      liked: currentLiked,
      likeSync: lastLikeEventRef.current,
      volume: p.volume,
    }
  }, [status.hostName])

  const buildHostSnapshotRef = useRef(buildHostSnapshot)
  buildHostSnapshotRef.current = buildHostSnapshot

  useEffect(() => {
    let active = true
    const offStatus = window.music.onSyncStatus(next => {
      if (!active) return
      const prevRole = prevRoleRef.current
      prevRoleRef.current = next.role
      if (next.role === 'client' && !next.connected) {
        if (playerRef.current.status === 'playing') playerRef.current.toggle()
      } else if (prevRole === 'client' && next.role !== 'client') {
        if (!manualClientExitRef.current) {
          if (playerRef.current.status === 'playing') playerRef.current.toggle()
          notifyRef.current(next.error || '协同连接已断开，已自动切回本机并暂停播放')
        }
        manualClientExitRef.current = false
      }
      setStatus(next)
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
            const clampedMs = Math.max(0, Math.round(cmd.positionMs))
            p.seek(clampedMs / 1000)
            void window.music.syncPublishState(buildHostSnapshotRef.current(clampedMs)).catch(() => {})
          }
          break
        case 'playIndex':
          if (typeof cmd.index === 'number') {
            const index = syncQueueIndex(p.queue.index, cmd.index, p.queue.entries.length)
            if (index >= 0 && (!cmd.trackId || cmd.trackId === p.queue.entries[index].track.id)) p.select(index)
          }
          break
        case 'playTracks':
          if (Array.isArray(cmd.tracks) && cmd.tracks.length > 0) {
            const resumeSec = typeof cmd.positionMs === 'number' && Number.isFinite(cmd.positionMs) && cmd.positionMs > 0
              ? cmd.positionMs / 1000
              : 0
            if (cmd.mode) {
              if (p.heartbeat) p.exitHeartbeat()
              p.changeMode(cmd.mode)
            }
            p.playList(cmd.tracks.map(syncToTrack), cmd.index ?? 0, [], `来自 ${peer.name}`, resumeSec)
          }
          break
        case 'enqueue':
          if (cmd.track) p.enqueue(syncToTrack(cmd.track))
          break
        case 'setMode':
          if (cmd.mode) {
            if (p.heartbeat) p.exitHeartbeat()
            if (p.fmActive) p.exitPersonalFm()
            p.changeMode(cmd.mode)
            requestHostPublish()
          }
          break
        case 'setQuality':
          if (cmd.quality) {
            p.changeQuality(cmd.quality)
            requestHostPublish()
          }
          break
        case 'setHeartbeat':
          if (cmd.heartbeat) {
            void p.startHeartbeat().then(() => {
              requestHostPublish()
            }).catch(reason => diagnostics.record('sync', 'remote startHeartbeat failed', reason))
          } else {
            p.exitHeartbeat()
            requestHostPublish()
          }
          break
        case 'setFm':
          if (cmd.fmActive) {
            void p.startPersonalFm(findPersonalFmChannel(cmd.fmChannelId)).then(() => {
              requestHostPublish()
            }).catch(reason => diagnostics.record('sync', 'remote startPersonalFm failed', reason))
          } else {
            p.exitPersonalFm()
            requestHostPublish()
          }
          break
        case 'trashFm':
          void p.trashCurrentFmTrack().then(() => {
            requestHostPublish()
          }).catch(reason => diagnostics.record('sync', 'remote trashCurrentFmTrack failed', reason))
          break
        case 'setVolume':
          if (typeof cmd.volume === 'number' && Number.isFinite(cmd.volume)) {
            p.setVolume(Math.max(0, Math.min(1, cmd.volume)))
          }
          break
        case 'setLike': {
          const targetId = cmd.trackId || cmd.track?.id || p.selected?.id || ''
          if (targetId && typeof cmd.liked === 'boolean') {
            likesRef.current?.applyRemoteLike(targetId, cmd.liked, cmd.syncedToCloud !== true)
            lastLikeEventRef.current = { trackId: targetId, liked: cmd.liked, seq: ++likeSeqRef.current }
            requestHostPublish()
          }
          break
        }
        case 'becomeHost':
          requestHostPublish()
          break
        case 'followHost':
          if (cmd.hostUrl) {
            const wantListen = cmd.listenTogether === true
            if (!wantListen && p.status === 'playing') p.toggle()
            void window.music.syncJoin({
              target: cmd.hostUrl,
              roomCode: cmd.quickToken ?? '',
              listenTogether: wantListen,
            }).then(next => {
              if (active) {
                setStatus(next)
                if (!next.error) {
                  notifyRef.current(`已加入「${cmd.hostName || peer.name || '同账号设备'}」的多端协同`)
                }
              }
            }).catch(reason => diagnostics.record('sync', 'followHost join failed', reason))
          }
          break
      }
    })
    void window.music.syncStatus().then(next => {
      if (active) setStatus(next)
    }).catch(reason => diagnostics.record('sync', 'load syncStatus failed', reason))
    return () => {
      active = false
      offStatus()
      offCmd()
    }
  }, [requestHostPublish])

  // Broadcast state whenever key playback fields change while hosting.
  useEffect(() => {
    void publishNonce
    void player.selected?.id
    void player.status
    void player.duration
    void player.queue.index
    void player.queue.entries.length
    void player.mode
    void player.heartbeat
    void player.fmActive
    void player.fmChannel.id
    void player.quality
    void player.actualQuality
    void player.volume
    void likes?.revision
    void likes?.hasAuthoritativeLikes
    if (status.role !== 'host') return
    void window.music.syncPublishState(buildHostSnapshot()).catch(reason => {
      diagnostics.record('sync', 'publish host state failed', reason)
    })
  }, [
    status.role,
    publishNonce,
    player.selected?.id,
    player.status,
    player.duration,
    player.queue.index,
    player.queue.entries.length,
    player.mode,
    player.heartbeat,
    player.fmActive,
    player.fmChannel.id,
    player.quality,
    player.actualQuality,
    player.volume,
    likes?.revision,
    likes?.hasAuthoritativeLikes,
    buildHostSnapshot,
  ])

  // Apply remote like state & explicit like events when Desktop acts as a Client.
  useEffect(() => {
    if (status.role !== 'client' || !status.connected || !status.remoteState) {
      lastSeenRemoteLikeSeq.current = 0
      lastSeenRemoteHostId.current = ''
      prevRemoteLikedTrack.current = { trackId: '' }
      return
    }
    const remote = status.remoteState
    if (remote.hostId && remote.hostId !== lastSeenRemoteHostId.current) {
      lastSeenRemoteHostId.current = remote.hostId
      lastSeenRemoteLikeSeq.current = 0
      prevRemoteLikedTrack.current = { trackId: '' }
    }
    const now = Date.now()
    if (remote.likeSync && remote.likeSync.seq > lastSeenRemoteLikeSeq.current && remote.likeSync.trackId) {
      lastSeenRemoteLikeSeq.current = remote.likeSync.seq
      const guardedAt = localLikeGuard.current.get(remote.likeSync.trackId) ?? 0
      if (now - guardedAt > 1500) {
        likesRef.current?.applyRemoteLike(remote.likeSync.trackId, remote.likeSync.liked, false)
      }
    }
    if (remote.track && typeof remote.liked === 'boolean') {
      const tid = remote.track.id
      const prev = prevRemoteLikedTrack.current
      const changed = prev.trackId !== tid || prev.liked !== remote.liked
      prevRemoteLikedTrack.current = { trackId: tid, liked: remote.liked }
      if (changed) {
        const guardedAt = localLikeGuard.current.get(tid) ?? 0
        if (now - guardedAt > 1500) {
          likesRef.current?.applyRemoteLike(tid, remote.liked, false)
        }
      }
    }
  }, [status.role, status.connected, status.remoteState])

  // Broadcast immediately when user drags the seek bar locally on Desktop Host.
  useEffect(() => {
    if (status.role !== 'host') return
    const elapsedSec = Math.max(0, (Date.now() - lastBroadcastWall.current) / 1000)
    const expectedSec = lastBroadcastPosSec.current + (player.status === 'playing' ? elapsedSec : 0)
    if (Math.abs(player.position - expectedSec) > 1.15) {
      void window.music.syncPublishState(buildHostSnapshot()).catch(() => {})
    }
  }, [status.role, player.position, player.status, buildHostSnapshot])

  // Periodic heartbeat while hosting so clients stay tightly aligned.
  useEffect(() => {
    if (status.role !== 'host') return
    const timer = window.setInterval(() => {
      void window.music.syncPublishState(buildHostSnapshot()).catch(() => {})
    }, 1500)
    return () => window.clearInterval(timer)
  }, [status.role, buildHostSnapshot])

  // Smoothly tick remote playback position when Desktop is acting as a remote controller.
  useEffect(() => {
    if (status.role !== 'client' || !status.connected || status.listenTogether || !status.remoteState?.playing) return
    setRemoteTickMs(Date.now())
    const timer = window.setInterval(() => setRemoteTickMs(Date.now()), 200)
    return () => window.clearInterval(timer)
  }, [status.role, status.connected, status.listenTogether, status.remoteState?.playing])

  // Clear local heartbeat/FM mode & pause local audio when entering pure remote-control mode.
  useEffect(() => {
    if (status.role !== 'client' || !status.connected) return
    const p = playerRef.current
    if (p.heartbeat) p.exitHeartbeat()
    if (p.fmActive) p.exitPersonalFm()
    if (!status.listenTogether && p.status === 'playing') p.toggle()
  }, [status.role, status.connected, status.listenTogether])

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

    if (player.selected?.id !== remote.track.id) {
      lastRemoteTrackId.current = remote.track.id
      pendingSeekMs.current = expectedMs
      const list = remote.queue.length > 0 ? remote.queue.map(syncToTrack) : [syncToTrack(remote.track)]
      const idx = Math.max(0, Math.min(list.length - 1, remote.currentIndex))
      p.playList(list, idx, [], `一起听 · ${remote.hostName}`)
      return
    }

    if (pendingSeekMs.current !== null && player.duration > 0) {
      const target = pendingSeekMs.current
      pendingSeekMs.current = null
      p.seek(target / 1000)
    } else if (remote.playing && player.status === 'playing') {
      const localMs = readPlayerPosMs(p)
      if (Math.abs(expectedMs - localMs) > 650) {
        p.seek(expectedMs / 1000)
      }
    }

    if (remote.playing && player.status === 'paused') {
      p.toggle()
    } else if (!remote.playing && player.status === 'playing') {
      p.toggle()
    }
  }, [status.role, status.connected, status.listenTogether, status.remoteState, status.clockOffsetMs, player.selected?.id, player.duration, player.status])

  const startHost = useCallback(async (options?: SyncHostStartOptions) => {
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

  const stop = useCallback(async (keepHost = true) => {
    manualClientExitRef.current = true
    const next = await window.music.syncStop(keepHost)
    setStatus(next)
    if (playerRef.current.status === 'playing') playerRef.current.toggle()
    notifyRef.current(keepHost ? '已断开远端协同，已切回本机并暂停播放' : '已关闭本机协同发现')
    return next
  }, [])

  const sendCommand = useCallback(async (cmd: SyncCommand) => {
    return window.music.syncSendCommand(cmd)
  }, [])

  const notifyLocalLike = useCallback((trackId: string, liked: boolean, syncedToCloud: boolean) => {
    if (!trackId) return
    localLikeGuard.current.set(trackId, Date.now())
    if (status.role === 'client' && status.connected) {
      void window.music.syncSendCommand({
        action: 'setLike',
        trackId,
        liked,
        syncedToCloud,
      }).catch(() => false)
    } else if (status.role === 'host') {
      lastLikeEventRef.current = { trackId, liked, seq: ++likeSeqRef.current }
      window.setTimeout(() => {
        void window.music.syncPublishState(buildHostSnapshotRef.current()).catch(() => {})
      }, 25)
    }
  }, [status.role, status.connected])

  const setListenTogether = useCallback(async (enabled: boolean) => {
    const next = await window.music.syncSetListenTogether(enabled)
    setStatus(next)
    if (!enabled && playerRef.current.status === 'playing') {
      playerRef.current.toggle()
    }
    notifyRef.current(enabled ? '已开启本机同步出声（一起听）' : '已切换为纯遥控模式')
    return next
  }, [])

  const inviteDevice = useCallback(async (host: SyncDiscoveredHost, listenTogether = false) => {
    void window.music.syncPublishState(buildHostSnapshotRef.current()).catch(() => {})
    const res = await window.music.syncInviteDevice(host.wsUrl, listenTogether)
    if (res.ok) {
      notifyRef.current(`已拉入「${host.hostName}」协同（本机为主设备）`)
    } else {
      notifyRef.current(res.error || '拉入协同失败')
    }
    return res
  }, [])

  const switchToDevice = useCallback(async (host: SyncDiscoveredHost, roomCodeOverride?: string) => {
    const token = roomCodeOverride ?? host.quickToken ?? ''
    let transferCmd: SyncCommand | undefined
    const p = playerRef.current

    if (status.role === 'client' && status.connected && status.remoteState?.track) {
      const remote = status.remoteState
      const remoteTrack = remote.track
      if (remote.playing && remoteTrack) {
        const liveMs = estimateRoomPositionMs(remote, Date.now(), status.clockOffsetMs)
        const selection = syncSelection(remote.queue, remote.currentIndex, remoteTrack)
        transferCmd = {
          action: 'playTracks',
          ...selection,
          positionMs: liveMs,
          mode: remote.playMode,
        }
        await window.music.syncSendCommand({ action: 'pause' }).catch(() => false)
      }
    } else if (p.selected && p.status === 'playing') {
      const entries = p.queue.entries
      const curIdx = p.queue.index
      const windowStart = syncQueueStart(curIdx)
      const slice = entries.slice(windowStart, windowStart + 60)
      const mappedIdx = curIdx >= 0 ? Math.max(0, curIdx - windowStart) : 0
      transferCmd = {
        action: 'playTracks',
        tracks: slice.map(e => trackToSync(e.track, e.track.id === p.selected?.id ? p.duration : 0)),
        index: mappedIdx,
        positionMs: readPlayerPosMs(p),
        mode: p.mode as SyncPlayMode,
      }
      p.toggle()
    }

    const next = await window.music.syncJoin({
      target: host.wsUrl,
      roomCode: token,
      listenTogether: false,
      initialCommand: transferCmd ?? { action: 'becomeHost' },
    })
    setStatus(next)
    notifyRef.current(transferCmd ? `正在切换到 ${host.hostName} 播放…` : `正在连接到 ${host.hostName}…`)
    return next
  }, [status.role, status.connected, status.remoteState, status.clockOffsetMs])

  const takeOverLocally = useCallback(async (pauseHost: boolean) => {
    const remote = status.remoteState
    const offset = status.clockOffsetMs
    if (pauseHost) {
      let localUrl = ''
      let localToken = ''
      let localName = ''
      if (status.localHostReady && status.shareLink) {
        try {
          const parsed = new URL(status.shareLink)
          localUrl = parsed.searchParams.get('url') ?? ''
          localToken = parsed.searchParams.get('token') ?? ''
          localName = parsed.searchParams.get('name') ?? ''
        } catch { /* ignore */ }
      }
      if (localUrl) {
        await window.music.syncSendCommand({
          action: 'followHost',
          hostUrl: localUrl,
          quickToken: localToken,
          hostName: localName || '此电脑',
        }).catch(() => false)
      } else {
        await window.music.syncSendCommand({ action: 'pause' }).catch(() => false)
      }
    }
    manualClientExitRef.current = true
    const next = await window.music.syncStop(true)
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
        p.playList(list, idx, [], `接力自 ${remote.hostName}`, targetMs / 1000)
      }
      notifyRef.current(pauseHost ? '已切换为本机播放' : '已退出协同，本机独立续播')
    }
  }, [status.remoteState, status.clockOffsetMs, status.localHostReady, status.shareLink])

  const effectivePlayer = useMemo<Player>(() => {
    if (status.role !== 'client' || !status.connected || !status.remoteState) {
      return player
    }
    const remote = status.remoteState
    const sendRemoteControls = {
      toggle: () => { void sendCommand({ action: 'toggle' }) },
      next: () => { void sendCommand({ action: 'next' }) },
      previous: () => { void sendCommand({ action: 'prev' }) },
      seek: (sec: number) => { void sendCommand({ action: 'seek', positionMs: Math.max(0, Math.round(sec * 1000)) }) },
      changeMode: (nextMode: PlaybackMode) => { void sendCommand({ action: 'setMode', mode: nextMode }) },
      changeQuality: (nextQuality: Player['quality']) => { void sendCommand({ action: 'setQuality', quality: nextQuality }) },
      startHeartbeat: async () => {
        await sendCommand({ action: 'setHeartbeat', heartbeat: true })
        return true
      },
      exitHeartbeat: () => { void sendCommand({ action: 'setHeartbeat', heartbeat: false }) },
      startPersonalFm: async (channel?: PersonalFmChannel) => {
        const chosen = channel ?? findPersonalFmChannel(remote.fmChannelId)
        await sendCommand({ action: 'setFm', fmActive: true, fmChannelId: chosen.id })
        return true
      },
      switchPersonalFmChannel: async (channel: PersonalFmChannel) => {
        await sendCommand({ action: 'setFm', fmActive: true, fmChannelId: channel.id })
        return true
      },
      exitPersonalFm: () => { void sendCommand({ action: 'setFm', fmActive: false }) },
      trashCurrentFmTrack: async () => {
        await sendCommand({ action: 'trashFm' })
        return true
      },
      select: (index: number) => {
        const track = status.listenTogether ? player.queue.entries[index]?.track : remote.queue[index]
        if (track) void sendCommand({ action: 'playIndex', index, trackId: track.id })
      },
      replay: (track: Track) => { void sendCommand({ action: 'playTracks', tracks: [trackToSync(track)], index: 0 }) },
      playList: (tracks: Track[], index?: number) => {
        if (!tracks.length) return
        const selection = syncSelection(tracks, index)
        void sendCommand({ action: 'playTracks', tracks: selection.tracks.map(t => trackToSync(t)), index: selection.index })
      },
      enqueue: (track: Track | Track[]) => {
        const first = Array.isArray(track) ? track[0] : track
        if (first) void sendCommand({ action: 'enqueue', track: trackToSync(first) })
      },
      smartReorderQueue: () => 0,
      autoSmartOrder: false,
      setAutoSmartOrder: () => 0,
    }

    const remoteFmActive = remote.fmActive === true
    const remoteFmChannel = remote.fmChannelId ? findPersonalFmChannel(remote.fmChannelId) : player.fmChannel

    if (status.listenTogether) {
      return {
        ...player,
        heartbeat: remote.heartbeat === true,
        fmActive: remoteFmActive,
        fmChannel: remoteFmChannel,
        fmLoading: false,
        ...sendRemoteControls,
      }
    }

    const mappedTracks = remote.queue.length > 0
      ? remote.queue.map(syncToTrack)
      : (remote.track ? [syncToTrack(remote.track)] : [])
    const idx = mappedTracks.length > 0
      ? Math.max(0, Math.min(mappedTracks.length - 1, remote.currentIndex))
      : -1
    const remoteQueue: Queue = {
      entries: mappedTracks.map((track, i) => ({ key: i + 1, track })),
      index: idx,
      sourceEnd: mappedTracks.length,
      nextKey: mappedTracks.length + 1,
    }
    const sections = queueSections(queueOrder(remoteQueue, null), idx)
    const selected = remote.track ? syncToTrack(remote.track) : (idx >= 0 ? mappedTracks[idx] : undefined)
    const upNext = idx >= 0 && idx + 1 < mappedTracks.length ? mappedTracks[idx + 1] : undefined
    const livePosMs = estimateRoomPositionMs(remote, remoteTickMs, status.clockOffsetMs)
    const durMs = remote.track?.durationMs ?? 0

    return {
      ...player,
      queue: remoteQueue,
      ...sections,
      selected: selected as Player['selected'],
      upNext: upNext as Player['upNext'],
      playlistTitle: `协同遥控 · ${remote.hostName || status.hostName || '主设备'}`,
      status: selected ? (remote.playing ? 'playing' : 'paused') : 'idle',
      error: '',
      trial: null,
      position: livePosMs / 1000,
      readLyricTime: readRemoteLyricTime,
      duration: durMs / 1000,
      mode: remote.playMode,
      quality: remote.quality ?? player.quality,
      actualQuality: remote.quality ?? player.actualQuality,
      heartbeat: remote.heartbeat === true,
      heartbeatLoading: false,
      fmActive: remoteFmActive,
      fmChannel: remoteFmChannel,
      fmLoading: false,
      canNext: mappedTracks.length > 0,
      canPrevious: mappedTracks.length > 0,
      mixing: false,
      mixMessage: '',
      ...sendRemoteControls,
    }
  }, [player, status.role, status.connected, status.listenTogether, status.remoteState, status.clockOffsetMs, status.hostName, remoteTickMs, sendCommand, readRemoteLyricTime])

  return {
    status,
    effectivePlayer,
    startHost,
    join,
    stop,
    switchToDevice,
    inviteDevice,
    sendCommand,
    setListenTogether,
    notifyLocalLike,
    handoffToLocal: () => takeOverLocally(true),
    leaveKeepPlaying: () => takeOverLocally(false),
  }
}

export type SyncController = ReturnType<typeof useSync>
