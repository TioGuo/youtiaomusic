export const AUTOMIX_SAMPLE_RATE = 22050
export const AUTOMIX_WINDOW_SECONDS = 40

export type AutoMixKind = 'beatmatch' | 'bridge' | 'crossfade'

export interface MusicalKey {
  camelotNumber: number
  camelotMode: 'A' | 'B'
  label: string
}

export interface TrackMixFeature {
  bpm: number
  camelotNumber: number
  camelotMode: 'A' | 'B'
}

export interface TrackSegmentAnalysis {
  windowStartSec: number
  windowDurationSec: number
  trackDurationSec: number
  bpm: number
  beatPeriod: number
  stability: number
  beats: number[]
  downbeats: number[]
  refRms: number
  rmsFrames: number[]
  vocalFrames: number[]
  introStartSec: number
  bodyEndSec: number
  chromaFrames: Float32Array[]
  key?: MusicalKey
}

export interface AutoMixPlan {
  kind: AutoMixKind
  outStartSec: number
  inStartSec: number
  durationSec: number
  outPlaybackRate: number
  bassSwapProgress: number
  loudnessRatio: number
  bpmOut: number
  bpmIn: number
  harmonicSim: number
  vocalClash?: number
  vocalDuck?: boolean
}

const FFT_SIZE = 1024
const HOP_SIZE = 441 // 20 ms at 22050 Hz (50 fps)
const FPS = AUTOMIX_SAMPLE_RATE / HOP_SIZE
const CHROMA_FFT_SIZE = 2048
const CHROMA_HOP_SIZE = 2205 // 100 ms at 22050 Hz (10 fps)

function buildHannWindow(size: number): Float32Array {
  const win = new Float32Array(size)
  for (let i = 0; i < size; i++) {
    win[i] = 0.5 * (1 - Math.cos((2 * Math.PI * i) / (size - 1)))
  }
  return win
}

const hann1024 = buildHannWindow(FFT_SIZE)
const hann2048 = buildHannWindow(CHROMA_FFT_SIZE)

function fftInPlace(real: Float32Array, imag: Float32Array): void {
  const n = real.length
  let j = 0
  for (let i = 1; i < n; i++) {
    let bit = n >> 1
    while (j & bit) {
      j ^= bit
      bit >>= 1
    }
    j ^= bit
    if (i < j) {
      const tr = real[i]; real[i] = real[j]; real[j] = tr
      const ti = imag[i]; imag[i] = imag[j]; imag[j] = ti
    }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const half = len >> 1
    const angle = (-2 * Math.PI) / len
    const wRealStep = Math.cos(angle)
    const wImagStep = Math.sin(angle)
    for (let start = 0; start < n; start += len) {
      let wr = 1
      let wi = 0
      for (let k = 0; k < half; k++) {
        const even = start + k
        const odd = even + half
        const or = real[odd] * wr - imag[odd] * wi
        const oi = real[odd] * wi + imag[odd] * wr
        real[odd] = real[even] - or
        imag[odd] = imag[even] - oi
        real[even] += or
        imag[even] += oi
        const nextWr = wr * wRealStep - wi * wImagStep
        wi = wr * wImagStep + wi * wRealStep
        wr = nextWr
      }
    }
  }
}

function percentile(values: number[], p: number): number {
  if (!values.length) return 0
  const sorted = [...values].sort((a, b) => a - b)
  const index = Math.max(0, Math.min(sorted.length - 1, Math.floor(p * (sorted.length - 1))))
  return sorted[index]
}

function median(values: number[]): number {
  return percentile(values, 0.5)
}

// Two-stage ITU-R BS.1770 K-weighting (+4 dB high-shelf at 1.5 kHz + 38 Hz high-pass)
// so loudness alignment reflects perceived volume instead of raw sub-bass energy.
function kWeightSamples(samples: Float32Array, sampleRate: number): Float32Array {
  const out = new Float32Array(samples.length)
  if (!samples.length) return out

  // Stage 1: +4 dB high-shelf at 1500 Hz, Q = 1/sqrt(2)
  const A = 10 ** (4 / 40)
  const w0 = (2 * Math.PI * 1500) / sampleRate
  const cos0 = Math.cos(w0)
  const sin0 = Math.sin(w0)
  const alpha0 = sin0 / (2 * Math.SQRT1_2)
  const sqrtA2 = 2 * Math.sqrt(A) * alpha0
  const a0s = (A + 1) - (A - 1) * cos0 + sqrtA2
  const b0s = (A * ((A + 1) + (A - 1) * cos0 + sqrtA2)) / a0s
  const b1s = (-2 * A * ((A - 1) + (A + 1) * cos0)) / a0s
  const b2s = (A * ((A + 1) + (A - 1) * cos0 - sqrtA2)) / a0s
  const a1s = (2 * ((A - 1) - (A + 1) * cos0)) / a0s
  const a2s = ((A + 1) - (A - 1) * cos0 - sqrtA2) / a0s

  // Stage 2: 2nd-order high-pass at 38 Hz, Q = 0.5
  const w1 = (2 * Math.PI * 38) / sampleRate
  const cos1 = Math.cos(w1)
  const sin1 = Math.sin(w1)
  const alpha1 = sin1 / (2 * 0.5)
  const a0h = 1 + alpha1
  const b0h = ((1 + cos1) / 2) / a0h
  const b1h = (-(1 + cos1)) / a0h
  const b2h = ((1 + cos1) / 2) / a0h
  const a1h = (-2 * cos1) / a0h
  const a2h = (1 - alpha1) / a0h

  let sx1 = 0, sx2 = 0, sy1 = 0, sy2 = 0
  let hx1 = 0, hx2 = 0, hy1 = 0, hy2 = 0
  for (let i = 0; i < samples.length; i++) {
    const x = samples[i]
    const y1 = b0s * x + b1s * sx1 + b2s * sx2 - a1s * sy1 - a2s * sy2
    sx2 = sx1; sx1 = x; sy2 = sy1; sy1 = y1
    const y2 = b0h * y1 + b1h * hx1 + b2h * hx2 - a1h * hy1 - a2h * hy2
    hx2 = hx1; hx1 = y1; hy2 = hy1; hy1 = y2
    out[i] = y2
  }
  return out
}

