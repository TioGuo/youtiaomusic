import assert from 'node:assert/strict'
import test from 'node:test'
import {
  computeFourStemHandoverGains,
  encodeStereoWav16,
  renderFourStemBridgePcm,
  separateFourStemsDsp,
  wsolaTimeStretchStereo,
} from '../src/shared/stem-four.ts'

function rms(arr: Float32Array, start = 0, end = arr.length): number {
  let sum = 0
  const count = Math.max(1, end - start)
  for (let i = start; i < end; i++) sum += arr[i] * arr[i]
  return Math.sqrt(sum / count)
}

test('computeFourStemHandoverGains hits exact boundary values and avoids vocal & bass clashes', () => {
  const beatmatchPlan = {
    kind: 'beatmatch' as const,
    bassSwapProgress: 0.5,
    loudnessRatio: 1.2,
    vocalClash: 0.4,
    vocalDuck: true,
  }
  const at0 = computeFourStemHandoverGains(beatmatchPlan, 0)
  assert.deepEqual(at0.out, { drums: 1, bass: 1, vocals: 1, other: 1 })
  assert.deepEqual(at0.in, { drums: 0, bass: 0, vocals: 0, other: 0 })

  const at1 = computeFourStemHandoverGains(beatmatchPlan, 1)
  assert.ok(Math.abs(at1.out.drums) < 1e-6 && Math.abs(at1.out.bass) < 1e-6 && Math.abs(at1.out.vocals) < 1e-6 && Math.abs(at1.out.other) < 1e-6)
  assert.ok(Math.abs(at1.in.drums - 1) < 1e-6 && Math.abs(at1.in.bass - 1) < 1e-6 && Math.abs(at1.in.vocals - 1) < 1e-6 && Math.abs(at1.in.other - 1) < 1e-6)

  // Under high vocal clash, outgoing vocals exit completely before incoming vocals rise.
  const at32 = computeFourStemHandoverGains(beatmatchPlan, 0.32)
  assert.ok(at32.out.vocals < 0.01)
  assert.ok(at32.in.vocals < 0.01)

  // Bass stays on Track A before swap and cleanly transfers to Track B after swap.
  const beforeSwap = computeFourStemHandoverGains(beatmatchPlan, 0.35)
  const afterSwap = computeFourStemHandoverGains(beatmatchPlan, 0.65)
  assert.ok(beforeSwap.out.bass > 0.9 && beforeSwap.in.bass < 0.05)
  assert.ok(afterSwap.out.bass < 0.05 && afterSwap.in.bass > 0.8)

  // Bridge mode cuts drums cleanly across the downbeat so mismatched BPM percussion never clashes.
  const bridgePlan = {
    kind: 'bridge' as const,
    bassSwapProgress: 0.5,
    loudnessRatio: 1,
    vocalClash: 0.1,
    vocalDuck: false,
  }
  const bridgeBefore = computeFourStemHandoverGains(bridgePlan, 0.40)
  const bridgeAfter = computeFourStemHandoverGains(bridgePlan, 0.60)
  assert.ok(bridgeBefore.out.drums > 0.95 && bridgeBefore.in.drums < 0.02)
  assert.ok(bridgeAfter.out.drums < 0.02 && bridgeAfter.in.drums > 0.95)
})

test('separateFourStemsDsp reconstructs the original stereo signal exactly and routes bass, drums, vocals, and other', () => {
  const sr = 22050
  const len = sr * 2
  const left = new Float32Array(len)
  const right = new Float32Array(len)

  // 80 Hz sustained bass (center) + 1000 Hz center vocal tone + 2200 Hz wide-panned synth (L/R opposite phase) + sharp drum impulses
  for (let i = 0; i < len; i++) {
    const t = i / sr
    const bass = 0.35 * Math.sin(2 * Math.PI * 80 * t)
    const vocal = 0.3 * Math.sin(2 * Math.PI * 1000 * t)
    const wide = 0.25 * Math.sin(2 * Math.PI * 2200 * t)
    left[i] = bass + vocal + wide
    right[i] = bass + vocal - wide
  }
  // Exact reconstruction on the composite signal
  const stems = separateFourStemsDsp(left, right, sr)
  let maxErr = 0
  for (let i = 0; i < len; i++) {
    const sumL = stems.drums.left[i] + stems.bass.left[i] + stems.vocals.left[i] + stems.other.left[i]
    const sumR = stems.drums.right[i] + stems.bass.right[i] + stems.vocals.right[i] + stems.other.right[i]
    maxErr = Math.max(maxErr, Math.abs(sumL - left[i]), Math.abs(sumR - right[i]))
  }
  assert.ok(maxErr < 1e-4, `reconstruction error too high: ${maxErr}`)

  // Isolated pure 80 Hz tone routes overwhelmingly to bass
  const bassOnly = Float32Array.from({ length: len }, (_, i) => 0.6 * Math.sin((2 * Math.PI * 80 * i) / sr))
  const bassStems = separateFourStemsDsp(bassOnly, bassOnly, sr)
  assert.ok(rms(bassStems.bass.left, 4096, len - 4096) > 4 * rms(bassStems.other.left, 4096, len - 4096))
  assert.ok(rms(bassStems.bass.left, 4096, len - 4096) > 4 * rms(bassStems.vocals.left, 4096, len - 4096))

  // Isolated center-panned 1000 Hz tone routes overwhelmingly to vocals
  const vocOnly = Float32Array.from({ length: len }, (_, i) => 0.6 * Math.sin((2 * Math.PI * 1000 * i) / sr))
  const vocStems = separateFourStemsDsp(vocOnly, vocOnly, sr)
  assert.ok(rms(vocStems.vocals.left, 4096, len - 4096) > 3 * rms(vocStems.other.left, 4096, len - 4096))

  // Isolated wide stereo (anti-phase) 1500 Hz tone stays in other rather than vocals
  const wideL = Float32Array.from({ length: len }, (_, i) => 0.5 * Math.sin((2 * Math.PI * 1500 * i) / sr))
  const wideR = Float32Array.from({ length: len }, (_, i) => -0.5 * Math.sin((2 * Math.PI * 1500 * i) / sr))
  const wideStems = separateFourStemsDsp(wideL, wideR, sr)
  assert.ok(rms(wideStems.other.left, 4096, len - 4096) > 4 * rms(wideStems.vocals.left, 4096, len - 4096))

  // Isolated percussive impulse train routes predominantly to drums
  const hits = new Float32Array(len)
  for (let pos = 2205; pos < len - 2205; pos += 5512) {
    hits[pos] = 0.95
    hits[pos + 1] = -0.7
    hits[pos + 2] = 0.45
  }
  const drumStems = separateFourStemsDsp(hits, hits, sr)
  assert.ok(rms(drumStems.drums.left, 2048, len - 2048) > 1.5 * rms(drumStems.other.left, 2048, len - 2048))
})

