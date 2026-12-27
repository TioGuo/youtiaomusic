import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import {
  analyzeTrackSegment,
  AUTOMIX_SAMPLE_RATE,
  camelotDistance,
  estimateMusicalKey,
  foldTempoRatio,
  mixCompatibilityScore,
  mixLoudnessGains,
  orderQueueForAutoMix,
  planAutoMix,
  type TrackMixFeature,
} from '../src/shared/automix.ts'

function synthBeatTrack(options: {
  bpm: number
  durationSec: number
  leadingSilenceSec?: number
  trailingSilenceSec?: number
  rootHz?: number
}): Float32Array {
  const sr = AUTOMIX_SAMPLE_RATE
  const total = Math.round(options.durationSec * sr)
  const out = new Float32Array(total)
  const beatPeriod = 60 / options.bpm
  const startSec = options.leadingSilenceSec ?? 0
  const endSec = options.durationSec - (options.trailingSilenceSec ?? 0)
  const rootHz = options.rootHz ?? 220

  for (let beat = 0; ; beat++) {
    const t0 = startSec + beat * beatPeriod
    if (t0 >= endSec - 0.1) break
    const isDownbeat = beat % 4 === 0
    const startSample = Math.round(t0 * sr)
    const kickLen = Math.round(0.11 * sr)
    for (let i = 0; i < kickLen && startSample + i < total; i++) {
      const dt = i / sr
      const freq = 135 * Math.exp(-dt * 28) + 45
      const env = Math.exp(-dt * 24) * (isDownbeat ? 0.95 : 0.62)
      out[startSample + i] += Math.sin(2 * Math.PI * freq * dt) * env
    }
    // Chord stab changes on downbeats to simulate harmonic bar boundaries.
    const chordHz = isDownbeat ? rootHz : rootHz * 1.25
    const padLen = Math.round(beatPeriod * 0.85 * sr)
    for (let i = 0; i < padLen && startSample + i < total; i++) {
      const dt = i / sr
      const env = Math.min(1, dt * 40) * Math.exp(-dt * 3.5) * 0.18
      out[startSample + i] += (Math.sin(2 * Math.PI * chordHz * dt) + 0.5 * Math.sin(2 * Math.PI * chordHz * 1.5 * dt)) * env
    }
  }
  return out
}

test('foldTempoRatio folds half-time and double-time tempos cleanly', () => {
  assert.ok(Math.abs(foldTempoRatio(60 / 124, 60 / 120) - 120 / 124) < 1e-6)
  assert.ok(Math.abs(foldTempoRatio(60 / 140, 60 / 70) - 1) < 1e-6)
  assert.ok(Math.abs(foldTempoRatio(60 / 72, 60 / 140) - 140 / 144) < 1e-6)
})

test('analyzeTrackSegment recovers BPM, stable beat grid, intro skip and tail body end', () => {
  const pcm = synthBeatTrack({ bpm: 120, durationSec: 20, leadingSilenceSec: 1.8, trailingSilenceSec: 2.5 })
  const incoming = analyzeTrackSegment(pcm, { windowStartSec: 0, trackDurationSec: 180, role: 'incoming' })
  assert.ok(Math.abs(incoming.bpm - 120) < 2.5, `expected ~120 BPM, got ${incoming.bpm}`)
  assert.ok(incoming.stability >= 0.85, `expected high stability, got ${incoming.stability}`)
  assert.ok(incoming.introStartSec >= 1.5 && incoming.introStartSec <= 2.2, `unexpected introStartSec ${incoming.introStartSec}`)
  assert.ok(incoming.downbeats.length >= 2)

  const outgoing = analyzeTrackSegment(pcm, { windowStartSec: 160, trackDurationSec: 180, role: 'outgoing' })
  assert.ok(outgoing.bodyEndSec >= 176.5 && outgoing.bodyEndSec <= 178.5, `unexpected bodyEndSec ${outgoing.bodyEndSec}`)
})

