import { createContext, useEffect, useRef, useState } from 'react'
import { Heart } from 'lucide-react'
import type { Track } from '../../shared/music'
import { errorText } from './view-helpers'

export function useNotice() {
  const [notice, setNotice] = useState('')
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined)
  useEffect(() => () => clearTimeout(timer.current), [])

  function notify(message: string) {
    clearTimeout(timer.current)
    setNotice(message)
    timer.current = setTimeout(() => setNotice(''), 4200)
  }

  return { notice, notify }
}

interface LikeSession {
  ids?: Set<string>
  loading: Promise<Set<string>>
}

export function useLikedSongs(
  accountId: string | undefined,
  openLogin: () => void,
  notify: (message: string) => void,
  onLikeToggled?: (trackId: string, liked: boolean, syncedToCloud: boolean) => void,
) {
  const active = useRef<LikeSession | null>(null)
  const onLikeToggledRef = useRef(onLikeToggled)
  onLikeToggledRef.current = onLikeToggled
  const [snapshot, setSnapshot] = useState<{ accountId: string; ids: Set<string> }>()
  const [remoteLikedMap, setRemoteLikedMap] = useState<Record<string, boolean>>({})
  const [busy, setBusy] = useState(false)
  const [revision, setRevision] = useState(0)
  const [refresh, setRefresh] = useState(0)

  useEffect(() => {
    void refresh
    if (!accountId) {
      setSnapshot(undefined)
      setBusy(false)
      return
    }
    const session: LikeSession = { loading: window.music.likedIds().then(ids => new Set(ids)) }
    active.current = session
    setBusy(false)
    void session.loading.then(ids => {
      if (active.current !== session) return
      session.ids = ids
      setSnapshot({ accountId, ids })
    }).catch(() => { /* 用户下次点击红心时重试。 */ })
    return () => { active.current = null }
  }, [accountId, refresh])

  async function toggle(id: string) {
    if (!accountId) {
      openLogin()
      return
    }
    const session = active.current
    if (!session || busy) return
    setBusy(true)
    try {
      const ids = session.ids ?? await session.loading.catch(async () => new Set(await window.music.likedIds()))
      if (active.current !== session) return
      const liked = !ids.has(id)
      await window.music.setLiked(id, liked)
      // 用户可能在请求途中退出登录。旧请求只能影响发起它的账号。
      if (active.current !== session) return
      const next = new Set(ids)
      if (liked) next.add(id)
      else next.delete(id)
      session.ids = next
      setSnapshot({ accountId, ids: next })
      setRevision(value => value + 1)
      onLikeToggledRef.current?.(id, liked, true)
    } catch (reason) {
      if (active.current === session) notify(errorText(reason))
    } finally {
      if (active.current === session) setBusy(false)
    }
  }

  function applyRemoteLike(id: string, liked: boolean, syncToCloud = false) {
    if (!id) return
    if (!accountId) {
      setRemoteLikedMap(prev => (prev[id] === liked ? prev : { ...prev, [id]: liked }))
      return
    }
    const session = active.current
    if (session?.ids) {
      const currentlyLiked = session.ids.has(id)
      if (currentlyLiked !== liked) {
        const next = new Set(session.ids)
        if (liked) next.add(id)
        else next.delete(id)
        session.ids = next
        setSnapshot({ accountId, ids: next })
        setRevision(value => value + 1)
      }
    } else {
      setSnapshot(prev => {
        const base = prev?.accountId === accountId ? prev.ids : new Set<string>()
        if (base.has(id) === liked) return prev
        const next = new Set(base)
        if (liked) next.add(id)
        else next.delete(id)
        if (session) session.ids = next
        return { accountId, ids: next }
      })
    }
    if (syncToCloud) {
      void window.music.setLiked(id, liked).catch(() => {})
    }
  }

  function reload() {
    setRevision(value => value + 1)
    setRefresh(value => value + 1)
  }

  return {
    isLiked: (id: string) => {
      if (accountId && snapshot?.accountId === accountId) return snapshot.ids.has(id)
      return remoteLikedMap[id] === true
    },
    hasAuthoritativeLikes: !!accountId && snapshot?.accountId === accountId,
    busy,
    revision,
    toggle,
    applyRemoteLike,
    reload,
  }
}

export const LikedSongsContext = createContext<ReturnType<typeof useLikedSongs> | null>(null)

export function LikeSongButton({ track, likes, inList = false }: {
  track: Track | undefined
  likes: ReturnType<typeof useLikedSongs>
  inList?: boolean
}) {
  const liked = !!track && likes.isLiked(track.id)
  const label = liked ? '取消喜欢' : '喜欢这首歌'
  return <button type="button" className={'icon-button like-song' + (liked ? ' is-active' : '')} title={label}
    aria-label={inList && track ? label + ' · ' + track.title : label}
    aria-pressed={liked} disabled={!track || likes.busy} onClick={() => track && void likes.toggle(track.id)}>
    <Heart size={17} fill={liked ? 'currentColor' : 'none'} />
  </button>
}
