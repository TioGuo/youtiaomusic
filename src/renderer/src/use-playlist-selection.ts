import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import type { Track } from '../../shared/music'

export function usePlaylistSelection(tracks: Track[], trackIds: string[] | undefined, busy: boolean) {
  const [selecting, setSelecting] = useState(false)
  const [selectedIds, setSelectedIds] = useState<Set<string>>(() => new Set())
  const lastClickedIndex = useRef<number | null>(null)

  const allIds = useMemo(() => [...new Set(trackIds?.length ? trackIds : tracks.map(track => track.id))], [trackIds, tracks])
  const selected = useMemo(() => allIds.filter(id => selectedIds.has(id)), [allIds, selectedIds])
  const allSelected = allIds.length > 0 && selected.length === allIds.length

  const exitSelection = useCallback(() => {
    setSelecting(false)
    setSelectedIds(new Set())
    lastClickedIndex.current = null
  }, [])

  useEffect(() => {
    if (!selecting || busy) return
    function onKey(event: KeyboardEvent) {
      if (event.key === 'Escape' && !document.querySelector('dialog[open], :popover-open')) {
        event.preventDefault()
        exitSelection()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [selecting, busy, exitSelection])

  function toggleTrack(id: string, index: number, shiftKey: boolean) {
    if (busy) return
    const anchor = shiftKey ? lastClickedIndex.current ?? index : index
    setSelectedIds(previous => {
      const next = new Set(previous)
      const shouldSelect = !previous.has(id)
      for (let row = Math.min(anchor, index); row <= Math.max(anchor, index); row++) {
        const rowId = tracks[row]?.id
        if (!rowId) continue
        if (shouldSelect) next.add(rowId)
        else next.delete(rowId)
      }
      return next
    })
    lastClickedIndex.current = index
  }

  function toggleAll() {
    lastClickedIndex.current = null
    setSelectedIds(new Set(allSelected ? [] : allIds))
  }

  return {
    selecting, startSelection: () => setSelecting(true), exitSelection,
    selected, selectedIds, allSelected, toggleTrack, toggleAll,
  }
}
