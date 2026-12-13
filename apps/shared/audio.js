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
    const pcm = new Int16Array(bytes.buffer)
    const mono = new Float32Array(Math.floor(pcm.length * 8000 / rate))
    for (let i = 0; i < mono.length; i++) {
      const end = Math.floor((i + 1) * rate / 8000)
      const start = Math.floor(i * rate / 8000)
      let sum = 0
      for (let j = start; j < end; j++) sum += pcm[j]
      mono[i] = sum / (end - start) / 32768
    }
    return mono
  }
  const context = new OfflineAudioContext(1, 1, 8000)
  const audio = await context.decodeAudioData(bytes.buffer)
  return audio.getChannelData(0)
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
  const folded = new Float32Array(period)
  for (let i = 0; i < frames; i++) folded[i % period] += attacks[i]
  const phase = folded.indexOf(Math.max(...folded))
  return [period * 5, phase * 5]
}

function beats(rate) {
  answer = ''
  samplesAt8k(rate).then(samples => {
    const grid = beatGrid(samples)
    answer = grid ? grid.join(',') : 'none'
  }).catch(() => { answer = 'none' })
}