function computeRmsFrames(samples: Float32Array, sampleRate: number): number[] {
  const weighted = kWeightSamples(samples, sampleRate)
  const hop = Math.max(1, Math.round(sampleRate * 0.1))
  const frames: number[] = []
  for (let start = 0; start + hop <= weighted.length; start += hop) {
    let sum = 0
    for (let i = 0; i < hop; i++) {
      const v = weighted[start + i]
      sum += v * v
    }
    frames.push(Math.sqrt(sum / hop))
  }
  return frames
}

function computeChromaAndVocalFrames(
  samples: Float32Array,
  sampleRate: number,
  rmsFrames: number[],
  refRms: number,
  sideSamples?: Float32Array,
) {
  const chromaFrames: Float32Array[] = []
  const rawVocal: number[] = []
  const real = new Float32Array(CHROMA_FFT_SIZE)
  const imag = new Float32Array(CHROMA_FFT_SIZE)
  const minBin = Math.max(1, Math.floor((55 * CHROMA_FFT_SIZE) / sampleRate))
  const chromaMaxBin = Math.min(CHROMA_FFT_SIZE / 2 - 1, Math.ceil((4000 * CHROMA_FFT_SIZE) / sampleRate))
  const lowMaxBin = Math.max(minBin + 1, Math.ceil((260 * CHROMA_FFT_SIZE) / sampleRate))
  const vocalMinBin = Math.max(lowMaxBin + 1, Math.floor((300 * CHROMA_FFT_SIZE) / sampleRate))
  const vocalMaxBin = Math.min(chromaMaxBin, Math.ceil((3400 * CHROMA_FFT_SIZE) / sampleRate))
  const highMaxBin = Math.min(CHROMA_FFT_SIZE / 2 - 1, Math.ceil((8500 * CHROMA_FFT_SIZE) / sampleRate))
  const binMidi = new Float32Array(chromaMaxBin + 1)
  for (let b = minBin; b <= chromaMaxBin; b++) {
    const freq = (b * sampleRate) / CHROMA_FFT_SIZE
    binMidi[b] = 69 + 12 * Math.log2(freq / 440)
  }

  let frameIdx = 0
  for (let start = 0; start + CHROMA_FFT_SIZE <= samples.length; start += CHROMA_HOP_SIZE, frameIdx++) {
    for (let i = 0; i < CHROMA_FFT_SIZE; i++) {
      real[i] = samples[start + i] * hann2048[i]
      imag[i] = 0
    }
    fftInPlace(real, imag)
    const chroma = new Float32Array(12)
    let lowPow = 0
    let vocalPow = 0
    let vocalPeak = 0
    let vocalBins = 0
    let highPow = 0

    for (let b = minBin; b <= highMaxBin; b++) {
      const mag = Math.hypot(real[b], imag[b])
      if (mag <= 1e-6) continue
      const pow = mag * mag
      if (b <= lowMaxBin) lowPow += pow
      else if (b >= vocalMinBin && b <= vocalMaxBin) {
        vocalPow += pow
        if (pow > vocalPeak) vocalPeak = pow
        vocalBins++
      } else if (b > vocalMaxBin) {
        highPow += pow
      }
      if (b <= chromaMaxBin) {
        const midi = ((binMidi[b] % 12) + 12) % 12
        const low = Math.floor(midi) % 12
        const high = (low + 1) % 12
        const frac = midi - Math.floor(midi)
        chroma[low] += mag * (1 - frac)
        chroma[high] += mag * frac
      }
    }
    let norm = 0
    for (let c = 0; c < 12; c++) norm += chroma[c] * chroma[c]
    norm = Math.sqrt(norm)
    if (norm > 1e-6) {
      for (let c = 0; c < 12; c++) chroma[c] /= norm
    }
    chromaFrames.push(chroma)

    // Estimate vocal presence from 300-3400 Hz band dominance, harmonic peakiness,
    // and stereo center-channel (Mid vs Side) concentration when stereo is available.
    const totalPow = lowPow + vocalPow + highPow + 1e-9
    const bandRatio = vocalPow / totalPow
    const meanVocalPow = vocalBins > 0 ? vocalPow / vocalBins : 0
    const peakiness = meanVocalPow > 1e-9 ? Math.min(1, (vocalPeak / meanVocalPow) / 18) : 0
    let centerFactor = 1
    if (sideSamples && start + CHROMA_HOP_SIZE <= sideSamples.length) {
      let midEnergy = 0
      let sideEnergy = 0
      for (let i = 0; i < CHROMA_HOP_SIZE; i++) {
        const m = samples[start + i]
        const s = sideSamples[start + i]
        midEnergy += m * m
        sideEnergy += s * s
      }
      const midShare = midEnergy / (midEnergy + sideEnergy + 1e-9)
      const centerBias = Math.max(0, Math.min(1, (midShare - 0.35) / 0.5))
      centerFactor = 0.5 + 0.5 * centerBias
    }
    const frameRms = rmsFrames[frameIdx] ?? 0
    const loudGate = refRms > 1e-4 ? Math.max(0, Math.min(1, (frameRms / refRms - 0.22) / 0.38)) : 0
    const score = loudGate * centerFactor
      * Math.max(0, Math.min(1, (bandRatio - 0.2) / 0.5))
      * (0.4 + 0.6 * peakiness)
    rawVocal.push(Math.max(0, Math.min(1, score)))
  }

  // Smooth over 300 ms to suppress brief drum/snare transients while preserving vocal phrases.
  const vocalFrames = rawVocal.map((_, i) => {
    const a = rawVocal[Math.max(0, i - 1)]
    const b = rawVocal[i]
    const c = rawVocal[Math.min(rawVocal.length - 1, i + 1)]
    return (a + b + c) / 3
  })
  return { chromaFrames, vocalFrames }
}

