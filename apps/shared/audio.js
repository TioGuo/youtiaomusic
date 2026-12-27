// Only local base64 bytes enter this page. The native client sends the fingerprint.
let chunks = []
let answer = ''
function appendAudio(chunk) {
  chunks.push(globalThis.b64decode(chunk))
}
async function samplesAt8k(rate) {
  const bytes = new Uint8Array(chunks.reduce((n, chunk) => n + chunk.length, 0))
  let offset = 0
  for (const chunk of chunks) {
    bytes.set(chunk, offset)
    offset += chunk.length
  }
  chunks = []
  if (rate) {
    const sampleCount = bytes.byteLength >> 1
    const pcm = new Int16Array(bytes.buffer, bytes.byteOffset, sampleCount)
    const mono = new Float32Array(Math.floor(pcm.length * 8000 / rate))
    for (let i = 0; i < mono.length; i++) {
      const end = Math.floor((i + 1) * rate / 8000)
      const start = Math.floor(i * rate / 8000)
      let sum = 0
      for (let j = start; j < end; j++) sum += pcm[j]
      mono[i] = sum / Math.max(1, end - start) / 32768
    }
    return mono
  }
  const context = new OfflineAudioContext(1, 1, 8000)
  const audio = await context.decodeAudioData(bytes.buffer)
  const channels = audio.numberOfChannels || 1
  if (channels <= 1) return audio.getChannelData(0)
  const mono = new Float32Array(audio.length)
  for (let c = 0; c < channels; c++) {
    const data = audio.getChannelData(c)
    for (let i = 0; i < mono.length; i++) mono[i] += data[i]
  }
  for (let i = 0; i < mono.length; i++) mono[i] /= channels
  return mono
}

function analyze(rate) {
  answer = ''
  samplesAt8k(rate).then(async samples => {
    const seconds = Math.min(12, Math.floor(samples.length / 8000))
    const clip = samples.subarray(0, seconds * 8000)
    if (seconds < 2 || !clip.some(n => Math.abs(n) > 0.0001)) {
      answer = 'silent'
      return
    }
    const fp = await GenerateFP(clip)
    answer = fp ? seconds + ':' + fp : 'silent'
  }).catch(() => { answer = 'error' })
}

// Score periodic attacks on a 5 ms energy envelope, then fold it into one beat.
// Quiet intros and weak pulses get the normal equal-power crossfade.
function beatGrid(samples) {
  const frames = Math.min(4800, Math.floor(samples.length / 40))
  if (frames < 1000) return null
  const attacks = new Float32Array(frames)
  let previous = 0
  let energy = 0
  for (let i = 0; i < frames; i++) {
    let power = 0
    for (let j = 0; j < 40; j++) power += samples[i * 40 + j] ** 2
    const level = Math.sqrt(power)
    attacks[i] = Math.max(0, level - previous)
    previous = level
    energy += attacks[i] ** 2
  }
  if (energy < 0.01) return null
  let best = 0
  let period = 0
  for (let lag = 67; lag <= 166; lag++) {
    let score = 0
    for (let i = lag + 1; i < frames; i++) {
      score += attacks[i] * (attacks[i - lag] + 0.5 * (attacks[i - lag - 1] + attacks[i - lag + 1]))
    }
    if (score > best) {
      best = score
      period = lag
    }
  }
  if (best / energy < 0.24) return null
  // Refine with the phase of all strong attacks. A one-frame tempo error
  // accumulates to seconds when extrapolating the intro to the outro.
  const peaks = []
  const floor = Math.sqrt(energy / frames) * 1.5
  for (let i = 0; i < frames; i++) {
    if (attacks[i] > floor && attacks[i] >= (attacks[i - 1] || 0) &&
      attacks[i] > (attacks[i + 1] || 0)) peaks.push(i)
  }
  if (peaks.length < 5) return null
  let coherence = 0
  let grid = null
  for (let ms = period * 5 - 24; ms <= period * 5 + 24; ms++) {
    let x = 0
    let y = 0
    let total = 0
    for (const i of peaks) {
      const angle = 2 * Math.PI * i * 5 / ms
      const weight = attacks[i] ** 2
      x += weight * Math.cos(angle)
      y += weight * Math.sin(angle)
      total += weight
    }
    const strength = Math.hypot(x, y) / total
    if (strength > coherence) {
      coherence = strength
      grid = [ms, (Math.round(Math.atan2(y, x) * ms / (2 * Math.PI)) + ms) % ms]
    }
  }
  return coherence >= 0.25 ? grid : null
}

function beats(rate) {
  answer = ''
  samplesAt8k(rate).then(samples => {
    const grid = beatGrid(samples)
    answer = grid ? grid.join(',') : 'none'
  }).catch(() => { answer = 'none' })
}

let outgoingAudio = null

async function samplesAtRate(targetRate) {
  const bytes = new Uint8Array(chunks.reduce((n, chunk) => n + chunk.length, 0))
  let offset = 0
  for (const chunk of chunks) {
    bytes.set(chunk, offset)
    offset += chunk.length
  }
  chunks = []
  const context = new OfflineAudioContext(1, 1, targetRate)
  const audio = await context.decodeAudioData(bytes.buffer)
  const channels = audio.numberOfChannels || 1
  if (channels <= 1) return audio.getChannelData(0)
  const mono = new Float32Array(audio.length)
  for (let c = 0; c < channels; c++) {
    const data = audio.getChannelData(c)
    for (let i = 0; i < mono.length; i++) mono[i] += data[i]
  }
  for (let i = 0; i < mono.length; i++) mono[i] /= channels
  return mono
}

function storeOutgoing(windowStartSec, trackDurationSec) {
  answer = ''
  samplesAtRate(22050).then(samples => {
    outgoingAudio = {
      samples,
      windowStartSec: Math.max(0, Number(windowStartSec) || 0),
      trackDurationSec: Math.max(30, Number(trackDurationSec) || 180),
    }
    answer = 'ok'
  }).catch(() => {
    outgoingAudio = null
    answer = 'error'
  })
}

function planMix(inTrackDurationSec, fadeSec) {
  answer = ''
  samplesAtRate(22050).then(incomingSamples => {
    const out = outgoingAudio
    outgoingAudio = null
    if (!out || !out.samples || !incomingSamples || !globalThis.AutoMixCore) {
      answer = 'none'
      return
    }
    const outgoing = globalThis.AutoMixCore.analyzeTrackSegment(out.samples, {
      windowStartSec: out.windowStartSec,
      trackDurationSec: out.trackDurationSec,
      role: 'outgoing',
    })
    const incoming = globalThis.AutoMixCore.analyzeTrackSegment(incomingSamples, {
      windowStartSec: 0,
      trackDurationSec: Math.max(30, Number(inTrackDurationSec) || 180),
      role: 'incoming',
    })
    const plan = globalThis.AutoMixCore.planAutoMix(outgoing, incoming, {
      fallbackCrossfadeSec: Math.max(2, Number(fadeSec) || 4),
    })
    if (!plan) {
      answer = 'none'
      return
    }
    answer = [
      plan.kind,
      plan.outStartSec.toFixed(3),
      plan.inStartSec.toFixed(3),
      plan.durationSec.toFixed(3),
      plan.outPlaybackRate.toFixed(4),
      plan.loudnessRatio.toFixed(4),
      plan.bpmOut.toFixed(1),
      plan.bpmIn.toFixed(1),
      outgoing.key ? outgoing.key.label : '',
      incoming.key ? incoming.key.label : '',
    ].join(',')
  }).catch(() => {
    outgoingAudio = null
    answer = 'none'
  })
}
