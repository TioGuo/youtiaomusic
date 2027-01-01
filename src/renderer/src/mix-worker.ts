import { env, InferenceSession, Tensor } from 'onnxruntime-web/wasm'
import wasmUrl from '../../../node_modules/onnxruntime-web/dist/ort-wasm-simd-threaded.wasm?url'
import {
  analyzeTrackSegment,
  planAutoMix,
  type TrackMixFeature,
  type TrackSegmentAnalysis,
} from '../../shared/automix'
import { MDX_DIM_F, MDX_DIM_T, MDX_SAMPLE_RATE, separateVocalChunks } from '../../shared/mdx-stft'
import { separateFourStemsDsp } from '../../shared/stem-four'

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

type AnalyzeJob = {
  type?: 'analyze'
  id: number
  tail: AnalysisInput
  head: AnalysisInput
  models: Uint8Array[] | null
  fade: number
}

type SeparateJob = {
  type: 'separate'
  id: number
  left: Float32Array
  right: Float32Array
  stemModel: Uint8Array | null
}

type SeparateFourJob = {
  type: 'separate4'
  id: number
  outLeft: Float32Array
  outRight: Float32Array
  inLeft: Float32Array
  inRight: Float32Array
  sampleRate: number
  stemModel: Uint8Array | null
  runAiOnIncoming?: boolean
}

type WorkerJob = AnalyzeJob | SeparateJob | SeparateFourJob

let cachedSessions: Promise<InferenceSession[]> | null = null
let cachedStemSession: Promise<InferenceSession> | null = null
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

async function getStemSession(bytes: Uint8Array | null): Promise<InferenceSession | null> {
  if (cachedStemSession) {
    try { return await cachedStemSession } catch { cachedStemSession = null }
  }
  if (!bytes?.byteLength) return null
  cachedStemSession = InferenceSession.create(bytes, { executionProviders: ['wasm'] })
  try {
    return await cachedStemSession
  } catch (reason) {
    cachedStemSession = null
    console.warn('Stem separation model unavailable', reason)
    return null
  }
}

function featureOf(analysis: TrackSegmentAnalysis): TrackMixFeature | undefined {
  if (analysis.bpm <= 0 || !analysis.key) return undefined
  return {
    bpm: analysis.bpm,
    camelotNumber: analysis.key.camelotNumber,
    camelotMode: analysis.key.camelotMode,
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

self.onmessage = async ({ data }: MessageEvent<WorkerJob>) => {
  try {
    if (data.type === 'separate4') {
      const session = await getStemSession(data.stemModel)
      let outPreVocals: { left: Float32Array; right: Float32Array } | undefined
      let inPreVocals: { left: Float32Array; right: Float32Array } | undefined
      if (session && data.sampleRate === MDX_SAMPLE_RATE) {
        const inputName = session.inputNames[0]
        const outputName = session.outputNames[0]
        const runChunk = async (spec: Float32Array) => {
          const out = await session.run({ [inputName]: new Tensor('float32', spec, [1, 4, MDX_DIM_F, MDX_DIM_T]) })
          return out[outputName].data as Float32Array
        }
        const outSep = await separateVocalChunks(data.outLeft, data.outRight, runChunk)
        outPreVocals = { left: outSep.vocalsLeft, right: outSep.vocalsRight }
        if (data.runAiOnIncoming && data.inLeft.length <= MDX_SAMPLE_RATE * 10) {
          const inSep = await separateVocalChunks(data.inLeft, data.inRight, runChunk)
          inPreVocals = { left: inSep.vocalsLeft, right: inSep.vocalsRight }
        }
      }
      const outStems = separateFourStemsDsp(data.outLeft, data.outRight, data.sampleRate, outPreVocals)
      const inStems = separateFourStemsDsp(data.inLeft, data.inRight, data.sampleRate, inPreVocals)
      const transfer: Transferable[] = [
        outStems.drums.left.buffer, outStems.drums.right.buffer,
        outStems.bass.left.buffer, outStems.bass.right.buffer,
        outStems.vocals.left.buffer, outStems.vocals.right.buffer,
        outStems.other.left.buffer, outStems.other.right.buffer,
        inStems.drums.left.buffer, inStems.drums.right.buffer,
        inStems.bass.left.buffer, inStems.bass.right.buffer,
        inStems.vocals.left.buffer, inStems.vocals.right.buffer,
        inStems.other.left.buffer, inStems.other.right.buffer,
      ]
      self.postMessage(
        { id: data.id, outStems, inStems, aiVocals: !!outPreVocals },
        { transfer },
      )
      return
    }

    if (data.type === 'separate') {
      const session = await getStemSession(data.stemModel)
      if (!session) {
        self.postMessage({ id: data.id, error: 'Stem model unavailable' })
        return
      }
      const inputName = session.inputNames[0]
      const outputName = session.outputNames[0]
      const separated = await separateVocalChunks(data.left, data.right, async spec => {
        const out = await session.run({ [inputName]: new Tensor('float32', spec, [1, 4, MDX_DIM_F, MDX_DIM_T]) })
        return out[outputName].data as Float32Array
      })
      self.postMessage(
        { id: data.id, ...separated },
        {
          transfer: [
            separated.vocalsLeft.buffer,
            separated.vocalsRight.buffer,
            separated.instLeft.buffer,
            separated.instRight.buffer,
          ],
        },
      )
      return
    }

    const sessions = await getSessions(data.models)
    const [outgoing, incoming] = await Promise.all([
      analyzeOne(data.tail, 'outgoing', sessions),
      analyzeOne(data.head, 'incoming', sessions),
    ])
    const plan = planAutoMix(outgoing, incoming, { fallbackCrossfadeSec: data.fade })
    self.postMessage({
      id: data.id,
      plan,
      ai: !!sessions,
      outFeature: featureOf(outgoing),
      inFeature: featureOf(incoming),
    })
  } catch (reason) {
    const message = reason instanceof Error ? reason.message : String(reason)
    self.postMessage({ id: data.id, error: message })
  }
}