function computeOnsetEnvelopes(samples: Float32Array, sampleRate: number) {
  const numFrames = Math.max(0, Math.floor((samples.length - FFT_SIZE) / HOP_SIZE) + 1)
  const onset = new Float32Array(numFrames)
  const kickOnset = new Float32Array(numFrames)
  if (!numFrames) return { onset, kickOnset }

  const real = new Float32Array(FFT_SIZE)
  const imag = new Float32Array(FFT_SIZE)
  const prevMag = new Float32Array(FFT_SIZE / 2)

  const lowMin = Math.max(1, Math.floor((30 * FFT_SIZE) / sampleRate))
  const lowMax = Math.max(lowMin + 1, Math.ceil((180 * FFT_SIZE) / sampleRate))
  const midMax = Math.min(FFT_SIZE / 2 - 1, Math.ceil((2500 * FFT_SIZE) / sampleRate))
  const highMax = Math.min(FFT_SIZE / 2 - 1, Math.ceil((8500 * FFT_SIZE) / sampleRate))

  for (let frame = 0; frame < numFrames; frame++) {
    const start = frame * HOP_SIZE
    for (let i = 0; i < FFT_SIZE; i++) {
      real[i] = samples[start + i] * hann1024[i]
      imag[i] = 0
    }
    fftInPlace(real, imag)

    let lowFlux = 0
    let midFlux = 0
    let highFlux = 0
    for (let b = lowMin; b <= highMax; b++) {
      const mag = Math.log1p(100 * Math.hypot(real[b], imag[b]))
      const diff = mag - prevMag[b]
      prevMag[b] = mag
      if (diff <= 0) continue
      if (b <= lowMax) lowFlux += diff
      else if (b <= midMax) midFlux += diff
      else highFlux += diff
    }
    const lowNorm = lowFlux / Math.max(1, lowMax - lowMin + 1)
    const midNorm = midFlux / Math.max(1, midMax - lowMax)
    const highNorm = highFlux / Math.max(1, highMax - midMax)
    kickOnset[frame] = lowNorm
    onset[frame] = 1.6 * lowNorm + 1.0 * midNorm + 0.5 * highNorm
  }

  // Subtract local moving average (±200 ms) so sustained tones don't mask rhythmic transients.
  const normalizeEnvelope = (src: Float32Array) => {
    const out = new Float32Array(src.length)
    const halfWin = 10
    let maxVal = 0
    for (let i = 0; i < src.length; i++) {
      const from = Math.max(0, i - halfWin)
      const to = Math.min(src.length - 1, i + halfWin)
      let sum = 0
      for (let k = from; k <= to; k++) sum += src[k]
      const val = Math.max(0, src[i] - sum / (to - from + 1))
      out[i] = val
      if (val > maxVal) maxVal = val
    }
    if (maxVal > 1e-6) {
      for (let i = 0; i < out.length; i++) out[i] /= maxVal
    }
    return out
  }

  return {
    onset: normalizeEnvelope(onset),
    kickOnset: normalizeEnvelope(kickOnset),
  }
}

function estimateTempoPeriodFrames(onset: Float32Array): number {
  const minLag = Math.max(12, Math.floor((60 / 185) * FPS)) // ~185 BPM
  const maxLag = Math.min(Math.floor(onset.length / 3), Math.ceil((60 / 62) * FPS)) // ~62 BPM
  if (maxLag <= minLag) return FPS * 0.5

  const ac = new Float32Array(maxLag + 1)
  for (let lag = minLag; lag <= maxLag; lag++) {
    let sum = 0
    const count = onset.length - lag
    for (let i = 0; i < count; i++) sum += onset[i] * onset[i + lag]
    ac[lag] = sum / count
  }

  let bestLag = Math.round(FPS * 0.5)
  let bestScore = -1
  for (let lag = minLag; lag <= maxLag; lag++) {
    const bpm = (60 * FPS) / lag
    // Mild log-Gaussian prior centered at 118 BPM to favor natural dance/pop tempo.
    const octaveDiff = Math.log2(bpm / 118)
    const prior = Math.exp(-0.5 * (octaveDiff / 0.65) ** 2)
    let score = ac[lag]
    const doubleLag = lag * 2
    if (doubleLag <= maxLag) score += 0.45 * ac[doubleLag]
    const halfLag = Math.round(lag / 2)
    if (halfLag >= minLag) score += 0.25 * ac[halfLag]
    score *= prior
    if (score > bestScore) {
      bestScore = score
      bestLag = lag
    }
  }

  if (bestLag > minLag && bestLag < maxLag) {
    const left = ac[bestLag - 1]
    const center = ac[bestLag]
    const right = ac[bestLag + 1]
    const denom = left - 2 * center + right
    if (Math.abs(denom) > 1e-9) {
      const delta = Math.max(-0.5, Math.min(0.5, 0.5 * (left - right) / denom))
      return bestLag + delta
    }
  }
  return bestLag
}

function trackBeatsEllis(onset: Float32Array, periodFrames: number): number[] {
  const n = onset.length
  if (n < periodFrames * 4) return []

  const scores = new Float32Array(n)
  const backlink = new Int32Array(n).fill(-1)
  const minDelta = Math.max(4, Math.round(periodFrames * 0.5))
  const maxDelta = Math.min(n - 1, Math.round(periodFrames * 2.0))
  const tightness = 95

  for (let t = 0; t < n; t++) {
    let bestPrev = -1
    let bestVal = 0
    const startPrev = Math.max(0, t - maxDelta)
    const endPrev = t - minDelta
    for (let prev = startPrev; prev <= endPrev; prev++) {
      const delta = t - prev
      const penalty = tightness * Math.log(delta / periodFrames) ** 2
      const candidate = scores[prev] - penalty
      if (bestPrev < 0 || candidate > bestVal) {
        bestVal = candidate
        bestPrev = prev
      }
    }
    scores[t] = onset[t] + (bestPrev >= 0 ? bestVal : 0)
    backlink[t] = bestPrev
  }

  let endFrame = n - 1
  const tailStart = Math.max(0, n - Math.round(periodFrames * 2))
  for (let t = tailStart; t < n; t++) {
    if (scores[t] > scores[endFrame]) endFrame = t
  }

  const frames: number[] = []
  let cursor = endFrame
  while (cursor >= 0) {
    frames.push(cursor)
    cursor = backlink[cursor]
  }
  frames.reverse()
  // Spectral flux peaks before the attack reaches the centre of the FFT window.
  const supported = frames.filter(frame => onset[frame] >= 0.12)
  if (supported.length < 8 || supported.length < frames.length * 0.4) return []
  return frames.map(frame => (frame + 1.5) / FPS)
}

