const TARGET_RMS = 0.2
const WINDOW_DURATION_SECS = 0.4
const INITIAL_WINDOW_DURATION_SECS = 0.1
const INITIAL_SMOOTHING = 0.4
const NORMAL_SMOOTHING = 0.08
const MAX_GAIN = 2.0
const MIN_GAIN = 0.25
const PEAK_HEADROOM = 0.95
const INITIAL_WINDOWS = 3

export function gainFromDb(gainDb: number | undefined, peak?: number): number | null {
  if (typeof gainDb !== 'number' || !Number.isFinite(gainDb) || Math.abs(gainDb) < 0.05) return null
  let linear = 10 ** (gainDb / 20)
  linear = Math.max(MIN_GAIN, Math.min(MAX_GAIN, linear))
  if (typeof peak === 'number' && Number.isFinite(peak) && peak > 1e-4) {
    linear = Math.min(linear, PEAK_HEADROOM / peak)
  }
  return Math.max(MIN_GAIN, Math.min(MAX_GAIN, linear))
}

export class LoudnessAnalyzer {
  private readonly windowSize: number
  private readonly initialWindowSize: number
  private sumSquares = 0
  private sampleCount = 0
  private currentGain = 1.0
  private windowsCompleted = 0
  private lockedReplayGain: number | null = null

  constructor(sampleRate: number, channels = 1) {
    const samplesPerSec = Math.max(8000, sampleRate) * Math.max(1, channels)
    this.windowSize = Math.max(256, Math.round(samplesPerSec * WINDOW_DURATION_SECS))
    this.initialWindowSize = Math.max(128, Math.round(samplesPerSec * INITIAL_WINDOW_DURATION_SECS))
  }

  reset(gainDb?: number, peak?: number): number {
    this.sumSquares = 0
    this.sampleCount = 0
    this.windowsCompleted = 0
    const preset = gainFromDb(gainDb, peak)
    this.lockedReplayGain = preset
    this.currentGain = preset ?? 1.0
    return this.currentGain
  }

  get gain(): number {
    return this.currentGain
  }

  process(samples: Float32Array): number {
    if (this.lockedReplayGain !== null) return this.lockedReplayGain
    let peak = 0
    for (let i = 0; i < samples.length; i++) {
      const s = samples[i]
      const abs = s < 0 ? -s : s
      if (abs > peak) peak = abs
      this.sumSquares += s * s
      this.sampleCount++
    }
    const isInitial = this.windowsCompleted < INITIAL_WINDOWS
    const window = isInitial ? this.initialWindowSize : this.windowSize
    const smoothing = isInitial ? INITIAL_SMOOTHING : NORMAL_SMOOTHING

    if (this.sampleCount >= window) {
      const rms = Math.sqrt(this.sumSquares / this.sampleCount)
      if (rms > 1e-4) {
        const target = Math.max(MIN_GAIN, Math.min(MAX_GAIN, TARGET_RMS / rms))
        this.currentGain += smoothing * (target - this.currentGain)
      }
      this.sumSquares = 0
      this.sampleCount = 0
      this.windowsCompleted++
    }

    if (peak > 1e-4) {
      this.currentGain = Math.min(this.currentGain, PEAK_HEADROOM / peak)
    }
    this.currentGain = Math.max(MIN_GAIN, Math.min(MAX_GAIN, this.currentGain))
    return this.currentGain
  }
}
