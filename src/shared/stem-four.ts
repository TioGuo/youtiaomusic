import type { AutoMixPlan } from './automix'

export type FourStemRole = 'drums' | 'bass' | 'vocals' | 'other'

export interface FourStemGains {
  drums: number
  bass: number
  vocals: number
  other: number
}

export interface FourStemHandoverGains {
  out: FourStemGains
  in: FourStemGains
}

export interface StereoAudio {
  left: Float32Array
  right: Float32Array
}

export interface FourStemBuffers {
  drums: StereoAudio
  bass: StereoAudio
  vocals: StereoAudio
  other: StereoAudio
}

const STEM_FFT_SIZE = 2048
const STEM_HOP_SIZE = 512
const STEM_BINS = STEM_FFT_SIZE / 2 + 1 // 1025
const STEM_HALF_FFT = STEM_FFT_SIZE / 2

const STEM_HANN = Float32Array.from(
  { length: STEM_FFT_SIZE },
  (_, i) => 0.5 * (1 - Math.cos((2 * Math.PI * i) / STEM_FFT_SIZE)),
)

function clamp01(v: number): number {
  return Math.max(0, Math.min(1, v))
}

function smoothCos(edge0: number, edge1: number, x: number): number {
  if (edge1 <= edge0) return x >= edge1 ? 1 : 0
  const t = clamp01((x - edge0) / (edge1 - edge0))
  return 0.5 * (1 - Math.cos(Math.PI * t))
}

function loudnessScale(loudnessRatio: number, progress: number) {
  const p = clamp01(progress)
  const r = Math.max(0.5, Math.min(2, Number.isFinite(loudnessRatio) ? loudnessRatio : 1))
  const outGain = 1 + (Math.min(r, 1) - 1) * p
  const rPrime = Math.max(r, 1)
  const inGain = (1 / rPrime) + (1 - 1 / rPrime) * p
  return { outGain, inGain }
}

// Shared 4-stem DJ handover choreography used identically across Desktop, HarmonyOS, Android, and iOS.
// Guarantees out = {1,1,1,1}, in = {0,0,0,0} at p = 0 and out = {0,0,0,0}, in = {1,1,1,1} at p = 1.
export function computeFourStemHandoverGains(
  plan: Pick<AutoMixPlan, 'kind' | 'bassSwapProgress' | 'loudnessRatio' | 'vocalClash' | 'vocalDuck'>,
  progress: number,
): FourStemHandoverGains {
  const p = clamp01(progress)
  const { outGain, inGain } = loudnessScale(plan.loudnessRatio, p)
  const swap = Math.max(0.25, Math.min(0.75, Number.isFinite(plan.bassSwapProgress) ? plan.bassSwapProgress : 0.5))
  const highVocalClash = (plan.vocalClash ?? 0) >= 0.24 || !!plan.vocalDuck

  let outVoc = 0
  let inVoc = 0
  let outBass = 0
  let inBass = 0
  let outDrums = 0
  let inDrums = 0
  const outOther = Math.cos(p * Math.PI * 0.5)
  const inOther = Math.sin(p * Math.PI * 0.5)

  if (plan.kind === 'beatmatch') {
    outVoc = 1 - smoothCos(0, highVocalClash ? 0.28 : 0.38, p)
    inVoc = smoothCos(highVocalClash ? 0.36 : 0.30, highVocalClash ? 0.64 : 0.58, p)
    outBass = 1 - smoothCos(swap - 0.10, swap + 0.08, p)
    inBass = smoothCos(swap - 0.08, swap + 0.10, p)
    outDrums = 1 - smoothCos(swap - 0.08, Math.min(0.92, swap + 0.28), p)
    inDrums = smoothCos(Math.max(0.12, swap - 0.26), swap + 0.10, p)
  } else if (plan.kind === 'bridge') {
    outVoc = 1 - smoothCos(0, highVocalClash ? 0.24 : 0.32, p)
    inVoc = smoothCos(Math.max(0.34, swap - 0.04), Math.min(0.76, swap + 0.26), p)
    outDrums = 1 - smoothCos(swap - 0.06, swap + 0.04, p)
    inDrums = smoothCos(swap - 0.04, swap + 0.06, p)
    outBass = 1 - smoothCos(swap - 0.08, swap + 0.04, p)
    inBass = smoothCos(swap - 0.04, swap + 0.08, p)
  } else {
    outVoc = 1 - smoothCos(0.04, highVocalClash ? 0.42 : 0.56, p)
    inVoc = smoothCos(highVocalClash ? 0.42 : 0.34, 0.82, p)
    outBass = 1 - smoothCos(0.28, 0.64, p)
    inBass = smoothCos(0.36, 0.72, p)
    outDrums = outOther
    inDrums = inOther
  }

  return {
    out: {
      drums: outGain * outDrums,
      bass: outGain * outBass,
      vocals: outGain * outVoc,
      other: outGain * outOther,
    },
    in: {
      drums: inGain * inDrums,
      bass: inGain * inBass,
      vocals: inGain * inVoc,
      other: inGain * inOther,
    },
  }
}

