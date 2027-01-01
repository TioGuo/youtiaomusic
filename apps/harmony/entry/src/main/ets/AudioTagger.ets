import { http } from '@kit.NetworkKit'
import { mediaUrl, artistText, Song } from './Catalog'

export interface TrackTagMeta {
  title: string
  artist: string
  album: string
  coverUrl: string
  explicit: boolean
  trackNumber?: number
  discNumber?: number
  year?: number
  genres?: string[]
}

function encodeUtf8(str: string): Uint8Array {
  const bytes: number[] = []
  for (let i = 0; i < str.length; i++) {
    let code = str.charCodeAt(i)
    if (code >= 0xD800 && code <= 0xDBFF && i + 1 < str.length) {
      const low = str.charCodeAt(i + 1)
      if (low >= 0xDC00 && low <= 0xDFFF) {
        code = ((code - 0xD800) << 10) + (low - 0xDC00) + 0x10000
        i++
      }
    }
    if (code < 0x80) {
      bytes.push(code)
    } else if (code < 0x800) {
      bytes.push(0xC0 | (code >> 6), 0x80 | (code & 0x3F))
    } else if (code < 0x10000) {
      bytes.push(0xE0 | (code >> 12), 0x80 | ((code >> 6) & 0x3F), 0x80 | (code & 0x3F))
    } else {
      bytes.push(
        0xF0 | (code >> 18),
        0x80 | ((code >> 12) & 0x3F),
        0x80 | ((code >> 6) & 0x3F),
        0x80 | (code & 0x3F)
      )
    }
  }
  return new Uint8Array(bytes)
}

function encodeAscii(str: string): Uint8Array {
  const out = new Uint8Array(str.length)
  for (let i = 0; i < str.length; i++) {
    out[i] = str.charCodeAt(i) & 0x7F
  }
  return out
}

function encodeUtf16LeWithBom(str: string): Uint8Array {
  const out = new Uint8Array(2 + str.length * 2)
  out[0] = 0xFF
  out[1] = 0xFE
  for (let i = 0; i < str.length; i++) {
    const c = str.charCodeAt(i)
    out[2 + i * 2] = c & 0xFF
    out[2 + i * 2 + 1] = (c >> 8) & 0xFF
  }
  return out
}

function concatBytes(parts: Uint8Array[]): Uint8Array {
  let total = 0
  for (let i = 0; i < parts.length; i++) total += parts[i].byteLength
  const out = new Uint8Array(total)
  let offset = 0
  for (let i = 0; i < parts.length; i++) {
    out.set(parts[i], offset)
    offset += parts[i].byteLength
  }
  return out
}

function uint32BE(val: number): Uint8Array {
  const out = new Uint8Array(4)
  out[0] = (val >>> 24) & 0xFF
  out[1] = (val >>> 16) & 0xFF
  out[2] = (val >>> 8) & 0xFF
  out[3] = val & 0xFF
  return out
}

function uint32LE(val: number): Uint8Array {
  const out = new Uint8Array(4)
  out[0] = val & 0xFF
  out[1] = (val >>> 8) & 0xFF
  out[2] = (val >>> 16) & 0xFF
  out[3] = (val >>> 24) & 0xFF
  return out
}

function syncSafe32(val: number): Uint8Array {
  const out = new Uint8Array(4)
  out[0] = (val >>> 21) & 0x7F
  out[1] = (val >>> 14) & 0x7F
  out[2] = (val >>> 7) & 0x7F
  out[3] = val & 0x7F
  return out
}

function detectImageMime(img: Uint8Array): string {
  if (img.byteLength >= 4 && img[0] === 0x89 && img[1] === 0x50 && img[2] === 0x4E && img[3] === 0x47) {
    return 'image/png'
  }
  return 'image/jpeg'
}

function buildId3TextFrame(id: string, text: string): Uint8Array {
  const utf16 = encodeUtf16LeWithBom(text)
  const payload = new Uint8Array(1 + utf16.byteLength)
  payload[0] = 0x01
  payload.set(utf16, 1)
  return concatBytes([encodeAscii(id), uint32BE(payload.byteLength), new Uint8Array([0, 0]), payload])
}

