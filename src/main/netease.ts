import { createRequire } from 'node:module'
import { audioQualities, type Account, type AlbumSummary, type Artist, type AudioQuality, type Playlist, type SongComment, type Stream, type Track } from '../shared/music'
import { isExplicitMark } from '../shared/explicit'

// Keep the package external. Its main entry loads endpoint modules from disk.
const require = createRequire(__filename)
const provider: Record<string, (input: Record<string, unknown>) => Promise<unknown>> =
  require('@mf-creations/neteasecloudmusicapi')

type Data = Record<string, unknown>

export function record(value: unknown): Data {
  return typeof value === 'object' && value !== null ? value as Data : {}
}

export function list(value: unknown): unknown[] {
  return Array.isArray(value) ? value : []
}

export function string(value: unknown): string {
  return typeof value === 'string' ? value : ''
}

export function number(value: unknown): number {
  return typeof value === 'number' && Number.isFinite(value) ? value : 0
}

export function upstreamId(value: unknown): string {
  if (typeof value === 'number' && Number.isSafeInteger(value) && value > 0) return String(value)
  return typeof value === 'string' && /^[1-9]\d{0,19}$/.test(value) ? value : ''
}

export function neteaseMedia(value: unknown): string | null {
  try {
    const url = new URL(string(value))
    const allowedHost = ['music.126.net', 'music.163.com'].some(
      host => url.hostname === host || url.hostname.endsWith('.' + host),
    ) || url.hostname.endsWith('.126.net') || url.hostname.endsWith('.163.com')
    if (!allowedHost || !['http:', 'https:'].includes(url.protocol) || url.username || url.password || url.port) {
      return null
    }
    url.protocol = 'https:'
    return url.href
  } catch {
    return null
  }
}

export async function callNetease(endpoint: string, params: Data = {}, cookie?: string): Promise<Data> {
  const invoke = provider[endpoint]
  if (!invoke) throw new Error('音乐接口暂不可用。')

  let timer: ReturnType<typeof setTimeout> | undefined
  try {
    const timeout = new Promise<never>((_, reject) => {
      timer = setTimeout(() => reject(new Error('upstream timeout')), 12_000)
    })
    return record(await Promise.race([invoke({ ...params, ...(cookie ? { cookie } : {}) }), timeout]))
  } catch (error) {
    // Some endpoints reject with a normal upstream status, including expired sessions.
    const response = record(error)
    if (response.body && typeof response.status === 'number') return response
    throw new Error('无法连接网易云，请检查网络后重试。')
  } finally {
    clearTimeout(timer)
  }
}

export function bodyOf(response: Data, message = '网易云暂时无法处理请求，请稍后重试。'): Data {
  const body = record(response.body)
  if (response.status !== 200 || (body.code !== undefined && body.code !== 200)) throw new Error(message)
  return body
}

export function commentsOf(input: unknown): SongComment[] {
  const items = new Map<string, SongComment>()
  for (const entry of list(input)) {
    const row = record(entry)
    const id = upstreamId(row.commentId)
    const text = string(row.content).trim()
    if (!id || !text) continue
    const user = record(row.user)
    const parent = record(list(row.beReplied)[0])
    const quote = string(parent.content).trim()
    items.set(id, {
      id, text, author: string(user.nickname) || '网易云用户',
      avatar: neteaseMedia(user.avatarUrl),
      time: number(row.time),
      liked: row.liked === true,
      likes: Math.max(0, number(row.likedCount)),
      quote: quote ? { author: string(record(parent.user).nickname) || '网易云用户', text: quote } : null,
    })
  }
  return [...items.values()]
}

export function trackOf(value: unknown): Track | null {
  const track = record(value)
  const id = upstreamId(track.id)
  if (!id) return null
  const album = record(track.al ?? track.album)
  const artists = list(track.ar ?? track.artists).map(record)
  return {
    id,
    title: string(track.name) || '未知歌曲',
    artists: artists.map(artist => ({ id: upstreamId(artist.id) || null, name: string(artist.name) })).filter(artist => artist.name),
    album: string(album.name),
    albumId: upstreamId(album.id) || null,
    cover: neteaseMedia(album.picUrl),
    durationMs: Math.max(0, number(track.dt ?? track.duration)),
    explicit: isExplicitMark(track.mark),
  }
}

