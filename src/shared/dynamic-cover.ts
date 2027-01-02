import { neteaseMedia } from './netease-media.ts'

export function dynamicCoverOf(value: unknown): string | null {
  const find = (input: unknown, depth: number): string | null => {
    if (depth > 3 || !input || typeof input !== 'object') return null
    const row = input as Record<string, unknown>
    for (const key of ['videoPlayUrl', 'url', 'videoUrl', 'dynamicCover', 'dynamicCoverUrl', 'mp4', 'video']) {
      const candidate = neteaseMedia(row[key])
      if (candidate) return candidate
    }
    for (const key of ['data', 'result', 'resource', 'cover']) {
      const nested = find(row[key], depth + 1)
      if (nested) return nested
    }
    return null
  }
  return find(value, 0)
}

export function activeDynamicCover(url: string | null, playing: boolean): string | null {
  return playing ? url : null
}

export function loopCrossfadeWindow(duration: number): number {
  if (!Number.isFinite(duration) || duration < 1.8) return 0
  return Math.min(2.2, Math.max(0.85, duration * 0.34))
}

export function crossfadeAlpha(remaining: number, fadeSec: number): number {
  if (fadeSec <= 0 || !Number.isFinite(remaining) || remaining > fadeSec) return 0
  const t = Math.min(1, Math.max(0, (fadeSec - remaining) / fadeSec))
  return 0.5 - 0.5 * Math.cos(Math.PI * t)
}
