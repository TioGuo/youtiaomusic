import { useCallback, useEffect, useState } from 'react'
import type { Track } from '../../shared/music'
import { recordPlay } from './player-logic'

function readRecent(key: string): Track[] {
  try {
    const items = JSON.parse(localStorage.getItem(key) ?? '[]')
    if (!Array.isArray(items)) return []
    return items.slice(0, 100).filter(track => typeof track?.id === 'string' && typeof track.title === 'string'
      && typeof track.album === 'string' && Number.isFinite(track.durationMs)
      && (track.cover === null || typeof track.cover === 'string') && Array.isArray(track.artists)
      && track.artists.every((artist: unknown) => !!artist && typeof artist === 'object'
        && 'name' in artist && typeof artist.name === 'string'))
  } catch { return [] }
}

export function useRecentTracks(accountId?: string) {
  const historyKey = 'youtiao-recent-' + (accountId ?? 'guest')
  const [history, setHistory] = useState(() => ({ key: historyKey, tracks: readRecent(historyKey) }))

  useEffect(() => {
    if (history.key !== historyKey) {
      setHistory({ key: historyKey, tracks: readRecent(historyKey) })
      return
    }
    try { localStorage.setItem(historyKey, JSON.stringify(history.tracks)) } catch { /* 存储不可用时保留本次记录。 */ }
  }, [history, historyKey])

  const record = useCallback((track: Track) => {
    setHistory(previous => {
      const tracks = recordPlay(previous.tracks, track)
      return tracks === previous.tracks ? previous : { ...previous, tracks }
    })
  }, [])

  return {
    record,
    recent: history.key === historyKey ? history.tracks : [],
    forget(id: string) {
      setHistory(previous => ({ ...previous, tracks: previous.tracks.filter(track => track.id !== id) }))
    },
  }
}
