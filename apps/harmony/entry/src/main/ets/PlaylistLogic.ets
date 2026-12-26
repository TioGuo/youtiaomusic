import { artistText, Song } from './Catalog'
import { songToSyncTrack, SyncTrackDto } from './SyncClient'

export interface CappedQueueSlice {
  tracks: Song[]
  index: number
}

export interface SyncTrackWindow {
  tracks: SyncTrackDto[]
  index: number
}

export function mergeNumberIds(primary: number[], secondary: number[]): number[] {
  const merged: number[] = []
  const seen: Set<number> = new Set<number>()
  for (let i = 0; i < primary.length; i++) {
    if (!seen.has(primary[i])) {
      seen.add(primary[i])
      merged.push(primary[i])
    }
  }
  for (let i = 0; i < secondary.length; i++) {
    if (!seen.has(secondary[i])) {
      seen.add(secondary[i])
      merged.push(secondary[i])
    }
  }
  return merged
}

export function filterSongsByQuery(tracks: Song[], query: string): Song[] {
  const q = query.trim().toLowerCase()
  if (!q) return tracks
  const out: Song[] = []
  for (let i = 0; i < tracks.length; i++) {
    const s = tracks[i]
    if (
      s.name.toLowerCase().includes(q) ||
      artistText(s).toLowerCase().includes(q) ||
      s.al.name.toLowerCase().includes(q)
    ) {
      out.push(s)
    }
  }
  return out
}

export function toggleNumberInList(list: number[], id: number): number[] {
  const idx = list.indexOf(id)
  if (idx >= 0) {
    const next: number[] = []
    for (let i = 0; i < list.length; i++) {
      if (i !== idx) next.push(list[i])
    }
    return next
  }
  return list.concat([id])
}

export function allSongsSelected(visible: Song[], selectedSet: Set<number>): boolean {
  if (visible.length === 0) return false
  for (let i = 0; i < visible.length; i++) {
    if (!selectedSet.has(visible[i].id)) return false
  }
  return true
}

export function collectSelectedSongs(all: Song[], selectedSet: Set<number>): Song[] {
  const out: Song[] = []
  for (let i = 0; i < all.length; i++) {
    if (selectedSet.has(all[i].id)) out.push(all[i])
  }
  return out
}

export function insertSongsAfterIndex(queue: Song[], currentIndex: number, picked: Song[]): Song[] {
  const insertAt = Math.min(currentIndex + 1, queue.length)
  const nextQueue: Song[] = []
  for (let i = 0; i < queue.length; i++) {
    if (i === insertAt) {
      for (let j = 0; j < picked.length; j++) nextQueue.push(picked[j])
    }
    nextQueue.push(queue[i])
  }
  if (insertAt >= queue.length) {
    for (let j = 0; j < picked.length; j++) nextQueue.push(picked[j])
  }
  return nextQueue
}

export function removeSongIdsFromTracks(tracks: Song[], removeSet: Set<number>): Song[] {
  const remaining: Song[] = []
  for (let i = 0; i < tracks.length; i++) {
    if (!removeSet.has(tracks[i].id)) remaining.push(tracks[i])
  }
  return remaining
}

export function capQueueForStorage(queue: Song[], currentIndex: number, maxSize: number = 100): CappedQueueSlice {
  if (queue.length <= maxSize) {
    return { tracks: queue, index: currentIndex }
  }
  const start = Math.max(0, Math.min(currentIndex - 20, queue.length - maxSize))
  const capped: Song[] = []
  for (let i = start; i < Math.min(queue.length, start + maxSize); i++) {
    capped.push(queue[i])
  }
  return { tracks: capped, index: Math.max(0, Math.min(currentIndex - start, capped.length - 1)) }
}

export function syncQueueStart(currentIndex: number): number {
  return Math.max(0, currentIndex - 15)
}

export function syncQueueIndex(queue: Song[], currentIndex: number, index: number, trackId?: string): number {
  if (!Number.isInteger(index) || index < 0 || index >= 80) return -1
  const target = syncQueueStart(currentIndex) + index
  if (target >= queue.length || (trackId && String(queue[target].id) !== trackId)) return -1
  return target
}

export function syncPlaylistSelection(songs: Song[], index: number): SyncTrackWindow {
  const start = index < 40 ? 0 : Math.min(syncQueueStart(index), songs.length - 40)
  const tracks = songs.slice(start, start + 40).map((song: Song) => songToSyncTrack(song))
  return { tracks: tracks, index: index - start }
}

export function buildSyncTrackWindow(
  queue: Song[],
  currentIndex: number,
  currentSong: Song | null,
  durationMs: number,
  maxCount: number
): SyncTrackWindow {
  const windowStart = syncQueueStart(currentIndex)
  const slice: SyncTrackDto[] = []
  for (let i = windowStart; i < queue.length && slice.length < maxCount; i++) {
    const item = songToSyncTrack(queue[i])
    if (i === currentIndex && item.durationMs <= 0 && durationMs > 1) {
      item.durationMs = Math.round(durationMs)
    }
    slice.push(item)
  }
  if (slice.length === 0 && currentSong) {
    const solo = songToSyncTrack(currentSong)
    if (solo.durationMs <= 0 && durationMs > 1) {
      solo.durationMs = Math.round(durationMs)
    }
    slice.push(solo)
    return { tracks: slice, index: 0 }
  }
  const mappedIdx = currentIndex >= 0 ? Math.max(0, Math.min(slice.length - 1, currentIndex - windowStart)) : -1
  return { tracks: slice, index: mappedIdx }
}