function fft2048(real: Float32Array, imag: Float32Array, inverse: boolean): void {
  const n = STEM_FFT_SIZE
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
  const sign = inverse ? 1 : -1
  for (let len = 2; len <= n; len <<= 1) {
    const half = len >> 1
    const angle = (sign * 2 * Math.PI) / len
    const wReStep = Math.cos(angle)
    const wImStep = Math.sin(angle)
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
        const nextWr = wr * wReStep - wi * wImStep
        wi = wr * wImStep + wi * wReStep
        wr = nextWr
      }
    }
  }
  if (inverse) {
    const inv = 1 / n
    for (let i = 0; i < n; i++) {
      real[i] *= inv
      imag[i] *= inv
    }
  }
}

function median9(buf: Float32Array, len: number): number {
  for (let i = 1; i < len; i++) {
    const v = buf[i]
    let k = i - 1
    while (k >= 0 && buf[k] > v) {
      buf[k + 1] = buf[k]
      k--
    }
    buf[k + 1] = v
  }
  return buf[len >> 1]
}

function buildBandWeights(sampleRate: number) {
  const bassWeight = new Float32Array(STEM_BINS)
  const drumWeight = new Float32Array(STEM_BINS)
  const vocalWeight = new Float32Array(STEM_BINS)
  const binHz = sampleRate / STEM_FFT_SIZE
  for (let b = 0; b < STEM_BINS; b++) {
    const hz = b * binHz
    bassWeight[b] = 1 - smoothCos(150, 230, hz)
    drumWeight[b] = smoothCos(30, 50, hz) * (1 - smoothCos(14000, 17500, hz))
    vocalWeight[b] = smoothCos(220, 320, hz) * (1 - smoothCos(3400, 4800, hz))
  }
  return { bassWeight, drumWeight, vocalWeight }
}

