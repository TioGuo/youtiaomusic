// Exact 6144-point mixed-radix (3 x 2048) FFT + UVR5 MDX-Net STFT/ISTFT
// matching UVR_MDXNET_3_9662.onnx (n_fft=6144, hop=1024, dim_f=2048, dim_t=256, compensate=1.035).

export const MDX_N_FFT = 6144
export const MDX_HOP = 1024
export const MDX_DIM_F = 2048
export const MDX_DIM_T = 256
export const MDX_COMPENSATE = 1.035
export const MDX_SAMPLE_RATE = 44100
export const MDX_MAX_SECONDS = 16

const RADIX2 = 2048
const PAD = MDX_N_FFT / 2 // 3072
const SQRT3_HALF = Math.sqrt(3) / 2

// Periodic Hann window matching torch.hann_window(6144, periodic=True).
const HANN = Float32Array.from({ length: MDX_N_FFT }, (_, i) => 0.5 * (1 - Math.cos((2 * Math.PI * i) / MDX_N_FFT)))

// Precomputed twiddle tables for radix-3 outer combine stage.
const TW1_RE = new Float32Array(RADIX2)
const TW1_IM = new Float32Array(RADIX2)
const TW2_RE = new Float32Array(RADIX2)
const TW2_IM = new Float32Array(RADIX2)
for (let k = 0; k < RADIX2; k++) {
  const a1 = (-2 * Math.PI * k) / MDX_N_FFT
  TW1_RE[k] = Math.cos(a1)
  TW1_IM[k] = Math.sin(a1)
  const a2 = 2 * a1
  TW2_RE[k] = Math.cos(a2)
  TW2_IM[k] = Math.sin(a2)
}

function fft2048InPlace(real: Float32Array, imag: Float32Array): void {
  const n = RADIX2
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
}

// Reusable scratch buffers for 6144-point mixed-radix FFT.
const r0 = new Float32Array(RADIX2)
const i0 = new Float32Array(RADIX2)
const r1 = new Float32Array(RADIX2)
const i1 = new Float32Array(RADIX2)
const r2 = new Float32Array(RADIX2)
const i2 = new Float32Array(RADIX2)

export function fft6144(real: Float32Array, imag: Float32Array): void {
  for (let m = 0; m < RADIX2; m++) {
    const base = m * 3
    r0[m] = real[base]; i0[m] = imag[base]
    r1[m] = real[base + 1]; i1[m] = imag[base + 1]
    r2[m] = real[base + 2]; i2[m] = imag[base + 2]
  }
  fft2048InPlace(r0, i0)
  fft2048InPlace(r1, i1)
  fft2048InPlace(r2, i2)

  for (let k = 0; k < RADIX2; k++) {
    const ar = r0[k]
    const ai = i0[k]
    const br = r1[k] * TW1_RE[k] - i1[k] * TW1_IM[k]
    const bi = r1[k] * TW1_IM[k] + i1[k] * TW1_RE[k]
    const cr = r2[k] * TW2_RE[k] - i2[k] * TW2_IM[k]
    const ci = r2[k] * TW2_IM[k] + i2[k] * TW2_RE[k]

    const bcRe = br + cr
    const bcIm = bi + ci
    const diffRe = br - cr
    const diffIm = bi - ci

    real[k] = ar + bcRe
    imag[k] = ai + bcIm

    const midRe = ar - 0.5 * bcRe
    const midIm = ai - 0.5 * bcIm
    const rotRe = SQRT3_HALF * diffIm
    const rotIm = -SQRT3_HALF * diffRe

    real[k + RADIX2] = midRe + rotRe
    imag[k + RADIX2] = midIm + rotIm
    real[k + RADIX2 * 2] = midRe - rotRe
    imag[k + RADIX2 * 2] = midIm - rotIm
  }
}

export function ifft6144(real: Float32Array, imag: Float32Array): void {
  for (let i = 0; i < MDX_N_FFT; i++) imag[i] = -imag[i]
  fft6144(real, imag)
  const inv = 1 / MDX_N_FFT
  for (let i = 0; i < MDX_N_FFT; i++) {
    real[i] *= inv
    imag[i] = -imag[i] * inv
  }
}

function reflectIndex(index: number, length: number): number {
  if (length <= 1) return 0
  let i = index
  while (i < 0 || i >= length) {
    if (i < 0) i = -i
    if (i >= length) i = 2 * length - 2 - i
  }
  return i
}

// Compute STFT tensor [1, 4, MDX_DIM_F, MDX_DIM_T] for a stereo chunk of chunkLen samples.
export function mdxStftChunk(left: Float32Array, right: Float32Array): Float32Array {
  const len = left.length
  const spec = new Float32Array(4 * MDX_DIM_F * MDX_DIM_T)
  const real = new Float32Array(MDX_N_FFT)
  const imag = new Float32Array(MDX_N_FFT)
  const plane = MDX_DIM_F * MDX_DIM_T

  for (let ch = 0; ch < 2; ch++) {
    const src = ch === 0 ? left : right
    const reBase = ch * 2 * plane
    const imBase = (ch * 2 + 1) * plane
    for (let t = 0; t < MDX_DIM_T; t++) {
      const origin = t * MDX_HOP - PAD
      for (let i = 0; i < MDX_N_FFT; i++) {
        real[i] = src[reflectIndex(origin + i, len)] * HANN[i]
        imag[i] = 0
      }
      fft6144(real, imag)
      for (let f = 0; f < MDX_DIM_F; f++) {
        const idx = f * MDX_DIM_T + t
        spec[reBase + idx] = real[f]
        spec[imBase + idx] = imag[f]
      }
    }
  }
  return spec
}

