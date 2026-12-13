import { mixLoudnessGains, type AutoMixPlan } from '../../shared/automix.ts'
import type { PreparedMix } from './mix-preparation'

function deck(context: AudioContext, buffer: AudioBuffer, plan: AutoMixPlan, start: number, incoming: boolean) {
  const source = context.createBufferSource()
  source.buffer = buffer
  const gain = context.createGain()
  const curve = Float32Array.from({ length: 257 }, (_, i) => {
    const p = i / 256
    const { outGain, inGain } = mixLoudnessGains(plan.loudnessRatio, p)
    return incoming ? inGain * Math.sin(p * Math.PI / 2) : outGain * Math.cos(p * Math.PI / 2)
  })
  gain.gain.value = incoming ? 0 : 1
  gain.gain.setValueCurveAtTime(curve, start, plan.durationSec)
  if (plan.kind === 'crossfade') {
    source.connect(gain)
  } else {
    const shelf = context.createBiquadFilter()
    shelf.type = 'lowshelf'
    shelf.frequency.value = 150
    const swap = start + plan.bassSwapProgress * plan.durationSec
    shelf.gain.value = incoming ? -30 : 0
    shelf.gain.setValueAtTime(shelf.gain.value, swap - 0.08)
    shelf.gain.linearRampToValueAtTime(-3, swap)
    shelf.gain.linearRampToValueAtTime(incoming ? 0 : -30, swap + 0.08)
    source.connect(shelf).connect(gain)
  }
  return { source, gain }
}

function limiter(context: AudioContext) {
  const input = context.createGain()
  input.gain.value = 0.5
  const shape = context.createWaveShaper()
  shape.curve = Float32Array.from({ length: 4097 }, (_, i) => {
    const x = i / 1024 - 2
    const over = Math.abs(x) - 0.85
    return over <= 0 ? x : Math.sign(x) * (0.85 + 0.15 * Math.tanh(over / 0.15))
  })
  input.connect(shape)
  return { input, shape }
}

export class MixEngine {
  readonly context: AudioContext
  private media: GainNode
  private output: GainNode
  private audio: HTMLAudioElement
  private cleanup?: () => void
  private clock?: () => number

  constructor(audio: HTMLAudioElement, context = new AudioContext()) {
    this.audio = audio
    this.context = context
    this.media = this.context.createGain()
    this.output = this.context.createGain()
    this.context.createMediaElementSource(audio).connect(this.media).connect(this.context.destination)
    this.output.connect(this.context.destination)
  }

  get active() { return !!this.cleanup }
  get position() { return this.clock?.() }

  setVolume(level: number) {
    this.output.gain.setTargetAtTime(level, this.context.currentTime, 0.005)
  }

  cancel() {
    this.cleanup?.()
  }

  close() {
    this.cancel()
    void this.context.close()
  }

  schedule(mix: PreparedMix, advance: (seconds: number) => boolean, onOverlap?: (mixing: boolean) => void) {
    const { audio, context, media } = this
    const { plan } = mix
    const delay = plan.outStartSec - audio.currentTime
    if (this.active || delay < 0.25 || delay > 1.5 || audio.paused || audio.seeking
      || context.state !== 'running' || audio.readyState < 3) return false

    const start = context.currentTime + delay
    const end = start + plan.durationSec
    const outgoing = deck(context, mix.outgoing, plan, start, false)
    const incoming = deck(context, mix.incoming, plan, start, true)
    const blend = limiter(context)
    const takeOver = context.createGain()
    const release = context.createGain()
    outgoing.gain.connect(takeOver).connect(blend.input)
    incoming.gain.connect(release).connect(blend.input)
    blend.shape.connect(this.output)
    // Ease from the normal stream to the buffered tail just before the shared downbeat.
    takeOver.gain.value = 0
    takeOver.gain.setValueAtTime(0, start - 0.12)
    takeOver.gain.linearRampToValueAtTime(1, start - 0.02)
    media.gain.setValueAtTime(1, start - 0.12)
    media.gain.linearRampToValueAtTime(0, start - 0.02)
    outgoing.source.start(start - 0.15, mix.offset - 0.15, plan.durationSec + 0.15)
    incoming.source.start(start, plan.inStartSec)

    let releasing = false
    // Scheduling starts early and the stream can keep catching up after the overlap.
    let mixing = false
    const setMixing = (value: boolean) => {
      if (mixing === value) return
      mixing = value
      onOverlap?.(value)
    }
    const position = () => plan.inStartSec + context.currentTime - start
    const timer = setInterval(() => {
      const now = context.currentTime
      if (now < start) {
        if (audio.paused || audio.seeking || Math.abs(plan.outStartSec - audio.currentTime - (start - now)) > 0.12) this.cancel()
        return
      }
      if (!this.clock) {
        this.clock = position
        if (!advance(position())) this.cancel()
        else if (this.active && now < end) setMixing(true)
        return
      }
      if (now >= end) setMixing(false)
      if (releasing || audio.paused || audio.seeking || audio.readyState < 3) return
      // The muted network stream can start late. Chase the sample clock before handing it back.
      const drift = position() - audio.currentTime
      if (Math.abs(drift) > 0.28) {
        audio.currentTime = position()
        return
      }
      const ready = Math.abs(drift) < 0.008
      // A hidden Electron window can get just one timer tick per second.
      // Correct less than one second of drift per second to avoid overshooting.
      audio.playbackRate = ready ? 1 : 1 + Math.max(-0.12, Math.min(0.12, drift * 0.75))
      if (now < end || (!ready && position() < mix.incoming.duration - 0.6)) return
      releasing = true
      audio.playbackRate = 1
      release.gain.setValueAtTime(1, now)
      release.gain.linearRampToValueAtTime(0, now + 0.08)
      media.gain.setValueAtTime(0, now)
      media.gain.linearRampToValueAtTime(1, now + 0.08)
      incoming.source.stop(now + 0.1)
    }, 40)
    incoming.source.onended = () => this.cancel()
    this.cleanup = () => {
      this.cleanup = undefined
      this.clock = undefined
      setMixing(false)
      clearInterval(timer)
      incoming.source.onended = null
      incoming.source.stop()
      outgoing.source.stop()
      blend.shape.disconnect()
      media.gain.cancelScheduledValues(0)
      media.gain.value = 1
      audio.playbackRate = 1
    }
    return true
  }
}
