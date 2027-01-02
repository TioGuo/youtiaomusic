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
