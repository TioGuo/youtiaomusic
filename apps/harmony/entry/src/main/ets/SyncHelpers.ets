import { pasteboard } from '@kit.BasicServicesKit'
import { AudioQuality, Song } from './Catalog'
import { diagnostics } from './Diagnostics'
import { buildSyncTrackWindow } from './PlaylistLogic'
import {
  estimateSyncPositionMs,
  songToSyncTrack,
  SyncInitialCmd,
  SyncLikeEventDto,
  SyncRoomStateDto,
  SyncTrackDto,
  syncTrackToSong
} from './SyncClient'
import { PlayMode } from './UiModels'

export interface HostSnapshotParams {
  revision: number
  hostId: string
  hostName: string
  playing: boolean
  song: Song | null
  queue: Song[]
  currentIndex: number
  durationMs: number
  positionMs: number
  playMode: PlayMode
  heartbeat: boolean
  fmActive?: boolean
  fmChannelId?: string
  quality: AudioQuality
  liked: boolean | undefined
  likeSync: SyncLikeEventDto | undefined
}

export interface SyncDriftCorrection {
  action: 'none' | 'seek' | 'rate'
  targetMs: number
  rateMultiplier: number
}

export function buildHostSnapshotDto(params: HostSnapshotParams): SyncRoomStateDto {
  const win = buildSyncTrackWindow(params.queue, params.currentIndex, null, params.durationMs, 80)
  let currentTrack: SyncTrackDto | null = null
  if (params.song) {
    currentTrack = songToSyncTrack(params.song)
    if (currentTrack.durationMs <= 0 && params.durationMs > 1) {
      currentTrack.durationMs = Math.round(params.durationMs)
    }
  }
  return {
    revision: params.revision,
    hostId: params.hostId,
    hostName: params.hostName || 'Mate 80 Pro Max',
    playing: params.playing,
    track: currentTrack,
    queue: win.tracks,
    currentIndex: win.index,
    positionMs: Math.max(0, Math.round(params.positionMs)),
    positionAtMs: Date.now(),
    playMode: params.playMode,
    heartbeat: params.heartbeat,
    fmActive: params.fmActive === true,
    fmChannelId: params.fmChannelId,
    quality: params.quality,
    liked: params.liked,
    likeSync: params.likeSync,
    volume: 1
  }
}

export function buildHandoffFromRemoteState(
  remote: SyncRoomStateDto,
  clockOffsetMs: number
): SyncInitialCmd | undefined {
  const remoteTrack = remote.track
  if (!remote.playing || !remoteTrack) return undefined
  const liveMs = estimateSyncPositionMs(remote, Date.now(), clockOffsetMs)
  let current = remote.currentIndex
  if (remote.queue[current]?.id !== remoteTrack.id) {
    current = remote.queue.findIndex((item: SyncTrackDto) => item.id === remoteTrack.id)
  }
  const start = current < 60 ? 0 : Math.min(current - 15, remote.queue.length - 60)
  const list = current < 0 ? [remoteTrack] : remote.queue.slice(start, start + 60)
  return {
    action: 'playTracks',
    extra: {
      tracks: list,
      index: Math.max(0, current - start),
      positionMs: liveMs,
      mode: remote.playMode
    }
  }
}

export function buildHandoffFromLocalPlayback(
  queue: Song[],
  currentIndex: number,
  song: Song,
  durationMs: number,
  posMs: number,
  playMode: PlayMode
): SyncInitialCmd {
  const win = buildSyncTrackWindow(queue, currentIndex, song, durationMs, 60)
  return {
    action: 'playTracks',
    extra: {
      tracks: win.tracks,
      index: Math.max(0, win.index),
      positionMs: Math.max(0, Math.round(posMs)),
      mode: playMode
    }
  }
}

export function mapSyncTracksToSongs(tracks: SyncTrackDto[], fallbackTrack?: SyncTrackDto | null): Song[] {
  const out: Song[] = []
  for (let i = 0; i < tracks.length; i++) {
    out.push(syncTrackToSong(tracks[i]))
  }
  if (out.length === 0 && fallbackTrack) {
    out.push(syncTrackToSong(fallbackTrack))
  }
  return out
}

export function computeListenTogetherDrift(liveMs: number, localMs: number): SyncDriftCorrection {
  const diff = liveMs - localMs
  const absDiff = Math.abs(diff)
  if (absDiff > 650) {
    return { action: 'seek', targetMs: Math.max(0, Math.round(liveMs)), rateMultiplier: 1 }
  }
  if (absDiff > 200) {
    return { action: 'rate', targetMs: 0, rateMultiplier: diff > 0 ? 1.04 : 0.96 }
  }
  return { action: 'none', targetMs: 0, rateMultiplier: 1 }
}

export async function copyTextToPasteboard(text: string): Promise<boolean> {
  if (!text) return false
  try {
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text)
    await pasteboard.getSystemPasteboard().setData(data)
    return true
  } catch (err) {
    diagnostics.record('sync', 'copyTextToPasteboard failed', err)
    return false
  }
}
