import { http } from '@kit.NetworkKit'

export interface Artist {
  id?: number
  name: string
}

export interface Album {
  name: string
  picUrl: string
}

export interface Song {
  id: number
  name: string
  ar: Artist[]
  al: Album
  dt: number
}

export interface PlaylistSummary {
  id: number
  name: string
  cover: string
  subtitle: string
  playCount: number
}

export interface PlaylistDetail {
  id: number
  name: string
  cover: string
  description: string
  tracks: Song[]
}

export interface LyricLine {
  timeMs: number
  text: string
  translation: string
}

export interface ParsedLyrics {
  lines: LyricLine[]
  plain: string
  synced: boolean
}

export interface BrowseCategory {
  title: string
  subtitle: string
  query: string
  startColor: string
  endColor: string
}

export const BROWSE_CATEGORIES: BrowseCategory[] = [
  { title: '华语流行', subtitle: '热门金曲与新声', query: '华语流行', startColor: '#A93A5C', endColor: '#561E36' },
  { title: '欧美热单', subtitle: '节奏与旋律精选', query: '欧美流行', startColor: '#2B5B84', endColor: '#172F4B' },
  { title: '深夜民谣', subtitle: '木吉他与故事感', query: '民谣', startColor: '#6C4B3B', endColor: '#35221B' },
  { title: '电子律动', subtitle: 'Synthwave & House', query: '电子', startColor: '#4E3A8E', endColor: '#231A4A' },
  { title: '日韩精选', subtitle: 'J-Pop / K-Pop', query: '日语', startColor: '#9C4B38', endColor: '#4C211A' },
  { title: '说唱节奏', subtitle: '中文与海外 Hip-Hop', query: '说唱', startColor: '#7B5A23', endColor: '#3B2A10' },
  { title: '轻音乐', subtitle: '专注与放松时刻', query: '纯音乐', startColor: '#246B62', endColor: '#123834' },
  { title: '影视原声', subtitle: '经典电影与动漫', query: 'OST', startColor: '#6F346B', endColor: '#331736' }
]

interface RawTrack {
  id?: number
  name?: string
  ar?: Artist[]
  artists?: Artist[]
  al?: Album
  album?: Album
  dt?: number
  duration?: number
}

interface SearchContainer {
  songs?: RawTrack[]
}

interface SearchResult {
  result?: SearchContainer
}

interface AudioSource {
  url?: string
}

interface StreamResult {
  data?: AudioSource[]
}

interface LyricBlock {
  lyric?: string
}

interface LyricResult {
  lrc?: LyricBlock
  tlyric?: LyricBlock
}

interface RawPersonalizedPlaylist {
  id?: number
  name?: string
  picUrl?: string
  copywriter?: string
  playCount?: number
}

interface PersonalizedPlaylistResult {
  result?: RawPersonalizedPlaylist[]
}

interface RawChartItem {
  id?: number
  name?: string
  coverImgUrl?: string
  updateFrequency?: string
  playCount?: number
}

interface TopListResult {
  list?: RawChartItem[]
}

interface RawNewSongItem {
  id?: number
  name?: string
  picUrl?: string
  song?: RawTrack
}

interface NewSongResult {
  result?: RawNewSongItem[]
}

interface RawPlaylistBody {
  id?: number
  name?: string
  coverImgUrl?: string
  description?: string
  tracks?: RawTrack[]
}

interface PlaylistDetailV6Result {
  playlist?: RawPlaylistBody
  result?: RawPlaylistBody
}

interface TimedEntry {
  timeMs: number
  text: string
}

async function request(path: string): Promise<string> {
  const task = http.createHttp()
  try {
    const response = await task.request('https://music.163.com/api/' + path, {
      header: {
        'Referer': 'https://music.163.com/',
        'User-Agent': 'Mozilla/5.0 (Linux; HarmonyOS) AppleWebKit/537.36'
      },
      connectTimeout: 8000,
      readTimeout: 12000,
      expectDataType: http.HttpDataType.STRING
    })
    if (response.responseCode !== 200) {
      throw new Error('网络请求失败')
    }
    return response.result as string
  } finally {
    task.destroy()
  }
}

