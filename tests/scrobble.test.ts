import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { buildNcblRecords, encryptNCBL, extractNcblContext, rsaWrap } from '../src/main/scrobble.ts'
import { createPlayProgress } from '../src/renderer/src/play-progress.ts'
import { gainFromDb, LoudnessAnalyzer } from '../src/renderer/src/loudness-normalizer.ts'

test('NCBL v3 encrypts metadata and zstd-compressed body with valid binary header', () => {
  const ctx = extractNcblContext('MUSIC_U=testtoken123; __csrf=csrf456; appver=3.1.37')
  assert.equal(ctx.auth.token, 'testtoken123')
  assert.equal(ctx.device.csrf, 'csrf456')

  const key = Buffer.alloc(32, 0x11)
  const wrapped = rsaWrap(key)
  assert.equal(wrapped.length, 32)
  assert.notDeepEqual(wrapped, key)

  const body = buildNcblRecords([{ time: 1700000000, action: '_pld', data: { id: '12345', time: 60 } }])
  assert.ok(body.includes('\x01_pld\x01'))
  const packet = encryptNCBL(JSON.stringify({ MUSIC_U: 'testtoken123' }), body)
  assert.equal(packet.subarray(0, 4).toString('ascii'), 'NCBL')
  assert.equal(packet.readUInt32LE(4), 3)
  const headerLen = packet.readUInt16LE(8)
  assert.ok(headerLen > 70)
  const trailingLen = packet.readUInt32LE(66)
  assert.equal(packet.length, headerLen + trailingLen)
})

test('createPlayProgress tracks only actual playing wall-clock time across pauses and track switches', () => {
  let now = 10_000
  const settled: Array<{ id: string; playedMs: number }> = []
  const progress = createPlayProgress<{ id: string }>({
    now: () => now,
    onSettle(payload, playedMs) {
      settled.push({ id: payload.id, playedMs })
    },
  })

  progress.load(200, { id: 'a' }, true)
  now += 15_000
  progress.setPlaying(false)
  now += 60_000 // paused for 60s — must NOT count
  progress.setPlaying(true)
  now += 25_000
  progress.load(180, { id: 'b' }, false)

  assert.deepEqual(settled, [{ id: 'a', playedMs: 40_000 }])
  now += 10_000 // still paused
  progress.end()
  assert.deepEqual(settled, [{ id: 'a', playedMs: 40_000 }, { id: 'b', playedMs: 0 }])
})

test('LoudnessAnalyzer normalizes loud and quiet tracks while respecting peak headroom and gainDb', () => {
  assert.equal(gainFromDb(0), null)
  const minus6 = gainFromDb(-6, 0.9)
  assert.ok(minus6 !== null && Math.abs(minus6 - 0.5012) < 0.01)
  const capped = gainFromDb(12, 0.95)
  assert.ok(capped !== null && capped <= 1.001)

  const analyzer = new LoudnessAnalyzer(48000, 1)
  // Quiet sine/DC-like buffer (RMS = 0.05 -> target 0.2 -> boosts toward 2.0 max)
  const quiet = new Float32Array(4800).fill(0.05)
  let gain = 1
  for (let i = 0; i < 6; i++) gain = analyzer.process(quiet)
  assert.ok(gain > 1.5 && gain <= 2.0, `Expected boost for quiet audio, got ${gain}`)

  // Loud signal (RMS = 0.7 -> target 0.2 -> attenuates below 0.5)
  analyzer.reset()
  const loud = new Float32Array(4800).fill(0.7)
  for (let i = 0; i < 8; i++) gain = analyzer.process(loud)
  assert.ok(gain < 0.5 && gain >= 0.25, `Expected attenuation for loud audio, got ${gain}`)
})
