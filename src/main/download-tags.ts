import { ByteVector, File, Id3v2FrameClassType, Id3v2UserTextInformationFrame, Picture, PictureType, ReadStyle, StringType, TagTypes, type Id3v2Tag } from 'node-taglib-sharp'
import { albumArtwork } from './cover-theme'
import { bodyOf, callNetease, list, neteaseMedia, number, record, string, trackOf, upstreamId } from './netease'

function positiveInteger(input: unknown) {
  const value = typeof input === 'string' && /^\d+$/.test(input) ? Number(input) : number(input)
  return Number.isSafeInteger(value) && value > 0 && value <= 65_535 ? value : 0
}

export async function readSongTags(id: string, auth?: string) {
  const details = bodyOf(await callNetease('song_detail', { ids: id }, auth), '暂时无法读取歌曲资料。')
  const raw = list(details.songs).map(record).find(song => upstreamId(song.id) === id)
  const track = trackOf(raw)
  if (!raw || !track) throw new Error('暂时无法读取歌曲资料。')
  const albumId = upstreamId(record(raw.al ?? raw.album).id)
  const album = albumId ? callNetease('album', { id: albumId, timeout: 4_500 }, auth)
    .then(response => record(bodyOf(response).album)).catch(() => ({})) : Promise.resolve({})
  const [info, trackCover] = await Promise.all([album.then(record), albumArtwork(track.cover)])
  const albumCover = neteaseMedia(info.picUrl)
  const cover = trackCover ?? (albumCover !== track.cover ? await albumArtwork(albumCover) : null)
  const albumArtists = list(info.artists).map(artist => string(record(artist).name)).filter(Boolean)
  const primaryArtist = string(record(info.artist).name)
  const publication = number(info.publishTime) || number(raw.publishTime)
  return {
    track,
    title: string(raw.name),
    artists: track.artists.map(artist => artist.name),
    albumArtists: albumArtists.length || !primaryArtist ? albumArtists : [primaryArtist],
    trackNumber: positiveInteger(raw.no),
    disc: positiveInteger(raw.cd),
    year: publication > 0 ? positiveInteger(new Date(publication).getUTCFullYear()) : 0,
    cover,
  }
}

export function writeSongTags(path: string, extension: string, metadata: Awaited<ReturnType<typeof readSongTags>>) {
  // 临时文件没有音频后缀，显式选择解码器。只填缺失字段，保留已有自定义标签。
  const file = File.createFromPath(path, 'taglib/' + extension, ReadStyle.None)
  try {
    if (!file.isWritable || file.isPossiblyCorrupt) throw new Error('此音频文件的标签无法写入。')
    const tag = file.tag
    let changed = false
    if (!tag.title && metadata.title) { tag.title = metadata.title; changed = true }
    if (!tag.performers.length && metadata.artists.length) { tag.performers = metadata.artists; changed = true }
    if (!tag.album && metadata.track.album) { tag.album = metadata.track.album; changed = true }
    if (!tag.albumArtists.length && metadata.albumArtists.length) { tag.albumArtists = metadata.albumArtists; changed = true }
    if (!tag.track && metadata.trackNumber) { tag.track = metadata.trackNumber; changed = true }
    if (!tag.disc && metadata.disc) { tag.disc = metadata.disc; changed = true }
    if (!tag.year && metadata.year) { tag.year = metadata.year; changed = true }
    if (metadata.track.explicit === true) {
      if (extension.toLowerCase() === 'mp3') {
        const id3 = file.getTag(TagTypes.Id3v2, true) as unknown as Id3v2Tag
        if (id3) {
          const frames = Id3v2UserTextInformationFrame.findUserTextInformationFrame(
            id3.getFramesByClassType(Id3v2FrameClassType.UserTextInformationFrame), 'ITUNESADVISORY', true,
          )
          if (!frames) {
            const frame = Id3v2UserTextInformationFrame.fromDescription('ITUNESADVISORY', StringType.UTF8)
            frame.text = ['1']
            id3.addFrame(frame)
            changed = true
          }
        }
      }
      if (extension.toLowerCase() === 'flac') {
        const xiph = file.getTag(TagTypes.Xiph, true) as unknown as { getFieldFirstValue?: (key: string) => string; setFieldAsStrings?: (key: string, value: string) => void }
        if (xiph?.setFieldAsStrings && xiph.getFieldFirstValue?.('ITUNESADVISORY') !== '1') {
          xiph.setFieldAsStrings('ITUNESADVISORY', '1')
          changed = true
        }
      }
    }
    if (metadata.cover && !tag.pictures.some(picture => picture.type === PictureType.FrontCover || picture.type === PictureType.Other)) {
      tag.pictures = [
        ...tag.pictures,
        Picture.fromFullData(ByteVector.fromByteArray(metadata.cover), PictureType.FrontCover, 'image/jpeg', 'Cover'),
      ]
      changed = true
    }
    if (changed) file.save()
    return changed
  } finally {
    file.dispose()
  }
}
