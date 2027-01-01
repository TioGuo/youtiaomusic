import { albumArtwork } from './cover-theme'
import { bodyOf, callNetease, list, neteaseMedia, number, record, string, trackOf, upstreamId } from './netease'
import {
  extractAlbumGenres,
  extractWikiGenres,
  parseTagPositiveInt,
  writeSongTags,
  yearFromPublishTime,
  type WritableSongTags,
} from './song-tags-core'

export { extractAlbumGenres, extractWikiGenres, parseTagPositiveInt, writeSongTags, yearFromPublishTime }

export interface SongTagMetadata extends WritableSongTags {
  track: NonNullable<ReturnType<typeof trackOf>>
}

export async function readSongTags(id: string, auth?: string): Promise<SongTagMetadata> {
  const details = bodyOf(await callNetease('song_detail', { ids: id }, auth), '暂时无法读取歌曲资料。')
  const raw = list(details.songs).map(record).find(song => upstreamId(song.id) === id)
  const track = trackOf(raw)
  if (!raw || !track) throw new Error('暂时无法读取歌曲资料。')
  const albumId = upstreamId(record(raw.al ?? raw.album).id)
  const album = albumId ? callNetease('album', { id: albumId, timeout: 4_500 }, auth)
    .then(response => record(bodyOf(response).album)).catch(() => ({})) : Promise.resolve({})
  const wiki = callNetease('song_wiki_summary', { id, timeout: 4_500 }, auth)
    .then(response => record(response.body)).catch(() => ({}))
  const [info, wikiBody, trackCover] = await Promise.all([album.then(record), wiki, albumArtwork(track.cover)])
  const albumCover = neteaseMedia(info.picUrl)
  const cover = trackCover ?? (albumCover !== track.cover ? await albumArtwork(albumCover) : null)
  const albumArtists = list(info.artists).map(artist => string(record(artist).name)).filter(Boolean)
  const primaryArtist = string(record(info.artist).name)
  const publication = number(info.publishTime) || number(raw.publishTime)
  const wikiGenres = extractWikiGenres(wikiBody)
  const genres = wikiGenres.length ? wikiGenres : extractAlbumGenres(info)
  return {
    track,
    title: string(raw.name),
    artists: track.artists.map(artist => artist.name),
    albumArtists: albumArtists.length || !primaryArtist ? albumArtists : [primaryArtist],
    trackNumber: parseTagPositiveInt(raw.no),
    disc: parseTagPositiveInt(raw.cd),
    year: yearFromPublishTime(publication),
    genres,
    cover,
  }
}
