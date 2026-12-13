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
