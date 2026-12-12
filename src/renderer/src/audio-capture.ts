export const RECOGNIZE_SAMPLE_RATE = 8000
export const RECOGNIZE_WINDOW_SECONDS = 3

export function mixToMono(channels: readonly Float32Array[]): Float32Array {
  if (!channels.length) return new Float32Array(0)
  if (channels.length === 1) return Float32Array.from(channels[0])
  const length = channels[0].length
  const output = new Float32Array(length)
  const scale = 1 / channels.length
  for (let channel = 0; channel < channels.length; channel++) {
    const source = channels[channel]
    for (let index = 0; index < length; index++) {
      output[index] += (source[index] ?? 0) * scale
    }
  }
  return output
}

export function resampleMono(
  samples: Float32Array,
  fromRate: number,
  toRate = RECOGNIZE_SAMPLE_RATE,
): Float32Array {
  if (!samples.length || fromRate <= 0 || toRate <= 0) return new Float32Array(0)
  if (fromRate === toRate) return samples
  const targetLength = Math.max(1, Math.round(samples.length * toRate / fromRate))
  const output = new Float32Array(targetLength)
  const ratio = fromRate / toRate
  const last = samples.length - 1
  for (let index = 0; index < targetLength; index++) {
    const position = index * ratio
    const low = Math.floor(position)
    const high = Math.min(last, low + 1)
    const weight = position - low
    output[index] = samples[low] * (1 - weight) + samples[high] * weight
  }
  return output
}

export function signalLevel(samples: Float32Array): number {
  if (!samples.length) return 0
  let sum = 0
  for (let index = 0; index < samples.length; index++) {
    const value = samples[index]
    sum += value * value
  }
  const rms = Math.sqrt(sum / samples.length)
  return Math.max(0, Math.min(1, rms * 4.5))
}

export function pickBestWindow(
  samples8k: Float32Array,
  windowSeconds = RECOGNIZE_WINDOW_SECONDS,
  maxScanSeconds = 60,
): Float32Array {
  const windowLength = windowSeconds * RECOGNIZE_SAMPLE_RATE
  if (samples8k.length <= windowLength) return samples8k
  const limit = Math.min(samples8k.length, maxScanSeconds * RECOGNIZE_SAMPLE_RATE)
  const step = RECOGNIZE_SAMPLE_RATE
  let bestStart = 0
  let bestEnergy = -1
  for (let start = 0; start + windowLength <= limit; start += step) {
    let energy = 0
    for (let offset = 0; offset < windowLength; offset += 4) {
      const value = samples8k[start + offset]
      energy += value * value
    }
    if (energy > bestEnergy) {
      bestEnergy = energy
      bestStart = start
    }
  }
  return samples8k.subarray(bestStart, bestStart + windowLength)
}