export function albumOf(value: unknown): AlbumSummary | null {
  const album = record(value)
  const id = upstreamId(album.id)
  if (!id) return null
  const primaryArtist = record(album.artist)
  const fallbackArtist = record(list(album.artists)[0])
  const artistName = string(primaryArtist.name) || string(fallbackArtist.name)
  const artistId = upstreamId(primaryArtist.id) || upstreamId(fallbackArtist.id) || null
  return {
    id,
    name: string(album.name) || '未知专辑',
    cover: neteaseMedia(album.picUrl ?? album.blurPicUrl),
    artist: artistName ? { id: artistId, name: artistName } : null,
    publishTime: Math.max(0, number(album.publishTime)),
    size: Math.max(0, number(album.size)),
    subType: string(album.subType) || string(album.type),
  }
}

export function artistOf(value: unknown): Artist | null {
  const artist = record(value)
  const id = upstreamId(artist.id)
  if (!id) return null
  return {
    id,
    name: string(artist.name) || '未知艺人',
    cover: neteaseMedia(artist.picUrl) ?? neteaseMedia(artist.img1v1Url),
    description: string(artist.briefDesc),
  }
}

export function playlistOf(value: unknown, accountId?: string, inLibrary = false): Playlist | null {
  const playlist = record(value)
  const id = upstreamId(playlist.id)
  if (!id) return null
  const trackCount = playlist.trackCount ?? playlist.trackNumber
  const ownerId = upstreamId(record(playlist.creator).userId) || upstreamId(playlist.userId)
  return {
    id,
    title: string(playlist.name) || '未命名歌单',
    description: string(playlist.description ?? playlist.copywriter),
    cover: neteaseMedia(playlist.coverImgUrl ?? playlist.picUrl),
    trackCount: typeof trackCount === 'number' && Number.isSafeInteger(trackCount) && trackCount >= 0 ? trackCount : null,
    group: accountId
      ? ownerId === accountId
        ? playlist.specialType === 5 ? 'liked' : 'created'
        : inLibrary || playlist.subscribed === true ? 'saved' : null
      : null,
  }
}

export function accountOf(value: unknown): Account | null {
  const response = record(value)
  const profile = record(response.profile)
  const id = upstreamId(profile.userId)
  if (!id) return null
  const vipType = profile.vipType ?? record(response.account).vipType
  return {
    id,
    name: string(profile.nickname) || '网易云用户',
    avatar: neteaseMedia(profile.avatarUrl),
    isVip: number(vipType) > 0,
  }
}

export function streamOf(value: unknown): Stream | null {
  const stream = record(value)
  const url = neteaseMedia(stream.url)
  if (!url || (stream.code !== undefined && stream.code !== 200)) return null
  const trialInfo = record(stream.freeTrialInfo)
  const startSeconds = Math.max(0, number(trialInfo.start))
  const endSeconds = number(trialInfo.end)
  const rawGain = typeof stream.gain === 'number' && Number.isFinite(stream.gain) ? stream.gain : undefined
  const rawPeak = typeof stream.peak === 'number' && Number.isFinite(stream.peak) && stream.peak > 0 ? stream.peak : undefined
  return {
    url,
    quality: qualityOf(stream.level),
    trial: endSeconds > startSeconds ? { startSeconds, endSeconds } : null,
    ...(rawGain !== undefined ? { gainDb: rawGain } : {}),
    ...(rawPeak !== undefined ? { peak: rawPeak } : {}),
  }
}

export function qualityOf(value: unknown): AudioQuality | null {
  return typeof value === 'string' && Object.hasOwn(audioQualities, value) ? value as AudioQuality : null
}

export function tracksOf(input: unknown): Track[] {
  return list(input).map(trackOf).filter(track => track !== null)
}

export function playlistsOf(input: unknown, accountId?: string, inLibrary = false): Playlist[] {
  return list(input).map(playlist => playlistOf(playlist, accountId, inLibrary)).filter(playlist => playlist !== null)
}
