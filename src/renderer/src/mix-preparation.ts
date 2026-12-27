import createStretch from 'signalsmith-stretch'
import stretchUrl from 'signalsmith-stretch?url'
import {
  attackOffset,
  AUTOMIX_SAMPLE_RATE,
  AUTOMIX_WINDOW_SECONDS,
  type AutoMixPlan,
  type TrackMixFeature,
} from '../../shared/automix'
import { MDX_MAX_SECONDS, MDX_SAMPLE_RATE } from '../../shared/mdx-stft'
import type { AnalysisInput } from './mix-worker'

createStretch.moduleUrl = stretchUrl

interface AnalysisResult {
  plan: AutoMixPlan
  ai: boolean
  outFeature?: TrackMixFeature
  inFeature?: TrackMixFeature
}

interface SeparationResult {
  vocalsLeft: Float32Array
  vocalsRight: Float32Array
  instLeft: Float32Array
  instRight: Float32Array
}

export interface PreparedMix extends AnalysisResult {
  outgoing: AudioBuffer
  offset: number
  incoming: AudioBuffer
  rampSec?: number
  outgoingInstrumental?: AudioBuffer
  outgoingVocals?: AudioBuffer
  stem?: boolean
}

interface WorkerResponse {
  id: number
  plan?: AutoMixPlan
  ai?: boolean
  outFeature?: TrackMixFeature
  inFeature?: TrackMixFeature
  vocalsLeft?: Float32Array
  vocalsRight?: Float32Array
  instLeft?: Float32Array
  instRight?: Float32Array
  error?: string
}

let sharedWorker: Worker | null = null
let workerSessionsReady = false
let workerStemReady = false
let nextJobId = 1
const pendingJobs = new Map<number, { resolve: (value: WorkerResponse) => void, reject: (reason: unknown) => void }>()

function resetWorker(reason: unknown) {
  sharedWorker?.terminate()
  sharedWorker = null
  workerSessionsReady = false
  workerStemReady = false
  for (const job of pendingJobs.values()) job.reject(reason)
  pendingJobs.clear()
}

function getWorker(): Worker {
  if (sharedWorker) return sharedWorker
  const worker = new Worker(new URL('./mix-worker.ts', import.meta.url), { type: 'module' })
  worker.onmessage = (event: MessageEvent<WorkerResponse>) => {
    const response = event.data
    const pending = pendingJobs.get(response.id)
    if (!pending) return
    pendingJobs.delete(response.id)
    if (response.error) {
      pending.reject(new Error(response.error))
      return
    }
    if (response.ai) workerSessionsReady = true
    if (response.vocalsLeft) workerStemReady = true
    pending.resolve(response)
  }
  worker.onerror = event => resetWorker(new Error(event.message || 'AutoMix worker crashed'))
  sharedWorker = worker
  return worker
}

function callWorker(message: Record<string, unknown>, transfer: Transferable[], signal: AbortSignal) {
  const worker = getWorker()
  const id = nextJobId++
  return new Promise<WorkerResponse>((resolve, reject) => {
    const onAbort = () => {
      pendingJobs.delete(id)
      reject(signal.reason)
    }
    signal.addEventListener('abort', onAbort, { once: true })
    pendingJobs.set(id, {
      resolve: value => {
        signal.removeEventListener('abort', onAbort)
        resolve(value)
      },
      reject: reason => {
        signal.removeEventListener('abort', onAbort)
        reject(reason)
      },
    })
    worker.postMessage({ ...message, id }, transfer)
  })
}

async function decode(context: AudioContext, url: string, duration: number, edge: 'head' | 'tail') {
  const bytes = await window.music.streamSegment(url, edge, duration)
  if (!bytes) throw new Error('Audio range unavailable')
  const buffer = await context.decodeAudioData(bytes.slice().buffer)
  if (buffer.duration < 12 || buffer.duration > duration + 1) throw new Error('Invalid segment')
  const span = Math.min(buffer.duration, AUTOMIX_WINDOW_SECONDS)
  const offset = edge === 'tail' ? buffer.duration - span : 0
  const channels = buffer.numberOfChannels >= 2 ? 2 : 1
  const resampler = new OfflineAudioContext(channels, Math.floor(span * AUTOMIX_SAMPLE_RATE), AUTOMIX_SAMPLE_RATE)
  const source = resampler.createBufferSource()
  source.buffer = buffer
  source.connect(resampler.destination)
  source.start(0, offset)
  const rendered = await resampler.startRendering()

  let samples: Float32Array
  let side: Float32Array | undefined
  if (channels >= 2) {
    const left = rendered.getChannelData(0)
    const right = rendered.getChannelData(1)
    samples = new Float32Array(left.length)
    side = new Float32Array(left.length)
    for (let i = 0; i < left.length; i++) {
      samples[i] = 0.5 * (left[i] + right[i])
      side[i] = 0.5 * (left[i] - right[i])
    }
  } else {
    samples = rendered.getChannelData(0)
  }

  const input: AnalysisInput = {
    samples,
    side,
    cacheKey: `${url}|${edge}|${Math.round(duration * 10)}`,
    windowStartSec: edge === 'tail' ? duration - span : 0,
    trackDurationSec: duration,
  }
  return { input, buffer }
}