test('planAutoMix selects beatmatch within ±8%, bridge for 8-25%, and crossfade when far apart', () => {
  const track120 = synthBeatTrack({ bpm: 120, durationSec: 22, rootHz: 220 })
  const track125 = synthBeatTrack({ bpm: 125, durationSec: 22, leadingSilenceSec: 1.0, rootHz: 220 })
  const track142 = synthBeatTrack({ bpm: 142, durationSec: 22, rootHz: 261.6 })
  const ambient = new Float32Array(22 * AUTOMIX_SAMPLE_RATE)
  for (let i = 0; i < ambient.length; i++) ambient[i] = Math.sin(2 * Math.PI * 220 * i / AUTOMIX_SAMPLE_RATE) * 0.25

  const out120 = analyzeTrackSegment(track120, { windowStartSec: 158, trackDurationSec: 180, role: 'outgoing' })
  const in125 = analyzeTrackSegment(track125, { windowStartSec: 0, trackDurationSec: 180, role: 'incoming' })
  const in142 = analyzeTrackSegment(track142, { windowStartSec: 0, trackDurationSec: 180, role: 'incoming' })
  const inAmbient = analyzeTrackSegment(ambient, { windowStartSec: 0, trackDurationSec: 180, role: 'incoming' })

  const beatPlan = planAutoMix(out120, in125)
  assert.equal(beatPlan.kind, 'beatmatch')
  assert.ok(Math.abs(beatPlan.outPlaybackRate - 125 / 120) < 0.03)
  assert.ok(beatPlan.inStartSec >= 0.8, 'incoming should skip leading silence')
  assert.ok(beatPlan.durationSec >= 3.5 && beatPlan.durationSec <= 18)

  const bridgePlan = planAutoMix(out120, in142)
  assert.equal(bridgePlan.kind, 'bridge')
  assert.equal(bridgePlan.outPlaybackRate, 1)
  const swap = bridgePlan.durationSec * bridgePlan.bassSwapProgress
  assert.ok(out120.downbeats.some(t => Math.abs(t - bridgePlan.outStartSec - swap) < 0.001))
  assert.ok(in142.downbeats.some(t => Math.abs(t - bridgePlan.inStartSec - swap) < 0.001))

  const fadePlan = planAutoMix(out120, inAmbient)
  assert.equal(fadePlan.kind, 'crossfade')
  assert.equal(fadePlan.outPlaybackRate, 1)
  assert.equal(inAmbient.stability, 0)
})

test('model peaks set bar phase and unreliable predictions disable beat matching', () => {
  const pcm = synthBeatTrack({ bpm: 120, durationSec: 22 })
  const beats = Array.from({ length: 42 }, (_, i) => i / 2)
  const downbeats = beats.filter((_, i) => i % 4 === 2)
  const opts = { windowStartSec: 0, trackDurationSec: 180, role: 'incoming' as const }
  for (const lag of [0, 0.02]) {
    const prediction = { beats: beats.map(t => t + lag), downbeats: downbeats.map(t => t + lag) }
    const result = analyzeTrackSegment(pcm, { ...opts, prediction })
    assert.equal(result.downbeats.length, downbeats.length)
    assert.ok(result.downbeats.every((t, i) => Math.abs(t - downbeats[i]) < 0.001))
  }
  const empty = analyzeTrackSegment(pcm, { ...opts, prediction: { beats: [], downbeats: [] } })
  assert.equal(empty.stability, 0)
  assert.equal(planAutoMix(analyzeTrackSegment(pcm, opts), empty).kind, 'crossfade')
  assert.equal(analyzeTrackSegment(new Float32Array(pcm.length), opts).stability, 0)
})

test('tempo thresholds include exactly 8% and 25% after folding', () => {
  const window = analyzeTrackSegment(synthBeatTrack({ bpm: 120, durationSec: 40 }), {
    windowStartSec: 0, trackDurationSec: 40, role: 'incoming',
  })
  const grid = (rate: number) => ({
    ...window, beatPeriod: 0.5 / rate, bpm: 120 * rate,
    downbeats: Array.from({ length: 28 }, (_, i) => 2 * i / rate),
  })
  assert.equal(planAutoMix(grid(1), grid(1.08)).kind, 'beatmatch')
  assert.equal(planAutoMix(grid(1), grid(0.92)).kind, 'beatmatch')
  assert.equal(planAutoMix(grid(1), grid(1.081)).kind, 'bridge')
  assert.equal(planAutoMix(grid(1), grid(1.25)).kind, 'bridge')
  assert.equal(planAutoMix(grid(1), grid(1.251)).kind, 'crossfade')
  assert.equal(planAutoMix(grid(1), grid(0.74)).kind, 'crossfade')
})

