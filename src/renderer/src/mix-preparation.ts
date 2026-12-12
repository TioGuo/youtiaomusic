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
}

async function decode(context: AudioContext, url: string, duration: number, edge: 'head' | 'tail') {
  const bytes = await window.music.streamSegment(url, edge, duration)
  if (!bytes) throw new Error('Audio range unavailable')
  const buffer = await context.decodeAudioData(bytes.slice().buffer)
  if (buffer.duration < 12 || buffer.duration > duration + 1) throw new Error('Invalid segment')
  const span = Math.min(buffer.duration, AUTOMIX_WINDOW_SECONDS)
  const offset = edge === 'tail' ? buffer.duration - span : 0
  const mono = new OfflineAudioContext(1, Math.floor(span * AUTOMIX_SAMPLE_RATE), AUTOMIX_SAMPLE_RATE)
  const source = mono.createBufferSource()
  source.buffer = buffer
  source.connect(mono.destination)
  source.start(0, offset)
  const rendered = await mono.startRendering()
  const input = {
    samples: rendered.getChannelData(0),
    windowStartSec: edge === 'tail' ? duration - span : 0,
    trackDurationSec: duration,
  }
  return { input, buffer }
}

async function analyze(tail: AnalysisInput, head: AnalysisInput, fade: number, signal: AbortSignal) {
  const models = await window.music.beatModels().catch(() => null)
  signal.throwIfAborted()
  const worker = new Worker(new URL('./mix-worker.ts', import.meta.url), { type: 'module' })
  const promise = new Promise<AnalysisResult>((resolve, reject) => {
    worker.onmessage = event => resolve(event.data)
    worker.onerror = event => reject(new Error(event.message))
    signal.addEventListener('abort', () => reject(signal.reason), { once: true })
    worker.postMessage({ tail, head, models, fade }, [
      tail.samples.buffer, head.samples.buffer, ...(models ?? []).map(model => model.buffer),
    ])
  })
  return promise.finally(() => worker.terminate())
}

function residualDelay(buffer: AudioBuffer, first: number, bpm: number, duration: number) {
  const beats = Array.from({ length: Math.floor(duration * bpm / 60) }, (_, i) => first + 60 * i / bpm)
  return attackOffset(buffer.getChannelData(0), beats, buffer.sampleRate, 0.012)
}

// Render ahead so time stretching cannot stall the live playback thread.
async function stretch(buffer: AudioBuffer, offset: number, incoming: AudioBuffer, plan: AutoMixPlan) {
  const rate = plan.outPlaybackRate
  const preRoll = 0.4
  const frames = Math.ceil((plan.durationSec + preRoll + 0.02) * buffer.sampleRate)
  const offline = new OfflineAudioContext(2, frames, buffer.sampleRate)
  const node = await createStretch(offline)
  node.connect(offline.destination)
  const channels = Array.from({ length: buffer.numberOfChannels }, (_, i) => buffer.getChannelData(i))
  await node.addBuffers(channels)
  await node.start(0, offset - preRoll * rate, undefined, rate)
  const outgoing = await offline.startRendering()
  node.disconnect()
  node.port.close()
  // Phase vocoding can shift transients. Correct only a repeatable small residual.
  const tail = residualDelay(outgoing, preRoll, plan.bpmOut * rate, plan.durationSec)
  const head = residualDelay(incoming, plan.inStartSec, plan.bpmIn, plan.durationSec)
  const delta = tail !== null && head !== null ? tail - head : 0
  return { outgoing, offset: preRoll + (Math.abs(delta) <= 0.008 ? delta : 0) }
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
    : { outgoing: tail.buffer, offset }
  return { plan, ai, ...deck, incoming: head.buffer }
}