// Phase-coherent 4-stem separation (drums / bass / vocals / other) with exact linear reconstruction:
// drums + bass + vocals + other === original (to float32 epsilon).
// When preSeparatedVocals (e.g. from UVR_MDXNET_3_9662.onnx) is provided, those AI vocals are
// preserved verbatim and the instrumental residual is split into bass / drums / other via STFT HPSS.
export function separateFourStemsDsp(
  left: Float32Array,
  right: Float32Array,
  sampleRate: number,
  preSeparatedVocals?: StereoAudio,
): FourStemBuffers {
  const total = Math.min(left.length, right.length)
  const drumsL = new Float32Array(total)
  const drumsR = new Float32Array(total)
  const bassL = new Float32Array(total)
  const bassR = new Float32Array(total)
  const vocalsL = new Float32Array(total)
  const vocalsR = new Float32Array(total)
  const otherL = new Float32Array(total)
  const otherR = new Float32Array(total)
  if (total === 0) {
    return {
      drums: { left: drumsL, right: drumsR },
      bass: { left: bassL, right: bassR },
      vocals: { left: vocalsL, right: vocalsR },
      other: { left: otherL, right: otherR },
    }
  }

  const usePreVocals = !!(preSeparatedVocals
    && preSeparatedVocals.left.length >= total
    && preSeparatedVocals.right.length >= total)

  const srcL = new Float32Array(total)
  const srcR = new Float32Array(total)
  if (usePreVocals) {
    for (let i = 0; i < total; i++) {
      const vl = preSeparatedVocals!.left[i]
      const vr = preSeparatedVocals!.right[i]
      vocalsL[i] = vl
      vocalsR[i] = vr
      srcL[i] = left[i] - vl
      srcR[i] = right[i] - vr
    }
  } else {
    srcL.set(left.subarray(0, total))
    srcR.set(right.subarray(0, total))
  }

  const pad = STEM_HALF_FFT
  const paddedLen = total + 2 * pad
  const numFrames = Math.max(1, Math.floor((paddedLen - STEM_FFT_SIZE) / STEM_HOP_SIZE) + 1)
  const totalBins = numFrames * STEM_BINS

  const lReAll = new Float32Array(totalBins)
  const lImAll = new Float32Array(totalBins)
  const rReAll = new Float32Array(totalBins)
  const rImAll = new Float32Array(totalBins)
  const magAll = new Float32Array(totalBins)

  const re = new Float32Array(STEM_FFT_SIZE)
  const im = new Float32Array(STEM_FFT_SIZE)

  const readSample = (arr: Float32Array, pos: number) => {
    const idx = pos - pad
    return idx >= 0 && idx < total ? arr[idx] : 0
  }

  for (let t = 0; t < numFrames; t++) {
    const origin = t * STEM_HOP_SIZE
    const base = t * STEM_BINS
    for (let i = 0; i < STEM_FFT_SIZE; i++) {
      re[i] = readSample(srcL, origin + i) * STEM_HANN[i]
      im[i] = 0
    }
    fft2048(re, im, false)
    for (let b = 0; b < STEM_BINS; b++) {
      lReAll[base + b] = re[b]
      lImAll[base + b] = im[b]
    }
    for (let i = 0; i < STEM_FFT_SIZE; i++) {
      re[i] = readSample(srcR, origin + i) * STEM_HANN[i]
      im[i] = 0
    }
    fft2048(re, im, false)
    for (let b = 0; b < STEM_BINS; b++) {
      const rRe = re[b]
      const rIm = im[b]
      rReAll[base + b] = rRe
      rImAll[base + b] = rIm
      const lRe = lReAll[base + b]
      const lIm = lImAll[base + b]
      magAll[base + b] = Math.sqrt(lRe * lRe + lIm * lIm + rRe * rRe + rIm * rIm)
    }
  }

  const { bassWeight, drumWeight, vocalWeight } = buildBandWeights(sampleRate)
  const winBuf = new Float32Array(9)
  const accDrumsL = new Float32Array(paddedLen)
  const accDrumsR = new Float32Array(paddedLen)
  const accBassL = new Float32Array(paddedLen)
  const accBassR = new Float32Array(paddedLen)
  const accVoc = usePreVocals ? null : new Float32Array(paddedLen)
  const norm = new Float32Array(paddedLen)

  const synthRe = new Float32Array(STEM_FFT_SIZE)
  const synthIm = new Float32Array(STEM_FFT_SIZE)
  const dReL = new Float32Array(STEM_BINS)
  const dImL = new Float32Array(STEM_BINS)
  const dReR = new Float32Array(STEM_BINS)
  const dImR = new Float32Array(STEM_BINS)
  const bReL = new Float32Array(STEM_BINS)
  const bImL = new Float32Array(STEM_BINS)
  const bReR = new Float32Array(STEM_BINS)
  const bImR = new Float32Array(STEM_BINS)
  const vRe = usePreVocals ? null : new Float32Array(STEM_BINS)
  const vIm = usePreVocals ? null : new Float32Array(STEM_BINS)

  const synthAndAdd = (specRe: Float32Array, specIm: Float32Array, acc: Float32Array, origin: number) => {
    synthRe[0] = specRe[0]
    synthIm[0] = 0
    synthRe[STEM_HALF_FFT] = specRe[STEM_HALF_FFT]
    synthIm[STEM_HALF_FFT] = 0
    for (let b = 1; b < STEM_HALF_FFT; b++) {
      const sr = specRe[b]
      const si = specIm[b]
      synthRe[b] = sr
      synthIm[b] = si
      synthRe[STEM_FFT_SIZE - b] = sr
      synthIm[STEM_FFT_SIZE - b] = -si
    }
    fft2048(synthRe, synthIm, true)
    for (let i = 0; i < STEM_FFT_SIZE; i++) {
      const pos = origin + i
      if (pos < paddedLen) acc[pos] += synthRe[i] * STEM_HANN[i]
    }
  }

  for (let t = 0; t < numFrames; t++) {
    const base = t * STEM_BINS
    const origin = t * STEM_HOP_SIZE
    for (let i = 0; i < STEM_FFT_SIZE; i++) {
      const pos = origin + i
      if (pos < paddedLen) norm[pos] += STEM_HANN[i] * STEM_HANN[i]
    }

    for (let b = 0; b < STEM_BINS; b++) {
      // Harmonic median across time (9 frames ~104 ms at 44.1 kHz)
      let tCount = 0
      for (let dt = -4; dt <= 4; dt++) {
        const ti = t + dt
        if (ti >= 0 && ti < numFrames) winBuf[tCount++] = magAll[ti * STEM_BINS + b]
      }
      const harm = median9(winBuf, tCount)

      // Percussive median across frequency (9 bins ~194 Hz at 44.1 kHz)
      let fCount = 0
      for (let df = -4; df <= 4; df++) {
        const fi = b + df
        if (fi >= 0 && fi < STEM_BINS) winBuf[fCount++] = magAll[base + fi]
      }
      const perc = median9(winBuf, fCount)

      const h2 = harm * harm
      const p2 = perc * perc
      const mPerc = p2 / (h2 + p2 + 1e-12)
      const mHarm = 1 - mPerc

      let lRe = lReAll[base + b]
      let lIm = lImAll[base + b]
      let rRe = rReAll[base + b]
      let rIm = rImAll[base + b]

      if (!usePreVocals && vRe && vIm) {
        const midRe = 0.5 * (lRe + rRe)
        const midIm = 0.5 * (lIm + rIm)
        const sideRe = 0.5 * (lRe - rRe)
        const sideIm = 0.5 * (lIm - rIm)
        const midPow = midRe * midRe + midIm * midIm
        const sidePow = sideRe * sideRe + sideIm * sideIm
        const centerMask = clamp01((midPow - 0.35 * sidePow) / (midPow + sidePow + 1e-12))
        const wVoc = mHarm * vocalWeight[b] * centerMask
        const vr = midRe * wVoc
        const vi = midIm * wVoc
        vRe[b] = vr
        vIm[b] = vi
        lRe -= vr
        lIm -= vi
        rRe -= vr
        rIm -= vi
      }

      const wBass = mHarm * bassWeight[b]
      const wDrum = mPerc * drumWeight[b]
      bReL[b] = lRe * wBass
      bImL[b] = lIm * wBass
      bReR[b] = rRe * wBass
      bImR[b] = rIm * wBass
      dReL[b] = lRe * wDrum
      dImL[b] = lIm * wDrum
      dReR[b] = rRe * wDrum
      dImR[b] = rIm * wDrum
    }

    synthAndAdd(dReL, dImL, accDrumsL, origin)
    synthAndAdd(dReR, dImR, accDrumsR, origin)
    synthAndAdd(bReL, bImL, accBassL, origin)
    synthAndAdd(bReR, bImR, accBassR, origin)
    if (accVoc && vRe && vIm) synthAndAdd(vRe, vIm, accVoc, origin)
  }

  for (let i = 0; i < total; i++) {
    const d = norm[i + pad]
    const inv = d > 1e-8 ? 1 / d : 0
    const dl = accDrumsL[i + pad] * inv
    const dr = accDrumsR[i + pad] * inv
    const bl = accBassL[i + pad] * inv
    const br = accBassR[i + pad] * inv
    drumsL[i] = dl
    drumsR[i] = dr
    bassL[i] = bl
    bassR[i] = br
    if (accVoc) {
      const v = accVoc[i + pad] * inv
      vocalsL[i] = v
      vocalsR[i] = v
    }
    otherL[i] = left[i] - vocalsL[i] - dl - bl
    otherR[i] = right[i] - vocalsR[i] - dr - br
  }

  return {
    drums: { left: drumsL, right: drumsR },
    bass: { left: bassL, right: bassR },
    vocals: { left: vocalsL, right: vocalsR },
    other: { left: otherL, right: otherR },
  }
}

