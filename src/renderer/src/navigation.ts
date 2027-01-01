import { useLayoutEffect, useRef, useState, type FormEvent } from 'react'
import { flushSync } from 'react-dom'
import type { AlbumSummary, Playlist, SearchKind } from '../../shared/music'

export type Route =
  | { kind: 'home' }
  | { kind: 'fm' }
  | { kind: 'daily' }
  | { kind: 'recent' }
  | { kind: 'downloads' }
  | { kind: 'search'; query: string; type: SearchKind }
  | { kind: 'playlist'; id: string; summary?: Playlist }
  | { kind: 'artist'; id: string; name: string }
  | { kind: 'album'; id: string; summary?: AlbumSummary }

interface Navigation {
  routes: Route[]
  index: number
}

export function useNavigation() {
  const [navigation, setNavigation] = useState<Navigation>({ routes: [{ kind: 'home' }], index: 0 })
  const navigationRequest = useRef(0)
  const route = navigation.routes[navigation.index]
  const [keyword, setKeyword] = useState('')
  const searchInput = useRef<HTMLInputElement>(null)
  const main = useRef<HTMLElement>(null)

  useLayoutEffect(() => {
    main.current?.scrollTo({ top: 0 })
    if (route.kind === 'search') setKeyword(route.query)
  }, [route])

  function navigate(next: Navigation, backward: boolean, animate = true) {
    const request = ++navigationRequest.current
    const update = () => {
      if (request === navigationRequest.current) flushSync(() => setNavigation(next))
    }
    if (!animate || !document.startViewTransition) {
      update()
      return
    }
    // 返回时由离开的页面决定方向，下载与日推沿纵向，歌单等页面沿横向。
    const moving = backward ? route : next.routes[next.index]
    const axis = moving.kind === 'daily' || moving.kind === 'downloads' ? 'vertical' : 'horizontal'
    void document.startViewTransition({ update, types: ['route-change', axis, backward ? 'route-exit' : 'route-enter'] })
      .finished.catch(() => {})
  }

  function go(next: Route, { animate = true, fromHome = false } = {}) {
    if (route.kind === next.kind && (
      (route.kind === 'home' || route.kind === 'fm' || route.kind === 'daily' || route.kind === 'downloads' || route.kind === 'recent')
      || (route.kind === 'search' && next.kind === 'search' && route.query === next.query)
      || (route.kind === 'playlist' && next.kind === 'playlist' && route.id === next.id)
      || (route.kind === 'artist' && next.kind === 'artist' && route.id === next.id)
      || (route.kind === 'album' && next.kind === 'album' && route.id === next.id)
    )) return
    // 侧栏歌单都是首页下的同级入口，搜索结果和艺人详情仍保留实际来路。
    const routes = fromHome
      ? navigation.routes.slice(0, 1)
      : navigation.routes.slice(0, navigation.index + 1)
    navigate({ routes: [...routes, next], index: routes.length }, next.kind === 'home', animate)
  }

  function moveHistory(offset: number) {
    const index = navigation.index + offset
    const target = navigation.routes[index]
    if (target) navigate({ ...navigation, index }, offset < 0 || target.kind === 'home')
  }

  function clearSearch() {
    setKeyword('')
    searchInput.current?.focus()
    if (route.kind !== 'search') return
    const index = navigation.routes.findLastIndex((entry, position) => position < navigation.index && entry.kind !== 'search')
    navigate({ ...navigation, index: Math.max(0, index) }, true)
  }

  function submitSearch(event: FormEvent) {
    event.preventDefault()
    const query = keyword.trim()
    if (query) go({ kind: 'search', query, type: 'tracks' })
    else clearSearch()
  }

  function setSearchKind(type: SearchKind) {
    setNavigation(previous => {
      const current = previous.routes[previous.index]
      if (current.kind !== 'search' || current.type === type) return previous
      const routes = previous.routes.slice()
      routes[previous.index] = { ...current, type }
      return { ...previous, routes }
    })
  }

  function setPlaylistGroup(playlistId: string, nextGroup: Playlist['group']) {
    setNavigation(previous => ({
      ...previous,
      routes: previous.routes.map(entry =>
        entry.kind === 'playlist' && entry.id === playlistId && entry.summary
          ? { ...entry, summary: { ...entry.summary, group: nextGroup } } : entry),
    }))
  }

  return {
    navigation, route, go, moveHistory, setSearchKind, setPlaylistGroup,
    keyword, setKeyword, searchInput, main, clearSearch, submitSearch,
  }
}