function buildId3ApicFrame(img: Uint8Array): Uint8Array {
  const mime = encodeAscii(detectImageMime(img))
  const payload = concatBytes([
    new Uint8Array([0x00]),
    mime,
    new Uint8Array([0x00, 0x03, 0x00]),
    img
  ])
  return concatBytes([encodeAscii('APIC'), uint32BE(payload.byteLength), new Uint8Array([0, 0]), payload])
}

function buildId3UserTextFrame(description: string, value: string): Uint8Array {
  const desc = encodeUtf16LeWithBom(description)
  const text = encodeUtf16LeWithBom(value)
  const payload = concatBytes([new Uint8Array([0x01]), desc, new Uint8Array([0, 0]), text])
  return concatBytes([encodeAscii('TXXX'), uint32BE(payload.byteLength), new Uint8Array([0, 0]), payload])
}

function embedMp3Tags(raw: Uint8Array, meta: TrackTagMeta, cover: Uint8Array | null): Uint8Array {
  let audioStart = 0
  if (raw.byteLength >= 10 && raw[0] === 0x49 && raw[1] === 0x44 && raw[2] === 0x33) {
    const existingSize =
      ((raw[6] & 0x7F) << 21) |
      ((raw[7] & 0x7F) << 14) |
      ((raw[8] & 0x7F) << 7) |
      (raw[9] & 0x7F)
    const hasFooter = (raw[5] & 0x10) !== 0
    const end = 10 + existingSize + (hasFooter ? 10 : 0)
    if (end < 10 || end >= raw.byteLength) return raw
    audioStart = end
    if (!cover) {
      for (let j = 10; j + 3 < end; j++) {
        if (raw[j] === 65 && raw[j+1] === 80 && raw[j+2] === 73 && raw[j+3] === 67) return raw
      }
    }
  }

  if (audioStart + 2 > raw.byteLength || raw[audioStart] !== 255 || (raw[audioStart+1] & 224) !== 224) return raw
  const frames: Uint8Array[] = []
  if (meta.title) frames.push(buildId3TextFrame('TIT2', meta.title))
  if (meta.artist) {
    frames.push(buildId3TextFrame('TPE1', meta.artist))
    frames.push(buildId3TextFrame('TPE2', meta.artist))
  }
  if (meta.album) frames.push(buildId3TextFrame('TALB', meta.album))
  if (meta.trackNumber && meta.trackNumber > 0) frames.push(buildId3TextFrame('TRCK', String(meta.trackNumber)))
  if (meta.discNumber && meta.discNumber > 0) frames.push(buildId3TextFrame('TPOS', String(meta.discNumber)))
  if (meta.year && meta.year > 0) frames.push(buildId3TextFrame('TYER', String(meta.year)))
  if (meta.genres && meta.genres.length > 0) {
    const cleanGenres: string[] = []
    for (let i = 0; i < meta.genres.length; i++) {
      const g = meta.genres[i].trim()
      if (g.length > 0 && cleanGenres.indexOf(g) < 0) cleanGenres.push(g)
    }
    if (cleanGenres.length > 0) frames.push(buildId3TextFrame('TCON', cleanGenres.join(' / ')))
  }
  if (meta.explicit) frames.push(buildId3UserTextFrame('ITUNESADVISORY', '1'))
  if (cover && cover.byteLength > 0) frames.push(buildId3ApicFrame(cover))
  if (frames.length === 0) return raw

  const framesBytes = concatBytes(frames)
  const header = concatBytes([
    encodeAscii('ID3'),
    new Uint8Array([0x03, 0x00, 0x00]),
    syncSafe32(framesBytes.byteLength)
  ])
  return concatBytes([header, framesBytes, raw.subarray(audioStart)])
}

interface FlacBlock {
  blockType: number
  data: Uint8Array
}