function fitStableBeatGrid(
  rawBeats: number[],
  preferLate: boolean,
  minTimeSec: number,
  maxTimeSec: number,
) {
  const clipped = rawBeats.filter(t => t >= minTimeSec && t <= maxTimeSec)
  if (clipped.length < 8) return { beatPeriod: 0, bpm: 0, stability: 0, beats: [] as number[] }

  const intervals: number[] = []
  for (let i = 1; i < clipped.length; i++) intervals.push(clipped[i] - clipped[i - 1])
  const medT = median(intervals)
  if (medT <= 0.25 || medT >= 1.2) return { beatPeriod: 0, bpm: 0, stability: 0, beats: [] as number[] }

  const tol = Math.max(0.04, 0.06 * medT)
  let bestStart = 0
  let bestLen = 1
  let curStart = 0
  let curLen = 1

  for (let i = 1; i < clipped.length; i++) {
    if (Math.abs(clipped[i] - clipped[i - 1] - medT) <= tol) {
      curLen++
    } else {
      if (curLen > bestLen || (preferLate && curLen >= 8 && curLen >= bestLen - 2)) {
        bestStart = curStart
        bestLen = curLen
      }
      curStart = i
      curLen = 1
    }
  }
  if (curLen > bestLen || (preferLate && curLen >= 8 && curLen >= bestLen - 2)) {
    bestStart = curStart
    bestLen = curLen
  }

  const segment = clipped.slice(bestStart, bestStart + bestLen)
  if (segment.length < 8 || segment[segment.length - 1] - segment[0] < 3.0) {
    return { beatPeriod: 0, bpm: 0, stability: 0, beats: [] as number[] }
  }

  // Least-squares linear fit: t_k = t0 + k * T
  const count = segment.length
  const meanK = (count - 1) / 2
  let meanT = 0
  for (const t of segment) meanT += t
  meanT /= count

  let num = 0
  let den = 0
  for (let k = 0; k < count; k++) {
    const dk = k - meanK
    num += dk * (segment[k] - meanT)
    den += dk * dk
  }
  const T = den > 0 ? num / den : medT
  const t0 = meanT - meanK * T

  let inliers = 0
  for (let k = 0; k < count; k++) {
    if (Math.abs(segment[k] - (t0 + k * T)) <= tol) inliers++
  }
  const stability = inliers / count
  const snapped = Array.from({ length: count }, (_, k) => t0 + k * T)
  return { beatPeriod: T, bpm: 60 / T, stability, beats: snapped }
}

function chromaDistance(a: Float32Array | undefined, b: Float32Array | undefined): number {
  if (!a || !b) return 0
  let dot = 0
  for (let i = 0; i < 12; i++) dot += a[i] * b[i]
  return 1 - Math.max(0, Math.min(1, dot))
}

function averageChroma(frames: Float32Array[], startSec: number, endSec: number): Float32Array {
  const avg = new Float32Array(12)
  const from = Math.max(0, Math.floor(startSec * 10))
  const to = Math.min(frames.length, Math.ceil(endSec * 10))
  if (to <= from) return avg
  for (let i = from; i < to; i++) {
    const frame = frames[i]
    for (let c = 0; c < 12; c++) avg[c] += frame[c]
  }
  let norm = 0
  for (let c = 0; c < 12; c++) norm += avg[c] * avg[c]
  norm = Math.sqrt(norm)
  if (norm > 1e-6) {
    for (let c = 0; c < 12; c++) avg[c] /= norm
  }
  return avg
}

function detectDownbeats(
  beats: number[],
  kickOnset: Float32Array,
  chromaFrames: Float32Array[],
): number[] {
  if (beats.length < 4) return []
  const phaseScores = [0, 0, 0, 0]
  const phaseCounts = [0, 0, 0, 0]

  for (let k = 0; k < beats.length; k++) {
    const t = beats[k]
    const onsetFrame = Math.max(0, Math.min(kickOnset.length - 1, Math.round(t * FPS)))
    let kickPeak = kickOnset[onsetFrame]
    if (onsetFrame > 0) kickPeak = Math.max(kickPeak, kickOnset[onsetFrame - 1])
    if (onsetFrame + 1 < kickOnset.length) kickPeak = Math.max(kickPeak, kickOnset[onsetFrame + 1])

    const cIdx = Math.round(t * 10)
    const before = averageChroma(chromaFrames, Math.max(0, (cIdx - 6) / 10), cIdx / 10)
    const after = averageChroma(chromaFrames, cIdx / 10, (cIdx + 6) / 10)
    const chordChange = chromaDistance(before, after)

    const phase = k % 4
    phaseScores[phase] += kickPeak * 1.4 + chordChange * 1.1
    phaseCounts[phase]++
  }

  let bestPhase = 0
  let bestAvg = -1
  for (let p = 0; p < 4; p++) {
    const avg = phaseCounts[p] ? phaseScores[p] / phaseCounts[p] : 0
    if (avg > bestAvg) {
      bestAvg = avg
      bestPhase = p
    }
  }

  const downbeats: number[] = []
  for (let k = bestPhase; k < beats.length; k += 4) downbeats.push(beats[k])
  return downbeats
}

