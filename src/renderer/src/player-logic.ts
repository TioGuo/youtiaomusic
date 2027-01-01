import { orderQueueForAutoMix, type TrackMixFeature } from '../../shared/automix.ts'
import type { Track } from '../../shared/music'

export interface QueueEntry {
  key: number
  track: Track
  fromHistory?: boolean
}

export interface Queue {
  entries: QueueEntry[]
  index: number
  nextKey: number
  sourceEnd: number
}

export const emptyQueue: Queue = { entries: [], index: -1, nextKey: 1, sourceEnd: 0 }

export function recordPlay(recent: Track[], track: Track): Track[] {
  if (recent[0] === track) return recent
  return [track, ...recent.filter(item => item.id !== track.id)].slice(0, 100)
}

export function replayQueue(queue: Queue, track: Track): Queue {
  const existing = queue.entries.findIndex(entry => entry.track.id === track.id)
  if (existing >= 0) return moveQueue(queue, existing)

  // 跨歌单重听时插入当前曲目之后，保留原本的待播歌曲和尚未加载的分页。
  const index = queue.index + 1
  const entry = { key: queue.nextKey, track, fromHistory: true }
  return {
    entries: [...queue.entries.slice(0, index), entry, ...queue.entries.slice(index)],
    index,
    nextKey: queue.nextKey + 1,
    sourceEnd: index <= queue.sourceEnd ? queue.sourceEnd + 1 : queue.sourceEnd,
  }
}

export const playbackModes = {
  sequential: '列表顺序',
  loop: '列表循环',
  repeat: '单曲循环',
  shuffle: '随机播放',
} as const

export type PlaybackMode = keyof typeof playbackModes

export function effectivePlaybackMode(mode: PlaybackMode, heartbeat: boolean, fmActive = false): PlaybackMode {
  // 心动模式沿用服务端推荐序列循环播放，私人 FM 按流式顺序持续推进。
  if (fmActive) return 'sequential'
  return heartbeat ? 'loop' : mode
}

export function startTrackIndex(
  count: number,
  mode: PlaybackMode,
  random = Math.random,
  avoidIndex = -1,
): number {
  if (count <= 0) return -1
  if (mode !== 'shuffle' || count === 1) return 0
  if (avoidIndex >= 0 && avoidIndex < count) {
    const pick = Math.floor(random() * (count - 1))
    return pick >= avoidIndex ? pick + 1 : pick
  }
  return Math.floor(random() * count)
}

export function shuffleItems<Item>(items: readonly Item[], random = Math.random): Item[] {
  const result = [...items]
  for (let index = result.length - 1; index > 0; index--) {
    const other = Math.floor(random() * (index + 1))
    const current = result[index]
    result[index] = result[other]
    result[other] = current
  }
  return result
}

export const DEFAULT_FADE_SECONDS = 1.5
export const MIN_FADE_SECONDS = 0.5
export const MAX_FADE_SECONDS = 6

export function clampFadeSeconds(value: number): number {
  if (!Number.isFinite(value)) return DEFAULT_FADE_SECONDS
  const clamped = Math.max(MIN_FADE_SECONDS, Math.min(MAX_FADE_SECONDS, value))
  return Math.round(clamped * 2) / 2
}

export function easeFade(progress: number): number {
  const t = Math.max(0, Math.min(1, progress))
  return t * t * (3 - 2 * t)
}

export function endFadeFactor(remainingSeconds: number, fadeSeconds: number): number {
  if (fadeSeconds <= 0 || remainingSeconds >= fadeSeconds) return 1
  if (remainingSeconds <= 0) return 0
  return easeFade(remainingSeconds / fadeSeconds)
}

export function pauseFadeDurationMs(fadeSeconds: number): number {
  return Math.round(Math.min(0.35, Math.max(0.18, fadeSeconds * 0.25)) * 1000)
}

export function reconcileShuffle(queue: Queue, previous: number[], random = Math.random): number[] {
  // 使用队列项的稳定键，分页插入或删除歌曲后，已经确定的随机顺序依旧有效。
  const remaining = new Set(queue.entries.map(entry => entry.key))
  const order = previous.filter(key => remaining.delete(key))
  const current = queue.entries[queue.index]?.key
  if (!order.length && current !== undefined && remaining.delete(current)) order.push(current)
  const newKeys = [...remaining]
  for (let index = newKeys.length - 1; index > 0; index--) {
    const other = Math.floor(random() * (index + 1))
    const key = newKeys[index]
    newKeys[index] = newKeys[other]
    newKeys[other] = key
  }
  return [...order, ...newKeys]
}