test('mixLoudnessGains matches louder track down at start and restores smoothly', () => {
  const louderIn = mixLoudnessGains(2, 0)
  assert.equal(louderIn.outGain, 1)
  assert.equal(louderIn.inGain, 0.5)
  const louderInEnd = mixLoudnessGains(2, 1)
  assert.equal(louderInEnd.outGain, 1)
  assert.equal(louderInEnd.inGain, 1)

  const louderOut = mixLoudnessGains(0.5, 1)
  assert.equal(louderOut.outGain, 0.5)
  assert.equal(louderOut.inGain, 1)
})

test('vocal detection avoids long vocal-on-vocal overlaps and enables mid ducking', () => {
  const sr = AUTOMIX_SAMPLE_RATE
  const addVocals = (base: Float32Array, fromSec: number, toSec: number) => {
    const out = Float32Array.from(base)
    const from = Math.max(0, Math.round(fromSec * sr))
    const to = Math.min(out.length, Math.round(toSec * sr))
    for (let i = from; i < to; i++) {
      const t = i / sr
      // Sustained centered singing formants in 600-2000 Hz
      out[i] += 0.45 * Math.sin(2 * Math.PI * 660 * t)
        + 0.35 * Math.sin(2 * Math.PI * 1320 * t)
        + 0.2 * Math.sin(2 * Math.PI * 1980 * t)
    }
    return out
  }

  const instA = synthBeatTrack({ bpm: 120, durationSec: 26, rootHz: 220 })
  const instB = synthBeatTrack({ bpm: 122, durationSec: 26, rootHz: 220 })
  const sideZero = new Float32Array(instA.length)
  const vocalA = addVocals(instA, 0, 25)
  const vocalB = addVocals(instB, 0, 25)

  const outInst = analyzeTrackSegment(instA, { side22k: sideZero, windowStartSec: 154, trackDurationSec: 180, role: 'outgoing' })
  const inInst = analyzeTrackSegment(instB, { side22k: sideZero, windowStartSec: 0, trackDurationSec: 180, role: 'incoming' })
  const outVocal = analyzeTrackSegment(vocalA, { side22k: sideZero, windowStartSec: 154, trackDurationSec: 180, role: 'outgoing' })
  const inVocal = analyzeTrackSegment(vocalB, { side22k: sideZero, windowStartSec: 0, trackDurationSec: 180, role: 'incoming' })

  const instMean = outInst.vocalFrames.reduce((a, b) => a + b, 0) / outInst.vocalFrames.length
  const vocalMean = outVocal.vocalFrames.reduce((a, b) => a + b, 0) / outVocal.vocalFrames.length
  assert.ok(vocalMean > instMean + 0.2, `expected vocal score (${vocalMean}) > instrumental (${instMean})`)

  const instPlan = planAutoMix(outInst, inInst)
  const clashPlan = planAutoMix(outVocal, inVocal)
  assert.equal(clashPlan.kind, 'beatmatch')
  assert.ok(clashPlan.durationSec < instPlan.durationSec, `expected vocal clash to shorten mix (${clashPlan.durationSec}s vs ${instPlan.durationSec}s)`)
  assert.equal(clashPlan.vocalDuck, true)
  assert.ok((clashPlan.vocalClash ?? 0) >= 0.24)
})

test('cross-BPM bridge stays tight and K-weighting prioritizes audible presence over sub-bass', () => {
  const sr = AUTOMIX_SAMPLE_RATE
  const subOnly = new Float32Array(12 * sr)
  const bright = new Float32Array(12 * sr)
  for (let i = 0; i < subOnly.length; i++) {
    const t = i / sr
    subOnly[i] = 0.5 * Math.sin(2 * Math.PI * 35 * t)
    bright[i] = 0.5 * Math.sin(2 * Math.PI * 2000 * t)
  }
  const subAnalysis = analyzeTrackSegment(subOnly, { windowStartSec: 0, trackDurationSec: 60, role: 'incoming' })
  const brightAnalysis = analyzeTrackSegment(bright, { windowStartSec: 0, trackDurationSec: 60, role: 'incoming' })
  assert.ok(brightAnalysis.refRms > subAnalysis.refRms * 1.8, 'K-weighting should rate 2 kHz louder than 35 Hz')

  const out100 = analyzeTrackSegment(synthBeatTrack({ bpm: 100, durationSec: 24 }), { windowStartSec: 156, trackDurationSec: 180, role: 'outgoing' })
  const in120 = analyzeTrackSegment(synthBeatTrack({ bpm: 120, durationSec: 24 }), { windowStartSec: 0, trackDurationSec: 180, role: 'incoming' })
  const bridge = planAutoMix(out100, in120)
  assert.equal(bridge.kind, 'bridge')
  assert.ok(bridge.durationSec <= 5.8, `expected tight DJ bridge <= 5.8s, got ${bridge.durationSec}`)
})