// A 50 Hz prediction can be a frame late. Move the whole grid only when many
// attacks agree, so an isolated snare or a syncopation cannot move a bar.
export function attackOffset(samples: Float32Array, beats: number[], sampleRate: number, searchSec = 0.035) {
  const width = Math.round(sampleRate * 0.004)
  const radius = Math.round(sampleRate * searchSec)
  const offsets: number[] = []
  for (const beat of beats) {
    const center = Math.round(beat * sampleRate)
    if (center - radius < width || center + radius + width >= samples.length) continue
    let before = 0
    let after = 0
    const power = (i: number) => samples[i] ** 2
    for (let i = center - radius; i < center - radius + width; i++) {
      before += power(i - width)
      after += power(i)
    }
    let strongest = 0
    let offset = 0
    for (let i = center - radius; i <= center + radius; i++) {
      if (after > 5 * before && after - before > strongest) {
        strongest = after - before
        offset = i - center
      }
      before += power(i) - power(i - width)
      after += power(i + width) - power(i)
    }
    if (strongest > 1e-4) offsets.push(offset / sampleRate)
  }
  const shift = median(offsets)
  const support = offsets.filter(t => Math.abs(t - shift) < 0.006).length
  return support >= Math.max(6, beats.length * 0.35) ? shift : null
}

const MAJOR_PROFILE = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88]
const MINOR_PROFILE = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17]
// Pitch class index (0=C, 1=C#, ..., 11=B) -> Camelot wheel number for Major (B) and Minor (A).
const MAJOR_CAMELOT = [8, 3, 10, 5, 12, 7, 2, 9, 4, 11, 6, 1]
const MINOR_CAMELOT = [5, 12, 7, 2, 9, 4, 11, 6, 1, 8, 3, 10]

export function estimateMusicalKey(chromaFrames: Float32Array[]): MusicalKey | undefined {
  if (!chromaFrames.length) return undefined
  const avg = new Float32Array(12)
  for (const frame of chromaFrames) {
    for (let c = 0; c < 12; c++) avg[c] += frame[c]
  }
  let mean = 0
  for (let c = 0; c < 12; c++) mean += avg[c]
  mean /= 12
  let varA = 0
  for (let c = 0; c < 12; c++) varA += (avg[c] - mean) ** 2
  if (varA <= 1e-8) return undefined

  const correlate = (profile: number[], shift: number) => {
    let meanP = 0
    for (let c = 0; c < 12; c++) meanP += profile[c]
    meanP /= 12
    let num = 0
    let varP = 0
    for (let c = 0; c < 12; c++) {
      const da = avg[(c + shift) % 12] - mean
      const dp = profile[c] - meanP
      num += da * dp
      varP += dp * dp
    }
    return varP > 0 ? num / Math.sqrt(varA * varP) : -1
  }

  let bestScore = -2
  let bestNum = 8
  let bestMode: 'A' | 'B' = 'B'
  for (let tonic = 0; tonic < 12; tonic++) {
    const maj = correlate(MAJOR_PROFILE, tonic)
    if (maj > bestScore) {
      bestScore = maj
      bestNum = MAJOR_CAMELOT[tonic]
      bestMode = 'B'
    }
    const min = correlate(MINOR_PROFILE, tonic)
    if (min > bestScore) {
      bestScore = min
      bestNum = MINOR_CAMELOT[tonic]
      bestMode = 'A'
    }
  }
  return { camelotNumber: bestNum, camelotMode: bestMode, label: `${bestNum}${bestMode}` }
}

export function camelotDistance(
  a: Pick<TrackMixFeature, 'camelotNumber' | 'camelotMode'>,
  b: Pick<TrackMixFeature, 'camelotNumber' | 'camelotMode'>,
): number {
  const diff = Math.abs(a.camelotNumber - b.camelotNumber)
  const wheel = Math.min(diff, 12 - diff)
  if (a.camelotMode === b.camelotMode) return wheel
  return wheel === 0 ? 1 : wheel + 1
}

export function mixCompatibilityScore(a: TrackMixFeature, b: TrackMixFeature): number {
  if (a.bpm <= 0 || b.bpm <= 0) return 0
  const ratio = foldTempoRatio(60 / a.bpm, 60 / b.bpm)
  const speedDiff = Math.abs(ratio - 1)
  // Strongly favor ±8% beatmatch zone; smoothly fall off across 8%-25% bridge zone.
  const tempoScore = speedDiff <= 0.08
    ? 70 - (speedDiff / 0.08) * 18
    : speedDiff <= 0.25
      ? 45 - ((speedDiff - 0.08) / 0.17) * 28
      : Math.max(0, 15 - (speedDiff - 0.25) * 40)
  const keyDist = camelotDistance(a, b)
  const keyScore = keyDist === 0 ? 30 : keyDist === 1 ? 26 : keyDist === 2 ? 15 : Math.max(0, 10 - keyDist * 2)
  return tempoScore + keyScore
}

// Greedy nearest-neighbor harmonic & tempo ordering for upcoming AutoMix tracks.
// Keeps unanalyzed tracks in their original order at the tail so playback stays predictable.
export function orderQueueForAutoMix<T>(
  upcoming: readonly T[],
  currentFeature: TrackMixFeature | undefined,
  featureOf: (item: T) => TrackMixFeature | undefined,
): T[] {
  if (upcoming.length <= 1) return [...upcoming]
  const known: { item: T; feature: TrackMixFeature }[] = []
  const unknown: T[] = []
  for (const item of upcoming) {
    const feature = featureOf(item)
    if (feature && feature.bpm > 0) known.push({ item, feature })
    else unknown.push(item)
  }
  if (known.length <= 1) return [...upcoming]

  const ordered: T[] = []
  const pool = [...known]
  let anchor = currentFeature
  if (!anchor) {
    const first = pool.shift()!
    ordered.push(first.item)
    anchor = first.feature
  }
  while (pool.length) {
    let bestIdx = 0
    let bestScore = -1
    for (let i = 0; i < pool.length; i++) {
      const score = mixCompatibilityScore(anchor, pool[i].feature)
      if (score > bestScore) {
        bestScore = score
        bestIdx = i
      }
    }
    const [picked] = pool.splice(bestIdx, 1)
    ordered.push(picked.item)
    anchor = picked.feature
  }
  return [...ordered, ...unknown]
}

