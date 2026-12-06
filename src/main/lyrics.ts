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
  if (!track?.title.trim() || !track.artists.length) return null
  const title = matchKey(track.title)
  const album = matchKey(track.album)
  const artists = track.artists.map(artist => artist.name)
  // 先按曲名查社区索引，再核对艺人。合辑和重发行版的专辑名可能不同。
  const query = new URLSearchParams({ musicName: track.title, pageSize: '30' })
  const search = await readDocument('https://api.amll.dev/v1/lyrics/search?' + query)
  if (search === null) return null
  const data = JSON.parse(search) as { data?: { items?: unknown } }
  if (!Array.isArray(data?.data?.items)) throw new Error('AMLL 搜索返回了无效的结果。')
  const matches: { filename: string; sameAlbum: boolean; ids: string[] }[] = []
  for (const entry of data.data.items) {
    if (!entry || !arrayOfStrings(entry.musicNames).some(name => matchKey(name) === title)
      || !sameArtists(artists, arrayOfStrings(entry.artistNames))
      || typeof entry.filename !== 'string' || !/^[\w-]+\.ttml$/.test(entry.filename)) continue
    matches.push({
      filename: entry.filename,
      sameAlbum: !!album && arrayOfStrings(entry.albumNames).some(name => matchKey(name) === album),
      ids: arrayOfStrings(entry.ncmMusicIds).filter(alias => /^[1-9]\d{0,19}$/.test(alias)),
    })
  }

  const exactMatch = matches.find(entry => entry.ids.includes(id))
  if (exactMatch) return readDocument(repository + 'raw-lyrics/' + exactMatch.filename)
  matches.sort((a, b) => Number(b.sameAlbum) - Number(a.sameAlbum))
  const aliases = [...new Set(matches.flatMap(entry => entry.ids))].slice(0, 32)
  // 有网易云版本可核对时，用时长排除剪辑版，专辑名只用于排序。
  const related = track.durationMs && aliases.length ? await tracksById(aliases) : []
  const verified = new Set(related.filter(candidate => candidate.durationMs > 0
    && Math.abs(candidate.durationMs - track.durationMs) <= 1000 && matchKey(candidate.title) === title
    && sameArtists(artists, candidate.artists.map(artist => artist.name))).map(candidate => candidate.id))
  const verifiedMatch = matches.find(entry => entry.ids.some(alias => verified.has(alias)))
  if (verifiedMatch) return readDocument(repository + 'raw-lyrics/' + verifiedMatch.filename)

  // 没有网易云标识的歌词可以按曲名和艺人采用，多个候选时优先唯一的同专辑条目。
  const unlinked = matches.filter(entry => !entry.ids.length)
  const sameAlbum = unlinked.filter(entry => entry.sameAlbum)
  const candidates = sameAlbum.length ? sameAlbum : unlinked
  return candidates.length === 1 ? readDocument(repository + 'raw-lyrics/' + candidates[0].filename) : null
}
