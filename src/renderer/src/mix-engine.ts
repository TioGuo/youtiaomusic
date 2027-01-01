import { mixLoudnessGains, type AutoMixPlan } from '../../shared/automix.ts'
import { computeFourStemHandoverGains, type FourStemRole } from '../../shared/stem-four.ts'
import { LoudnessAnalyzer } from './loudness-normalizer.ts'
import type { FourStemAudioBuffers, PreparedMix } from './mix-preparation'

function attachVocalDuck(
  context: AudioContext,
  input: AudioNode,
  plan: AutoMixPlan,
  start: number,
): AudioNode {
  if (!plan.vocalDuck) return input
  const dip = context.createBiquadFilter()
  dip.type = 'peaking'
  dip.frequency.value = 1800
  if (dip.Q) dip.Q.value = 1.0
  const swap = start + plan.bassSwapProgress * plan.durationSec
  const begin = start + plan.durationSec * 0.12
  dip.gain.value = 0
  dip.gain.setValueAtTime(0, begin)
  dip.gain.linearRampToValueAtTime(-6, Math.max(begin + 0.1, swap))
  dip.gain.setValueAtTime(-6, start + plan.durationSec)
  input.connect(dip)
  return dip
}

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
  const extraCleanup: (() => void)[] = []

  if (plan.kind === 'crossfade') {
    const stage = incoming ? source : attachVocalDuck(context, source, plan, start)
    stage.connect(gain)
  } else if (plan.kind === 'bridge') {
    const swap = start + plan.bassSwapProgress * plan.durationSec
    const end = start + plan.durationSec
    if (!incoming) {
      // DJ High-Pass Sweep lifts out competing drums & bass across mismatched tempos.
      const hpf = context.createBiquadFilter()
      hpf.type = 'highpass'
      hpf.frequency.value = 40
      if (hpf.Q) hpf.Q.value = 0.85
      hpf.frequency.setValueAtTime(40, start)
      if (typeof hpf.frequency.exponentialRampToValueAtTime === 'function') {
        hpf.frequency.exponentialRampToValueAtTime(220, Math.max(start + 0.1, swap))
        hpf.frequency.exponentialRampToValueAtTime(2200, Math.max(swap + 0.1, end))
      } else {
        hpf.frequency.linearRampToValueAtTime(220, Math.max(start + 0.1, swap))
        hpf.frequency.linearRampToValueAtTime(2200, Math.max(swap + 0.1, end))
      }
      source.connect(hpf)
      const stage = attachVocalDuck(context, hpf, plan, start)
      stage.connect(gain)

      // Subtle beat-synced 1/8-note Echo-Out tail carries outgoing energy over the downbeat.
      if (typeof context.createDelay === 'function') {
        const beatSec = 60 / Math.max(60, Math.min(200, plan.bpmOut || 120))
        const echoTime = Math.max(0.15, Math.min(0.45, beatSec * 0.5))
        const delay = context.createDelay(1)
        delay.delayTime.value = echoTime
        const damp = context.createBiquadFilter()
        damp.type = 'lowpass'
        damp.frequency.value = 2400
        const feedback = context.createGain()
        feedback.gain.value = 0.32
        const send = context.createGain()
        send.gain.value = 0
        send.gain.setValueAtTime(0, start)
        send.gain.linearRampToValueAtTime(0.32, Math.max(start + 0.1, swap))
        send.gain.linearRampToValueAtTime(0, Math.max(swap + 0.1, end - 0.15))
        const wet = context.createGain()
        wet.gain.value = 1
        wet.gain.setValueAtTime(1, Math.max(start, end - 0.25))
        wet.gain.linearRampToValueAtTime(0, end)

        stage.connect(send).connect(delay).connect(damp).connect(wet).connect(gain)
        damp.connect(feedback).connect(delay)
        extraCleanup.push(() => {
          feedback.disconnect()
          delay.disconnect()
          wet.disconnect()
        })
      }
    } else {
      const shelf = context.createBiquadFilter()
      shelf.type = 'lowshelf'
      shelf.frequency.value = 150
      shelf.gain.value = -24
      shelf.gain.setValueAtTime(-24, Math.max(start, swap - 0.12))
      shelf.gain.linearRampToValueAtTime(0, swap + 0.08)
      source.connect(shelf).connect(gain)
    }
  } else {
    const shelf = context.createBiquadFilter()
    shelf.type = 'lowshelf'
    shelf.frequency.value = 150
    const swap = start + plan.bassSwapProgress * plan.durationSec
    shelf.gain.value = incoming ? -30 : 0
    shelf.gain.setValueAtTime(shelf.gain.value, swap - 0.08)
    shelf.gain.linearRampToValueAtTime(-3, swap)
    shelf.gain.linearRampToValueAtTime(incoming ? 0 : -30, swap + 0.08)
    source.connect(shelf)
    const stage = incoming ? shelf : attachVocalDuck(context, shelf, plan, start)
    stage.connect(gain)
  }
  return { source, gain, cleanup: () => { for (const fn of extraCleanup) fn() } }
}

