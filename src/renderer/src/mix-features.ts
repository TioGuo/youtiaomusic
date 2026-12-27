import type { TrackMixFeature } from '../../shared/automix'

const STORAGE_KEY = 'youtiao-mix-features-v1'
const MAX_ENTRIES = 500

let cache: Map<string, TrackMixFeature> | null = null

function loadStore(): Map<string, TrackMixFeature> {
  if (cache) return cache
  cache = new Map()
  try {
    const raw = localStorage.getItem(STORAGE_KEY)
    if (!raw) return cache
    const parsed = JSON.parse(raw) as [string, TrackMixFeature][]
    if (!Array.isArray(parsed)) return cache
    for (const [id, feat] of parsed) {
      if (typeof id === 'string' && feat && Number.isFinite(feat.bpm) && feat.bpm > 0
        && Number.isInteger(feat.camelotNumber) && (feat.camelotMode === 'A' || feat.camelotMode === 'B')) {
        cache.set(id, feat)
      }
    }
  } catch { /* ignore corrupted storage */ }
  return cache
}

function persistStore() {
  if (!cache) return
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify([...cache.entries()]))
  } catch { /* ignore quota errors */ }
}

export function getMixFeature(trackId: string): TrackMixFeature | undefined {
  return loadStore().get(trackId)
}

export function recordMixFeature(trackId: string | undefined, feature: TrackMixFeature | undefined) {
  if (!trackId || !feature || !Number.isFinite(feature.bpm) || feature.bpm <= 0) return
  const store = loadStore()
  store.delete(trackId)
  store.set(trackId, {
    bpm: Math.round(feature.bpm * 10) / 10,
    camelotNumber: feature.camelotNumber,
    camelotMode: feature.camelotMode,
  })
  while (store.size > MAX_ENTRIES) {
    const oldest = store.keys().next().value
    if (oldest === undefined) break
    store.delete(oldest)
  }
  persistStore()
}
