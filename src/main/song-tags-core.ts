import { ByteVector, File, Id3v2FrameClassType, Id3v2UserTextInformationFrame, Picture, PictureType, ReadStyle, StringType, TagTypes, type Id3v2Tag } from 'node-taglib-sharp'

type Data = Record<string, unknown>

function asRecord(value: unknown): Data {
  return typeof value === 'object' && value !== null ? value as Data : {}
}

function asList(value: unknown): unknown[] {
  return Array.isArray(value) ? value : []
}

function asString(value: unknown): string {
  return typeof value === 'string' ? value.trim() : ''
}

function asNumber(value: unknown): number {
  const num = Number(value)
  return Number.isFinite(num) ? num : 0
}

export function parseTagPositiveInt(input: unknown): number {
  if (typeof input === 'string') {
    const match = /^\s*0*([1-9]\d{0,4})(?:\s*\/\s*\d+)?\s*$/.exec(input)
    if (!match) return 0
    const parsed = Number(match[1])
    return Number.isSafeInteger(parsed) && parsed > 0 && parsed <= 65_535 ? parsed : 0
  }
  const value = asNumber(input)
  return Number.isSafeInteger(value) && value > 0 && value <= 65_535 ? value : 0
}

export function yearFromPublishTime(input: unknown): number {
  const publication = asNumber(input)
  if (publication <= 0) return 0
  // 网易云发行时间戳以北京时间（UTC+8）零点计，避免 1 月 1 日跨年偏移。
  const year = new Date(publication + 8 * 3_600_000).getUTCFullYear()
  return year >= 1900 && year <= 2100 ? year : 0
}

function uniqueGenres(values: string[]): string[] {
  const out: string[] = []
  const seen = new Set<string>()
  for (const raw of values) {
    const clean = raw.trim()
    if (!clean || seen.has(clean)) continue
    seen.add(clean)
    out.push(clean)
  }
  return out
}

export function extractWikiGenres(wikiBody: unknown): string[] {
  const data = asRecord(asRecord(wikiBody).data)
  const blocks = asList(data.blocks).map(asRecord)
  const found: string[] = []
  for (const block of blocks) {
    const code = asString(block.code)
    if (code && code !== 'SONG_PLAY_ABOUT_SONG_BASIC') continue
    for (const creative of asList(block.creatives).map(asRecord)) {
      if (asString(creative.creativeType) !== 'songTag') continue
      for (const resource of asList(creative.resources).map(asRecord)) {
        const title = asString(asRecord(asRecord(resource.uiElement).mainTitle).title)
        if (title) found.push(title)
      }
      for (const link of asList(asRecord(creative.uiElement).textLinks).map(asRecord)) {
        const text = asString(link.text)
        if (text) found.push(text)
      }
    }
  }
  return uniqueGenres(found)
}

export function extractAlbumGenres(albumInfo: unknown): string[] {
  const tags = asString(asRecord(albumInfo).tags)
  if (!tags) return []
  return uniqueGenres(tags.split(/[,，/、;；]+/))
}

export interface WritableSongTags {
  track: { album: string; explicit?: boolean }
  title: string
  artists: string[]
  albumArtists: string[]
  trackNumber: number
  disc: number
  year: number
  genres: string[]
  cover: Uint8Array | null
}

export function writeSongTags(path: string, extension: string, metadata: WritableSongTags): boolean {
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
    if (!tag.genres.length && metadata.genres.length) { tag.genres = metadata.genres; changed = true }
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
