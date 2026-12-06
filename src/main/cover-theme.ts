import { nativeImage } from 'electron'
import { coverColorFromBitmap } from '../shared/cover-color'
import { neteaseMedia } from './netease'

const cache = new Map<string, Promise<string | null>>()
const maxBytes = 256 * 1024

async function loadColor(url: URL): Promise<string | null> {
  try {
    const response = await fetch(url, { redirect: 'error', signal: AbortSignal.timeout(5_000) })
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

    const image = nativeImage.createFromBuffer(Buffer.concat(chunks, size))
    return image.isEmpty() ? null : coverColorFromBitmap(image.resize({ width: 48, height: 48 }).toBitmap())
  } catch {
    return null
  }
}

export async function coverTheme(input: unknown): Promise<string | null> {
  if (typeof input !== 'string' || input.length > 2048) return null
  const cover = neteaseMedia(input)
  if (!cover) return null

  const url = new URL(cover)
  if (url.hostname !== 'music.126.net' && !url.hostname.endsWith('.music.126.net')) return null
  url.searchParams.set('param', '64y64')
  url.hash = ''
  const key = url.href
  const cached = cache.get(key)
  if (cached) return cached

  const pending = loadColor(url)
  cache.set(key, pending)
  if (cache.size > 64) {
    const oldest = cache.keys().next().value
    if (oldest) cache.delete(oldest)
  }
  const color = await pending
  if (!color && cache.get(key) === pending) cache.delete(key)
  return color
}