export function mediaUrl(raw: string, size: number = 0): string {
  if (!raw) return ''
  if (!/^https?:\/\/([a-z0-9-]+\.)*music\.126\.net\//i.test(raw) &&
    !/^https?:\/\/([a-z0-9-]+\.)*music\.163\.com\//i.test(raw)) {
    return ''
  }
  const secure = raw.replace(/^http:/i, 'https:')
  if (size > 0 && /^https:\/\/([a-z0-9-]+\.)*music\.126\.net\//i.test(secure)) {
    const base = secure.split('?')[0]
    return `${base}?param=${size}y${size}`
  }
  return secure
}

export function artistText(song: Song): string {
  if (!song.ar || song.ar.length === 0) return '未知艺人'
  const names: string[] = []
  for (let i = 0; i < song.ar.length; i++) {
    const name = song.ar[i].name
    if (name) names.push(name)
  }
  return names.length > 0 ? names.join(' / ') : '未知艺人'
}

export function formatTime(ms: number): string {
  const safeMs = Number.isFinite(ms) && ms > 0 ? ms : 0
  const totalSeconds = Math.floor(safeMs / 1000)
  const minutes = Math.floor(totalSeconds / 60)
  const seconds = totalSeconds % 60
  const minText = minutes < 10 ? '0' + minutes : String(minutes)
  const secText = seconds < 10 ? '0' + seconds : String(seconds)
  return `${minText}:${secText}`
}

export function formatPlayCount(count: number): string {
  if (!Number.isFinite(count) || count <= 0) return ''
  if (count >= 100000000) {
    return (count / 100000000).toFixed(1) + '亿'
  }
  if (count >= 10000) {
    return Math.round(count / 10000) + '万'
  }
  return String(Math.floor(count))
}

function normalizeTrack(raw: RawTrack, fallbackCover: string = ''): Song | null {
  const id = raw.id ?? 0
  if (id <= 0) return null
  const artists = raw.ar ?? raw.artists ?? []
  const albumRaw = raw.al ?? raw.album
  const album: Album = {
    name: albumRaw?.name ?? '',
    picUrl: albumRaw?.picUrl ?? fallbackCover
  }
  return {
    id: id,
    name: raw.name ?? '未知歌曲',
    ar: artists,
    al: album,
    dt: raw.dt ?? raw.duration ?? 0
  }
}

export async function searchSongs(query: string): Promise<Song[]> {
  const response = JSON.parse(await request('cloudsearch/pc?type=1&limit=30&s=' + encodeURIComponent(query))) as SearchResult
  const rawList = response.result?.songs ?? []
  const songs: Song[] = []
  for (let i = 0; i < rawList.length; i++) {
    const normalized = normalizeTrack(rawList[i])
    if (normalized) songs.push(normalized)
  }
  return songs
}

export async function fetchRecommendedPlaylists(limit: number = 12): Promise<PlaylistSummary[]> {
  const response = JSON.parse(await request('personalized/playlist?limit=' + limit)) as PersonalizedPlaylistResult
  const rawList = response.result ?? []
  const playlists: PlaylistSummary[] = []
  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i]
    if (!item.id || !item.name) continue
    playlists.push({
      id: item.id,
      name: item.name,
      cover: mediaUrl(item.picUrl ?? '', 360),
      subtitle: item.copywriter ? item.copywriter : formatPlayCount(item.playCount ?? 0) + ' 次播放',
      playCount: item.playCount ?? 0
    })
  }
  return playlists
}

export async function fetchTopCharts(limit: number = 8): Promise<PlaylistSummary[]> {
  const response = JSON.parse(await request('toplist')) as TopListResult
  const rawList = response.list ?? []
  const charts: PlaylistSummary[] = []
  for (let i = 0; i < rawList.length && charts.length < limit; i++) {
    const item = rawList[i]
    if (!item.id || !item.name) continue
    charts.push({
      id: item.id,
      name: item.name,
      cover: mediaUrl(item.coverImgUrl ?? '', 360),
      subtitle: item.updateFrequency ?? '官方榜单',
      playCount: item.playCount ?? 0
    })
  }
  return charts
}

export async function fetchNewSongs(limit: number = 12): Promise<Song[]> {
  const response = JSON.parse(await request('personalized/newsong?limit=' + limit)) as NewSongResult
  const rawList = response.result ?? []
  const songs: Song[] = []
  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i]
    if (!item.song) continue
    const normalized = normalizeTrack(item.song, item.picUrl ?? '')
    if (normalized) songs.push(normalized)
  }
  return songs
}