test('Camelot key estimation and smart queue ordering group compatible BPM and harmonic neighbors', () => {
  const cMajor = new Float32Array([1, 0, 0.3, 0, 0.85, 0.3, 0, 0.9, 0, 0.25, 0, 0.2])
  const aMinor = new Float32Array([0.85, 0, 0.3, 0, 0.9, 0.25, 0, 0.2, 0, 1, 0, 0.2])
  assert.equal(estimateMusicalKey([cMajor])?.label, '8B')
  assert.equal(estimateMusicalKey([aMinor])?.label, '8A')
  assert.equal(camelotDistance({ camelotNumber: 8, camelotMode: 'B' }, { camelotNumber: 8, camelotMode: 'A' }), 1)
  assert.equal(camelotDistance({ camelotNumber: 12, camelotMode: 'A' }, { camelotNumber: 1, camelotMode: 'A' }), 1)

  const feats: Record<string, TrackMixFeature> = {
    cur: { bpm: 120, camelotNumber: 8, camelotMode: 'A' },
    far: { bpm: 155, camelotNumber: 2, camelotMode: 'B' },
    near1: { bpm: 122, camelotNumber: 8, camelotMode: 'B' },
    near2: { bpm: 124, camelotNumber: 9, camelotMode: 'B' },
  }
  assert.ok(mixCompatibilityScore(feats.cur, feats.near1) > mixCompatibilityScore(feats.cur, feats.far) + 30)
  const ordered = orderQueueForAutoMix(['far', 'unknown1', 'near2', 'near1', 'unknown2'], feats.cur, id => feats[id])
  assert.deepEqual(ordered, ['near1', 'near2', 'far', 'unknown1', 'unknown2'])
})

test('AutoMix trims silent intros, isolated clicks, and long fade-out tails to avoid dead-air mixing', () => {
  const sr = AUTOMIX_SAMPLE_RATE
  // Outgoing: 20 s of 120 BPM music followed by 14 s of dead silence with a single 0.08 s blip at 31 s.
  const outSamples = synthBeatTrack({ bpm: 120, durationSec: 34, trailingSilenceSec: 14 })
  for (let i = Math.round(31 * sr); i < Math.round(31.08 * sr); i++) outSamples[i] = 0.25
  // Incoming: 6 s of dead silence with a single 0.08 s count-in click at 1 s, then 28 s of 122 BPM music.
  const inSamples = synthBeatTrack({ bpm: 122, durationSec: 34, leadingSilenceSec: 6 })
  for (let i = Math.round(1.0 * sr); i < Math.round(1.08 * sr); i++) inSamples[i] = 0.25

  const outAnalysis = analyzeTrackSegment(outSamples, { windowStartSec: 146, trackDurationSec: 180, role: 'outgoing' })
  const inAnalysis = analyzeTrackSegment(inSamples, { windowStartSec: 0, trackDurationSec: 180, role: 'incoming' })
  assert.ok(outAnalysis.bodyEndSec < 168.5, `expected silent tail trimmed before blip, got ${outAnalysis.bodyEndSec}`)
  assert.ok(inAnalysis.introStartSec >= 5.5, `expected silent intro & click skipped, got ${inAnalysis.introStartSec}`)

  const plan = planAutoMix(outAnalysis, inAnalysis, { fallbackCrossfadeSec: 4 })
  assert.ok(plan.outStartSec + plan.durationSec <= outAnalysis.bodyEndSec + 0.2,
    `overlap should finish inside active body (${plan.outStartSec + plan.durationSec} vs ${outAnalysis.bodyEndSec})`)
  assert.ok(plan.inStartSec >= 5.5, `incoming start should skip silent intro, got ${plan.inStartSec}`)
})
