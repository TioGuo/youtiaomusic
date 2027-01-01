import { http } from '@kit.NetworkKit'
import { mediaUrl, artistText, Song } from './Catalog'

export interface TrackTagMeta {
  title: string
  artist: string
  album: string
  coverUrl: string
  explicit: boolean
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

export async function embedAudioMetadata(buffer: ArrayBuffer, ext: string, song: Song): Promise<ArrayBuffer> {
  const meta: TrackTagMeta = { title: song.name, artist: artistText(song), album: song.al.name, coverUrl: song.al.picUrl, explicit: song.explicit === true }
  const lower = ext.toLowerCase()
  if (lower !== 'mp3' && lower !== 'flac') return buffer
  const cover = await fetchCoverBytes(meta.coverUrl)
  const raw = new Uint8Array(buffer)
  try {
    const tagged = lower === 'flac' ? embedFlacTags(raw, meta, cover) : embedMp3Tags(raw, meta, cover)
    return tagged.buffer as ArrayBuffer
  } catch {
    return buffer
  }
}
