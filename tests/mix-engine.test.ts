import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { MixEngine } from '../src/renderer/src/mix-engine.ts'
import type { PreparedMix } from '../src/renderer/src/mix-preparation'

const mix: PreparedMix = {
  plan: {
    kind: 'beatmatch', outStartSec: 42, inStartSec: 1, durationSec: 8, outPlaybackRate: 1.04,
    bassSwapProgress: 0.5, loudnessRatio: 1, bpmOut: 120, bpmIn: 125, harmonicSim: 0.8,
  },
  incoming: { duration: 40 } as AudioBuffer, outgoing: {} as AudioBuffer, offset: 0.4, ai: true,
}

function fixture() {
  const starts: number[][] = []
  const filters: { type: string, frequency: { value: number } }[] = []
  const delays: { delayTime: { value: number } }[] = []
  const parameter = () => ({
    value: 1, setValueAtTime() {}, linearRampToValueAtTime() {}, exponentialRampToValueAtTime() {},
    cancelScheduledValues() {}, setValueCurveAtTime() {},
  })
  const node = () => ({
    type: '', gain: parameter(), frequency: parameter(), Q: parameter(), delayTime: parameter(),
    connect: (target: unknown) => target, disconnect() {},
    start: (...args: number[]) => starts.push(args), stop() {}, onended: null as (() => void) | null,
  })
  const sources: ReturnType<typeof node>[] = []
  const context = {
    currentTime: 10, state: 'running', createMediaElementSource: node, createGain: node,
    createWaveShaper: node,
    createBiquadFilter() {
      const f = node()
      filters.push(f)
      return f
    },
    createDelay() {
      const d = node()
      delays.push(d)
      return d
    },
    createBufferSource() {
      const source = node()
      sources.push(source)
      return source
    },
  }
  const audio = { currentTime: 41, paused: false, readyState: 4, playbackRate: 1 } as HTMLAudioElement
  const engine = new MixEngine(audio, context as unknown as AudioContext)
  return { engine, audio, context, starts, sources, filters, delays }
}

test('two decks share a downbeat, advance only once, and release at normal speed', t => {
  t.mock.timers.enable({ apis: ['setInterval'] })
  const { engine, audio, context, starts, sources } = fixture()
  let advances = 0
  const accept = () => ++advances === 1
  assert.ok(engine.schedule(mix, accept))
  assert.equal(engine.schedule(mix, accept), false)
  assert.equal(starts[0][0] + 0.15, starts[1][0])
  assert.equal(starts[1][1], 1)
  context.currentTime = 11
  t.mock.timers.tick(40)
  assert.equal(engine.position, 1)
  audio.currentTime = 0.9
  t.mock.timers.tick(40)
  assert.ok(audio.playbackRate > 1)
  context.currentTime = 19
  audio.currentTime = 9
  t.mock.timers.tick(40)
  sources[1].onended?.()
  assert.equal(engine.active, false)
  assert.equal(audio.playbackRate, 1)
  assert.equal(advances, 1)
})

test('seeking, a stale queue, and manual cancellation cannot leave a second deck playing', t => {
  t.mock.timers.enable({ apis: ['setInterval'] })
  const { engine, audio, context } = fixture()
  let calls = 0
  const stale = () => { calls++; return false }
  assert.ok(engine.schedule(mix, stale))
  audio.currentTime = 20
  t.mock.timers.tick(40)
  assert.equal(engine.active, false)
  audio.currentTime = 41
  assert.ok(engine.schedule(mix, stale))
  context.currentTime = 11
  t.mock.timers.tick(40)
  assert.equal(engine.active, false)
  assert.ok(engine.schedule(mix, stale))
  engine.cancel()
  context.currentTime = 12
  t.mock.timers.tick(120)
  assert.equal(calls, 1)
  assert.equal(engine.position, undefined)
})

test('a prepared mix can be scheduled again after a seek or buffering interruption', t => {
  t.mock.timers.enable({ apis: ['setInterval'] })
  const { engine, audio, context, starts } = fixture()
  const advance = t.mock.fn(() => true)
  assert.ok(engine.schedule(mix, advance))
  Object.assign(audio, { seeking: true, readyState: 2, currentTime: 36 })
  t.mock.timers.tick(40)
  assert.equal(engine.active, false)
  assert.equal(engine.schedule(mix, advance), false)
  Object.assign(audio, { seeking: false, readyState: 4, currentTime: 41, paused: true })
  assert.equal(engine.schedule(mix, advance), false)
  Object.assign(audio, { paused: false })
  context.currentTime = 16
  assert.ok(engine.schedule(mix, advance))
  assert.equal(starts[3][0], 17)
  context.currentTime = 17
  t.mock.timers.tick(40)
  assert.equal(advance.mock.callCount(), 1)
  engine.cancel()
})

test('AutoMix indicator covers only the audible overlap, even when the next stream is buffering', t => {
  t.mock.timers.enable({ apis: ['setInterval'] })
  const { engine, context, audio } = fixture()
  const changes: boolean[] = []
  assert.ok(engine.schedule(mix, () => true, value => changes.push(value)))
  t.mock.timers.tick(40)
  assert.deepEqual(changes, [])
  context.currentTime = 11
  t.mock.timers.tick(40)
  Object.assign(audio, { readyState: 2 })
  context.currentTime = 18.9
  t.mock.timers.tick(80)
  assert.deepEqual(changes, [true])
  context.currentTime = 19
  t.mock.timers.tick(80)
  assert.equal(engine.active, true)
  assert.deepEqual(changes, [true, false])
  engine.cancel()
  assert.equal(changes.length, 2)
})