export function queueOrder(queue: Queue, shuffle: number[] | null): number[] {
  if (!shuffle) return queue.entries.map((_, index) => index)
  const byKey = new Map(queue.entries.map((entry, index) => [entry.key, index]))
  return shuffle.flatMap(key => {
    const index = byKey.get(key)
    return index === undefined ? [] : [index]
  })
}

export function queueSections(order: number[], current: number) {
  const position = order.indexOf(current)
  return {
    earlier: order.slice(0, Math.max(0, position)),
    upcoming: order.slice(position + 1),
  }
}

export function adjacentTrack(queue: Queue, mode: PlaybackMode, order: number[], direction: -1 | 1, automatic = false): number {
  if (!order.length) return -1
  // 单曲循环只影响自然播完，手动切歌仍按列表前进。
  if (mode === 'repeat' && automatic) return queue.index
  const position = order.indexOf(queue.index)
  if (position < 0) return direction === 1 ? order[0] : -1
  if (!automatic && order.length === 1) return -1
  const next = position + direction
  if (mode === 'loop' || mode === 'shuffle') return order[(next + order.length) % order.length]
  return order[next] ?? -1
}

export function replaceQueue(queue: Queue, tracks: Track[], index: number): Queue {
  if (!tracks[index]) return queue
  return {
    entries: tracks.map((track, position) => ({ key: queue.nextKey + position, track })),
    index,
    nextKey: queue.nextKey + tracks.length,
    sourceEnd: tracks.length,
  }
}

export function appendQueue(queue: Queue, selection: Track | Track[]): Queue {
  const tracks = Array.isArray(selection) ? selection : [selection]
  return {
    ...queue,
    entries: [...queue.entries, ...tracks.map((track, index) => ({ key: queue.nextKey + index, track }))],
    nextKey: queue.nextKey + tracks.length,
  }
}

export function extendQueue(queue: Queue, tracks: Track[]): Queue {
  const newEntries = tracks.map((track, position) => ({ key: queue.nextKey + position, track }))
  // 歌单补载的曲目排在手动追加曲目之前，并跟随当前曲目修正索引。
  return {
    entries: [...queue.entries.slice(0, queue.sourceEnd), ...newEntries, ...queue.entries.slice(queue.sourceEnd)],
    index: queue.index < queue.sourceEnd ? queue.index : queue.index + newEntries.length,
    nextKey: queue.nextKey + newEntries.length,
    sourceEnd: queue.sourceEnd + newEntries.length,
  }
}

export function removeUpcoming(queue: Queue, key: number, order?: number[]): Queue {
  const index = queue.entries.findIndex(entry => entry.key === key)
  if (index < 0 || (order ? order.indexOf(index) <= order.indexOf(queue.index) : index <= queue.index)) return queue
  return {
    ...queue,
    entries: [...queue.entries.slice(0, index), ...queue.entries.slice(index + 1)],
    index: index < queue.index ? queue.index - 1 : queue.index,
    sourceEnd: index < queue.sourceEnd ? queue.sourceEnd - 1 : queue.sourceEnd,
  }
}

export function moveQueue(queue: Queue, index: number): Queue {
  return queue.entries[index] ? { ...queue, index } : queue
}

export function reorderUpcomingQueue(queue: Queue, orderedUpcoming: readonly number[]): Queue {
  if (queue.index < 0 || orderedUpcoming.length <= 1) return queue
  const seen = new Set<number>()
  const valid: number[] = []
  for (const idx of orderedUpcoming) {
    if (idx > queue.index && idx < queue.entries.length && !seen.has(idx)) {
      seen.add(idx)
      valid.push(idx)
    }
  }
  if (valid.length <= 1) return queue
  const head = queue.entries.slice(0, queue.index + 1)
  const rest = queue.entries.slice(queue.index + 1)
  const reordered = valid.map(idx => queue.entries[idx])
  for (let i = 0; i < rest.length; i++) {
    const originalIdx = queue.index + 1 + i
    if (!seen.has(originalIdx)) reordered.push(rest[i])
  }
  return { ...queue, entries: [...head, ...reordered] }
}