// Fast pitch-preserving WSOLA stereo time-stretch for mobile beatmatch (±8% tempo sync).
// rate > 1 plays outgoing faster (shorter output), rate < 1 plays outgoing slower (longer output).
export function wsolaTimeStretchStereo(
  left: Float32Array,
  right: Float32Array,
  sampleRate: number,
  rate: number,
): StereoAudio {
  const srcLen = Math.min(left.length, right.length)
  if (srcLen === 0 || !Number.isFinite(rate) || Math.abs(rate - 1) <= 0.002) {
    return { left: Float32Array.from(left.subarray(0, srcLen)), right: Float32Array.from(right.subarray(0, srcLen)) }
  }
  const clampedRate = Math.max(0.85, Math.min(1.18, rate))
  const outLen = Math.max(1, Math.round(srcLen / clampedRate))
  const winSize = Math.max(256, Math.round(sampleRate * 0.028) & ~1)
  const synHop = winSize >> 1
  const searchRadius = Math.max(32, Math.round(sampleRate * 0.007))
  const win = Float32Array.from({ length: winSize }, (_, i) => 0.5 * (1 - Math.cos((2 * Math.PI * i) / (winSize - 1))))

  const outL = new Float32Array(outLen)
  const outR = new Float32Array(outLen)
  const norm = new Float32Array(outLen)

  const mono = new Float32Array(srcLen)
  for (let i = 0; i < srcLen; i++) mono[i] = 0.5 * (left[i] + right[i])

  let prevNaturalEnd = 0
  for (let outPos = 0; outPos < outLen; outPos += synHop) {
    const targetIn = Math.round(outPos * clampedRate)
    let bestIn = Math.max(0, Math.min(srcLen - winSize, targetIn))
    if (outPos > 0 && prevNaturalEnd + synHop < srcLen) {
      const minCand = Math.max(0, targetIn - searchRadius)
      const maxCand = Math.min(srcLen - winSize, targetIn + searchRadius)
      let bestScore = -Infinity
      for (let cand = minCand; cand <= maxCand; cand += 2) {
        let dot = 0
        let eA = 1e-9
        let eB = 1e-9
        for (let k = 0; k < synHop; k += 2) {
          const refIdx = prevNaturalEnd + k
          if (refIdx >= srcLen) break
          const a = mono[refIdx]
          const b = mono[cand + k]
          dot += a * b
          eA += a * a
          eB += b * b
        }
        const score = dot / Math.sqrt(eA * eB)
        if (score > bestScore) {
          bestScore = score
          bestIn = cand
        }
      }
    }
    prevNaturalEnd = Math.min(srcLen - 1, bestIn + synHop)
    const copy = Math.min(winSize, outLen - outPos, srcLen - bestIn)
    for (let k = 0; k < copy; k++) {
      const w = win[k]
      outL[outPos + k] += left[bestIn + k] * w
      outR[outPos + k] += right[bestIn + k] * w
      norm[outPos + k] += w
    }
  }
  for (let i = 0; i < outLen; i++) {
    const d = norm[i]
    if (d > 1e-6) {
      outL[i] /= d
      outR[i] /= d
    }
  }
  return { left: outL, right: outR }
}

