import { env, InferenceSession, Tensor } from 'onnxruntime-web/wasm'
import wasmUrl from '../../../node_modules/onnxruntime-web/dist/ort-wasm-simd-threaded.wasm?url'
import { analyzeTrackSegment, planAutoMix } from '../../shared/automix'

env.wasm.numThreads = 1
env.wasm.wasmPaths = { wasm: new URL(wasmUrl, self.location.href).href }

export interface AnalysisInput {
  samples: Float32Array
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
  tail: AnalysisInput
  head: AnalysisInput
  models: Uint8Array[] | null
  fade: number
}

self.onmessage = async ({ data: { tail, head, models, fade } }: MessageEvent<Job>) => {
  let predictions: [{ beats: number[]; downbeats: number[] }, { beats: number[]; downbeats: number[] }] | undefined
  if (models) {
    try {
      const sessions = await Promise.all(models.map(bytes => InferenceSession.create(bytes, { executionProviders: ['wasm'] })))
      predictions = [await predict(sessions, tail.samples), await predict(sessions, head.samples)]
    } catch (reason) {
      console.warn('Beat This! unavailable, using spectral flux', reason)
    }
  }
  const outgoing = analyzeTrackSegment(tail.samples, { ...tail, role: 'outgoing', prediction: predictions?.[0] })
  const incoming = analyzeTrackSegment(head.samples, { ...head, role: 'incoming', prediction: predictions?.[1] })
  const plan = planAutoMix(outgoing, incoming, { fallbackCrossfadeSec: fade })
  self.postMessage({ plan, ai: !!predictions })
}
