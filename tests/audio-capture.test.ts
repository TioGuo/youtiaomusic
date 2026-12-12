import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import {
  mixToMono, pickBestWindow, RECOGNIZE_SAMPLE_RATE, resampleMono, signalLevel,
} from '../src/renderer/src/audio-capture.ts'

test('mixToMono averages channels without mutating inputs', () => {
  const left = new Float32Array([1, 0, -1])
  const right = new Float32Array([0, 0.5, -1])
  const mono = mixToMono([left, right])
  assert.deepEqual([...mono], [0.5, 0.25, -1])
  assert.deepEqual([...left], [1, 0, -1])
})

test('resampleMono preserves signal length ratio and avoids copying when rate matches', () => {
  const same = new Float32Array([0.1, 0.2, 0.3])
  assert.equal(resampleMono(same, 8000, 8000), same)

  const stereo48k = new Float32Array(48_000)
  for (let i = 0; i < stereo48k.length; i++) stereo48k[i] = Math.sin(2 * Math.PI * 440 * i / 48_000)
  const down = resampleMono(stereo48k, 48_000, 8000)
  assert.equal(down.length, 8000)
  assert.ok(signalLevel(down) > 0.5)
})

test('pickBestWindow skips silent intros and selects the loudest segment', () => {
  const total = new Float32Array(8 * RECOGNIZE_SAMPLE_RATE)
  // Silence for 0-4s, audible signal for 4-7s
  for (let i = 4 * RECOGNIZE_SAMPLE_RATE; i < 7 * RECOGNIZE_SAMPLE_RATE; i++) {
    total[i] = 0.6
  }
  const picked = pickBestWindow(total, 3, 20)
  assert.equal(picked.length, 3 * RECOGNIZE_SAMPLE_RATE)
  assert.ok(signalLevel(picked) > 0.9)
})
