import { audioQualities, type AudioQuality, type Stream } from '../../shared/music'
import { clampFadeSeconds, DEFAULT_FADE_SECONDS, playbackModes, type PlaybackMode } from './player-logic'

export function readVolume(): number {
  try {
    const raw = localStorage.getItem('youtiao-volume')
    const value = raw === null ? 0.72 : Number(raw)
    return Number.isFinite(value) ? Math.max(0, Math.min(1, value)) : 0.72
  } catch {
    return 0.72
  }
}

export function saveVolume(volume: number) {
  try { localStorage.setItem('youtiao-volume', String(volume)) } catch { /* Playback remains available. */ }
}

export function readMode(): PlaybackMode {
  try {
    const mode = localStorage.getItem('youtiao-playback-mode')
    if (mode && Object.hasOwn(playbackModes, mode)) return mode as PlaybackMode
  } catch { /* The default works without storage. */ }
  return 'sequential'
}

export function saveMode(mode: PlaybackMode) {
  try { localStorage.setItem('youtiao-playback-mode', mode) } catch { /* Playback remains available. */ }
}

export function readQuality(): AudioQuality {
  try {
    const value = localStorage.getItem('youtiao-audio-quality')
    if (value && Object.hasOwn(audioQualities, value)) return value as AudioQuality
  } catch { /* The default works without storage. */ }
  return 'standard'
}

export function saveQuality(quality: AudioQuality) {
  try { localStorage.setItem('youtiao-audio-quality', quality) } catch { /* Playback remains available. */ }
}

export function readFadeEnabled(): boolean {
  try {
    return localStorage.getItem('youtiao-fade-enabled') !== 'false'
  } catch {
    return true
  }
}

export function saveFadeEnabled(enabled: boolean) {
  try { localStorage.setItem('youtiao-fade-enabled', String(enabled)) } catch { /* Playback remains available. */ }
}

export function readFadeSeconds(): number {
  try {
    const raw = localStorage.getItem('youtiao-fade-seconds')
    return raw === null ? DEFAULT_FADE_SECONDS : clampFadeSeconds(Number(raw))
  } catch {
    return DEFAULT_FADE_SECONDS
  }
}

export function saveFadeSeconds(seconds: number) {
  try { localStorage.setItem('youtiao-fade-seconds', String(seconds)) } catch { /* Playback remains available. */ }
}

export function saveAutoMix(enabled: boolean) {
  try { localStorage.setItem('youtiao-auto-mix', String(enabled)) } catch { /* Session only. */ }
}

export function readAutoSmartOrder(): boolean {
  try { return localStorage.getItem('youtiao-auto-smart-order') === 'true' } catch { return false }
}

export function saveAutoSmartOrder(enabled: boolean) {
  try { localStorage.setItem('youtiao-auto-smart-order', String(enabled)) } catch { /* Session only. */ }
}

export function readLoudnessNorm(): boolean {
  try { return localStorage.getItem('youtiao-loudness-norm') === 'true' } catch { return false }
}

export function saveLoudnessNorm(enabled: boolean) {
  try { localStorage.setItem('youtiao-loudness-norm', String(enabled)) } catch { /* Session only. */ }
}

export function readDynamicCover(): boolean {
  try { return localStorage.getItem('youtiao-dynamic-cover') !== 'false' } catch { return true }
}

export function saveDynamicCover(enabled: boolean) {
  try { localStorage.setItem('youtiao-dynamic-cover', String(enabled)) } catch { /* Session only. */ }
}

export function readSponsorEnabled(): boolean {
  try { return localStorage.getItem('youtiao-sponsor-enabled') !== 'false' } catch { return true }
}

export function saveSponsorEnabled(enabled: boolean) {
  try { localStorage.setItem('youtiao-sponsor-enabled', String(enabled)) } catch { /* Session only. */ }
}

export function readScrobbleEnabled(): boolean {
  try { return localStorage.getItem('youtiao-scrobble-enabled') === 'true' } catch { return false }
}

export function saveScrobbleEnabled(enabled: boolean) {
  try { localStorage.setItem('youtiao-scrobble-enabled', String(enabled)) } catch { /* Session only. */ }
}

export function readScrobbleMode(): 'ncbl' | 'legacy' {
  try { return localStorage.getItem('youtiao-scrobble-mode') === 'legacy' ? 'legacy' : 'ncbl' } catch { return 'ncbl' }
}

export function saveScrobbleMode(mode: 'ncbl' | 'legacy') {
  try { localStorage.setItem('youtiao-scrobble-mode', mode) } catch { /* Session only. */ }
}

export function streamBounds(audio: HTMLAudioElement, stream: Stream | null, fallback: number) {
  const duration = Number.isFinite(audio.duration) ? audio.duration : fallback
  if (!stream?.trial) return { start: 0, end: Math.max(0, duration) }

  const trialLength = stream.trial.endSeconds - stream.trial.startSeconds
  // 网易云有时返回已裁剪的试听文件，有时提供整首文件及允许试听的时间段。
  if (Number.isFinite(audio.duration) && duration <= trialLength + 1) {
    return { start: 0, end: Math.min(duration, trialLength) }
  }
  const start = stream.trial.startSeconds
  return { start, end: Math.max(start, Math.min(duration || stream.trial.endSeconds, stream.trial.endSeconds)) }
}
