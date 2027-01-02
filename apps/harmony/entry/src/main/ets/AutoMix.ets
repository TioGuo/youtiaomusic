import { fileIo } from '@kit.CoreFileKit'
import { media } from '@kit.MediaKit'
import { http } from '@kit.NetworkKit'
import { util } from '@kit.ArkTS'
import { webview } from '@kit.ArkWeb'
import capture from 'libcapture.so'
import { AudioQuality } from './Catalog'
import { audioCall, audioEval, audioScript } from './Recognition'

export interface MobileMixPlan {
  kind: 'beatmatch' | 'bridge' | 'crossfade'
  outStartMs: number
  outWindowStartMs: number
  inStartMs: number
  durationMs: number
  outPlaybackRate: number
  loudnessRatio: number
  bpmOut: number
  bpmIn: number
  outKey: string
  inKey: string
  bassSwapProgress: number
  vocalClash: number
  vocalDuck: boolean
}

export interface MixGains {
  outGain: number
  inGain: number
}

export function computeMixGains(loudnessRatio: number, progress: number): MixGains {
  const p = Math.max(0, Math.min(1, progress))
  const r = Math.max(0.5, Math.min(2, loudnessRatio))
  const outGain = 1 + (Math.min(r, 1) - 1) * p
  const rPrime = Math.max(r, 1)
  const inGain = (1 / rPrime) + (1 - 1 / rPrime) * p
  return { outGain: outGain, inGain: inGain }
}

export function computeBridgeRate(outPlaybackRate: number, progress: number): number {
  if (!Number.isFinite(outPlaybackRate) || Math.abs(outPlaybackRate - 1) <= 0.004) return 1
  const startRate = Math.max(0.88, Math.min(1.12, 1 / outPlaybackRate))
  const p = Math.max(0, Math.min(1, progress))
  if (p <= 0.35) return startRate
  const ramp = Math.max(0, Math.min(1, (p - 0.35) / 0.60))
  return startRate + (1 - startRate) * ramp
}

export function computeNormalizedVolume(enabled: boolean, gainDb?: number): number {
  if (!enabled || gainDb === undefined || !Number.isFinite(gainDb) || gainDb >= -0.05) {
    return 1.0
  }
  const linear = Math.pow(10, gainDb / 20)
  return Math.max(0.25, Math.min(1.0, linear))
}

export function computeInitialPlayVolume(targetVolume: number, fadeWindowSec: number): number {
  const clamped = Math.max(0, Math.min(1, Number.isFinite(targetVolume) ? targetVolume : 1))
  if (fadeWindowSec > 0) {
    return Math.min(0.06, clamped * 0.1)
  }
  return clamped
}

export function computeFadeOutVolume(targetVolume: number, remainingMs: number, windowMs: number): number {
  const clamped = Math.max(0, Math.min(1, Number.isFinite(targetVolume) ? targetVolume : 1))
  const ratio = Math.max(0, Math.min(1, remainingMs / Math.max(windowMs, 1)))
  const floor = Math.min(0.04, clamped * 0.1)
  return Math.max(floor, Math.min(clamped, clamped * ratio))
}

export class MixDeck {
  index: number
  id: number
  player: media.AVPlayer
  quality: AudioQuality
  gainDb: number = 0
  fd: number = -1
  url: string = ''
  shift: number = 0
  window: number = 0
  rate: number = 1
  plan: MobileMixPlan | null = null
  inSeekApplied: boolean = false
  lastAppliedRate: number = 1
  startAtOutMs: number = 0
  stemPlayer?: media.AVPlayer
  stemFd: number = -1
  stemWavPath: string = ''
  stemActive: boolean = false
  stemIsBridge: boolean = false
  stemAi: boolean = false

  constructor(index: number, id: number, player: media.AVPlayer, quality: AudioQuality) {
    this.index = index
    this.id = id
    this.player = player
    this.quality = quality
  }
}

interface SegmentClip {
  bytes: ArrayBuffer
  windowStartSec: number
}

function buildFlacTail(header: Uint8Array, tailData: Uint8Array): ArrayBuffer | null {
  if (header.byteLength < 42) return null
  if (header[0] !== 0x66 || header[1] !== 0x4C || header[2] !== 0x61 || header[3] !== 0x43) return null
  const blockLen = ((header[5] << 16) | (header[6] << 8) | header[7])
  if (blockLen !== 34) return null
  const info = new Uint8Array(42)
  info.set(header.subarray(0, 42))
  info[4] = 0x80
  info[21] = info[21] & 0xF0
  for (let i = 22; i < 42; i++) info[i] = 0
  const merged = new Uint8Array(42 + tailData.byteLength)
  merged.set(info, 0)
  merged.set(tailData, 42)
  return merged.buffer as ArrayBuffer
}

