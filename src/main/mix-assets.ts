import { createHash } from 'node:crypto'
import type { DiskCache } from './disk-cache'
import type { Stream } from '../shared/music'
import { AUTOMIX_WINDOW_SECONDS } from '../shared/automix.ts'

const probeSize = 65536
const maxSegment = 16 * 1024 * 1024
type RequestAsset = (url: string, init: RequestInit) => Promise<Response>

// Byte ranges are only available for recent, unrestricted streams issued to this account.
export class MixStreams {
  private entries = new Map<string, { account?: string, expires: number }>()

  remember(stream: Stream, account?: string) {
    this.entries.delete(stream.url)
    if (!stream.trial) {
      this.entries.set(stream.url, { account, expires: Date.now() + 3600000 })
      if (this.entries.size > 32) this.entries.delete(this.entries.keys().next().value!)
    }
    return stream
  }

  allows(url: string, account?: string) {
    const entry = this.entries.get(url)
    return !!entry && entry.account === account && entry.expires > Date.now()
  }
}

async function boundedBody(response: Response, size: number) {
  const reader = response.body?.getReader()
  if (!reader) throw new Error('Missing asset body')
  const result = Buffer.alloc(size)
  let used = 0
  try {
    while (true) {
      const { done, value } = await reader.read()
      if (done) break
      if (used + value.length > size) throw new Error('Oversized asset')
      result.set(value, used)
      used += value.length
    }
    if (used !== size) throw new Error('Incomplete asset')
    return result
  } finally {
    void reader.cancel().catch(() => {})
  }
}

export async function streamSegment(
  url: string, edge: 'head' | 'tail', duration: number, request: RequestAsset,
) {
  if (!['head', 'tail'].includes(edge) || !Number.isFinite(duration) || duration < 50) return null
  const signal = AbortSignal.timeout(18000)
  async function read(start: number, end: number, expectedTotal?: number) {
    const response = await request(url, {
      signal, credentials: 'omit', redirect: 'error',
      headers: { Range: 'bytes=' + start + '-' + end, 'Accept-Encoding': 'identity' },
    })
    const range = response.headers.get('content-range')?.match(/^bytes (\d+)-(\d+)\/(\d+)$/)
    const total = Number(range?.[3])
    if (response.status !== 206 || !range || +range[1] !== start || +range[2] !== end
        || !Number.isSafeInteger(total) || total <= end || (expectedTotal && total !== expectedTotal)) {
      void response.body?.cancel().catch(() => {})
      throw new Error('Unsupported byte range')
    }
    return { data: await boundedBody(response, end - start + 1), total }
  }
  const { data: header, total } = await read(0, probeSize - 1)
  // A small margin covers VBR and partial frames. Never fetch the entire stream.
  const size = Math.min(Math.ceil(total * (AUTOMIX_WINDOW_SECONDS + 5) / duration), maxSegment)
  if (size <= probeSize || size + probeSize >= total) return null
  if (edge === 'head') {
    const rest = await read(probeSize, size - 1, total)
    return Buffer.concat([header, rest.data])
  }
  const { data } = await read(total - size, total - 1, total)
  if (header.toString('ascii', 0, 4) !== 'fLaC') return data
  // FLAC needs its STREAMINFO block before the first decodable frame.
  if (header.readUInt32BE(4) % 0x80000000 !== 34) return null
  const info = header.subarray(0, 42)
  info[4] = 0x80
  info[21] &= 0xf0
  info.fill(0, 22)
  return Buffer.concat([info, data])
}

const models = [
  ['logmel.onnx', 4468830, 'f5afa499f5a42b05ea89a214561170cd4b76f92d67d3227f7c9833e8d79bbb43'],
  ['beat_this_small0.onnx', 10555642, '53fda6e96afae7f44d898fa5f020272eda967a92839306bf7a3d0898fb8a0d9a'],
] as const

export async function loadBeatModels(cache: DiskCache, request: RequestAsset) {
  return Promise.all(models.map(async ([file, size, hash]) => {
    const valid = (data: Buffer) => data.length === size && createHash('sha256').update(data).digest('hex') === hash
    const cached = await cache.read(hash, Infinity, size)
    if (cached && valid(cached)) return cached
    const response = await request('https://huggingface.co/nilsbc/beat-this-onnx/resolve/main/' + file, {
      credentials: 'omit', signal: AbortSignal.timeout(60000),
    })
    if (!response.ok) {
      void response.body?.cancel().catch(() => {})
      throw new Error('Model unavailable')
    }
    const data = await boundedBody(response, size)
    if (!valid(data)) throw new Error('Invalid model checksum')
    await cache.write(hash, data)
    return data
  }))
}