export function analyzeTrackSegment(
  samples22k: Float32Array,
  options: {
    side22k?: Float32Array
    prediction?: { beats: number[], downbeats: number[] }
    windowStartSec: number
    trackDurationSec: number
    role: 'outgoing' | 'incoming'
  },
): TrackSegmentAnalysis {
  const sampleRate = AUTOMIX_SAMPLE_RATE
  const windowDurationSec = samples22k.length / sampleRate
  const rmsFrames = computeRmsFrames(samples22k, sampleRate)
  const activeRms = rmsFrames.filter(v => v > 1e-4)
  const refRms = percentile(activeRms, 0.75)

  // Detect intro start (skip dead air at start) and body end (before quiet tail).
  let introStartSec = 0
  if (refRms > 1e-4) {
    // Use a 1.0 s rolling RMS window + >= 2 active 100 ms frames so sparse rhythmic intros
    // (e.g. kick-only / plucked notes) pass while isolated clicks or whispered fade-ins are trimmed.
    const sustainThreshold = Math.max(0.008, refRms * 0.24)
    const frameFloor = Math.max(0.006, refRms * 0.18)
    const win = Math.min(10, rmsFrames.length)
    let found = false
    for (let i = 0; i + win <= rmsFrames.length; i++) {
      let sq = 0
      let active = 0
      let firstActive = -1
      for (let j = 0; j < win; j++) {
        const v = rmsFrames[i + j]
        sq += v * v
        if (v >= frameFloor) {
          if (firstActive < 0) firstActive = i + j
          active++
        }
      }
      if (Math.sqrt(sq / win) >= sustainThreshold && active >= Math.min(2, win)) {
        introStartSec = Math.max(0, (firstActive >= 0 ? firstActive : i) * 0.1)
        found = true
        break
      }
    }
    if (!found) introStartSec = Math.max(0, windowDurationSec - 2)
  }

  let bodyEndLocal = windowDurationSec
  if (refRms > 1e-4) {
    // Trim trailing dead silence and low-level fade-out tails (~ -11 dB below body)
    // using a 1.0 s rolling RMS window + >= 2 active frames so isolated blips don't extend the tail.
    const sustainThreshold = Math.max(0.010, refRms * 0.28)
    const frameFloor = Math.max(0.007, refRms * 0.20)
    const win = Math.min(10, rmsFrames.length)
    let found = false
    for (let i = rmsFrames.length - win; i >= 0; i--) {
      let sq = 0
      let active = 0
      let lastActive = -1
      for (let j = 0; j < win; j++) {
        const v = rmsFrames[i + j]
        sq += v * v
        if (v >= frameFloor) {
          lastActive = i + j
          active++
        }
      }
      if (Math.sqrt(sq / win) >= sustainThreshold && active >= Math.min(2, win)) {
        bodyEndLocal = Math.min(windowDurationSec, ((lastActive >= 0 ? lastActive : i + win - 1) + 1) * 0.1)
        found = true
        break
      }
    }
    if (!found) bodyEndLocal = Math.min(windowDurationSec, 2)
  }

  const { chromaFrames, vocalFrames } = computeChromaAndVocalFrames(
    samples22k, sampleRate, rmsFrames, refRms, options.side22k,
  )
  const prediction = options.prediction
  const envelope = prediction ? null : computeOnsetEnvelopes(samples22k, sampleRate)
  const rawBeats = envelope
    ? trackBeatsEllis(envelope.onset, estimateTempoPeriodFrames(envelope.onset))
    : prediction!.beats
  const fitted = fitStableBeatGrid(
    rawBeats,
    options.role === 'outgoing',
    introStartSec,
    bodyEndLocal,
  )
  const localDownbeats = prediction
    ? fitted.beats.filter(t => prediction.downbeats.some(d => Math.abs(t - d) <= 0.08))
    : detectDownbeats(fitted.beats, envelope!.kickOnset, chromaFrames)
  const shift = attackOffset(samples22k, fitted.beats, sampleRate) ?? 0
  const absoluteTime = (t: number) => options.windowStartSec + Math.max(0, t + shift)

  return {
    windowStartSec: options.windowStartSec,
    windowDurationSec,
    trackDurationSec: options.trackDurationSec,
    bpm: fitted.bpm,
    beatPeriod: fitted.beatPeriod,
    stability: fitted.stability,
    beats: fitted.beats.map(absoluteTime),
    downbeats: localDownbeats.map(absoluteTime),
    refRms,
    rmsFrames,
    vocalFrames,
    introStartSec: options.windowStartSec + introStartSec,
    bodyEndSec: options.windowStartSec + bodyEndLocal,
    chromaFrames,
    key: estimateMusicalKey(chromaFrames),
  }
}

export function foldTempoRatio(outPeriod: number, inPeriod: number): number {
  if (outPeriod <= 0 || inPeriod <= 0) return 1
  const rho = outPeriod / inPeriod
  const candidates = [rho / 2, rho, rho * 2]
  let best = rho
  let bestDist = Infinity
  for (const c of candidates) {
    if (c <= 0) continue
    const dist = Math.abs(Math.log(c))
    if (dist < bestDist) {
      bestDist = dist
      best = c
    }
  }
  return best
}

function windowLoudness(analysis: TrackSegmentAnalysis, startSec: number, endSec: number): number {
  const from = Math.max(0, Math.floor((startSec - analysis.windowStartSec) * 10))
  const to = Math.min(analysis.rmsFrames.length, Math.ceil((endSec - analysis.windowStartSec) * 10))
  if (to <= from) return analysis.refRms
  return percentile(analysis.rmsFrames.slice(from, to), 0.65)
}