async function readLocalRange(path: string, offset: number, limit: number): Promise<Uint8Array> {
  const file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY)
  try {
    const fileSize = fileIo.statSync(file.fd).size
    const start = Math.max(0, Math.min(offset, fileSize))
    const target = Math.min(limit, fileSize - start)
    const out = new Uint8Array(target)
    let pos = 0
    while (pos < target) {
      const step = Math.min(256 * 1024, target - pos)
      const chunk = new ArrayBuffer(step)
      const n = await fileIo.read(file.fd, chunk, { offset: start + pos, length: step })
      if (n <= 0) break
      out.set(new Uint8Array(chunk, 0, n), pos)
      pos += n
    }
    return out.subarray(0, pos)
  } finally {
    try { fileIo.closeSync(file.fd) } catch {}
  }
}

interface RangeResult {
  data: Uint8Array
  total: number
}

async function fetchHttpRange(url: string, start: number, end: number): Promise<RangeResult | null> {
  const task = http.createHttp()
  try {
    const response = await task.request(url, {
      header: { 'Range': `bytes=${start}-${end}`, 'Referer': 'https://music.163.com/' },
      connectTimeout: 4000, readTimeout: 5500, maxLimit: (end - start + 1) + 4096,
      expectDataType: http.HttpDataType.ARRAY_BUFFER
    })
    if (response.responseCode !== 206 && response.responseCode !== 200) return null
    const raw = new Uint8Array(response.result as ArrayBuffer)
    const headers = response.header as Record<string, string>
    const cr = headers?.['content-range'] ?? headers?.['Content-Range'] ?? ''
    const match = cr.match(/\/(\d+)$/)
    const total = match ? Number(match[1]) : raw.byteLength
    return { data: raw, total: total }
  } catch {
    return null
  } finally {
    task.destroy()
  }
}

async function readAudioSegment(path: string, tail: boolean, durationSec: number): Promise<SegmentClip | null> {
  const maxBytes = 2097152
  if (!path.startsWith('https://')) {
    const file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY)
    let total = 0
    try {
      total = fileIo.statSync(file.fd).size
    } finally {
      try { fileIo.closeSync(file.fd) } catch {}
    }
    if (total <= 0) return null
    if (!tail || total <= maxBytes) {
      const head = await readLocalRange(path, 0, maxBytes)
      return { bytes: head.buffer.slice(head.byteOffset, head.byteOffset + head.byteLength) as ArrayBuffer, windowStartSec: 0 }
    }
    const header = await readLocalRange(path, 0, 64)
    const tailBytes = await readLocalRange(path, total - maxBytes, maxBytes)
    const flac = buildFlacTail(header, tailBytes)
    const winStart = Math.max(0, durationSec * (1 - maxBytes / total))
    if (flac) return { bytes: flac, windowStartSec: winStart }
    return { bytes: tailBytes.buffer.slice(tailBytes.byteOffset, tailBytes.byteOffset + tailBytes.byteLength) as ArrayBuffer, windowStartSec: winStart }
  }

  if (!tail) {
    const first = await fetchHttpRange(path, 0, maxBytes - 1)
    if (!first || first.data.byteLength === 0) return null
    const slice = first.data.byteLength > maxBytes ? first.data.subarray(0, maxBytes) : first.data
    return { bytes: slice.buffer.slice(slice.byteOffset, slice.byteOffset + slice.byteLength) as ArrayBuffer, windowStartSec: 0 }
  }

  const probe = await fetchHttpRange(path, 0, 4095)
  if (!probe || probe.total <= 0) return null
  if (probe.total <= maxBytes) {
    const full = await fetchHttpRange(path, 0, probe.total - 1)
    if (!full) return null
    return { bytes: full.data.buffer.slice(full.data.byteOffset, full.data.byteOffset + full.data.byteLength) as ArrayBuffer, windowStartSec: 0 }
  }
  const startByte = Math.max(0, probe.total - maxBytes)
  const tailResp = await fetchHttpRange(path, startByte, probe.total - 1)
  if (!tailResp || tailResp.data.byteLength === 0) return null
  const winStart = Math.max(0, durationSec * (startByte / probe.total))
  const flac = buildFlacTail(probe.data, tailResp.data)
  if (flac) return { bytes: flac, windowStartSec: winStart }
  return { bytes: tailResp.data.buffer.slice(tailResp.data.byteOffset, tailResp.data.byteOffset + tailResp.data.byteLength) as ArrayBuffer, windowStartSec: winStart }
}