function buildFlacVorbisComment(meta: TrackTagMeta): Uint8Array {
  const vendor = encodeUtf8('YoutiaoMusic')
  const comments: Uint8Array[] = []
  if (meta.title) comments.push(encodeUtf8('TITLE=' + meta.title))
  if (meta.artist) {
    comments.push(encodeUtf8('ARTIST=' + meta.artist))
    comments.push(encodeUtf8('ALBUMARTIST=' + meta.artist))
  }
  if (meta.album) comments.push(encodeUtf8('ALBUM=' + meta.album))
  if (meta.trackNumber && meta.trackNumber > 0) comments.push(encodeUtf8('TRACKNUMBER=' + String(meta.trackNumber)))
  if (meta.discNumber && meta.discNumber > 0) comments.push(encodeUtf8('DISCNUMBER=' + String(meta.discNumber)))
  if (meta.year && meta.year > 0) comments.push(encodeUtf8('DATE=' + String(meta.year)))
  if (meta.genres && meta.genres.length > 0) {
    const seenGenres: string[] = []
    for (let i = 0; i < meta.genres.length; i++) {
      const g = meta.genres[i].trim()
      if (g.length > 0 && seenGenres.indexOf(g) < 0) {
        seenGenres.push(g)
        comments.push(encodeUtf8('GENRE=' + g))
      }
    }
  }
  if (meta.explicit) comments.push(encodeUtf8('ITUNESADVISORY=1'))
  const parts: Uint8Array[] = [uint32LE(vendor.byteLength), vendor, uint32LE(comments.length)]
  for (let i = 0; i < comments.length; i++) {
    parts.push(uint32LE(comments[i].byteLength), comments[i])
  }
  return concatBytes(parts)
}

function buildFlacPictureBlock(img: Uint8Array): Uint8Array {
  const mime = encodeAscii(detectImageMime(img))
  return concatBytes([
    uint32BE(3),
    uint32BE(mime.byteLength),
    mime,
    uint32BE(0),
    uint32BE(0),
    uint32BE(0),
    uint32BE(0),
    uint32BE(0),
    uint32BE(img.byteLength),
    img
  ])
}

function embedFlacTags(raw: Uint8Array, meta: TrackTagMeta, cover: Uint8Array | null): Uint8Array {
  if (raw.byteLength < 8 || raw[0] !== 0x66 || raw[1] !== 0x4C || raw[2] !== 0x61 || raw[3] !== 0x43) {
    return raw
  }
  const kept: FlacBlock[] = []
  let pos = 4
  let isLast = false
  while (!isLast && pos + 4 <= raw.byteLength) {
    const b0 = raw[pos]
    isLast = (b0 & 0x80) !== 0
    const blockType = b0 & 0x7F
    const len = ((raw[pos + 1] << 16) | (raw[pos + 2] << 8) | raw[pos + 3]) >>> 0
    const dataStart = pos + 4
    const dataEnd = dataStart + len
    if (dataEnd > raw.byteLength) return raw
    if (blockType !== 4 && (blockType !== 6 || !cover)) {
      kept.push({ blockType: blockType, data: raw.subarray(dataStart, dataEnd) })
    }
    pos = dataEnd
  }

  if (!isLast || !kept.length || kept[0].blockType !== 0 || kept[0].data.byteLength !== 34) return raw
  kept.push({ blockType: 4, data: buildFlacVorbisComment(meta) })
  if (cover && cover.byteLength > 0 && cover.byteLength < 15_000_000) {
    kept.push({ blockType: 6, data: buildFlacPictureBlock(cover) })
  }

  const parts: Uint8Array[] = [encodeAscii('fLaC')]
  for (let i = 0; i < kept.length; i++) {
    const blk = kept[i]
    const lastFlag = i === kept.length - 1 ? 0x80 : 0x00
    const len = blk.data.byteLength
    const hdr = new Uint8Array([
      lastFlag | (blk.blockType & 0x7F),
      (len >>> 16) & 0xFF,
      (len >>> 8) & 0xFF,
      len & 0xFF
    ])
    parts.push(hdr, blk.data)
  }
  parts.push(raw.subarray(pos))
  return concatBytes(parts)
}