async function analyze(tail: AnalysisInput, head: AnalysisInput, fade: number, signal: AbortSignal): Promise<AnalysisResult> {
  const models = workerSessionsReady ? null : await window.music.beatModels().catch(() => null)
  signal.throwIfAborted()
  const transfer: Transferable[] = [tail.samples.buffer, head.samples.buffer]
  if (tail.side) transfer.push(tail.side.buffer)
  if (head.side) transfer.push(head.side.buffer)
  if (models) transfer.push(...models.map(model => model.buffer))
  const res = await callWorker({ type: 'analyze', tail, head, models, fade }, transfer, signal)
  if (!res.plan) throw new Error('AutoMix analysis failed')
  return { plan: res.plan, ai: !!res.ai, outFeature: res.outFeature, inFeature: res.inFeature }
}

function residualDelay(buffer: AudioBuffer, first: number, bpm: number, duration: number) {
  const beats = Array.from({ length: Math.floor(duration * bpm / 60) }, (_, i) => first + 60 * i / bpm)
  return attackOffset(buffer.getChannelData(0), beats, buffer.sampleRate, 0.012)
}

// Render ahead so time stretching cannot stall the live playback thread.
// When tempo differs noticeably, ramp smoothly from 1.0x into the target rate before
// the downbeat so the listener never hears an abrupt speed jump at handover.
async function stretch(buffer: AudioBuffer, offset: number, incoming: AudioBuffer, plan: AutoMixPlan) {
  const rate = plan.outPlaybackRate
  const preRoll = 0.35
  const beatSec = 60 / Math.max(60, plan.bpmOut || 120)
  const wantedRamp = Math.abs(rate - 1) > 0.012 ? Math.min(1.6, Math.max(0.8, 2 * beatSec)) : 0
  const maxRamp = Math.max(0, (offset - preRoll - 0.1) / ((1 + rate) / 2))
  const rampSec = wantedRamp > 0 && maxRamp >= 0.6 ? Math.min(wantedRamp, maxRamp) : 0
  const deltaIn = rampSec * (1 + rate) / 2
  const startInput = offset - preRoll - deltaIn
  const downbeatOut = preRoll + rampSec
  const frames = Math.ceil((downbeatOut + plan.durationSec + 0.08) * buffer.sampleRate)
  const offline = new OfflineAudioContext(2, frames, buffer.sampleRate)
  const node = await createStretch(offline)
  node.connect(offline.destination)
  const channels = Array.from({ length: buffer.numberOfChannels }, (_, i) => buffer.getChannelData(i))
  await node.addBuffers(channels)
  if (rampSec > 0 && typeof node.schedule === 'function') {
    await node.schedule({ active: true, output: 0, input: startInput, rate: 1 })
    const steps = 16
    for (let i = 0; i < steps; i++) {
      const u = (i + 0.5) / steps
      const eased = 0.5 * (1 - Math.cos(Math.PI * u))
      await node.schedule({ output: preRoll + (i / steps) * rampSec, rate: 1 + (rate - 1) * eased })
    }
    await node.schedule({ output: downbeatOut, rate })
  } else {
    await node.start(0, offset - preRoll * rate, undefined, rate)
  }
  const outgoing = await offline.startRendering()
  node.disconnect()
  node.port.close()
  // Phase vocoding can shift transients. Correct only a repeatable small residual.
  const tail = residualDelay(outgoing, downbeatOut, plan.bpmOut * rate, plan.durationSec)
  const head = residualDelay(incoming, plan.inStartSec, plan.bpmIn, plan.durationSec)
  const delta = tail !== null && head !== null ? tail - head : 0
  return { outgoing, offset: downbeatOut + (Math.abs(delta) <= 0.008 ? delta : 0), rampSec }
}

async function resampleBuffer(buffer: AudioBuffer, startSec: number, durationSec: number, targetRate: number) {
  const frames = Math.max(1, Math.round(durationSec * targetRate))
  const offline = new OfflineAudioContext(2, frames, targetRate)
  const src = offline.createBufferSource()
  src.buffer = buffer
  src.connect(offline.destination)
  src.start(0, startSec, durationSec)
  return offline.startRendering()
}

async function stereoToBuffer(
  context: AudioContext,
  left: Float32Array,
  right: Float32Array,
  sourceRate: number,
  targetRate: number,
): Promise<AudioBuffer> {
  const raw = context.createBuffer(2, left.length, sourceRate)
  raw.copyToChannel(Float32Array.from(left), 0)
  raw.copyToChannel(Float32Array.from(right), 1)
  if (sourceRate === targetRate) return raw
  return resampleBuffer(raw, 0, raw.duration, targetRate)
}