function windowActiveFraction(
  analysis: TrackSegmentAnalysis,
  startSec: number,
  endSec: number,
  minRatio = 0.22,
): number {
  const from = Math.max(0, Math.floor((startSec - analysis.windowStartSec) * 10))
  const to = Math.min(analysis.rmsFrames.length, Math.ceil((endSec - analysis.windowStartSec) * 10))
  if (to <= from) return 0
  // Evaluate 1.0 s (10-frame) RMS blocks so sparse rhythmic kicks aren't misread as silence,
  // while multi-second dead air or deep fade-out tails score near 0.
  const floor = Math.max(0.007, analysis.refRms * minRatio)
  const block = Math.min(10, to - from)
  let totalBlocks = 0
  let activeBlocks = 0
  for (let i = from; i < to; i += block) {
    const end = Math.min(to, i + block)
    let sq = 0
    for (let j = i; j < end; j++) sq += analysis.rmsFrames[j] ** 2
    totalBlocks++
    if (Math.sqrt(sq / (end - i)) >= floor) activeBlocks++
  }
  return totalBlocks > 0 ? activeBlocks / totalBlocks : 0
}

function cosineSimilarity(a: Float32Array, b: Float32Array): number {
  let dot = 0
  for (let i = 0; i < 12; i++) dot += a[i] * b[i]
  return Math.max(0, Math.min(1, dot))
}

function vocalAt(analysis: TrackSegmentAnalysis, absoluteSec: number): number {
  const frames = analysis.vocalFrames
  if (!frames?.length) return 0
  const idx = Math.max(0, Math.min(frames.length - 1, Math.round((absoluteSec - analysis.windowStartSec) * 10)))
  return frames[idx]
}

function measureVocalClash(
  outgoing: TrackSegmentAnalysis,
  outStartSec: number,
  outSpanSec: number,
  incoming: TrackSegmentAnalysis,
  inStartSec: number,
  durationSec: number,
): number {
  const steps = 10
  let sum = 0
  for (let i = 0; i < steps; i++) {
    const u = (i + 0.5) / steps
    const outV = vocalAt(outgoing, outStartSec + u * outSpanSec)
    const inV = vocalAt(incoming, inStartSec + u * durationSec)
    // Weight the middle of the crossfade where both decks are near full audible energy.
    const weight = 0.5 + 0.5 * Math.sin(u * Math.PI)
    sum += outV * inV * weight
  }
  return Math.min(1, (sum / steps) * 1.35)
}