export async function fetchCoverBytes(rawCoverUrl: string): Promise<Uint8Array | null> {
  const sized = mediaUrl(rawCoverUrl, 600)
  if (!sized) return null
  const task = http.createHttp()
  try {
    const res = await task.request(sized, {
      header: { 'Referer': 'https://music.163.com/' },
      connectTimeout: 5000,
      readTimeout: 7000,
      expectDataType: http.HttpDataType.ARRAY_BUFFER
    })
    if (res.responseCode === 200 && res.result) {
      const buf = res.result as ArrayBuffer
      if (buf.byteLength > 128 && buf.byteLength < 8_000_000) {
        const img = new Uint8Array(buf)
        if (detectImageMime(img) === 'image/png' || (img[0] === 255 && img[1] === 216 && img[2] === 255)) return img
      }
    }
    return null
  } catch {
    return null
  } finally {
    task.destroy()
  }
}

interface ExtraTrackTags {
  trackNumber: number
  discNumber: number
  year: number
  genres: string[]
}

function parsePositiveTagInt(val: Object | undefined): number {
  if (typeof val === 'number') {
    const n = Math.floor(val)
    return Number.isFinite(n) && n > 0 && n <= 65535 ? n : 0
  }
  if (typeof val === 'string') {
    const m = /^\s*0*([1-9]\d{0,4})(?:\s*\/\s*\d+)?\s*$/.exec(val)
    if (m) {
      const n = Number(m[1])
      return Number.isFinite(n) && n > 0 && n <= 65535 ? n : 0
    }
  }
  return 0
}

function yearFromNeteaseTimestamp(ms: number): number {
  if (!Number.isFinite(ms) || ms <= 0) return 0
  const y = new Date(ms + 8 * 3600000).getUTCFullYear()
  return y >= 1900 && y <= 2100 ? y : 0
}

async function fetchJsonObj(url: string, postBody?: string): Promise<Record<string, Object> | null> {
  const req = http.createHttp()
  try {
    const headers: Record<string, string> = { 'Referer': 'https://music.163.com/' }
    if (postBody !== undefined) headers['Content-Type'] = 'application/x-www-form-urlencoded'
    const opts: http.HttpRequestOptions = {
      method: postBody !== undefined ? http.RequestMethod.POST : http.RequestMethod.GET,
      header: headers,
      extraData: postBody,
      connectTimeout: 4000,
      readTimeout: 4500,
      expectDataType: http.HttpDataType.STRING
    }
    const res = await req.request(url, opts)
    if (res.responseCode === 200 && typeof res.result === 'string' && res.result.length > 0) {
      return JSON.parse(res.result) as Record<string, Object>
    }
    return null
  } catch {
    return null
  } finally {
    req.destroy()
  }
}

