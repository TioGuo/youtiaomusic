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
  const parameter = () => ({
    value: 1, setValueAtTime() {}, linearRampToValueAtTime() {}, cancelScheduledValues() {}, setValueCurveAtTime() {},
  })
  const node = () => ({
    gain: parameter(), frequency: parameter(), connect: (target: unknown) => target, disconnect() {},
    start: (...args: number[]) => starts.push(args), stop() {}, onended: null as (() => void) | null,
  })
  const sources: ReturnType<typeof node>[] = []
  const context = {
    currentTime: 10, state: 'running', createMediaElementSource: node, createGain: node,
    createBiquadFilter: node, createWaveShaper: node,
    createBufferSource() {
      const source = node()
      sources.push(source)
      return source
    },
  }
  const audio = { currentTime: 41, paused: false, readyState: 4, playbackRate: 1 } as HTMLAudioElement
  const engine = new MixEngine(audio, context as unknown as AudioContext)
  return { engine, audio, context, starts, sources }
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