export async function planMobileMix(
  controller: webview.WebviewController,
  outPath: string,
  outDurationSec: number,
  inPath: string,
  inDurationSec: number,
  fadeSec: number,
  active: () => boolean,
  onProgress?: (percent: number, stage: string) => void
): Promise<MobileMixPlan | null> {
  try {
    if (onProgress) onProgress(18, '拉取当前曲尾片段…')
    const outSeg = await readAudioSegment(outPath, true, outDurationSec)
    if (!outSeg || !active()) return null
    if (onProgress) onProgress(42, '分析当前曲尾节拍…')
    const stored = await audioCall(
      controller,
      outSeg.bytes,
      `storeOutgoing(${outSeg.windowStartSec.toFixed(3)}, ${Math.max(30, outDurationSec).toFixed(3)})`,
      active
    )
    if (stored !== 'ok' || !active()) return null
    if (onProgress) onProgress(58, '拉取下一首开头片段…')
    const inSeg = await readAudioSegment(inPath, false, inDurationSec)
    if (!inSeg || !active()) return null
    if (onProgress) onProgress(82, '规划 AutoMix 节拍衔接…')
    const raw = await audioCall(
      controller,
      inSeg.bytes,
      `planMix(${Math.max(30, inDurationSec).toFixed(3)}, ${Math.max(2, fadeSec).toFixed(2)})`,
      active
    )
    if (!active() || !raw || raw === 'none') return null
    const parts = raw.split(',')
    if (parts.length < 8) return null
    const kind = parts[0] === 'beatmatch' ? 'beatmatch' : (parts[0] === 'bridge' ? 'bridge' : 'crossfade')
    const outStartSec = Number(parts[1])
    const inStartSec = Number(parts[2])
    const durationSec = Number(parts[3])
    const outPlaybackRate = Number(parts[4])
    const loudnessRatio = Number(parts[5])
    const bpmOut = Number(parts[6])
    const bpmIn = Number(parts[7])
    if (!Number.isFinite(outStartSec) || !Number.isFinite(durationSec) || durationSec < 1.5) return null
    const bassSwap = parts.length > 10 ? Number(parts[10]) : 0.5
    const vocalClash = parts.length > 11 ? Number(parts[11]) : 0
    const vocalDuck = parts.length > 12 ? (parts[12].trim() === '1' || parts[12].trim() === 'true') : false
    const exactWinStart = parts.length > 13 ? Number(parts[13]) : outSeg.windowStartSec
    if (onProgress) onProgress(100, 'AutoMix 已就位')
    return {
      kind: kind,
      outStartMs: Math.max(0, Math.round(outStartSec * 1000)),
      outWindowStartMs: Math.max(0, Math.round((Number.isFinite(exactWinStart) ? exactWinStart : outSeg.windowStartSec) * 1000)),
      inStartMs: Math.max(0, Math.round(inStartSec * 1000)),
      durationMs: Math.max(1500, Math.round(durationSec * 1000)),
      outPlaybackRate: Number.isFinite(outPlaybackRate) ? Math.max(0.88, Math.min(1.12, outPlaybackRate)) : 1,
      loudnessRatio: Number.isFinite(loudnessRatio) ? Math.max(0.5, Math.min(2, loudnessRatio)) : 1,
      bpmOut: Number.isFinite(bpmOut) ? bpmOut : 0,
      bpmIn: Number.isFinite(bpmIn) ? bpmIn : 0,
      outKey: parts.length > 8 ? parts[8].trim() : '',
      inKey: parts.length > 9 ? parts[9].trim() : '',
      bassSwapProgress: Number.isFinite(bassSwap) ? Math.max(0.25, Math.min(0.75, bassSwap)) : 0.5,
      vocalClash: Number.isFinite(vocalClash) ? Math.max(0, Math.min(1, vocalClash)) : 0,
      vocalDuck: vocalDuck
    }
  } catch {
    return null
  }
}

