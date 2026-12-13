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

export function useLikedSongs(accountId: string | undefined, openLogin: () => void, notify: (message: string) => void) {
  const active = useRef<LikeSession | null>(null)
  const [snapshot, setSnapshot] = useState<{ accountId: string; ids: Set<string> }>()
  const [busy, setBusy] = useState(false)
  const [revision, setRevision] = useState(0)
  const [refresh, setRefresh] = useState(0)

  useEffect(() => {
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
    } catch (reason) {
      if (active.current === session) notify(errorText(reason))
    } finally {
      if (active.current === session) setBusy(false)
    }
  }

  function reload() {
    setRevision(value => value + 1)
    setRefresh(value => value + 1)
  }

  return {
    isLiked: (id: string) => !!accountId && snapshot?.accountId === accountId && snapshot.ids.has(id),
    busy,
    revision,
    toggle,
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
