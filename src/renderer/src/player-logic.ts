import type { Track } from '../../shared/music'

export interface QueueEntry {
  key: number
  track: Track
}

export interface Queue {
  entries: QueueEntry[]
  index: number
  nextKey: number
  sourceEnd: number
}

export const emptyQueue: Queue = { entries: [], index: -1, nextKey: 1, sourceEnd: 0 }

export function replaceQueue(queue: Queue, tracks: Track[], index: number): Queue {
  if (!tracks[index]) return queue
  return {
    entries: tracks.map((track, position) => ({ key: queue.nextKey + position, track })),
    index,
    nextKey: queue.nextKey + tracks.length,
    sourceEnd: tracks.length,
  }
}

export function appendQueue(queue: Queue, track: Track): Queue {
  return {
    ...queue,
    entries: [...queue.entries, { key: queue.nextKey, track }],
    nextKey: queue.nextKey + 1,
  }
}

export function extendQueue(queue: Queue, tracks: Track[]): Queue {
  const newEntries = tracks.map((track, position) => ({ key: queue.nextKey + position, track }))
  return {
    entries: [...queue.entries.slice(0, queue.sourceEnd), ...newEntries, ...queue.entries.slice(queue.sourceEnd)],
    index: queue.index < queue.sourceEnd ? queue.index : queue.index + newEntries.length,
    nextKey: queue.nextKey + newEntries.length,
    sourceEnd: queue.sourceEnd + newEntries.length,
  }
}

export function removeUpcoming(queue: Queue, key: number): Queue {
  const index = queue.entries.findIndex(entry => entry.key === key)
  if (index < 0 || index <= queue.index) return queue
  return {
    ...queue,
    entries: [...queue.entries.slice(0, index), ...queue.entries.slice(index + 1)],
    sourceEnd: index < queue.sourceEnd ? queue.sourceEnd - 1 : queue.sourceEnd,
  }
}

export function moveQueue(queue: Queue, index: number): Queue {
  return queue.entries[index] ? { ...queue, index } : queue
}

export function createLatestRequest() {
  let generation = 0
  return {
    start() {
      const request = ++generation
      return () => request === generation
    },
    invalidate() {
      generation++
    },
  }
}

export interface LyricLine {
  timeMs: number
  text: string
}

export function parseLyrics(source: string): LyricLine[] {
  const offset = Number(source.match(/\[offset:\s*([+-]?\d+)\s*\]/i)?.[1] ?? 0)
  return source.split(/\r?\n/).flatMap(line => {
    const tags = [...line.matchAll(/\[(\d{1,3}):([0-5]\d)(?:[.:](\d{1,3}))?\]/g)]
    const lastTag = tags.at(-1)
    if (!lastTag) return []
    const text = line.slice((lastTag.index ?? 0) + lastTag[0].length).trim()
    if (!text) return []
    return tags.map(([, minutes, seconds, fraction]) => ({
      timeMs: Math.max(0, (Number(minutes) * 60 + Number(seconds)) * 1000 + Number((fraction ?? '').padEnd(3, '0')) + offset),
      text,
    }))
  }).sort((left, right) => left.timeMs - right.timeMs)
}

export function activeLyric(lines: LyricLine[], timeMs: number): number {
  let low = 0
  let high = lines.length
  while (low < high) {
    const middle = Math.floor((low + high) / 2)
    if (lines[middle].timeMs <= timeMs) low = middle + 1
    else high = middle
  }
  return low - 1
}
