import { useEffect, useState } from 'react'

const cache = new Map<string, string | null>()
const pending = new Map<string, Promise<string | null>>()

function loadDynamicCover(id: string): Promise<string | null> {
  const existing = pending.get(id)
  if (existing) return existing
  const request = window.music.dynamicCover(id).catch(() => null).then(url => {
    cache.set(id, url)
    pending.delete(id)
    return url
  })
  pending.set(id, request)
  return request
}

export function useDynamicCover(id: string | undefined, enabled: boolean): string | null {
  const [url, setUrl] = useState<string | null>(null)
  useEffect(() => {
    let active = true
    setUrl(null)
    if (!id || !enabled) return () => { active = false }
    if (cache.has(id)) {
      setUrl(cache.get(id) ?? null)
      return () => { active = false }
    }
    void loadDynamicCover(id).then(next => {
      if (active) setUrl(next)
    })
    return () => { active = false }
  }, [id, enabled])
  return url
}