function softLimit(x: number): number {
  const scaled = x * 0.94
  const over = Math.abs(scaled) - 0.85
  return over <= 0 ? scaled : Math.sign(scaled) * (0.85 + 0.15 * Math.tanh(over / 0.15))
}

// Render a sample-locked 4-stem DJ transition bridge (durationSec + tailSec of clean incoming Track B)
// as interleaved 16-bit PCM, ready to wrap in a WAV header for HarmonyOS, Android, and iOS playback.
export function renderFourStemBridgePcm(
  outAudio: StereoAudio,
  inAudio: StereoAudio,
  sampleRate: number,
  plan: Pick<AutoMixPlan, 'kind' | 'durationSec' | 'outPlaybackRate' | 'bassSwapProgress' | 'loudnessRatio' | 'vocalClash' | 'vocalDuck'>,
  tailSec = 0.5,
  preOutVocals?: StereoAudio,
  preInVocals?: StereoAudio,
): Int16Array {
  const mixFrames = Math.max(1, Math.round(plan.durationSec * sampleRate))
  const rate = Number.isFinite(plan.outPlaybackRate) ? Math.max(0.88, Math.min(1.12, plan.outPlaybackRate)) : 1
  const outStretched = Math.abs(rate - 1) > 0.004
    ? wsolaTimeStretchStereo(outAudio.left, outAudio.right, sampleRate, rate)
    : outAudio
  const outVocStretched = preOutVocals && Math.abs(rate - 1) > 0.004
    ? wsolaTimeStretchStereo(preOutVocals.left, preOutVocals.right, sampleRate, rate)
    : preOutVocals

  const availMix = Math.min(mixFrames, outStretched.left.length, inAudio.left.length)
  if (availMix < Math.round(sampleRate * 0.5)) return new Int16Array(0)

  const outStems = separateFourStemsDsp(
    outStretched.left.subarray(0, availMix),
    outStretched.right.subarray(0, availMix),
    sampleRate,
    outVocStretched
      ? { left: outVocStretched.left.subarray(0, availMix), right: outVocStretched.right.subarray(0, availMix) }
      : undefined,
  )
  const inStems = separateFourStemsDsp(
    inAudio.left.subarray(0, availMix),
    inAudio.right.subarray(0, availMix),
    sampleRate,
    preInVocals
      ? { left: preInVocals.left.subarray(0, availMix), right: preInVocals.right.subarray(0, availMix) }
      : undefined,
  )

  const extraTail = Math.max(0, Math.min(Math.round(tailSec * sampleRate), inAudio.left.length - availMix))
  const totalFrames = availMix + extraTail
  const pcm = new Int16Array(totalFrames * 2)
  const denom = Math.max(1, availMix - 1)

  for (let i = 0; i < availMix; i++) {
    const p = i / denom
    const g = computeFourStemHandoverGains(plan, p)
    const mixL =
      outStems.drums.left[i] * g.out.drums +
      outStems.bass.left[i] * g.out.bass +
      outStems.vocals.left[i] * g.out.vocals +
      outStems.other.left[i] * g.out.other +
      inStems.drums.left[i] * g.in.drums +
      inStems.bass.left[i] * g.in.bass +
      inStems.vocals.left[i] * g.in.vocals +
      inStems.other.left[i] * g.in.other
    const mixR =
      outStems.drums.right[i] * g.out.drums +
      outStems.bass.right[i] * g.out.bass +
      outStems.vocals.right[i] * g.out.vocals +
      outStems.other.right[i] * g.out.other +
      inStems.drums.right[i] * g.in.drums +
      inStems.bass.right[i] * g.in.bass +
      inStems.vocals.right[i] * g.in.vocals +
      inStems.other.right[i] * g.in.other
    const sl = softLimit(mixL)
    const sr = softLimit(mixR)
    pcm[i * 2] = sl < 0 ? Math.round(sl * 32768) : Math.round(sl * 32767)
    pcm[i * 2 + 1] = sr < 0 ? Math.round(sr * 32768) : Math.round(sr * 32767)
  }

  for (let i = 0; i < extraTail; i++) {
    const sl = softLimit(inAudio.left[availMix + i])
    const sr = softLimit(inAudio.right[availMix + i])
    const idx = (availMix + i) * 2
    pcm[idx] = sl < 0 ? Math.round(sl * 32768) : Math.round(sl * 32767)
    pcm[idx + 1] = sr < 0 ? Math.round(sr * 32768) : Math.round(sr * 32767)
  }

  return pcm
}

export function encodeStereoWav16(pcm: Int16Array, sampleRate: number): Uint8Array {
  const dataBytes = pcm.byteLength
  const out = new Uint8Array(44 + dataBytes)
  const view = new DataView(out.buffer)
  out.set([0x52, 0x49, 0x46, 0x46], 0) // RIFF
  view.setUint32(4, 36 + dataBytes, true)
  out.set([0x57, 0x41, 0x56, 0x45, 0x66, 0x6d, 0x74, 0x20], 8) // WAVEfmt 
  view.setUint32(16, 16, true)
  view.setUint16(20, 1, true) // PCM
  view.setUint16(22, 2, true) // stereo
  view.setUint32(24, sampleRate, true)
  view.setUint32(28, sampleRate * 4, true)
  view.setUint16(32, 4, true)
  view.setUint16(34, 16, true)
  out.set([0x64, 0x61, 0x74, 0x61], 36) // data
  view.setUint32(40, dataBytes, true)
  out.set(new Uint8Array(pcm.buffer, pcm.byteOffset, pcm.byteLength), 44)
  return out
}