export function planAutoMix(
  outgoing: TrackSegmentAnalysis,
  incoming: TrackSegmentAnalysis,
  options?: { fallbackCrossfadeSec?: number },
): AutoMixPlan {
  const fallbackCrossfade = Math.max(2, Math.min(8, options?.fallbackCrossfadeSec ?? 4))
  const loudnessRatio = outgoing.refRms > 1e-4 && incoming.refRms > 1e-4
    ? Math.max(0.5, Math.min(2.0, incoming.refRms / outgoing.refRms))
    : 1

  const canUseGrid = outgoing.stability >= 0.78 && incoming.stability >= 0.78
    && outgoing.beatPeriod > 0 && incoming.beatPeriod > 0
    && outgoing.downbeats.length >= 2 && incoming.downbeats.length >= 2

  const ratio = canUseGrid ? foldTempoRatio(outgoing.beatPeriod, incoming.beatPeriod) : 1
  const speedDiff = Math.round(Math.abs(ratio - 1) * 1e6) / 1e6

  // Tier 1: Beatmatched AutoMix (speed difference <= 8%, pitch-preserving tempo sync on outgoing)
  if (canUseGrid && speedDiff <= 0.08) {
    const firstIn = incoming.downbeats.find(t => t >= Math.max(0, incoming.introStartSec - 0.15)) ?? incoming.downbeats[0]
    const inCandidates = incoming.downbeats
      .filter(t => t >= firstIn - 0.01 && t <= firstIn + 8.5)
      .slice(0, 3)
    const barIn = incoming.beatPeriod * 4

    let bestPlan: AutoMixPlan | null = null
    let bestCost = Infinity

    for (const inStart of inCandidates) {
      const inChroma = averageChroma(
        incoming.chromaFrames,
        inStart - incoming.windowStartSec,
        inStart - incoming.windowStartSec + barIn * 4,
      )
      for (const bars of [8, 4, 2]) {
        const targetDur = bars * barIn
        if (targetDur < 3.2 || targetDur > 18) continue
        const outSpanSec = targetDur * ratio // Outgoing advances faster/slower at playbackRate = ratio
        for (const outStart of outgoing.downbeats) {
          const outEnd = outStart + outSpanSec
          if (outEnd > outgoing.trackDurationSec - 0.25 || outEnd > outgoing.bodyEndSec + 0.15) continue
          if (outStart < outgoing.windowStartSec + 0.5) continue
          if (inStart + targetDur > incoming.windowStartSec + incoming.windowDurationSec - 2) continue
          const swap = targetDur / 2
          if (!outgoing.downbeats.some(t => Math.abs(t - outStart - swap * ratio) < 0.08)
            || !incoming.downbeats.some(t => Math.abs(t - inStart - swap) < 0.08)) continue

          const lOut = Math.max(1e-4, windowLoudness(outgoing, outStart, outEnd))
          const lIn = Math.max(1e-4, windowLoudness(incoming, inStart, inStart + targetDur))
          // Avoid dead-air mixing over silent tails or near-silent intros.
          if (lOut < Math.max(0.008, outgoing.refRms * 0.28) || lIn < Math.max(0.008, incoming.refRms * 0.26)) continue
          const outActive = windowActiveFraction(outgoing, outStart, outEnd, 0.22)
          const inActive = windowActiveFraction(incoming, inStart, inStart + targetDur, 0.20)
          if (outActive < 0.65 || inActive < 0.60) continue

          const outChroma = averageChroma(
            outgoing.chromaFrames,
            outStart - outgoing.windowStartSec,
            outEnd - outgoing.windowStartSec,
          )
          const harmonicSim = cosineSimilarity(outChroma, inChroma)
          const vocalClash = measureVocalClash(outgoing, outStart, outSpanSec, incoming, inStart, targetDur)
          const preferredDur = vocalClash >= 0.24 ? 4.2 : (harmonicSim >= 0.7 ? 14 : 7.5)

          const cost =
            Math.abs(targetDur - preferredDur) / preferredDur
            + 0.22 * (Math.abs(outEnd - outgoing.bodyEndSec) / Math.max(1.5, barIn))
            + 0.4 * (Math.max(0, Math.log((outgoing.refRms || lOut) / lOut)) + Math.max(0, Math.log((incoming.refRms || lIn) / lIn)))
            + 0.1 * Math.abs(Math.log(lOut / lIn))
            + (1 - harmonicSim) * (targetDur / 8)
            + vocalClash * (1.8 + targetDur / 5)
            + 0.06 * Math.max(0, inStart - firstIn)
            + (1 - outActive) * 1.4
            + (1 - inActive) * 1.1

          if (cost < bestCost) {
            bestCost = cost
            bestPlan = {
              kind: 'beatmatch',
              outStartSec: outStart,
              inStartSec: inStart,
              durationSec: targetDur,
              outPlaybackRate: ratio,
              bassSwapProgress: 0.5,
              loudnessRatio: Math.max(0.5, Math.min(2, lIn / lOut)),
              bpmOut: outgoing.bpm,
              bpmIn: incoming.bpm,
              harmonicSim,
              vocalClash,
              vocalDuck: vocalClash >= 0.24,
            }
          }
        }
      }
    }
    if (bestPlan) return bestPlan
  }

  // Tier 2: Cross-BPM Downbeat Bridge (8% - 25% speed diff): tight 2-bar DJ HPF + Echo-Out
  // anchored on the cleanest low-vocal shared downbeat so two drum grooves never trainwreck.
  if (canUseGrid && speedDiff > 0.08 && speedDiff <= 0.25) {
    const inStart = incoming.downbeats.find(t => t >= Math.max(0, incoming.introStartSec - 0.15)) ?? incoming.downbeats[0]
    const barIn = incoming.beatPeriod * 4
    const bars = barIn > 2.8 ? 1 : 2
    const durationSec = Math.max(2.4, Math.min(5.8, bars * barIn))
    const swap = incoming.downbeats.find(t => t >= inStart + 0.3 * durationSec && t <= inStart + 0.7 * durationSec)
      ?? (bars === 1 ? inStart : undefined)
    const offset = (swap ?? inStart) - inStart
    const lastEnd = Math.min(outgoing.bodyEndSec, outgoing.trackDurationSec - 0.3)
    let bestBridge: AutoMixPlan | null = null
    let bestScore = Infinity
    for (const anchor of outgoing.downbeats) {
      const outStart = anchor - offset
      if (outStart < outgoing.windowStartSec + 0.5 || outStart + durationSec > lastEnd) continue
      if (inStart + durationSec >= incoming.windowStartSec + incoming.windowDurationSec - 2) continue
      const outActive = windowActiveFraction(outgoing, outStart, outStart + durationSec, 0.22)
      const inActive = windowActiveFraction(incoming, inStart, inStart + durationSec, 0.20)
      if (outActive < 0.60 || inActive < 0.55) continue
      const vocalClash = measureVocalClash(outgoing, outStart, durationSec, incoming, inStart, durationSec)
      const tailDist = (lastEnd - (outStart + durationSec)) / Math.max(1.5, barIn)
      const score = tailDist * 0.35 + vocalClash * 2.0 + (1 - outActive) * 1.2
      if (score < bestScore) {
        bestScore = score
        bestBridge = {
          kind: 'bridge',
          outStartSec: outStart,
          inStartSec: inStart,
          durationSec,
          outPlaybackRate: 1,
          bassSwapProgress: durationSec > 0 ? offset / durationSec : 0.5,
          loudnessRatio,
          bpmOut: outgoing.bpm,
          bpmIn: incoming.bpm,
          harmonicSim: 0.5,
          vocalClash,
          vocalDuck: vocalClash >= 0.24,
        }
      }
    }
    if (swap && bestBridge) return bestBridge
  }

  // Tier 3: Smart Equal-Power Crossfade fallback (trims dead silence & whispered fade-out tails)
  const inStart = Math.max(0, incoming.introStartSec)
  const audibleTailSpan = Math.max(0, outgoing.bodyEndSec - outgoing.windowStartSec - 0.5)
  const outgoingHasBody = outgoing.refRms >= 0.008 && audibleTailSpan >= 1.5
  let safeDuration = Math.max(
    1.5,
    Math.min(
      fallbackCrossfade,
      outgoing.trackDurationSec * 0.25,
      Math.max(1.5, incoming.trackDurationSec - inStart - 2),
      outgoingHasBody ? Math.max(1.5, audibleTailSpan) : 1.5,
    ),
  )
  let outStart = Math.max(
    outgoing.windowStartSec + 0.5,
    Math.min(outgoing.trackDurationSec - safeDuration - 0.2, outgoing.bodyEndSec - safeDuration),
  )
  // If the candidate overlap is still mostly silent, tighten to a crisp 1.5 s transition
  // right at the last active body edge so we never linger over dead air.
  if (windowActiveFraction(outgoing, outStart, outStart + safeDuration, 0.22) < 0.45) {
    safeDuration = Math.min(safeDuration, 1.5)
    outStart = Math.max(
      outgoing.windowStartSec + 0.5,
      Math.min(outgoing.trackDurationSec - safeDuration - 0.2, outgoing.bodyEndSec - safeDuration),
    )
  }
  const vocalClash = measureVocalClash(outgoing, outStart, safeDuration, incoming, inStart, safeDuration)

  return {
    kind: 'crossfade',
    outStartSec: outStart,
    inStartSec: inStart,
    durationSec: safeDuration,
    outPlaybackRate: 1,
    bassSwapProgress: 0.5,
    loudnessRatio,
    bpmOut: outgoing.bpm,
    bpmIn: incoming.bpm,
    harmonicSim: 0,
    vocalClash,
    vocalDuck: vocalClash >= 0.28,
  }
}

export function mixLoudnessGains(loudnessRatio: number, progress: number) {
  const p = Math.max(0, Math.min(1, progress))
  const r = Math.max(0.5, Math.min(2, loudnessRatio))
  const outGain = 1 + (Math.min(r, 1) - 1) * p
  const rPrime = Math.max(r, 1)
  const inGain = (1 / rPrime) + (1 - 1 / rPrime) * p
  return { outGain, inGain }
}
