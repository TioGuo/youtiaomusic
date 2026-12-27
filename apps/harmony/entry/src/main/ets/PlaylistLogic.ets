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

export interface TrackMixFeature {
  bpm: number
  camelotNumber: number
  camelotMode: 'A' | 'B'
}

export interface SmartReorderResult {
  tracks: Song[]
  knownCount: number
  changed: boolean
}

interface IndexedFeatureSong {
  song: Song
  feature: TrackMixFeature
}

export function parseCamelotLabel(label: string): TrackMixFeature | null {
  const clean = label.trim().toUpperCase()
  const match = clean.match(/^(\d{1,2})([AB])$/)
  if (!match) return null
  const num = Number(match[1])
  if (!Number.isInteger(num) || num < 1 || num > 12) return null
  return { bpm: 0, camelotNumber: num, camelotMode: match[2] === 'A' ? 'A' : 'B' }
}

export function foldTempoRatio(outInterval: number, inInterval: number): number {
  let ratio = outInterval / inInterval
  while (ratio > 1.4142) ratio /= 2
  while (ratio < 0.7071) ratio *= 2
  return ratio
}

export function camelotDistance(a: TrackMixFeature, b: TrackMixFeature): number {
  if (a.camelotNumber < 1 || b.camelotNumber < 1) return 2
  const diff = Math.abs(a.camelotNumber - b.camelotNumber)
  const wheel = Math.min(diff, 12 - diff)
  if (a.camelotMode === b.camelotMode) return wheel
  return wheel === 0 ? 1 : wheel + 1
}

export function mixCompatibilityScore(a: TrackMixFeature, b: TrackMixFeature): number {
  if (a.bpm <= 0 || b.bpm <= 0) return 0
  const ratio = foldTempoRatio(60 / a.bpm, 60 / b.bpm)
  const speedDiff = Math.abs(ratio - 1)
  const tempoScore = speedDiff <= 0.08
    ? 70 - (speedDiff / 0.08) * 18
    : speedDiff <= 0.25
      ? 45 - ((speedDiff - 0.08) / 0.17) * 28
      : Math.max(0, 15 - (speedDiff - 0.25) * 40)
  const keyDist = camelotDistance(a, b)
  const keyScore = keyDist === 0 ? 30 : keyDist === 1 ? 26 : keyDist === 2 ? 15 : Math.max(0, 10 - keyDist * 2)
  return tempoScore + keyScore
}

export function smartReorderHarmonyQueue(
  queue: Song[],
  currentIndex: number,
  features: Record<string, TrackMixFeature>,
  preserveImmediateNext: boolean = false
): SmartReorderResult {
  if (currentIndex < 0 || currentIndex >= queue.length) {
    return { tracks: queue, knownCount: 0, changed: false }
  }
  const upcomingStart = currentIndex + 1
  const upcoming = queue.slice(upcomingStart)
  if (upcoming.length < 2) {
    return { tracks: queue, knownCount: 0, changed: false }
  }
  let knownCount = 0
  for (let i = 0; i < upcoming.length; i++) {
    const feat = features[String(upcoming[i].id)]
    if (feat && feat.bpm > 0) knownCount++
  }
  if (knownCount < 2) {
    return { tracks: queue, knownCount: knownCount, changed: false }
  }

  let prefixEnd = upcomingStart
  let anchorSong = queue[currentIndex]
  let candidates = upcoming
  if (preserveImmediateNext) {
    if (upcoming.length < 3) {
      return { tracks: queue, knownCount: knownCount, changed: false }
    }
    prefixEnd = upcomingStart + 1
    anchorSong = upcoming[0]
    candidates = upcoming.slice(1)
  }

  const known: IndexedFeatureSong[] = []
  const unknown: Song[] = []
  for (let i = 0; i < candidates.length; i++) {
    const song = candidates[i]
    const feat = features[String(song.id)]
    if (feat && feat.bpm > 0) known.push({ song: song, feature: feat })
    else unknown.push(song)
  }
  if (known.length <= 1) {
    return { tracks: queue, knownCount: knownCount, changed: false }
  }

  const ordered: Song[] = []
  const pool: IndexedFeatureSong[] = known.slice()
  let anchor: TrackMixFeature | undefined = features[String(anchorSong.id)]
  if (!anchor || anchor.bpm <= 0) {
    const first = pool.shift()!
    ordered.push(first.song)
    anchor = first.feature
  }
  while (pool.length > 0) {
    let bestIdx = 0
    let bestScore = -1
    for (let i = 0; i < pool.length; i++) {
      const score = mixCompatibilityScore(anchor, pool[i].feature)
      if (score > bestScore) {
        bestScore = score
        bestIdx = i
      }
    }
    const picked = pool.splice(bestIdx, 1)[0]
    ordered.push(picked.song)
    anchor = picked.feature
  }

  const nextTail: Song[] = ordered.concat(unknown)
  let changed = false
  for (let i = 0; i < nextTail.length; i++) {
    if (nextTail[i].id !== candidates[i].id) {
      changed = true
      break
    }
  }
  if (!changed) {
    return { tracks: queue, knownCount: knownCount, changed: false }
  }
  const nextTracks = queue.slice(0, prefixEnd).concat(nextTail)
  return { tracks: nextTracks, knownCount: knownCount, changed: true }
}
