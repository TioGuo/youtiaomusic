import { useEffect, useState } from 'react'

const CACHE_TTL_MS = 10 * 60 * 1000
const cache = new Map<string, { url: string | null; expiresAt: number }>()
const pending = new Map<string, Promise<string | null>>()

function loadDynamicCover(key: string, id: string): Promise<string | null> {
  const existing = pending.get(key)
  if (existing) return existing
  const request = window.music.dynamicCover(id).then(url => {
    cache.set(key, { url, expiresAt: Date.now() + CACHE_TTL_MS })
    pending.delete(key)
    return url
  }).catch(() => {
    pending.delete(key)
    return null
  })
  pending.set(key, request)
  return request
}

export function useDynamicCover(id: string | undefined, enabled: boolean, accountId?: string): string | null {
  const [url, setUrl] = useState<string | null>(null)
  useEffect(() => {
    let active = true
    setUrl(null)
    if (!id || !enabled || !accountId) return () => { active = false }
    const key = `${accountId}:${id}`
    const cached = cache.get(key)
    if (cached && cached.expiresAt > Date.now()) {
      setUrl(cached.url)
      return () => { active = false }
    }
    void loadDynamicCover(key, id).then(next => {
      if (active) setUrl(next)
    })
    return () => { active = false }
  }, [id, enabled, accountId])
  return url
}
