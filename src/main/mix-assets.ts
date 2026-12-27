import { createHash } from 'node:crypto'
import type { DiskCache } from './disk-cache'
import type { BeatModelStatus, Stream } from '../shared/music'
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

async function boundedBody(response: Response, size: number, received?: (bytes: number) => void) {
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
      received?.(value.length)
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

type Model = readonly [file: string, size: number, hash: string]

const models: readonly Model[] = [
  ['logmel.onnx', 4468830, 'f5afa499f5a42b05ea89a214561170cd4b76f92d67d3227f7c9833e8d79bbb43'],
  ['beat_this_small0.onnx', 10555642, '53fda6e96afae7f44d898fa5f020272eda967a92839306bf7a3d0898fb8a0d9a'],
]

export const stemModels: readonly Model[] = [
  ['UVR_MDXNET_3_9662.onnx', 29704436, 'e02220e80d8253f4c2209f8924298b2b686bbdf2868b788ff5500fb9bd94aadc'],
]

export const stemModelBaseUrl = 'https://huggingface.co/notabilia/uvr5-models/resolve/main/'

function validModel(data: Buffer | undefined, [, size, hash]: Model): data is Buffer {
  return data?.length === size && createHash('sha256').update(data).digest('hex') === hash
}

export class BeatModelStore {
  private cache: Pick<DiskCache, 'read' | 'write'>
  private request: RequestAsset
  private notify: (status: BeatModelStatus) => void
  private files: readonly Model[]
  private baseUrl: string
  private snapshot: BeatModelStatus
  private pending?: Promise<Buffer[] | null>

  constructor(
    cache: Pick<DiskCache, 'read' | 'write'>, request: RequestAsset,
    notify: (status: BeatModelStatus) => void, files = models,
    baseUrl = 'https://huggingface.co/nilsbc/beat-this-onnx/resolve/main/',
  ) {
    this.cache = cache
    this.request = request
    this.notify = notify
    this.files = files
    this.baseUrl = baseUrl
    this.snapshot = { state: 'missing', received: 0, total: files.reduce((sum, [, size]) => sum + size, 0) }
  }

  private async read(model: Model) {
    const [, size, hash] = model
    const data = await this.cache.read(hash, Infinity, size)
    return validModel(data, model) ? data : undefined
  }

  // Opening settings only inspects the cache. A live download takes precedence over a slow read.
  async status(): Promise<BeatModelStatus> {
    const previous = this.snapshot
    if (this.pending) return previous
    const cached = await Promise.all(this.files.map(file => this.read(file)))
    if (previous !== this.snapshot || this.pending) return this.snapshot
    const received = cached.reduce((sum, file) => sum + (file?.length ?? 0), 0)
    const state = received === previous.total ? 'ready' : previous.state === 'failed' ? 'failed' : 'missing'
    this.snapshot = { state, received, total: previous.total }
    return this.snapshot
  }

  private update(state: BeatModelStatus['state'], received: number) {
    const previous = this.snapshot
    const total = previous.total
    this.snapshot = { state, received, total }
    if (state !== previous.state || Math.floor(received * 100 / total) !== Math.floor(previous.received * 100 / total)) {
      this.notify(this.snapshot)
    }
  }

  private async download(model: Model, count: (bytes: number) => void) {
    const [file, size, hash] = model
    const response = await this.request(this.baseUrl + file, {
      credentials: 'omit', signal: AbortSignal.timeout(120000),
    })
    if (!response.ok) {
      void response.body?.cancel().catch(() => {})
      throw new Error('Model unavailable')
    }
    const data = await boundedBody(response, size, count)
    if (!validModel(data, model)) throw new Error('Invalid model checksum')
    await this.cache.write(hash, data)
    // DiskCache tolerates write failures. Only report a persistent download after reading it back.
    if (!await this.read(model)) throw new Error('Model not saved')
    return data
  }

  private async prepare() {
    const cached = await Promise.all(this.files.map(file => this.read(file)))
    const { total } = this.snapshot
    let received = cached.reduce((sum, file) => sum + (file?.length ?? 0), 0)
    if (received < total) this.update('downloading', received)
    const count = (bytes: number) => {
      received += bytes
      this.update(received === total ? 'verifying' : 'downloading', received)
    }
    // Await both transfers so an old download cannot change progress after a retry.
    const results = await Promise.allSettled(this.files.map((model, i) => cached[i] ?? this.download(model, count)))
    const verified = results.flatMap(result => result.status === 'fulfilled' ? [result.value] : [])
    if (verified.length !== this.files.length) {
      this.update('failed', verified.reduce((sum, file) => sum + file.length, 0))
      return null
    }
    this.update('ready', total)
    return verified
  }

  // Return verified cached files without starting a network download (for opt-in models).
  async cachedOnly(): Promise<Buffer[] | null> {
    const cached = await Promise.all(this.files.map(file => this.read(file)))
    const verified = cached.flatMap(item => item ? [item] : [])
    return verified.length === this.files.length ? verified : null
  }

  load() {
    this.pending ??= this.prepare().catch(() => {
      this.update('failed', 0)
      return null
    }).finally(() => { this.pending = undefined })
    return this.pending
  }
}
