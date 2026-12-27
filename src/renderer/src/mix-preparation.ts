import createStretch from 'signalsmith-stretch'
import stretchUrl from 'signalsmith-stretch?url'
import { attackOffset, AUTOMIX_SAMPLE_RATE, AUTOMIX_WINDOW_SECONDS, type AutoMixPlan } from '../../shared/automix'
import type { AnalysisInput } from './mix-worker'

createStretch.moduleUrl = stretchUrl

interface AnalysisResult {
  plan: AutoMixPlan
  ai: boolean
}

export interface PreparedMix extends AnalysisResult {
  outgoing: AudioBuffer
  offset: number
  incoming: AudioBuffer
  rampSec?: number
}

interface WorkerResponse {
  id: number
  plan?: AutoMixPlan
  ai?: boolean
  error?: string
}

let sharedWorker: Worker | null = null
let workerSessionsReady = false
let nextJobId = 1
const pendingJobs = new Map<number, { resolve: (value: AnalysisResult) => void, reject: (reason: unknown) => void }>()

function resetWorker(reason: unknown) {
  sharedWorker?.terminate()
  sharedWorker = null
  workerSessionsReady = false
  for (const job of pendingJobs.values()) job.reject(reason)
  pendingJobs.clear()
}

function getWorker(): Worker {
  if (sharedWorker) return sharedWorker
  const worker = new Worker(new URL('./mix-worker.ts', import.meta.url), { type: 'module' })
  worker.onmessage = (event: MessageEvent<WorkerResponse>) => {
    const { id, plan, ai, error } = event.data
    const pending = pendingJobs.get(id)
    if (!pending) return
    pendingJobs.delete(id)
    if (error || !plan) {
      pending.reject(new Error(error || 'AutoMix analysis failed'))
      return
    }
    if (ai) workerSessionsReady = true
    pending.resolve({ plan, ai: !!ai })
  }
  worker.onerror = event => resetWorker(new Error(event.message || 'AutoMix worker crashed'))
  sharedWorker = worker
  return worker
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

async function analyze(tail: AnalysisInput, head: AnalysisInput, fade: number, signal: AbortSignal) {
  const models = workerSessionsReady ? null : await window.music.beatModels().catch(() => null)
  signal.throwIfAborted()
  const worker = getWorker()
  const id = nextJobId++
  return new Promise<AnalysisResult>((resolve, reject) => {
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
    const transfer: Transferable[] = [tail.samples.buffer, head.samples.buffer]
    if (tail.side) transfer.push(tail.side.buffer)
    if (head.side) transfer.push(head.side.buffer)
    if (models) transfer.push(...models.map(model => model.buffer))
    worker.postMessage({ id, tail, head, models, fade }, transfer)
  })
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

export async function prepareMix(
  context: AudioContext, current: string, duration: number, next: string, nextDuration: number,
  fade: number, signal: AbortSignal,
): Promise<PreparedMix> {
  const [tail, head] = await Promise.all([
    decode(context, current, duration, 'tail'),
    decode(context, next, nextDuration, 'head'),
  ])
  signal.throwIfAborted()
  const { plan, ai } = await analyze(tail.input, head.input, fade, signal)
  signal.throwIfAborted()
  const offset = plan.outStartSec - (duration - tail.buffer.duration)
  if (offset < 0.45 || offset + plan.durationSec * plan.outPlaybackRate > tail.buffer.duration
      || plan.inStartSec + plan.durationSec + 1 > head.buffer.duration) throw new Error('Insufficient overlap')
  const deck = Math.abs(plan.outPlaybackRate - 1) > 0.0001
    ? await stretch(tail.buffer, offset, head.buffer, plan)
    : { outgoing: tail.buffer, offset, rampSec: 0 }
  return { plan, ai, ...deck, incoming: head.buffer }
}