test('a rejected transition stays dark and cancelling a live mix clears the indicator', t => {
  t.mock.timers.enable({ apis: ['setInterval'] })
  const { engine, context } = fixture()
  const changes: boolean[] = []
  const report = (value: boolean) => changes.push(value)
  assert.ok(engine.schedule(mix, () => false, report))
  context.currentTime = 11
  t.mock.timers.tick(40)
  assert.deepEqual(changes, [])
  assert.ok(engine.schedule(mix, () => true, report))
  context.currentTime = 12
  t.mock.timers.tick(40)
  assert.deepEqual(changes, [true])
  engine.cancel()
  assert.deepEqual(changes, [true, false])
})

test('the muted stream converges without overshooting on one-second background ticks', t => {
  t.mock.timers.enable({ apis: ['setInterval'] })
  const { engine, audio, context } = fixture()
  assert.ok(engine.schedule(mix, () => true))
  context.currentTime = 11
  t.mock.timers.tick(40)
  audio.currentTime = 0.85
  for (let second = 0; second < 8; second++) {
    t.mock.timers.tick(40)
    assert.ok(audio.playbackRate >= 1)
    audio.currentTime += audio.playbackRate
    context.currentTime++
  }
  assert.ok(Math.abs(engine.position! - audio.currentTime) < 0.008)
  assert.equal(audio.playbackRate, 1)
  engine.cancel()
})

test('smooth tempo ramp takes over before the downbeat and bridge uses HPF sweep with beat-synced echo', t => {
  t.mock.timers.enable({ apis: ['setInterval'] })
  const { engine, audio, context, starts, filters } = fixture()
  const rampedMix: PreparedMix = {
    ...mix,
    plan: { ...mix.plan, vocalDuck: true },
    offset: 1.55,
    rampSec: 1.2,
  }
  audio.currentTime = 39.8 // 1.0s before takeover (outStartSec 42 - ramp 1.2 = 40.8)
  let advances = 0
  assert.ok(engine.schedule(rampedMix, () => { advances++; return true }))
  // Outgoing starts at takeover - 0.15 = 10.85, incoming starts at start = takeover + ramp = 12.2
  assert.ok(Math.abs(starts[0][0] - 10.85) < 1e-6)
  assert.ok(Math.abs(starts[1][0] - 12.2) < 1e-6)
  assert.ok(filters.some(f => f.type === 'peaking' && f.frequency.value === 1800))
  context.currentTime = 11.5 // during ramp, before downbeat
  t.mock.timers.tick(40)
  assert.equal(advances, 0)
  context.currentTime = 12.2 // downbeat arrives
  t.mock.timers.tick(40)
  assert.equal(advances, 1)
  engine.cancel()

  const f2 = fixture()
  const bridgeMix: PreparedMix = {
    ...mix,
    plan: { ...mix.plan, kind: 'bridge', outPlaybackRate: 1, bpmOut: 120, bpmIn: 142, durationSec: 3.4 },
  }
  assert.ok(f2.engine.schedule(bridgeMix, () => true))
  assert.ok(f2.filters.some(f => f.type === 'highpass'))
  assert.ok(f2.filters.some(f => f.type === 'lowpass'))
  assert.equal(f2.delays.length, 1)
  assert.ok(Math.abs(f2.delays[0].delayTime.value - 0.25) < 1e-6)
  f2.engine.cancel()

  const f3 = fixture()
  const stemMix: PreparedMix = {
    ...mix,
    outgoingInstrumental: {} as AudioBuffer,
    outgoingVocals: {} as AudioBuffer,
    stem: true,
  }
  assert.ok(f3.engine.schedule(stemMix, () => true))
  assert.equal(f3.sources.length, 3)
  f3.engine.cancel()

  const f4 = fixture()
  const fourStemMix: PreparedMix = {
    ...mix,
    plan: { ...mix.plan, kind: 'bridge', outPlaybackRate: 1, bpmOut: 120, bpmIn: 140, durationSec: 4 },
    outgoingStems: {
      drums: {} as AudioBuffer,
      bass: {} as AudioBuffer,
      vocals: {} as AudioBuffer,
      other: {} as AudioBuffer,
    },
    incomingStems: {
      drums: {} as AudioBuffer,
      bass: {} as AudioBuffer,
      vocals: {} as AudioBuffer,
      other: {} as AudioBuffer,
    },
    stem: true,
    stemMode: 'dsp-4stem',
  }
  assert.ok(f4.engine.schedule(fourStemMix, () => true))
  // 4 outgoing stems + 4 incoming stems = 8 synchronized deck sources
  assert.equal(f4.sources.length, 8)
  // Bridge mode attaches HPF + echo-out to outgoing `other` stem
  assert.ok(f4.filters.some(f => f.type === 'highpass'))
  assert.equal(f4.delays.length, 1)
  f4.engine.cancel()
})