async function fetchExtraTrackTags(songId: number): Promise<ExtraTrackTags> {
  const result: ExtraTrackTags = { trackNumber: 0, discNumber: 0, year: 0, genres: [] }
  if (!Number.isFinite(songId) || songId <= 0) return result
  const detailPromise = fetchJsonObj(
    'https://music.163.com/api/v3/song/detail',
    'c=' + encodeURIComponent(`[{"id":${Math.floor(songId)}}]`)
  )
  const wikiPromise = fetchJsonObj(
    `https://music.163.com/api/song/play/about/block/page?songId=${Math.floor(songId)}`
  )
  const detail = await detailPromise
  let albumId = 0
  let publishTime = 0
  if (detail && Array.isArray(detail['songs'])) {
    const songs = detail['songs'] as Object[]
    if (songs.length > 0 && songs[0] && typeof songs[0] === 'object') {
      const s = songs[0] as Record<string, Object>
      result.trackNumber = parsePositiveTagInt(s['no'])
      result.discNumber = parsePositiveTagInt(s['cd'])
      if (typeof s['publishTime'] === 'number') publishTime = s['publishTime'] as number
      if (s['al'] && typeof s['al'] === 'object') {
        const al = s['al'] as Record<string, Object>
        if (typeof al['id'] === 'number') albumId = Math.floor(al['id'] as number)
      }
    }
  }
  const wiki = await wikiPromise
  if (wiki && wiki['data'] && typeof wiki['data'] === 'object') {
    const dataObj = wiki['data'] as Record<string, Object>
    if (Array.isArray(dataObj['blocks'])) {
      const blocks = dataObj['blocks'] as Object[]
      for (let i = 0; i < blocks.length; i++) {
        if (!blocks[i] || typeof blocks[i] !== 'object') continue
        const blk = blocks[i] as Record<string, Object>
        const code = typeof blk['code'] === 'string' ? (blk['code'] as string) : ''
        if (code.length > 0 && code !== 'SONG_PLAY_ABOUT_SONG_BASIC') continue
        if (!Array.isArray(blk['creatives'])) continue
        const creatives = blk['creatives'] as Object[]
        for (let j = 0; j < creatives.length; j++) {
          if (!creatives[j] || typeof creatives[j] !== 'object') continue
          const cr = creatives[j] as Record<string, Object>
          if (cr['creativeType'] !== 'songTag') continue
          if (Array.isArray(cr['resources'])) {
            const resources = cr['resources'] as Object[]
            for (let k = 0; k < resources.length; k++) {
              if (!resources[k] || typeof resources[k] !== 'object') continue
              const resObj = resources[k] as Record<string, Object>
              if (resObj['uiElement'] && typeof resObj['uiElement'] === 'object') {
                const ui = resObj['uiElement'] as Record<string, Object>
                if (ui['mainTitle'] && typeof ui['mainTitle'] === 'object') {
                  const mt = ui['mainTitle'] as Record<string, Object>
                  const t = typeof mt['title'] === 'string' ? (mt['title'] as string).trim() : ''
                  if (t.length > 0 && result.genres.indexOf(t) < 0) result.genres.push(t)
                }
              }
            }
          }
          if (cr['uiElement'] && typeof cr['uiElement'] === 'object') {
            const ui = cr['uiElement'] as Record<string, Object>
            if (Array.isArray(ui['textLinks'])) {
              const links = ui['textLinks'] as Object[]
              for (let k = 0; k < links.length; k++) {
                if (!links[k] || typeof links[k] !== 'object') continue
                const linkObj = links[k] as Record<string, Object>
                const t = typeof linkObj['text'] === 'string' ? (linkObj['text'] as string).trim() : ''
                if (t.length > 0 && result.genres.indexOf(t) < 0) result.genres.push(t)
              }
            }
          }
        }
      }
    }
  }
  if ((publishTime <= 0 || result.genres.length === 0) && albumId > 0) {
    const albumObj = await fetchJsonObj(`https://music.163.com/api/v1/album/${albumId}`)
    if (albumObj && albumObj['album'] && typeof albumObj['album'] === 'object') {
      const al = albumObj['album'] as Record<string, Object>
      if (publishTime <= 0 && typeof al['publishTime'] === 'number') {
        publishTime = al['publishTime'] as number
      }
      if (result.genres.length === 0 && typeof al['tags'] === 'string') {
        const parts = (al['tags'] as string).split(/[,，/、;；]+/)
        for (let i = 0; i < parts.length; i++) {
          const t = parts[i].trim()
          if (t.length > 0 && result.genres.indexOf(t) < 0) result.genres.push(t)
        }
      }
    }
  }
  result.year = yearFromNeteaseTimestamp(publishTime)
  return result
}

export async function embedAudioMetadata(buffer: ArrayBuffer, ext: string, song: Song): Promise<ArrayBuffer> {
  const lower = ext.toLowerCase()
  if (lower !== 'mp3' && lower !== 'flac') return buffer
  const coverPromise = fetchCoverBytes(song.al.picUrl)
  const extraPromise = fetchExtraTrackTags(song.id)
  const cover = await coverPromise
  const extra = await extraPromise
  const meta: TrackTagMeta = {
    title: song.name,
    artist: artistText(song),
    album: song.al.name,
    coverUrl: song.al.picUrl,
    explicit: song.explicit === true,
    trackNumber: extra.trackNumber,
    discNumber: extra.discNumber,
    year: extra.year,
    genres: extra.genres
  }
  const raw = new Uint8Array(buffer)
  try {
    const tagged = lower === 'flac' ? embedFlacTags(raw, meta, cover) : embedMp3Tags(raw, meta, cover)
    return tagged.buffer as ArrayBuffer
  } catch {
    return buffer
  }
}