// Stage 2 (opt-in): separate up to 16 s of the outgoing overlap into vocals + instrumental
// using cached UVR_MDXNET_3_9662.onnx so Track A's vocals exit cleanly before Track B enters.
export async function separateOutgoingStems(
  context: AudioContext,
  mix: PreparedMix,
  signal: AbortSignal,
): Promise<boolean> {
  const stemFiles = workerStemReady ? null : await window.music.stemModels?.().catch(() => null)
  if (!workerStemReady && !stemFiles?.length) return false
  signal.throwIfAborted()

  const ramp = Math.max(0, mix.rampSec ?? 0)
  const sliceStart = Math.max(0, mix.offset - 0.1)
  const sliceDur = Math.min(MDX_MAX_SECONDS, Math.max(1, mix.outgoing.duration - sliceStart))
  if (sliceDur < 1.5) return false

  const resampled = await resampleBuffer(mix.outgoing, sliceStart, sliceDur, MDX_SAMPLE_RATE)
  signal.throwIfAborted()
  const left = Float32Array.from(resampled.getChannelData(0))
  const right = Float32Array.from(resampled.getChannelData(resampled.numberOfChannels > 1 ? 1 : 0))
  const stemModel = stemFiles?.[0] ? new Uint8Array(stemFiles[0]) : null
  const transfer: Transferable[] = [left.buffer, right.buffer]
  if (stemModel) transfer.push(stemModel.buffer)

  const res = await callWorker({ type: 'separate', left, right, stemModel }, transfer, signal) as WorkerResponse & Partial<SeparationResult>
  signal.throwIfAborted()
  if (!res.vocalsLeft || !res.vocalsRight || !res.instLeft || !res.instRight) return false

  const sr = mix.outgoing.sampleRate
  const [vocSlice, instSlice] = await Promise.all([
    stereoToBuffer(context, res.vocalsLeft, res.vocalsRight, MDX_SAMPLE_RATE, sr),
    stereoToBuffer(context, res.instLeft, res.instRight, MDX_SAMPLE_RATE, sr),
  ])
  signal.throwIfAborted()

  const fullLen = mix.outgoing.length
  const fullInst = context.createBuffer(2, fullLen, sr)
  const fullVoc = context.createBuffer(2, fullLen, sr)
  const insertAt = Math.round(sliceStart * sr)
  const blendLen = Math.min(Math.round(0.06 * sr), Math.floor(vocSlice.length / 4))

  for (let ch = 0; ch < 2; ch++) {
    const src = mix.outgoing.getChannelData(Math.min(ch, mix.outgoing.numberOfChannels - 1))
    const instDst = fullInst.getChannelData(ch)
    const vocDst = fullVoc.getChannelData(ch)
    // Before the separated overlap (including takeover + tempo ramp), keep full unmodified mix in instDst.
    instDst.set(src.subarray(0, Math.min(insertAt, fullLen)), 0)
    const vSrc = vocSlice.getChannelData(ch)
    const iSrc = instSlice.getChannelData(ch)
    const copyLen = Math.min(vSrc.length, fullLen - insertAt)
    for (let i = 0; i < copyLen; i++) {
      const t = i < blendLen ? i / Math.max(1, blendLen) : 1
      instDst[insertAt + i] = src[insertAt + i] * (1 - t) + iSrc[i] * t
      vocDst[insertAt + i] = vSrc[i] * t
    }
    const tailAt = insertAt + copyLen
    if (tailAt < fullLen) {
      instDst.set(src.subarray(tailAt), tailAt)
    }
  }

  void ramp
  mix.outgoingInstrumental = fullInst
  mix.outgoingVocals = fullVoc
  mix.stem = true
  return true
}

export async function prepareMix(
  context: AudioContext, current: string, duration: number, next: string, nextDuration: number,
  fade: number, signal: AbortSignal,
): Promise<PreparedMix> {
  const [tail, head] = await Promise.all([
    decode(context, current, duration, 'tail'),
    decode(context, next, nextDuration, 'head'),
  ])
  signal.throwIfAborted()
  const { plan, ai, outFeature, inFeature } = await analyze(tail.input, head.input, fade, signal)
  signal.throwIfAborted()
  const offset = plan.outStartSec - (duration - tail.buffer.duration)
  if (offset < 0.45 || offset + plan.durationSec * plan.outPlaybackRate > tail.buffer.duration
      || plan.inStartSec + plan.durationSec + 1 > head.buffer.duration) throw new Error('Insufficient overlap')
  const deck = Math.abs(plan.outPlaybackRate - 1) > 0.0001
    ? await stretch(tail.buffer, offset, head.buffer, plan)
    : { outgoing: tail.buffer, offset, rampSec: 0 }
  return { plan, ai, outFeature, inFeature, ...deck, incoming: head.buffer }
}