const FOUR_STEM_ROLES: readonly FourStemRole[] = ['drums', 'bass', 'vocals', 'other']

function fourStemDeck(
  context: AudioContext,
  stems: FourStemAudioBuffers,
  plan: AutoMixPlan,
  start: number,
  incoming: boolean,
) {
  const bus = context.createGain()
  const sources: AudioBufferSourceNode[] = []
  const extraCleanup: (() => void)[] = []
  let primary: AudioBufferSourceNode | undefined

  for (const role of FOUR_STEM_ROLES) {
    const source = context.createBufferSource()
    source.buffer = stems[role]
    const gain = context.createGain()
    const curve = Float32Array.from({ length: 257 }, (_, i) => {
      const gains = computeFourStemHandoverGains(plan, i / 256)
      return incoming ? gains.in[role] : gains.out[role]
    })
    gain.gain.value = incoming ? 0 : 1
    gain.gain.setValueCurveAtTime(curve, start, plan.durationSec)

    if (!incoming && plan.kind === 'bridge' && role === 'other') {
      const swap = start + plan.bassSwapProgress * plan.durationSec
      const end = start + plan.durationSec
      const hpf = context.createBiquadFilter()
      hpf.type = 'highpass'
      hpf.frequency.value = 40
      if (hpf.Q) hpf.Q.value = 0.8
      hpf.frequency.setValueAtTime(40, start)
      if (typeof hpf.frequency.exponentialRampToValueAtTime === 'function') {
        hpf.frequency.exponentialRampToValueAtTime(200, Math.max(start + 0.1, swap))
        hpf.frequency.exponentialRampToValueAtTime(1600, Math.max(swap + 0.1, end))
      } else {
        hpf.frequency.linearRampToValueAtTime(200, Math.max(start + 0.1, swap))
        hpf.frequency.linearRampToValueAtTime(1600, Math.max(swap + 0.1, end))
      }
      source.connect(hpf).connect(gain)

      if (typeof context.createDelay === 'function') {
        const beatSec = 60 / Math.max(60, Math.min(200, plan.bpmOut || 120))
        const echoTime = Math.max(0.15, Math.min(0.45, beatSec * 0.5))
        const delay = context.createDelay(1)
        delay.delayTime.value = echoTime
        const damp = context.createBiquadFilter()
        damp.type = 'lowpass'
        damp.frequency.value = 2400
        const feedback = context.createGain()
        feedback.gain.value = 0.30
        const send = context.createGain()
        send.gain.value = 0
        send.gain.setValueAtTime(0, start)
        send.gain.linearRampToValueAtTime(0.28, Math.max(start + 0.1, swap))
        send.gain.linearRampToValueAtTime(0, Math.max(swap + 0.1, end - 0.15))
        const wet = context.createGain()
        wet.gain.value = 1
        wet.gain.setValueAtTime(1, Math.max(start, end - 0.25))
        wet.gain.linearRampToValueAtTime(0, end)
        hpf.connect(send).connect(delay).connect(damp).connect(wet).connect(gain)
        damp.connect(feedback).connect(delay)
        extraCleanup.push(() => {
          feedback.disconnect()
          delay.disconnect()
          wet.disconnect()
        })
      }
    } else {
      source.connect(gain)
    }

    gain.connect(bus)
    sources.push(source)
    if (role === 'other') primary = source
  }

  return {
    sources,
    primary: primary!,
    gain: bus,
    cleanup: () => {
      for (const fn of extraCleanup) fn()
      bus.disconnect()
    },
  }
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
  private normGain: GainNode
  private analyser: AnalyserNode | null
  private analyserBuf: Float32Array<ArrayBuffer>
  private loudness: LoudnessAnalyzer
  private loudnessEnabled = false
  private loudnessTimer: ReturnType<typeof setInterval> | null = null
  private output: GainNode
  private audio: HTMLAudioElement
  private cleanup?: () => void
  private clock?: () => number

  constructor(audio: HTMLAudioElement, context = new AudioContext()) {
    this.audio = audio
    this.context = context
    this.media = this.context.createGain()
    this.normGain = this.context.createGain()
    this.analyser = typeof this.context.createAnalyser === 'function' ? this.context.createAnalyser() : null
    if (this.analyser) this.analyser.fftSize = 2048
    this.analyserBuf = new Float32Array(new ArrayBuffer((this.analyser?.fftSize ?? 2048) * 4))
    this.loudness = new LoudnessAnalyzer(this.context.sampleRate || 48000, 1)
    this.output = this.context.createGain()
    const src = this.context.createMediaElementSource(audio)
    if (this.analyser) {
      src.connect(this.analyser).connect(this.normGain).connect(this.media).connect(this.context.destination)
    } else {
      src.connect(this.normGain).connect(this.media).connect(this.context.destination)
    }
    this.output.connect(this.context.destination)
  }

  get active() { return !!this.cleanup }
  get position() { return this.clock?.() }

  setLoudnessEnabled(enabled: boolean) {
    this.loudnessEnabled = enabled
    if (!enabled) {
      if (this.loudnessTimer !== null) {
        clearInterval(this.loudnessTimer)
        this.loudnessTimer = null
      }
      this.normGain.gain.setTargetAtTime(1, this.context.currentTime, 0.04)
      return
    }
    this.normGain.gain.setTargetAtTime(this.loudness.gain, this.context.currentTime, 0.04)
    if (this.loudnessTimer === null && this.analyser) {
      const analyser = this.analyser
      this.loudnessTimer = setInterval(() => {
        if (!this.loudnessEnabled || this.audio.paused || this.active || this.context.state !== 'running') return
        analyser.getFloatTimeDomainData(this.analyserBuf)
        const gain = this.loudness.process(this.analyserBuf)
        this.normGain.gain.setTargetAtTime(gain, this.context.currentTime, 0.06)
      }, 50)
    }
  }

  resetLoudness(gainDb?: number, peak?: number) {
    const initial = this.loudness.reset(gainDb, peak)
    if (this.loudnessEnabled) {
      this.normGain.gain.setTargetAtTime(initial, this.context.currentTime, 0.03)
    }
  }

  setVolume(level: number) {
    this.output.gain.setTargetAtTime(level, this.context.currentTime, 0.005)
  }

  cancel() {
    this.cleanup?.()
  }

  close() {
    if (this.loudnessTimer !== null) {
      clearInterval(this.loudnessTimer)
      this.loudnessTimer = null
    }
    this.cancel()
    void this.context.close()
  }

  schedule(mix: PreparedMix, advance: (seconds: number) => boolean, onOverlap?: (mixing: boolean) => void) {
    const { audio, context, media } = this
    const { plan } = mix
    const ramp = Math.max(0, mix.rampSec ?? 0)
    const takeoverOutSec = plan.outStartSec - ramp
    const delay = takeoverOutSec - audio.currentTime
    if (this.active || delay < 0.25 || delay > 1.5 || audio.paused || audio.seeking
      || context.state !== 'running' || audio.readyState < 3) return false

    const takeover = context.currentTime + delay
    const start = takeover + ramp
    const end = start + plan.durationSec
    const useFourStems = !!(mix.outgoingStems && mix.incomingStems)
    const useStems = !useFourStems && !!(mix.outgoingInstrumental && mix.outgoingVocals)
    const blend = limiter(context)
    const takeOver = context.createGain()
    const release = context.createGain()
    blend.shape.connect(this.output)

    const allOutgoingSources: AudioBufferSourceNode[] = []
    const allIncomingSources: AudioBufferSourceNode[] = []
    let primaryIncoming: AudioBufferSourceNode
    let cleanupDecks: () => void

    if (useFourStems) {
      const outDeck = fourStemDeck(context, mix.outgoingStems!, plan, start, false)
      const inDeck = fourStemDeck(context, mix.incomingStems!, plan, start, true)
      outDeck.gain.connect(takeOver).connect(blend.input)
      inDeck.gain.connect(release).connect(blend.input)
      allOutgoingSources.push(...outDeck.sources)
      allIncomingSources.push(...inDeck.sources)
      primaryIncoming = inDeck.primary
      cleanupDecks = () => {
        outDeck.cleanup()
        inDeck.cleanup()
      }
    } else {
      const outgoing = deck(context, useStems ? mix.outgoingInstrumental! : mix.outgoing, plan, start, false)
      const incoming = deck(context, mix.incoming, plan, start, true)
      outgoing.gain.connect(takeOver).connect(blend.input)
      incoming.gain.connect(release).connect(blend.input)
      allOutgoingSources.push(outgoing.source)
      allIncomingSources.push(incoming.source)
      primaryIncoming = incoming.source
      if (useStems) {
        const vocalSource = context.createBufferSource()
        vocalSource.buffer = mix.outgoingVocals!
        const vocalGain = context.createGain()
        const vocalExitEnd = start + Math.max(0.4, Math.min(plan.durationSec * 0.42, 3.2))
        vocalGain.gain.value = 1
        vocalGain.gain.setValueAtTime(1, start)
        vocalGain.gain.linearRampToValueAtTime(0, vocalExitEnd)
        vocalSource.connect(vocalGain).connect(takeOver)
        allOutgoingSources.push(vocalSource)
      }
      cleanupDecks = () => {
        outgoing.cleanup()
        incoming.cleanup()
      }
    }

    // Ease from the normal stream to the buffered tail at 1.0x speed before any tempo ramp.
    takeOver.gain.value = 0
    takeOver.gain.setValueAtTime(0, takeover - 0.12)
    takeOver.gain.linearRampToValueAtTime(1, takeover - 0.02)
    media.gain.setValueAtTime(1, takeover - 0.12)
    media.gain.linearRampToValueAtTime(0, takeover - 0.02)
    for (const src of allOutgoingSources) {
      src.start(takeover - 0.15, mix.offset - ramp - 0.15, ramp + plan.durationSec + 0.15)
    }
    for (const src of allIncomingSources) {
      src.start(start, plan.inStartSec)
    }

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
      if (now < takeover) {
        if (audio.paused || audio.seeking || Math.abs(takeoverOutSec - audio.currentTime - (takeover - now)) > 0.12) this.cancel()
        return
      }
      if (now < start) {
        if (audio.paused || audio.seeking) this.cancel()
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
      for (const src of allIncomingSources) src.stop(now + 0.1)
    }, 40)
    primaryIncoming.onended = () => this.cancel()
    this.cleanup = () => {
      this.cleanup = undefined
      this.clock = undefined
      setMixing(false)
      clearInterval(timer)
      primaryIncoming.onended = null
      for (const src of allIncomingSources) src.stop()
      for (const src of allOutgoingSources) src.stop()
      cleanupDecks()
      blend.shape.disconnect()
      media.gain.cancelScheduledValues(0)
      media.gain.value = 1
      audio.playbackRate = 1
    }
    return true
  }
}
