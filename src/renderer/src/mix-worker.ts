import { env, InferenceSession, Tensor } from 'onnxruntime-web/wasm'
import wasmUrl from '../../../node_modules/onnxruntime-web/dist/ort-wasm-simd-threaded.wasm?url'
import { analyzeTrackSegment, planAutoMix, type TrackSegmentAnalysis } from '../../shared/automix'

env.wasm.numThreads = 1
env.wasm.wasmPaths = { wasm: new URL(wasmUrl, self.location.href).href }

export interface AnalysisInput {
  samples: Float32Array
  side?: Float32Array
  cacheKey?: string
  windowStartSec: number
  trackDurationSec: number
}

function peaks(logits: Float32Array) {
  const times: number[] = []
  for (let i = 0; i < logits.length; i++) {
    if (logits[i] <= 0) continue
    const max = Math.max(...logits.subarray(Math.max(0, i - 3), i + 4))
    if (logits[i] === max && (!times.length || i / 50 - times.at(-1)! > 0.08)) times.push(i / 50)
  }
  return times
}

async function predict([frontend, tracker]: InferenceSession[], samples: Float32Array) {
  const { mel } = await frontend.run({ audio: new Tensor('float32', samples, [1, samples.length]) })
  const rows = mel.dims[0]
  const beat = new Float32Array(rows)
  const downbeat = new Float32Array(rows)
  // Overlap the two windows around the midpoint and discard edge predictions.
  const split = Math.ceil(rows / 2)
  const windows = rows <= 1500 ? [[0, rows]] : [[0, split + 100], [split - 100, rows]]
  for (const [start, end] of windows) {
    const data = (mel.data as Float32Array).subarray(128 * start, 128 * end)
    const result = await tracker.run({ mel: new Tensor('float32', data, [1, end - start, 128]) })
    const skip = start ? 100 : 0
    beat.set((result.beat_logits.data as Float32Array).subarray(skip), start + skip)
    downbeat.set((result.downbeat_logits.data as Float32Array).subarray(skip), start + skip)
  }
  return { beats: peaks(beat), downbeats: peaks(downbeat) }
}

interface Job {
  id: number
  tail: AnalysisInput
  head: AnalysisInput
  models: Uint8Array[] | null
  fade: number
}

let cachedSessions: Promise<InferenceSession[]> | null = null
const analysisCache = new Map<string, TrackSegmentAnalysis>()
const MAX_CACHE = 16

function getCached(key: string | undefined) {
  if (!key) return undefined
  const hit = analysisCache.get(key)
  if (!hit) return undefined
  analysisCache.delete(key)
  analysisCache.set(key, hit)
  return hit
}

function setCached(key: string | undefined, value: TrackSegmentAnalysis) {
  if (!key) return
  analysisCache.delete(key)
  analysisCache.set(key, value)
  if (analysisCache.size > MAX_CACHE) {
    const oldest = analysisCache.keys().next().value
    if (oldest !== undefined) analysisCache.delete(oldest)
  }
}

async function getSessions(models: Uint8Array[] | null): Promise<InferenceSession[] | null> {
  if (cachedSessions) {
    try { return await cachedSessions } catch { cachedSessions = null }
  }
  if (!models?.length) return null
  cachedSessions = Promise.all(models.map(bytes => InferenceSession.create(bytes, { executionProviders: ['wasm'] })))
  try {
    return await cachedSessions
  } catch (reason) {
    cachedSessions = null
    console.warn('Beat This! unavailable, using spectral flux', reason)
    return null
  }
}

async function analyzeOne(
  input: AnalysisInput,
  role: 'outgoing' | 'incoming',
  sessions: InferenceSession[] | null,
): Promise<TrackSegmentAnalysis> {
  const key = input.cacheKey ? `${input.cacheKey}:${sessions ? 'ai' : 'dsp'}` : undefined
  const hit = getCached(key)
  if (hit) return hit
  const prediction = sessions ? await predict(sessions, input.samples) : undefined
  const analysis = analyzeTrackSegment(input.samples, {
    side22k: input.side,
    windowStartSec: input.windowStartSec,
    trackDurationSec: input.trackDurationSec,
    role,
    prediction,
  })
  setCached(key, analysis)
  return analysis
}

self.onmessage = async ({ data: { id, tail, head, models, fade } }: MessageEvent<Job>) => {
  try {
    const sessions = await getSessions(models)
    const [outgoing, incoming] = await Promise.all([
      analyzeOne(tail, 'outgoing', sessions),
      analyzeOne(head, 'incoming', sessions),
    ])
    const plan = planAutoMix(outgoing, incoming, { fallbackCrossfadeSec: fade })
    self.postMessage({ id, plan, ai: !!sessions })
  } catch (reason) {
    const message = reason instanceof Error ? reason.message : String(reason)
    self.postMessage({ id, error: message })
  }
}