// Inverse STFT from [1, 4, MDX_DIM_F, MDX_DIM_T] back to stereo time-domain chunk.
export function mdxIstftChunk(spec: Float32Array, chunkLen: number, compensate = MDX_COMPENSATE): {
  left: Float32Array
  right: Float32Array
} {
  const paddedLen = chunkLen + 2 * PAD
  const real = new Float32Array(MDX_N_FFT)
  const imag = new Float32Array(MDX_N_FFT)
  const plane = MDX_DIM_F * MDX_DIM_T
  const norm = new Float32Array(paddedLen)

  for (let t = 0; t < MDX_DIM_T; t++) {
    const origin = t * MDX_HOP
    for (let i = 0; i < MDX_N_FFT; i++) {
      const pos = origin + i
      if (pos < paddedLen) norm[pos] += HANN[i] * HANN[i]
    }
  }

  const channels = [new Float32Array(chunkLen), new Float32Array(chunkLen)]
  for (let ch = 0; ch < 2; ch++) {
    const acc = new Float32Array(paddedLen)
    const reBase = ch * 2 * plane
    const imBase = (ch * 2 + 1) * plane
    for (let t = 0; t < MDX_DIM_T; t++) {
      real.fill(0)
      imag.fill(0)
      // Fill positive frequencies 0..MDX_DIM_F-1 and Hermitian mirror.
      real[0] = spec[reBase + t]
      imag[0] = spec[imBase + t]
      for (let f = 1; f < MDX_DIM_F; f++) {
        const idx = f * MDX_DIM_T + t
        const re = spec[reBase + idx]
        const im = spec[imBase + idx]
        real[f] = re
        imag[f] = im
        real[MDX_N_FFT - f] = re
        imag[MDX_N_FFT - f] = -im
      }
      ifft6144(real, imag)
      const origin = t * MDX_HOP
      for (let i = 0; i < MDX_N_FFT; i++) {
        const pos = origin + i
        if (pos < paddedLen) acc[pos] += real[i] * HANN[i]
      }
    }
    const out = channels[ch]
    for (let i = 0; i < chunkLen; i++) {
      const denom = norm[i + PAD]
      out[i] = denom > 1e-8 ? (acc[i + PAD] / denom) * compensate : 0
    }
  }
  return { left: channels[0], right: channels[1] }
}

// Separate stereo 44.1 kHz audio into vocals + instrumental using overlapping 5.94 s chunks
// with smooth cosine crossfading across chunk boundaries to avoid seam artifacts.
export async function separateVocalChunks(
  left: Float32Array,
  right: Float32Array,
  runChunk: (spec: Float32Array) => Promise<Float32Array>,
): Promise<{
  vocalsLeft: Float32Array
  vocalsRight: Float32Array
  instLeft: Float32Array
  instRight: Float32Array
}> {
  const total = Math.min(left.length, right.length)
  const chunkSamples = (MDX_DIM_T - 1) * MDX_HOP // 255 * 1024 = 261,120 samples (~5.92 s)
  const overlap = 16 * MDX_HOP // ~0.37 s overlap crossfade between chunks
  const step = chunkSamples - overlap

  const vocalsLeft = new Float32Array(total)
  const vocalsRight = new Float32Array(total)
  const weights = new Float32Array(total)

  const chunkL = new Float32Array(chunkSamples)
  const chunkR = new Float32Array(chunkSamples)

  for (let start = 0; start < total; start += step) {
    const valid = Math.min(chunkSamples, total - start)
    chunkL.fill(0)
    chunkR.fill(0)
    chunkL.set(left.subarray(start, start + valid), 0)
    chunkR.set(right.subarray(start, start + valid), 0)

    const spec = mdxStftChunk(chunkL, chunkR)
    const vocalSpec = await runChunk(spec)
    const { left: vL, right: vR } = mdxIstftChunk(vocalSpec, chunkSamples)

    const hasPrev = start > 0
    const hasNext = start + chunkSamples < total
    for (let i = 0; i < valid; i++) {
      let w = 1
      if (hasPrev && i < overlap) w = Math.min(w, 0.5 * (1 - Math.cos((Math.PI * i) / overlap)))
      if (hasNext && i >= valid - overlap) w = Math.min(w, 0.5 * (1 - Math.cos((Math.PI * (valid - 1 - i)) / overlap)))
      vocalsLeft[start + i] += vL[i] * w
      vocalsRight[start + i] += vR[i] * w
      weights[start + i] += w
    }
    if (!hasNext) break
  }

  const instLeft = new Float32Array(total)
  const instRight = new Float32Array(total)
  for (let i = 0; i < total; i++) {
    const w = weights[i] > 1e-6 ? weights[i] : 1
    vocalsLeft[i] /= w
    vocalsRight[i] /= w
    instLeft[i] = left[i] - vocalsLeft[i]
    instRight[i] = right[i] - vocalsRight[i]
  }
  return { vocalsLeft, vocalsRight, instLeft, instRight }
}