export function smartReorderUpcoming(
  queue: Queue,
  order: number[],
  featureOf: (trackId: string) => TrackMixFeature | undefined,
  preserveImmediateNext = false,
): { earlier: number[]; upcoming: number[]; knownCount: number; changed: boolean } {
  const { earlier, upcoming } = queueSections(order, queue.index)
  if (queue.index < 0 || upcoming.length < 2) {
    return { earlier, upcoming, knownCount: 0, changed: false }
  }
  const trackFeature = (idx: number) => featureOf(queue.entries[idx]?.track.id ?? '')
  const knownCount = upcoming.filter(idx => !!trackFeature(idx)).length
  if (knownCount < 2) {
    return { earlier, upcoming, knownCount, changed: false }
  }
  let nextUpcoming: number[]
  if (preserveImmediateNext) {
    const [pinned, ...rest] = upcoming
    if (rest.length < 2) return { earlier, upcoming, knownCount, changed: false }
    const anchor = trackFeature(pinned)
    const harmonizedRest = orderQueueForAutoMix(rest, anchor, trackFeature)
    nextUpcoming = [pinned, ...harmonizedRest]
  } else {
    const anchor = trackFeature(queue.index)
    nextUpcoming = orderQueueForAutoMix(upcoming, anchor, trackFeature)
  }
  const changed = nextUpcoming.some((idx, i) => idx !== upcoming[i])
  return { earlier, upcoming: nextUpcoming, knownCount, changed }
}

export function createLatestRequest() {
  // 协作式丢弃过期请求：上游响应可以晚到，但只能由当前请求更新播放器。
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

export interface LyricWord {
  text: string
  timing?: { startMs: number; endMs: number }
}

export interface LyricLine {
  timeMs: number
  text: string
  endMs?: number
  words?: LyricWord[]
  translation?: string
  romanization?: string
  isDuet?: boolean
  isBackground?: boolean
}

const lyricMetadataPrefix = /^(?:[-–—•·\s]*(?:作曲|作詞|作词|编曲|編曲|制作人|製作人|演唱|歌手|混音|母带|母帶|录音|錄音|监制|監製|填词|填詞|和声|和聲|风格|風格|bpm|key|速度|拍号|拍號|音名|调号|調號|调式|調式)\s*[:：])/i

export function isLyricMetadata(text: string): boolean {
  const value = text.replace(/\s+/g, ' ').trim()
  if (!value) return true
  if (lyricMetadataPrefix.test(value)) return true
  return /停止售卖|停止售賣|禁止使用|禁止转载|禁止轉載|仅供试听|僅供試聽/.test(value)
}

export function parseLyrics(source: string): LyricLine[] {
  const offset = Number(source.match(/\[offset:\s*([+-]?\d+)\s*\]/i)?.[1] ?? 0)
  return source.split(/\r?\n/).flatMap(line => {
    const tags = [...line.matchAll(/\[(\d{1,3}):([0-5]\d)(?:[.:](\d{1,3}))?\]/g)]
    const lastTag = tags.at(-1)
    if (!lastTag) return []
    const suffix = line.slice((lastTag.index ?? 0) + lastTag[0].length)
    if (/^\s*[-+]?\d+\]/.test(suffix)) return []
    const text = line.slice((lastTag.index ?? 0) + lastTag[0].length).trim()
    if (!text || isLyricMetadata(text)) return []
    return tags.map(([, minutes, seconds, fraction]) => ({
      timeMs: Math.max(0, (Number(minutes) * 60 + Number(seconds)) * 1000 + Number((fraction ?? '').padEnd(3, '0')) + offset),
      text,
    }))
  }).sort((left, right) => left.timeMs - right.timeMs)
}

export function alignLyricLines(lines: LyricLine[], extra: LyricLine[], matches = (_a: LyricLine, _b: LyricLine) => true) {
  const aligned = new Map<number, LyricLine>()
  let candidate = 0
  lines.forEach((line, index) => {
    // 时间戳可能有轻微偏差。每条附加歌词只分配给最接近的原文行。
    while (candidate < extra.length) {
      const value = extra[candidate]
      const distance = Math.abs(value.timeMs - line.timeMs)
      const next = lines[index + 1]
      if (value.timeMs > line.timeMs + 650
        || (next && matches(next, value) && Math.abs(value.timeMs - next.timeMs) < distance)) break
      const following = extra[candidate + 1]
      candidate++
      if (distance > 650 || !matches(line, value)) continue
      if (following && Math.abs(following.timeMs - line.timeMs) < distance && matches(line, following)) continue
      aligned.set(index, value)
      break
    }
  })
  return aligned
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

export function activeLyricRows(lines: LyricLine[], timeMs: number): [number, number] {
  const primary = activeLyric(lines, timeMs)
  const line = lines[primary]
  if (!line) return [primary, -1]
  // 两个声部或背景人声重叠时，上一声部仍按照自己的时间轴继续高亮。
  const harmony = lines.findLastIndex((entry, index) => index < primary
    && (entry.isBackground !== line.isBackground || (line.isDuet !== undefined && entry.isDuet !== line.isDuet))
    && !!entry.words && (entry.endMs ?? 0) > timeMs)
  return [primary, harmony]
}

export function lyricWordProgress(timeMs: number, startMs: number, endMs: number) {
  return Math.max(0, Math.min(1, (timeMs - startMs) / (endMs - startMs)))
}
