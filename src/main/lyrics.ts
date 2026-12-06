import type { Track } from '../shared/music'

const repository = 'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/'
const lyricLimit = 512 * 1024

async function readDocument(url: string, limit = lyricLimit): Promise<string | null> {
  const response = await fetch(url, { redirect: 'error', signal: AbortSignal.timeout(4000) })
  if (response.status === 404) {
    await response.body?.cancel()
    return null
  }
  if (!response.ok || !response.body) throw new Error('暂时无法连接 AMLL 歌词库。')

  const reader = response.body.getReader()
  const decoder = new TextDecoder()
  let size = 0
  let xml = ''
  try {
    for (;;) {
      const { done, value } = await reader.read()
      if (done) return xml + decoder.decode()
      size += value.byteLength
      if (size > limit) throw new Error('AMLL 歌词数据过大。')
      xml += decoder.decode(value, { stream: true })
    }
  } finally {
    await reader.cancel().catch(() => {})
  }
}

function matchKey(text: string) {
  return text.normalize('NFKD').toLowerCase().replace(/[^\p{L}\p{N}]/gu, '')
}

function sameArtists(expected: string[], candidate: string[]) {
  const names = new Set(candidate.map(matchKey).filter(Boolean))
  const input = [...new Set(expected.map(matchKey).filter(Boolean))]
  const minimum = Math.min(2, input.length, names.size)
  return minimum > 0 && input.filter(name => names.has(name)).length >= minimum
}

function arrayOfStrings(value: unknown): string[] {
  return Array.isArray(value) ? value.filter((entry): entry is string => typeof entry === 'string') : []
}

export async function fetchCommunityLyrics(id: string, tracksById: (ids: string[]) => Promise<Track[]>): Promise<string | null> {
  const exact = await readDocument(repository + 'ncm-lyrics/' + id + '.ttml')
  if (exact !== null) return exact

  const [track] = await tracksById([id])
  if (!track?.album.trim() || !track.durationMs || !track.artists.length) return null
  const title = matchKey(track.title)
  const album = matchKey(track.album)
  const artists = track.artists.map(artist => artist.name)
  // 公开搜索只发送曲名和专辑。网易云会话仅用于读取本服务的曲目资料。
  const query = new URLSearchParams({ musicName: track.title, albumName: track.album, pageSize: '20' })
  const search = await readDocument('https://api.amll.dev/v1/lyrics/search?' + query)
  if (search === null) return null
  const data = JSON.parse(search) as { data?: { items?: unknown } }
  if (!Array.isArray(data?.data?.items)) throw new Error('AMLL 搜索返回了无效的结果。')
  const files = new Map<string, string>()
  for (const entry of data.data.items) {
    if (!entry || !arrayOfStrings(entry.musicNames).some(name => matchKey(name) === title)
      || !arrayOfStrings(entry.albumNames).some(name => matchKey(name) === album)
      || !sameArtists(artists, arrayOfStrings(entry.artistNames))
      || typeof entry.filename !== 'string' || !/^[\w-]+\.ttml$/.test(entry.filename)) continue
    for (const alias of arrayOfStrings(entry.ncmMusicIds)) {
      if (/^[1-9]\d{0,19}$/.test(alias) && !files.has(alias)) files.set(alias, entry.filename)
    }
  }

  if (!files.size) return null
  const exactFilename = files.get(id)
  if (exactFilename) return readDocument(repository + 'raw-lyrics/' + exactFilename)
  // 用网易云的曲目资料再次确认时长、专辑与表演者，避免拿到翻唱或剪辑版的时间轴。
  const related = await tracksById([...files.keys()].slice(0, 32))
  const verified = related.find(candidate => Math.abs(candidate.durationMs - track.durationMs) <= 1000
    && matchKey(candidate.title) === title && matchKey(candidate.album) === album
    && sameArtists(artists, candidate.artists.map(artist => artist.name)))
  const filename = verified && files.get(verified.id)
  return filename ? readDocument(repository + 'raw-lyrics/' + filename) : null
}