test('separateFourStemsDsp preserves AI pre-separated vocals verbatim and splits residual', () => {
  const sr = 22050
  const len = sr
  const preVocL = Float32Array.from({ length: len }, (_, i) => 0.25 * Math.sin((2 * Math.PI * 880 * i) / sr))
  const preVocR = Float32Array.from({ length: len }, (_, i) => 0.20 * Math.sin((2 * Math.PI * 880 * i) / sr))
  const bass = Float32Array.from({ length: len }, (_, i) => 0.4 * Math.sin((2 * Math.PI * 90 * i) / sr))
  const origL = Float32Array.from({ length: len }, (_, i) => preVocL[i] + bass[i])
  const origR = Float32Array.from({ length: len }, (_, i) => preVocR[i] + bass[i])

  const stems = separateFourStemsDsp(origL, origR, sr, { left: preVocL, right: preVocR })
  for (let i = 0; i < len; i++) {
    assert.equal(stems.vocals.left[i], preVocL[i])
    assert.equal(stems.vocals.right[i], preVocR[i])
    const sumL = stems.drums.left[i] + stems.bass.left[i] + stems.vocals.left[i] + stems.other.left[i]
    assert.ok(Math.abs(sumL - origL[i]) < 1e-4)
  }
  assert.ok(rms(stems.bass.left, 2048, len - 2048) > 4 * rms(stems.other.left, 2048, len - 2048))
})

test('wsolaTimeStretchStereo and renderFourStemBridgePcm produce valid bounded stereo WAV output', () => {
  const sr = 22050
  const len = sr * 3
  const outL = Float32Array.from({ length: len }, (_, i) => 0.5 * Math.sin((2 * Math.PI * 100 * i) / sr))
  const outR = Float32Array.from({ length: len }, (_, i) => 0.5 * Math.sin((2 * Math.PI * 100 * i) / sr))
  const inL = Float32Array.from({ length: len }, (_, i) => 0.5 * Math.sin((2 * Math.PI * 140 * i) / sr))
  const inR = Float32Array.from({ length: len }, (_, i) => 0.5 * Math.sin((2 * Math.PI * 140 * i) / sr))

  const stretched = wsolaTimeStretchStereo(outL, outR, sr, 1.05)
  assert.ok(Math.abs(stretched.left.length - Math.round(len / 1.05)) <= 2)
  assert.ok(rms(stretched.left, 1024, stretched.left.length - 1024) > 0.25)

  const pcm = renderFourStemBridgePcm(
    { left: outL, right: outR },
    { left: inL, right: inR },
    sr,
    {
      kind: 'beatmatch',
      durationSec: 2.0,
      outPlaybackRate: 1.04,
      bassSwapProgress: 0.5,
      loudnessRatio: 1,
      vocalClash: 0.3,
      vocalDuck: true,
    },
    0.4,
  )
  assert.equal(pcm.length, Math.round(2.4 * sr) * 2)
  const wav = encodeStereoWav16(pcm, sr)
  assert.equal(wav.byteLength, 44 + pcm.byteLength)
  assert.equal(String.fromCharCode(wav[0], wav[1], wav[2], wav[3]), 'RIFF')
  assert.equal(String.fromCharCode(wav[8], wav[9], wav[10], wav[11]), 'WAVE')
})
