import type { Track } from '../shared/music'
import { day, type DiskCache } from './disk-cache.ts'

const repository = 'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/'
const api = 'https://api.amll.dev/v1/lyrics/'
const lyricLimit = 1024 * 1024
const indexLimit = 12 * 1024 * 1024
type Lookup = (ids: string[]) => Promise<Track[]>

async function readDocument(url: string, limit = lyricLimit, timeout = 6000): Promise<string | null> {
  const response = await fetch(url, { redirect: 'error', signal: AbortSignal.timeout(timeout) })
  if (!response.ok || !response.body) {
    await response.body?.cancel()
    if (response.status === 404) return null
    throw new Error('暂时无法连接 AMLL 歌词库。')
  }
  const reader = response.body.getReader()
  const decoder = new TextDecoder()
  let size = 0
  let text = ''
  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) return text + decoder.decode()
      size += value.byteLength
      if (size > limit) throw new Error('AMLL 数据过大。')
      text += decoder.decode(value, { stream: true })
    }
  } finally {
    await reader.cancel().catch(() => {})
  }
}

function matchKey(text: string) {
  return text.normalize('NFKD').toLowerCase().replace(/[^\p{L}\p{N}]/gu, '')
}

// 合作艺人有时写在歌名里。保留 Live、Remix 等决定版本的字样。
function titleOf(text: string) {
  return text.normalize('NFKC').replace(/\s*(?:[(\[]\s*|\s+)(?:feat(?:uring)?|ft)\.?\s+[^)\]]+[)\]]?\s*$/i, '').trim()
}

function sameArtists(expected: string[], candidate: string[]) {
  const names = (artists: string[]) => new Set(artists.flatMap(name =>
    name.split(/\s*(?:、|;|；|／|\/|\s+(?:feat\.?|ft\.?|&)\s+)\s*/i).map(matchKey).filter(Boolean)))
  const input = names(expected)
  const other = names(candidate)
  const minimum = Math.min(2, input.size, other.size)
  return minimum > 0 && [...input].filter(name => other.has(name)).length >= minimum
}

function strings(value: unknown): string[] {
  return Array.isArray(value) ? value.filter(entry => typeof entry === 'string') : []
}

interface Entry {
  filename: string
  titles: string[]
  artists: string[]
  albums: string[]
  ids: string[]
}

function entryOf(raw: Record<string, unknown>): Entry | undefined {
  const filename = raw.filename
  // 多人合作投稿的文件名里允许出现逗号，拒绝路径和任意 URL。
  if (typeof filename !== 'string' || !/^[\w,-]{1,180}\.ttml$/.test(filename)) return
  return {
    filename, titles: strings(raw.musicNames).map(name => matchKey(titleOf(name))).filter(Boolean),
    artists: strings(raw.artistNames), albums: strings(raw.albumNames).map(matchKey),
    ids: Array.isArray(raw.ncmMusicIds) ? raw.ncmMusicIds.map(String).filter(id => /^[1-9]\d{0,19}$/.test(id)) : [],
  }
}

export function parseIndex(text: string) {
  const byId = new Map<string, Entry>()
  const byTitle = new Map<string, Entry[]>()
  for (const line of text.split('\n')) {
    if (!line.trim()) continue
    const raw = JSON.parse(line)
    const meta = Object.fromEntries(raw.metadata)
    const entry = entryOf({
      filename: raw.rawLyricFile, musicNames: meta.musicName, artistNames: meta.artists,
      albumNames: meta.album, ncmMusicIds: meta.ncmMusicId,
    })
    if (!entry) continue
    for (const id of entry.ids) {
      if ((byId.get(id)?.filename ?? '') < entry.filename) byId.set(id, entry)
    }
    for (const title of new Set(entry.titles)) {
      const list = byTitle.get(title) ?? []
      list.push(entry)
      byTitle.set(title, list)
    }
  }
  if (!byTitle.size) throw new Error('空的 AMLL 索引')
  return { byId, byTitle }
}

type Index = ReturnType<typeof parseIndex>

export class CommunityIndex {
  current?: Index
  private refreshAt = 0
  private pending?: Promise<void>

  refresh(cache: DiskCache): Promise<void> {
    if (this.pending || Date.now() < this.refreshAt) return this.pending ?? Promise.resolve()
    this.pending = this.update(cache).then(
      () => { this.refreshAt = Date.now() + day / 2 },
      () => { this.refreshAt = Date.now() + 10 * 60_000 },
    ).finally(() => { this.pending = undefined })
    return this.pending
  }

  private async update(cache: DiskCache) {
    // 启动先读旧索引，联网更新不阻塞首屏和歌词直查。
    const key = 'amll-index-v1'
    const fresh = await cache.read(key, day / 2, indexLimit)
    const local = fresh ?? (!this.current && await cache.read(key, 30 * day, indexLimit))
    if (local) {
      try {
        this.current = parseIndex(local.toString())
        if (fresh) return
      } catch { /* 损坏时重新下载。 */ }
    }
    const text = await readDocument(repository + 'metadata/raw-lyrics-index.jsonl', indexLimit, 30_000)
    if (!text) throw new Error('AMLL 索引不可用')
    this.current = parseIndex(text)
    await cache.write(key, text)
  }
}