export async function beatGrid(controller: webview.WebviewController, path: string, active: () => boolean): Promise<number[]> {
  const seg = await readAudioSegment(path, false, 180)
  if (!seg || !active()) return []
  const result = await audioScript(controller, seg.bytes, 0, 'beats', active)
  return result.split(',').map((s: string) => Number(s))
}

export function isNativeStemAvailable(): boolean {
  try {
    return capture.stemAvailable()
  } catch {
    return false
  }
}

export async function separateHarmonyStemWav(
  controller: webview.WebviewController,
  plan: MobileMixPlan,
  modelPath: string,
  outWavPath: string,
  active: () => boolean
): Promise<string | null> {
  if (!modelPath || !outWavPath || !isNativeStemAvailable() || !active()) return null
  try {
    const localStartSec = Math.max(0, (plan.outStartMs - plan.outWindowStartMs) / 1000)
    const sliceDurSec = Math.min(12.5, Math.max(1.5, plan.durationMs / 1000 + 0.4))
    const b64 = await audioEval(
      controller,
      `extractOutgoingPcm44k(${localStartSec.toFixed(3)}, ${sliceDurSec.toFixed(3)})`,
      active
    )
    if (!active() || !b64 || b64 === 'none') return null
    const decoded = new util.Base64Helper().decodeSync(b64)
    if (!active() || decoded.byteLength < 44100 * 4) return null
    const pcmBuf = decoded.buffer.slice(decoded.byteOffset, decoded.byteOffset + decoded.byteLength) as ArrayBuffer
    const vocalFadeSec = Math.min(Math.max(1.2, (plan.durationMs / 1000) * 0.42), 3.2)
    const statsJson = await capture.separateStemWav(modelPath, pcmBuf, vocalFadeSec, outWavPath)
    if (!active()) return null
    return statsJson
  } catch {
    return null
  }
}

export async function renderHarmonyFourStemBridgeWav(
  controller: webview.WebviewController,
  plan: MobileMixPlan,
  modelPath: string,
  outWavPath: string,
  active: () => boolean
): Promise<string | null> {
  if (!outWavPath || !active()) return null
  try {
    const durSec = Math.min(14.0, Math.max(1.5, plan.durationMs / 1000))
    const tailSec = 0.5
    const rate = Math.max(0.88, Math.min(1.12, plan.outPlaybackRate))
    const outLocalStartSec = Math.max(0, (plan.outStartMs - plan.outWindowStartMs) / 1000)
    const outNeededSec = Math.min(15.0, durSec * rate + 0.2)
    const inStartSec = Math.max(0, plan.inStartMs / 1000)
    const inNeededSec = Math.min(15.5, durSec + tailSec + 0.15)

    const outB64 = await audioEval(
      controller,
      `extractOutgoingPcm44k(${outLocalStartSec.toFixed(3)}, ${outNeededSec.toFixed(3)})`,
      active
    )
    if (!active() || !outB64 || outB64 === 'none') return null
    const inB64 = await audioEval(
      controller,
      `extractIncomingPcm44k(${inStartSec.toFixed(3)}, ${inNeededSec.toFixed(3)})`,
      active
    )
    if (!active() || !inB64 || inB64 === 'none') return null

    const helper = new util.Base64Helper()
    const outDecoded = helper.decodeSync(outB64)
    const inDecoded = helper.decodeSync(inB64)
    if (!active() || outDecoded.byteLength < 44100 * 2 || inDecoded.byteLength < 44100 * 2) return null

    const outBuf = outDecoded.buffer.slice(outDecoded.byteOffset, outDecoded.byteOffset + outDecoded.byteLength) as ArrayBuffer
    const inBuf = inDecoded.buffer.slice(inDecoded.byteOffset, inDecoded.byteOffset + inDecoded.byteLength) as ArrayBuffer
    const planSpec = [
      plan.kind,
      durSec.toFixed(3),
      rate.toFixed(4),
      plan.bassSwapProgress.toFixed(3),
      plan.loudnessRatio.toFixed(4),
      plan.vocalClash.toFixed(3),
      plan.vocalDuck ? '1' : '0'
    ].join(',')
    const statsJson = await capture.renderFourStemBridgeWav(modelPath, outBuf, inBuf, planSpec, tailSec, outWavPath)
    if (!active()) return null
    return statsJson
  } catch {
    return null
  }
}
