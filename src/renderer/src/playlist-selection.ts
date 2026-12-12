import type { Track } from '../../shared/music'

// 首屏已包含完整的曲目 ID，只有入队和下载才需要补齐未滚动到的歌曲资料。
export async function resolveSelection(ids: string[], loaded: Track[], fetch: (ids: string[]) => Promise<Track[]>) {
  const byId = new Map(loaded.map(track => [track.id, track]))
  const missing = ids.filter(id => !byId.has(id))
  for (let start = 0; start < missing.length; start += 100) {
    const batch = await fetch(missing.slice(start, start + 100))
    for (const track of batch) byId.set(track.id, track)
  }
  return ids.flatMap(id => byId.get(id) ?? [])
}