export async function fetchPlaylistDetail(id: number): Promise<PlaylistDetail> {
  let body: RawPlaylistBody | undefined = undefined
  try {
    const v6 = JSON.parse(await request('v6/playlist/detail?id=' + id)) as PlaylistDetailV6Result
    body = v6.playlist
  } catch {
    body = undefined
  }
  if (!body || !body.tracks || body.tracks.length === 0) {
    const fallback = JSON.parse(await request('playlist/detail?id=' + id)) as PlaylistDetailV6Result
    body = fallback.result ?? fallback.playlist ?? body
  }
  const rawTracks = body?.tracks ?? []
  const tracks: Song[] = []
  for (let i = 0; i < rawTracks.length; i++) {
    const normalized = normalizeTrack(rawTracks[i])
    if (normalized) tracks.push(normalized)
  }
  return {
    id: body?.id ?? id,
    name: body?.name ?? '精选歌单',
    cover: mediaUrl(body?.coverImgUrl ?? '', 500),
    description: (body?.description ?? '').replace(/\s+/g, ' ').trim(),
    tracks: tracks
  }
}

export async function songUrl(id: number): Promise<string> {
  const high = JSON.parse(await request('song/enhance/player/url?br=320000&ids=%5B' + id + '%5D')) as StreamResult
  const highUrl = mediaUrl(high.data?.[0]?.url ?? '')
  if (highUrl) return highUrl
  const standard = JSON.parse(await request('song/enhance/player/url?br=128000&ids=%5B' + id + '%5D')) as StreamResult
  return mediaUrl(standard.data?.[0]?.url ?? '')
}

function parseTimedLrc(raw: string): TimedEntry[] {
  const entries: TimedEntry[] = []
  const rows = raw.split(/\r?\n/)
  const tagPattern = /\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]/g
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i].trim()
    if (!row) continue
    const times: number[] = []
    let match: RegExpExecArray | null = tagPattern.exec(row)
    while (match !== null) {
      const minutes = parseInt(match[1], 10)
      const seconds = parseInt(match[2], 10)
      const fracRaw = match[3] ?? '0'
      const millis = fracRaw.length === 1
        ? parseInt(fracRaw, 10) * 100
        : fracRaw.length === 2
          ? parseInt(fracRaw, 10) * 10
          : parseInt(fracRaw.slice(0, 3), 10)
      times.push(minutes * 60000 + seconds * 1000 + millis)
      match = tagPattern.exec(row)
    }
    tagPattern.lastIndex = 0
    if (times.length === 0) continue
    const text = row.replace(/\[[^\]]*\]/g, '').trim()
    if (!text) continue
    for (let t = 0; t < times.length; t++) {
      entries.push({ timeMs: times[t], text: text })
    }
  }
  entries.sort((a: TimedEntry, b: TimedEntry) => a.timeMs - b.timeMs)
  return entries
}

export async function fetchLyrics(id: number): Promise<ParsedLyrics> {
  const result = JSON.parse(await request('song/lyric?lv=-1&tv=-1&id=' + id)) as LyricResult
  const rawMain = result.lrc?.lyric ?? ''
  const rawTrans = result.tlyric?.lyric ?? ''
  const mainEntries = parseTimedLrc(rawMain)
  const transEntries = parseTimedLrc(rawTrans)

  if (mainEntries.length > 0) {
    const lines: LyricLine[] = []
    let transCursor = 0
    for (let i = 0; i < mainEntries.length; i++) {
      const item = mainEntries[i]
      let matchedTrans = ''
      while (transCursor < transEntries.length && transEntries[transCursor].timeMs < item.timeMs - 160) {
        transCursor++
      }
      if (transCursor < transEntries.length && Math.abs(transEntries[transCursor].timeMs - item.timeMs) <= 160) {
        matchedTrans = transEntries[transCursor].text
        transCursor++
      }
      lines.push({
        timeMs: item.timeMs,
        text: item.text,
        translation: matchedTrans
      })
    }
    return {
      lines: lines,
      plain: '',
      synced: true
    }
  }

  const plain = rawMain.replace(/\[[^\]]*\]/g, '').trim()
  return {
    lines: [],
    plain: plain || '暂无歌词',
    synced: false
  }
}

export function activeLyricIndex(lines: LyricLine[], elapsedMs: number): number {
  if (lines.length === 0) return -1
  let low = 0
  let high = lines.length - 1
  let result = -1
  while (low <= high) {
    const mid = Math.floor((low + high) / 2)
    if (lines[mid].timeMs <= elapsedMs + 180) {
      result = mid
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  return result
}
