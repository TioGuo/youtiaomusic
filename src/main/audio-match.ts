import { createRequire } from 'node:module'
import type { RecognizedTrack, Track } from '../shared/music'
import { bodyOf, callNetease, list, number, record, trackOf } from './netease'

const SAMPLE_RATE = 8000
const MIN_DURATION_SECONDS = 2
const MAX_DURATION_SECONDS = 15

const require = createRequire(__filename)
let fingerprintGenerator: ((samples: Float32Array) => Promise<string>) | undefined

function generateFingerprint(samples: Float32Array): Promise<string> {
  if (!fingerprintGenerator) {
    const mod = require('@mf-creations/neteasecloudmusicapi/public/audio_match_demo/afp.js') as {
      GenerateFP: (samples: Float32Array) => Promise<string>
    }
    fingerprintGenerator = mod.GenerateFP
  }
  return fingerprintGenerator(samples)
}

function toFloat32Samples(input: unknown): Float32Array | null {
  if (input instanceof Float32Array) return input
  if (ArrayBuffer.isView(input) && input.byteLength % 4 === 0) {
    return new Float32Array(input.buffer.slice(input.byteOffset, input.byteOffset + input.byteLength))
  }
  return null
}

export async function recognizeAudio(
  input: unknown,
  durationInput: unknown,
  hydrate?: (ids: string[]) => Promise<Track[]>,
): Promise<RecognizedTrack[]> {
  const raw = toFloat32Samples(input)
  const duration = typeof durationInput === 'number' && Number.isFinite(durationInput)
    ? Math.round(durationInput) : 0
  if (!raw || duration < MIN_DURATION_SECONDS || duration > MAX_DURATION_SECONDS) {
    throw new Error('无效的音频采样数据。')
  }
  const targetLength = duration * SAMPLE_RATE
  if (raw.length < MIN_DURATION_SECONDS * SAMPLE_RATE || raw.length > MAX_DURATION_SECONDS * SAMPLE_RATE) {
    throw new Error('音频片段长度超出识别范围。')
  }
  const pcm = raw.length >= targetLength ? raw.subarray(0, targetLength) : (() => {
    const padded = new Float32Array(targetLength)
    padded.set(raw)
    return padded
  })()

  let peak = 0
  for (let index = 0; index < pcm.length; index++) {
    const value = Math.abs(pcm[index])
    if (value > peak) peak = value
  }
  if (peak < 1e-4) return []

  const audioFP = await generateFingerprint(pcm)
  if (!audioFP) return []

  const response = await callNetease('audio_match', { duration, audioFP })
  const body = bodyOf(response, '听歌识曲暂时不可用，请稍后重试。')
  const items = list(record(body.data).result)
  const seen = new Set<string>()
  const matches: RecognizedTrack[] = []
  for (const item of items) {
    const entry = record(item)
    const track = trackOf(entry.song ?? entry)
    if (!track || seen.has(track.id)) continue
    seen.add(track.id)
    matches.push({ track, startTimeMs: Math.max(0, number(entry.startTime)) })
  }
  if (!matches.length) return []

  if (hydrate) {
    const missing = matches.filter(match => !match.track.cover).map(match => match.track.id)
    if (missing.length) {
      try {
        const detailed = new Map((await hydrate(missing)).map(track => [track.id, track]))
        return matches.map(match => ({
          ...match,
          track: detailed.get(match.track.id) ?? match.track,
        }))
      } catch { /* 封面补全失败时仍返回已识别出的歌曲信息。 */ }
    }
  }
  return matches
}
