import { join } from 'node:path'
import { coverColorFromBitmap } from '../shared/cover-color.ts'
import { day, DiskCache } from './disk-cache.ts'
import { MemoryCache } from './memory-cache.ts'

export interface DecodedCover {
  smallBitmap(): Uint8Array
  toArtworkJpeg(): Buffer
}

type CoverDecoder = (bytes: Buffer) => DecodedCover | null
type CoverFetcher = (url: string, init: RequestInit) => Promise<Response>

async function readImageBytes(url: URL, maxBytes: number, fetcher: CoverFetcher): Promise<Buffer | null> {
  try {
    const response = await fetcher(url.href, { redirect: 'error', signal: AbortSignal.timeout(6_000) })
    if (!response.body) return null
    if (!response.ok || !/^image\/(?:jpe?g|png|webp)(?:;|$)/i.test(response.headers.get('content-type') ?? '')) {
      await response.body.cancel()
      return null
    }

    const reader = response.body.getReader()
    const chunks: Uint8Array[] = []
    let size = 0
    try {
      while (true) {
        const { value, done } = await reader.read()
        if (done) break
        size += value.byteLength
        if (size > maxBytes) {
          await reader.cancel()
          return null
        }
        chunks.push(value)
      }
    } finally {
      reader.releaseLock()
    }
    return size ? Buffer.concat(chunks, size) : null
  } catch {
    return null
  }
}

function coverUrl(input: unknown, size: number): URL | null {
  if (typeof input !== 'string' || !input || input.length > 2048) return null
  try {
    const url = new URL(input)
    const allowed = url.hostname === 'music.126.net' || url.hostname.endsWith('.music.126.net')
    if (!allowed || !['http:', 'https:'].includes(url.protocol) || url.username || url.password || url.port) {
      return null
    }
    url.protocol = 'https:'
    url.searchParams.set('param', size + 'y' + size)
    url.hash = ''
    return url
  } catch {
    return null
  }
}

export function createCoverStore(disk: DiskCache, decode: CoverDecoder, fetcher: CoverFetcher = fetch) {
  const themes = new MemoryCache<{ color: string | null } | null>(256, day)
  const artworks = new MemoryCache<Buffer | null>(64, 30 * 60_000)

  return {
    async albumArtwork(input: string | null): Promise<Buffer | null> {
      const url = coverUrl(input, 640)
      if (!url) return null
      return artworks.load(url.pathname, async () => {
        const file = 'artwork:640:' + url.pathname
        const saved = await disk.read(file, 30 * day, 4 * 1024 * 1024)
        if (saved?.length) return saved
        const bytes = await readImageBytes(url, 4 * 1024 * 1024, fetcher)
        const jpeg = bytes ? decode(bytes)?.toArtworkJpeg() ?? null : null
        if (jpeg?.length) await disk.write(file, jpeg)
        return jpeg
      })
    },

    async coverTheme(input: unknown): Promise<string | null> {
      const url = coverUrl(input, 64)
      if (!url) return null
      const entry = await themes.load(url.pathname, async () => {
        const file = 'theme:v1:' + url.pathname
        const saved = (await disk.read(file, 30 * day, 16))?.toString()
        if (saved === 'none') return { color: null }
        if (saved && /^#[0-9a-f]{6}$/i.test(saved)) return { color: saved }
        const bytes = await readImageBytes(url, 256 * 1024, fetcher)
        const decoded = bytes ? decode(bytes) : null
        if (!decoded) return null
        const color = coverColorFromBitmap(decoded.smallBitmap())
        await disk.write(file, color ?? 'none')
        return { color }
      })
      return entry?.color ?? null
    },
  }
}

let defaultStore: ReturnType<typeof createCoverStore> | undefined
let pendingStore: Promise<ReturnType<typeof createCoverStore>> | undefined

async function store() {
  if (defaultStore) return defaultStore
  if (!pendingStore) {
    pendingStore = import('electron').then(({ default: electron }) => {
      const disk = new DiskCache(join(electron.app.getPath('userData'), 'covers-v1'), 128 * 1024 * 1024)
      const decode: CoverDecoder = bytes => {
        const image = electron.nativeImage.createFromBuffer(bytes)
        if (image.isEmpty()) return null
        return {
          smallBitmap: () => image.resize({ width: 48, height: 48 }).toBitmap(),
          toArtworkJpeg: () => (image.getSize().width > 640 ? image.resize({ width: 640 }) : image).toJPEG(90),
        }
      }
      const fetcher: CoverFetcher = typeof electron.net?.fetch === 'function'
        ? (url, init) => electron.net.fetch(url, init)
        : fetch
      defaultStore = createCoverStore(disk, decode, fetcher)
      return defaultStore
    }).catch(error => {
      pendingStore = undefined
      throw error
    })
  }
  return pendingStore
}

export async function albumArtwork(input: string | null) {
  return (await store()).albumArtwork(input)
}

export async function coverTheme(input: unknown): Promise<string | null> {
  return (await store()).coverTheme(input)
}
