import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import {
  fft6144,
  ifft6144,
  MDX_DIM_F,
  MDX_DIM_T,
  MDX_N_FFT,
  MDX_SAMPLE_RATE,
  mdxIstftChunk,
  mdxStftChunk,
  separateVocalChunks,
} from '../src/shared/mdx-stft.ts'

test('fft6144 and ifft6144 invert a mixed-frequency signal accurately', () => {
  const original = new Float32Array(MDX_N_FFT)
  const real = new Float32Array(MDX_N_FFT)
  const imag = new Float32Array(MDX_N_FFT)
  for (let i = 0; i < MDX_N_FFT; i++) {
    const v = Math.sin((2 * Math.PI * 17 * i) / MDX_N_FFT) + 0.5 * Math.cos((2 * Math.PI * 413 * i) / MDX_N_FFT)
    original[i] = v
    real[i] = v
  }
  fft6144(real, imag)
  ifft6144(real, imag)
  let maxErr = 0
  for (let i = 0; i < MDX_N_FFT; i++) {
    maxErr = Math.max(maxErr, Math.abs(real[i] - original[i]), Math.abs(imag[i]))
  }
  assert.ok(maxErr < 1e-4, `expected round-trip FFT error < 1e-4, got ${maxErr}`)
})

test('mdxStftChunk and mdxIstftChunk reconstruct band-limited stereo audio', () => {
  const len = 65536
  const left = new Float32Array(len)
  const right = new Float32Array(len)
  for (let i = 0; i < len; i++) {
    const t = i / MDX_SAMPLE_RATE
    left[i] = 0.6 * Math.sin(2 * Math.PI * 440 * t) + 0.3 * Math.sin(2 * Math.PI * 1200 * t)
    right[i] = 0.5 * Math.sin(2 * Math.PI * 660 * t) + 0.25 * Math.sin(2 * Math.PI * 2400 * t)
  }
  const spec = mdxStftChunk(left, right)
  assert.equal(spec.length, 4 * MDX_DIM_F * MDX_DIM_T)
  const { left: outL, right: outR } = mdxIstftChunk(spec, len, 1)
  // Measure interior reconstruction error away from edge padding.
  let maxErr = 0
  for (let i = 4096; i < len - 4096; i++) {
    maxErr = Math.max(maxErr, Math.abs(outL[i] - left[i]), Math.abs(outR[i] - right[i]))
  }
  assert.ok(maxErr < 1e-3, `expected STFT/ISTFT reconstruction error < 1e-3, got ${maxErr}`)
})

test('separateVocalChunks processes multi-chunk audio and conserves mix = vocals + instrumental', async () => {
  const total = Math.round(7.5 * MDX_SAMPLE_RATE) // spans 2 overlapping chunks
  const left = new Float32Array(total)
  const right = new Float32Array(total)
  for (let i = 0; i < total; i++) {
    const t = i / MDX_SAMPLE_RATE
    left[i] = 0.5 * Math.sin(2 * Math.PI * 520 * t)
    right[i] = 0.4 * Math.sin(2 * Math.PI * 780 * t)
  }
  let calls = 0
  const separated = await separateVocalChunks(left, right, async spec => {
    calls++
    // Mock vocal extractor returning half the input spectrum.
    return spec.map(v => v * 0.5)
  })
  assert.equal(calls, 2)
  assert.equal(separated.vocalsLeft.length, total)
  assert.equal(separated.instLeft.length, total)
  let maxSumErr = 0
  for (let i = 0; i < total; i++) {
    maxSumErr = Math.max(
      maxSumErr,
      Math.abs(separated.vocalsLeft[i] + separated.instLeft[i] - left[i]),
      Math.abs(separated.vocalsRight[i] + separated.instRight[i] - right[i]),
    )
  }
  assert.ok(maxSumErr < 1e-5, `expected exact stem conservation, got ${maxSumErr}`)
})