async function choose(entries: Entry[], track: Track, lookup: Lookup): Promise<string | undefined> {
  const direct = entries.find(entry => entry.ids.includes(track.id))
  if (direct) return direct.filename
  const title = matchKey(titleOf(track.title))
  const album = matchKey(track.album)
  const artists = track.artists.map(artist => artist.name)
  const sameAlbum = (entry: Entry) => !!album && entry.albums.includes(album)
  const matches = entries.filter(entry => entry.titles.includes(title) && sameArtists(artists, entry.artists))
    .sort((a, b) => Number(sameAlbum(b)) - Number(sameAlbum(a)) || b.filename.localeCompare(a.filename))
  const aliases = [...new Set(matches.flatMap(entry => entry.ids))].slice(0, 64)
  // 同名翻唱、现场版和剪辑版不能只凭歌名选中。
  const related = track.durationMs && aliases.length ? await lookup(aliases) : []
  const verified = new Set(related.filter(candidate => candidate.durationMs > 0
    && Math.abs(candidate.durationMs - track.durationMs) <= 1000 && matchKey(titleOf(candidate.title)) === title
    && sameArtists(artists, candidate.artists.map(artist => artist.name))).map(candidate => candidate.id))
  const verifiedMatch = matches.find(entry => entry.ids.some(alias => verified.has(alias)))
  if (verifiedMatch) return verifiedMatch.filename
  const unlinked = matches.filter(entry => !entry.ids.length)
  const same = unlinked.filter(sameAlbum)
  const candidates = same.length ? same : unlinked
  return candidates.length === 1 ? candidates[0].filename : undefined
}

export function isTimedText(xml: unknown): xml is string {
  return typeof xml === 'string' && !/<!DOCTYPE/i.test(xml) && /<(?:\w+:)?tt[\s>]/.test(xml)
    && /<(?:\w+:)?p\s[^>]*\bbegin\s*=/.test(xml) && /<\/(?:\w+:)?tt>\s*$/.test(xml)
}

async function getFromApi(key: 'filename' | 'ncmMusicId', value: string) {
  const text = await readDocument(api + 'get?' + new URLSearchParams({ [key]: value }), 2 * lyricLimit, 14000)
  if (!text) return null
  const xml = JSON.parse(text)?.data?.lyrics
  if (!isTimedText(xml)) throw new Error('AMLL 数据无效')
  return xml
}

async function byFilename(filename: string) {
  const xml = await readDocument(repository + 'raw-lyrics/' + filename).catch(() => null)
  return isTimedText(xml) ? xml : getFromApi('filename', filename)
}

async function search(track: Track, lookup: Lookup) {
  const name = titleOf(track.title)
  const title = matchKey(name)
  if (!title || !track.artists.length) return null
  const entries: Entry[] = []
  for (let page = 1; page <= 3; page++) {
    const query = new URLSearchParams({ musicName: name, pageSize: '100', page: String(page) })
    const text = await readDocument(api + 'search?' + query, lyricLimit, 14000)
    if (text === null) break
    const data = JSON.parse(text)?.data
    if (!Array.isArray(data?.items)) throw new Error('AMLL 搜索返回了无效的结果。')
    for (const item of data.items) {
      const entry = item && entryOf(item)
      if (entry) entries.push(entry)
    }
    if (!(data.pagination?.hasMore ?? data.pageInfo?.hasMore ?? data.hasMore) || !data.items.length) break
  }
  const online = await choose(entries, track, lookup)
  return online ? byFilename(online) : null
}

export async function fetchCommunityLyrics(id: string, lookup: Lookup, index?: CommunityIndex, hint?: Track): Promise<string | null> {
  const known = index?.current?.byId.get(id)
  // 已有同名索引时提前校验其他发行版，避免串行等待 GitHub 404 和网易云详情。
  const local = !known && hint && index?.current?.byTitle.get(matchKey(titleOf(hint.title)))
  const candidate = local && hint ? choose(local, hint, lookup).catch(() => undefined) : undefined
  const direct = readDocument(repository + 'ncm-lyrics/' + id + '.ttml', lyricLimit, 4500)
  let failed = false
  const xml = await direct.catch(() => { failed = true; return null })
  if (isTimedText(xml)) return xml
  const filename = known?.filename ?? await candidate
  if (filename) {
    const fallback = await byFilename(filename).catch(() => { failed = true; return null })
    if (fallback) return fallback
  }
  const byName = async () => {
    const track = hint ?? (await lookup([id]))[0]
    if (!track?.title.trim()) return null
    const entries = index?.current?.byTitle.get(matchKey(titleOf(track.title)))
    if (entries && entries !== local) {
      const file = await choose(entries, track, lookup)
      if (file && file !== filename) {
        const result = await byFilename(file)
        if (result) return result
      }
    }
    return search(track, lookup)
  }
  if (!failed && xml === null) return byName()
  // GitHub 超时或返回异常内容时，仍并行尝试官方 ID 接口和歌名检索。
  const usable = async (result: Promise<string | null>) => {
    const text = await result
    if (!text) throw new Error('未命中')
    return text
  }
  return Promise.any([usable(getFromApi('ncmMusicId', id)), usable(byName())])
}
