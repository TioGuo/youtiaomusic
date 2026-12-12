import { useCallback, useEffect, useLayoutEffect, useRef, useState, type CSSProperties, type FormEvent } from 'react'
import { flushSync } from 'react-dom'
import { createRoot } from 'react-dom/client'
import {
  ArrowLeft, CalendarDays, ChevronLeft, ChevronRight, Disc3, Download, Heart, History, House,
  ListMusic, ListPlus, LoaderCircle, PanelLeftClose, PanelLeftOpen, Play, Search, UserRound, X,
} from 'lucide-react'
import { PAGE_SIZE, type Account, type ArtistCredit, type Playlist, type SearchKind, type Track } from '../../shared/music'
import { sizedCoverUrl } from '../../shared/cover-color'
import {
  AccountDialog, BrandMark, Cover, LyricsView, PlayerBar, PlaylistGrid, StatusView, TrackList, WindowTitleBar,
} from './components'
import { DownloadSongButton, DownloadsPage, useDownloads } from './downloads'
import { usePreloadLyrics } from './lyrics'
import { usePlayer, type Player } from './player'
import { LikeSongButton, useLikedSongs, useNotice } from './song-actions'
import { errorText } from './view-helpers'
import './styles.css'

type Route =
  | { kind: 'home' }
  | { kind: 'daily' }
  | { kind: 'recent' }
  | { kind: 'downloads' }
  | { kind: 'search'; query: string; type: SearchKind }
  | { kind: 'playlist'; id: string; summary?: Playlist }
  | { kind: 'artist'; id: string; name: string }

interface Navigation {
  routes: Route[]
  index: number
}

function usePages<Page extends { hasMore: boolean }>(fetchPage: (offset: number) => Promise<Page>) {
  const [pages, setPages] = useState<Page[]>([])
  const [request, setRequest] = useState({ offset: 0 })
  const [settled, setSettled] = useState<typeof request>()
  const [error, setError] = useState('')
  const loading = settled !== request

  useEffect(() => {
    // 切歌单、换搜索词或重试时作废上一轮结果，防止旧响应覆盖当前页。
    let current = true
    setError('')
    void fetchPage(request.offset).then(
      page => {
        if (!current) return
        setPages(previous => request.offset ? [...previous, page] : [page])
        setSettled(request)
      },
      reason => {
        if (!current) return
        setError(errorText(reason))
        setSettled(request)
      },
    )
    return () => { current = false }
  }, [fetchPage, request])

  const more = useCallback(() => {
    const offset = pages.length * PAGE_SIZE
    setRequest(previous => previous.offset < offset ? { offset } : previous)
  }, [pages.length])

  return {
    pages,
    loading,
    error: loading ? '' : error,
    hasMore: pages.at(-1)?.hasMore === true,
    retry: () => setRequest({ offset: request.offset }),
    more,
  }
}

function PageEnd({ more }: { more: () => void }) {
  const marker = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const element = marker.current
    if (!element) return
    // 在各自的滚动区内提前约四行加载。下一页渲染后若仍未填满，会继续触发。
    const observer = new IntersectionObserver(entries => {
      if (!entries.some(entry => entry.isIntersecting)) return
      observer.disconnect()
      more()
    }, {
      root: element.closest('.main-content, .sidebar-playlists, .queue-body'),
      rootMargin: '0px 0px 200px',
    })
    observer.observe(element)
    return () => observer.disconnect()
  }, [more])
  return <div ref={marker} aria-hidden="true" style={{ height: 1 }} />
}

function PageFooter({ loading, error, hasMore, retry, more }: ReturnType<typeof usePages>) {
  if (error) return <StatusView text={error} retry={retry} />
  if (loading) return <div className="load-footer" role="status"><LoaderCircle size={18} className="spin" /> 正在加载</div>
  return hasMore ? <PageEnd more={more} /> : null
}

interface DailyRecommendations {
  tracks: Track[]
  loading: boolean
  error: string
}

const waitingForDaily: DailyRecommendations = { tracks: [], loading: true, error: '' }
const recommendationDate = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai' })

function Home({ open, playlists, loading, error, retry, daily, signedIn, openDaily, openLogin }: {
  open: (playlist: Playlist) => void
  playlists: Playlist[]
  loading: boolean
  error: string
  retry: () => void
  daily: DailyRecommendations
  signedIn: boolean
  openDaily: () => void
  openLogin: () => void
}) {
  const dailyDescription = !signedIn ? '登录网易云音乐后，查看为你推荐的歌曲。'
    : daily.loading ? '正在加载今天的推荐歌曲。'
      : daily.error ? '暂时无法加载推荐歌曲。'
        : daily.tracks.length ? '今天为你推荐 ' + daily.tracks.length + ' 首歌曲。' : '今天暂时没有推荐歌曲。'
  return <>
    <section className="hero" aria-labelledby="hero-title">
      <div className="hero-content">
        <span className="hero-kicker"><CalendarDays size={16} /> 网易云音乐</span>
        <h1 id="hero-title">每日推荐</h1>
        <p>{dailyDescription}</p>
        <button className="button primary" onClick={signedIn ? openDaily : openLogin}>
          {signedIn ? '查看每日推荐' : '登录查看'} <ChevronRight size={17} />
        </button>
      </div>
      <div className="hero-art" aria-hidden="true">
        <div className="hero-sleeve-back" />
        <div className="hero-record"><span /></div>
        <Cover className="hero-sleeve" url={daily.tracks[0]?.cover} size={320} eager />
      </div>
    </section>
    <section className="recommendations" aria-labelledby="recommendations-title">
      <div className="section-title"><h2 id="recommendations-title">推荐歌单</h2></div>
      {loading ? <div className="playlist-grid skeleton-grid" role="status" aria-label="正在加载推荐歌单">
        {Array.from({ length: 5 }, (_, index) => <div className="card-skeleton" key={index}><span /><span /><span /></div>)}
      </div> : error ? <StatusView text={error} retry={retry} />
        : playlists.length ? <PlaylistGrid playlists={playlists} open={open} />
          : <StatusView text="暂时没有推荐歌单" icon={<Disc3 size={24} />} />}
    </section>
  </>
}

function DailyPage({ daily, signedIn, player, retry, back, openLogin }: {
  daily: DailyRecommendations
  signedIn: boolean
  player: Player
  retry: () => void
  back: () => void
  openLogin: () => void
}) {
  const play = (index: number) => player.playList(daily.tracks, index, [], '每日推荐')
  return <section className="inner-page" aria-labelledby="daily-heading">
    <button className="back-link" onClick={back}><ArrowLeft size={16} /> 返回</button>
    <header className="page-heading"><h1 id="daily-heading">每日推荐</h1></header>
    {!signedIn ? <button className="button primary" onClick={openLogin}>登录查看</button>
      : daily.loading ? <StatusView text="正在加载每日推荐" loading />
        : daily.error ? <StatusView text={daily.error} retry={retry} />
          : daily.tracks.length ? <>
            <button className="button primary playlist-play" onClick={() => play(0)}>
              <Play size={17} fill="currentColor" /> 播放全部
            </button>
            <TrackList tracks={daily.tracks} player={player} onPlay={play} />
          </> : <StatusView text="今天暂时没有推荐歌曲" icon={<CalendarDays size={24} />} />}
  </section>
}

function SearchResults({ query, kind, player, open, openArtist }: {
  query: string
  kind: SearchKind
  player: Player
  open: (playlist: Playlist) => void
  openArtist: (artist: ArtistCredit) => void
}) {
  const fetch = useCallback((offset: number) => window.music.search(query, kind, offset), [query, kind])
  const state = usePages(fetch)
  const results = state.pages.flatMap(page => page.tracks)
  const playlists = state.pages.flatMap(page => page.playlists)
  const artists = state.pages.flatMap(page => page.artists)
  if (state.loading && !state.pages.length) return <StatusView text="正在搜索" loading />
  if (state.error && !state.pages.length) return <StatusView text={state.error} retry={state.retry} />
  if (!state.hasMore && !results.length && !playlists.length && !artists.length) return <StatusView text="没有找到相关结果，试试其他搜索词" icon={<Search size={24} />} />
  return <>
    {kind === 'tracks' && <TrackList tracks={results} player={player} />}
    {kind === 'playlists' && <PlaylistGrid playlists={playlists} open={open} />}
    {kind === 'artists' && <div className="playlist-grid">
      {artists.map(artist => <button className="playlist-card artist-card" key={artist.id} title={artist.name}
        onClick={() => openArtist(artist)}>
        <span className="card-art"><Cover url={artist.cover} size={320} /></span>
        <span className="card-title">{artist.name}</span>
      </button>)}
    </div>}
    <PageFooter {...state} />
  </>
}

const searchTabs = { tracks: '歌曲', artists: '艺人', playlists: '歌单' } as const

function SearchPage({ query, kind, setKind, player, open, openArtist }: {
  query: string
  kind: SearchKind
  setKind: (kind: SearchKind) => void
  player: Player
  open: (playlist: Playlist) => void
  openArtist: (artist: ArtistCredit) => void
}) {
  return <section className="inner-page" aria-labelledby="search-heading">
    <header className="page-heading"><h1 id="search-heading">搜索结果</h1>
      <p title={query}>与你搜索的「{query}」相关</p>
    </header>
    <div className="tabs content-tabs" aria-label="搜索类型">
      {(Object.keys(searchTabs) as SearchKind[]).map(tab => <button key={tab}
        className={kind === tab ? 'active' : ''} aria-pressed={kind === tab}
        onClick={() => setKind(tab)}>{searchTabs[tab]}</button>)}
    </div>
    <SearchResults key={kind} query={query} kind={kind} player={player} open={open} openArtist={openArtist} />
  </section>
}

function ArtistPage({ route, player, back }: {
  route: Extract<Route, { kind: 'artist' }>
  player: Player
  back: () => void
}) {
  const fetch = useCallback(async (offset: number) => {
    const [page, artist] = await Promise.all([window.music.artistTracks(route.id, offset), offset ? null : window.music.artist(route.id)])
    return { ...page, artist }
  }, [route.id])
  const state = usePages(fetch)
  const artist = state.pages[0]?.artist
  const tracks = state.pages.flatMap(page => page.items)
  return <section className="inner-page" aria-labelledby="artist-heading">
    <button className="back-link" onClick={back}><ArrowLeft size={16} /> 返回</button>
    <header className="playlist-heading artist-heading">
      <Cover url={artist?.cover} size={320} eager />
      <div>
        <span className="context-label"><UserRound size={16} /> 艺人</span>
        <h1 id="artist-heading">{artist?.name || route.name}</h1>
        {artist?.description && <p title={artist.description}>{artist.description}</p>}
      </div>
    </header>
    {tracks.length > 0 ? <>
      <h2 className="artist-songs-title">热门歌曲</h2>
      <TrackList tracks={tracks} player={player} />
    </> : !state.error && !state.loading && !state.hasMore && <StatusView text="这位艺人暂时没有歌曲" icon={<UserRound size={24} />} />}
    <PageFooter {...state} />
  </section>
}

function PlaylistPage({ route, player, back }: {
  route: Extract<Route, { kind: 'playlist' }>
  player: Player
  back: () => void
}) {
  const fetch = useCallback((offset: number) => window.music.playlist(route.id, offset), [route.id])
  const state = usePages(fetch)
  const playlist = state.pages[0]?.playlist ?? route.summary
  const tracks = state.pages.flatMap(page => page.items)
  const play = (index: number) => player.playList(
    tracks, index, state.pages[0]?.trackIds.slice(state.pages.length * PAGE_SIZE),
    playlist?.group === 'liked' ? '我喜欢的音乐' : playlist?.title,
  )
  return <section className="inner-page playlist-page" aria-labelledby="playlist-heading">
    <button className="back-link" onClick={back}><ArrowLeft size={16} /> 返回</button>
    <header className="playlist-heading">
      <Cover url={playlist?.cover} size={320} />
      <div>
        <span className="context-label"><ListMusic size={16} /> 歌单</span>
        <h1 id="playlist-heading">{playlist?.title || '歌单详情'}</h1>
        {playlist?.description && <p title={playlist.description}>{playlist.description}</p>}
        {playlist?.trackCount != null && <small>{playlist.trackCount} 首歌曲</small>}
      </div>
    </header>
    {tracks.length > 0 ? <>
      <button className="button primary playlist-play" onClick={() => play(0)}><Play size={17} fill="currentColor" /> 播放歌单</button>
      <TrackList tracks={tracks} player={player} onPlay={play} />
    </> : !state.error && !state.loading && !state.hasMore && <StatusView text="这个歌单里还没有歌曲" icon={<ListMusic size={24} />} />}
    <PageFooter {...state} />
  </section>
}

function RecentPage({ player }: { player: Player }) {
  const tracks = player.recent
  return <section className="inner-page recent-page" aria-labelledby="recent-heading">
    <header className="page-heading">
      <h1 id="recent-heading">最近播放</h1>
      {tracks.length > 0 && <p>{tracks.length} 首歌曲 · 按最近播放时间排序</p>}
    </header>
    {tracks.length
      ? <TrackList tracks={tracks} player={player} onPlay={index => player.replay(tracks[index])} onForget={player.forget} />
      : <StatusView text="还没有播放记录" icon={<History size={24} />} />}
  </section>
}

function SidebarPlaylists({ activeId, open, shortcut }: {
  activeId: string | undefined
  open: (playlist: Playlist) => void
  shortcut: React.ReactNode
}) {
  const { pages, loading, error, hasMore, retry, more } = usePages(window.music.library)
  const items = pages.flatMap(page => page.items)
  const liked = items.find(playlist => playlist.group === 'liked')
  const playlists = items.filter(playlist => playlist.group !== 'liked')

  return <>
    <nav className="sidebar-shortcuts" aria-label="音乐快捷入口">
      {liked && <button className={liked.id === activeId ? 'active' : ''} aria-current={liked.id === activeId ? 'page' : undefined}
        onClick={() => open(liked)}><Heart size={20} fill="currentColor" aria-hidden="true" /><span>我喜欢的音乐</span></button>}
      {shortcut}
    </nav>
    <section className="sidebar-library" aria-labelledby="sidebar-library-title">
      <h2 id="sidebar-library-title">个人歌单</h2>
      <div className="sidebar-playlists">
        <ul className="playlist-links">
          {playlists.map(playlist => <li key={playlist.id}>
            <button className="playlist-link" title={playlist.title}
              aria-current={playlist.id === activeId ? 'page' : undefined} onClick={() => open(playlist)}>
              <Cover url={playlist.cover} />
              <span>{playlist.title}</span>
            </button>
          </li>)}
        </ul>
        {loading && <p className="sidebar-note" role="status">正在加载歌单</p>}
        {error && <div className="sidebar-note" role="alert">
          <p>{error}</p><button className="sidebar-action" onClick={retry}>重试</button>
        </div>}
        {!loading && !error && (hasMore
          ? <PageEnd more={more} />
          : !playlists.length && <p className="sidebar-note">暂无个人歌单</p>)}
      </div>
    </section>
  </>
}

function PlaylistChoices({ choose }: { choose: (playlist: Playlist) => void }) {
  const library = usePages(window.music.library)
  const created = library.pages.flatMap(page => page.items).filter(playlist => playlist.group === 'created')
  return <div className="queue-body">
    {created.map(playlist => <div className="queued-track" key={playlist.id}>
      <button className="queued-main" title={playlist.title} popoverTarget="save-playlist" popoverTargetAction="hide"
        onClick={() => choose(playlist)}>
        <Cover url={playlist.cover} />
        <span><strong>{playlist.title}</strong>
          {playlist.trackCount !== null && <small>{playlist.trackCount} 首歌曲</small>}
        </span>
      </button>
    </div>)}
    {!created.length && !library.loading && !library.error && !library.hasMore &&
      <p className="queue-empty">请先在网易云音乐创建歌单</p>}
    <PageFooter {...library} />
  </div>
}

const rememberedThemes = new Map<string, string>()
function rememberTheme(cover: string, color: string) {
  rememberedThemes.delete(cover)
  rememberedThemes.set(cover, color)
  if (rememberedThemes.size > 128) rememberedThemes.delete(rememberedThemes.keys().next().value!)
}

function App() {
  const [account, setAccount] = useState<Account | null>(null)
  const accountId = account?.id
  const player = usePlayer(accountId)
  usePreloadLyrics(player.selected?.id, player.upNext?.id)
  const cover = player.selected?.cover
  const nextCover = player.upNext?.cover
  const [theme, setTheme] = useState<string | null>(null)
  const [navigation, setNavigation] = useState<Navigation>({ routes: [{ kind: 'home' }], index: 0 })
  const navigationRequest = useRef(0)
  const route = navigation.routes[navigation.index]
  const [keyword, setKeyword] = useState('')
  const [lyricsOpen, setLyricsOpen] = useState(false)
  const [sidebarCollapsed, setSidebarCollapsed] = useState(false)
  const requestedLyrics = useRef(false)
  const { notice, notify } = useNotice()
  const likes = useLikedSongs(accountId, openLogin, notify)
  const [saving, setSaving] = useState(false)
  const [playlistRevision, setPlaylistRevision] = useState({ id: '', version: 0 })
  async function saveSong(playlist: Playlist, track: Track) {
    if (saving) return
    setSaving(true)
    try {
      const result = await window.music.addToPlaylist(playlist.id, track.id)
      notify(result === 'exists' ? '歌曲已在「' + playlist.title + '」中' : '已收藏到「' + playlist.title + '」')
      setPlaylistRevision(previous => ({ id: playlist.id, version: previous.version + 1 }))
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setSaving(false)
    }
  }
  const downloads = useDownloads(!!accountId, openLogin, notify)
  const [dailyResult, setDailyResult] = useState<(DailyRecommendations & { accountId: string }) | null>(null)
  const [dailyAttempt, setDailyAttempt] = useState(0)
  const [dailyDate, setDailyDate] = useState(() => recommendationDate.format())
  const daily = dailyResult && dailyResult.accountId === accountId ? dailyResult : waitingForDaily
  const [accountOpen, setAccountOpen] = useState(false)
  const [sessionError, setSessionError] = useState('')
  const [discovery, setDiscovery] = useState<{ playlists: Playlist[]; error: string; loading: boolean }>({
    playlists: [], error: '', loading: true,
  })
  const [discoverAttempt, setDiscoverAttempt] = useState(0)
  const [sessionAttempt, setSessionAttempt] = useState(0)
  const searchInput = useRef<HTMLInputElement>(null)
  const main = useRef<HTMLElement>(null)
  const closeAccount = useCallback(() => setAccountOpen(false), [])
  const changeLyrics = useCallback((open: boolean, onChange?: () => void) => {
    requestedLyrics.current = open
    const update = () => {
      if (requestedLyrics.current !== open) return
      // 视图过渡在 update 结束后截图，歌词层必须在这之前提交到 DOM。
      flushSync(() => setLyricsOpen(open))
      if (open) document.getElementById('lyrics-collapse')?.focus({ preventScroll: true })
      onChange?.()
    }
    if (!document.startViewTransition) {
      update()
      return
    }
    void document.startViewTransition({ update, types: [open ? 'lyrics-expand' : 'lyrics-collapse'] }).finished.catch(() => {})
  }, [])
  const closeLyrics = useCallback(() => {
    changeLyrics(false, () => document.getElementById('lyrics-toggle')?.focus())
  }, [changeLyrics])
  const updateAccount = useCallback((next: Account | null) => { setAccount(next); setSessionError('') }, [])

  useEffect(() => {
    if (!cover) {
      setTheme(null)
      return
    }
    const cached = rememberedThemes.get(cover)
    if (cached) {
      setTheme(cached)
      return
    }
    let current = true
    void window.music.coverTheme(cover).then(
      color => {
        if (color) rememberTheme(cover, color)
        if (current) setTheme(color)
      },
      () => { if (current) setTheme(null) },
    )
    return () => { current = false }
  }, [cover])

  useEffect(() => {
    if (!nextCover || nextCover === cover) return
    const timer = setTimeout(() => {
      void window.music.coverTheme(nextCover).then(color => {
        if (color) rememberTheme(nextCover, color)
      }).catch(() => {})
      for (const size of lyricsOpen ? [128, 640] as const : [128] as const) {
        const src = sizedCoverUrl(nextCover, size)
        if (src) new Image().src = src
      }
    }, 4000)
    return () => clearTimeout(timer)
  }, [cover, lyricsOpen, nextCover])

  useEffect(() => {
    // 网易云日推按北京时间更新，回到窗口或切页时重新检查日期。
    const refreshDate = () => setDailyDate(recommendationDate.format())
    refreshDate()
    window.addEventListener('focus', refreshDate)
    return () => window.removeEventListener('focus', refreshDate)
  }, [route.kind])

  useEffect(() => {
    if (!accountId) {
      setDailyResult(null)
      return
    }
    let current = true
    setDailyResult({ accountId, ...waitingForDaily })
    void window.music.dailyRecommendations().then(
      tracks => { if (current) setDailyResult({ accountId, tracks, loading: false, error: '' }) },
      reason => {
        if (current) setDailyResult({ accountId, tracks: [], loading: false, error: errorText(reason) })
      },
    )
    return () => { current = false }
  }, [accountId, dailyAttempt, dailyDate])

  useEffect(() => {
    let current = true
    setDiscovery({ playlists: [], error: '', loading: true })
    void window.music.discover().then(
      playlists => { if (current) setDiscovery({ playlists, error: '', loading: false }) },
      reason => { if (current) setDiscovery({ playlists: [], error: errorText(reason), loading: false }) },
    )
    return () => { current = false }
  }, [discoverAttempt, accountId])

  useEffect(() => {
    let current = true
    let retryTimer: ReturnType<typeof setTimeout> | undefined
    setSessionError('')
    void window.music.session().then(
      next => { if (current && next) setAccount(next) },
      reason => {
        if (!current) return
        setSessionError(errorText(reason))
        if (sessionAttempt < 2) {
          retryTimer = setTimeout(() => setSessionAttempt(attempt => attempt + 1), 2500)
        }
      },
    )
    return () => {
      current = false
      clearTimeout(retryTimer)
    }
  }, [sessionAttempt])

  useLayoutEffect(() => {
    main.current?.scrollTo({ top: 0 })
    if (route.kind === 'search') setKeyword(route.query)
  }, [route])

  useEffect(() => {
    function onKey(event: KeyboardEvent) {
      if (accountOpen) return
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'k') {
        event.preventDefault()
        if (requestedLyrics.current) changeLyrics(false, () => searchInput.current?.focus())
        else searchInput.current?.focus()
      } else if (event.code === 'Space' && event.target instanceof HTMLElement
        && !event.target.closest('input, textarea, button, a, select, [contenteditable]')) {
        event.preventDefault()
        player.toggle()
      } else if (event.key === 'Escape' && lyricsOpen && !document.querySelector(':popover-open')) {
        closeLyrics()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [accountOpen, changeLyrics, closeLyrics, lyricsOpen, player.toggle])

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
      (route.kind === 'home' || route.kind === 'daily' || route.kind === 'downloads' || route.kind === 'recent')
      || (route.kind === 'search' && next.kind === 'search' && route.query === next.query)
      || (route.kind === 'playlist' && next.kind === 'playlist' && route.id === next.id)
      || (route.kind === 'artist' && next.kind === 'artist' && route.id === next.id)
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

  const open = (playlist: Playlist) => go({ kind: 'playlist', id: playlist.id, summary: playlist })
  function openArtist(artist: ArtistCredit) {
    if (!artist.id) return
    const next: Route = { kind: 'artist', id: artist.id, name: artist.name }
    if (requestedLyrics.current) changeLyrics(false, () => go(next, { animate: false }))
    else go(next)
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
  function openLogin() { setAccountOpen(true) }
  const shortcuts = <>
    <button className={route.kind === 'recent' ? 'active' : ''}
      aria-current={route.kind === 'recent' ? 'page' : undefined} onClick={() => go({ kind: 'recent' }, { fromHome: true })}>
      <History size={19} aria-hidden="true" /><span>最近播放</span>
    </button>
    <button className={route.kind === 'downloads' ? 'active' : ''}
      aria-current={route.kind === 'downloads' ? 'page' : undefined} onClick={() => go({ kind: 'downloads' })}>
      <Download size={19} aria-hidden="true" /><span>下载</span>
    </button>
  </>

  const themeStyle = theme ? { '--theme-tone': theme, '--theme-seed': theme } as CSSProperties : undefined
  const sidebarLabel = sidebarCollapsed ? '展开侧栏' : '收起侧栏'
  const viewClass = 'application' + (lyricsOpen ? ' lyrics-open' : '') + (sidebarCollapsed ? ' sidebar-collapsed' : '')
  return <div className={viewClass} style={themeStyle}>
    <WindowTitleBar account={account} openAccount={openLogin}>
      <div className="navigation-tools">
        <button className="icon-button sidebar-toggle" title={sidebarLabel} aria-label={sidebarLabel}
          aria-expanded={!sidebarCollapsed} aria-controls="app-sidebar" onClick={() => setSidebarCollapsed(value => !value)}>
          {sidebarCollapsed ? <PanelLeftOpen size={19} /> : <PanelLeftClose size={19} />}
        </button>
        <div className="history-controls">
          <button className="icon-button" title="后退" aria-label="后退" disabled={navigation.index === 0}
            onClick={() => moveHistory(-1)}><ChevronLeft size={22} /></button>
          <button className="icon-button" title="前进" aria-label="前进" disabled={navigation.index === navigation.routes.length - 1}
            onClick={() => moveHistory(1)}><ChevronRight size={22} /></button>
        </div>
        <form className="search-bar" role="search" onSubmit={submitSearch}>
          <button type="submit" className="icon-button" aria-label="提交搜索"><Search size={19} /></button>
          <input ref={searchInput} aria-label="搜索歌曲、艺人或歌单" placeholder="搜索歌曲、艺人或歌单"
            maxLength={100} value={keyword} onChange={event => setKeyword(event.currentTarget.value)} />
          {keyword ? <button className="icon-button clear-search" type="button" aria-label="清空搜索" onClick={clearSearch}><X size={16} /></button> : <kbd>Ctrl K</kbd>}
        </form>
      </div>
    </WindowTitleBar>
    <aside id="app-sidebar" className="sidebar" aria-label="主导航" inert={lyricsOpen} hidden={sidebarCollapsed}>
      <button className="brand" onClick={() => go({ kind: 'home' })} aria-label="油条音乐首页">
        <BrandMark /><span>油条音乐</span>
      </button>
      <nav>
        <button aria-label="首页" className={route.kind === 'home' ? 'active' : ''} aria-current={route.kind === 'home' ? 'page' : undefined}
          onClick={() => go({ kind: 'home' })}><House size={20} /><span>首页</span></button>
      </nav>
      {account ? <SidebarPlaylists key={account.id} activeId={route.kind === 'playlist' ? route.id : undefined}
        open={playlist => go({ kind: 'playlist', id: playlist.id, summary: playlist }, { fromHome: true })}
        shortcut={shortcuts} />
        : <><nav className="sidebar-shortcuts" aria-label="音乐快捷入口">{shortcuts}</nav>
        <section className="sidebar-library" aria-labelledby="sidebar-library-title">
          <h2 id="sidebar-library-title">个人歌单</h2>
          {sessionError ? <div className="sidebar-note" role="alert">
            <p>{sessionError}</p>
            <button className="sidebar-action" onClick={() => setSessionAttempt(attempt => attempt + 1)}>重试</button>
          </div> : <button className="sidebar-action" onClick={openLogin}>登录查看歌单</button>}
        </section></>}
    </aside>

    <div className="workspace" inert={lyricsOpen}>
      <div className="workspace-body">
        <main ref={main} className="main-content">
          <div className="page-view" data-route={route.kind} key={route.kind === 'playlist' ? 'playlist-' + route.id : navigation.index}>
            {route.kind === 'home' && <Home {...discovery} open={open} retry={() => setDiscoverAttempt(attempt => attempt + 1)}
              daily={daily} signedIn={!!account} openDaily={() => go({ kind: 'daily' })} openLogin={openLogin} />}
            {route.kind === 'daily' && <DailyPage daily={daily} signedIn={!!account} player={player} openLogin={openLogin}
              back={() => moveHistory(-1)} retry={() => setDailyAttempt(attempt => attempt + 1)} />}
            {route.kind === 'search' && <SearchPage query={route.query} kind={route.type} setKind={setSearchKind}
              player={player} open={open} openArtist={openArtist} />}
            {route.kind === 'playlist' && <PlaylistPage key={route.summary?.group === 'liked' ? likes.revision
              : route.id === playlistRevision.id ? playlistRevision.version : undefined}
              route={route} player={player} back={() => moveHistory(-1)} />}
            {route.kind === 'artist' && <ArtistPage route={route} player={player} back={() => moveHistory(-1)} />}
            {route.kind === 'recent' && <RecentPage player={player} />}
            {route.kind === 'downloads' && <DownloadsPage downloads={downloads} notify={notify} />}
          </div>
        </main>
      </div>
    </div>
    {lyricsOpen && <>
      <div className="lyrics-backdrop" aria-hidden="true"><Cover url={cover} size={640} eager /></div>
      <LyricsView player={player} close={closeLyrics} openArtist={openArtist} />
    </>}
    <PlayerBar player={player} lyricsOpen={lyricsOpen} toggleLyrics={() => changeLyrics(!requestedLyrics.current)} openArtist={openArtist}
      songActions={<>
        <LikeSongButton track={player.selected} likes={likes} />
        {player.selected && <SaveSongButton key={accountId} track={player.selected} signedIn={!!accountId}
          openLogin={openLogin} saving={saving} save={saveSong} />}
        <DownloadSongButton track={player.selected} quality={player.quality} downloads={downloads} />
      </>} />
    <div className="song-notice" role="status" hidden={!notice}>{notice}</div>
    {accountOpen && <AccountDialog account={account} close={closeAccount} onAccount={updateAccount} />}
  </div>
}

function SaveSongButton({ track, signedIn, openLogin, saving, save }: {
  track: Track
  signedIn: boolean
  openLogin: () => void
  saving: boolean
  save: (playlist: Playlist, track: Track) => void
}) {
  // 打开时固定要收藏的歌曲，选歌单途中自动切歌也不改变收藏目标。
  const [target, setTarget] = useState<Track>()
  return <>
    <button className="icon-button" title="收藏到歌单" aria-label="收藏到歌单" disabled={saving}
      popoverTarget={signedIn ? 'save-playlist' : undefined} onClick={signedIn ? undefined : openLogin}>
      {saving ? <LoaderCircle size={17} className="spin" /> : <ListPlus size={18} />}
    </button>
    {signedIn && <section id="save-playlist" className="queue-popover" popover="auto" role="dialog" aria-label="收藏到歌单"
      onBeforeToggle={event => { if (event.newState === 'open') setTarget(track) }}
      onToggle={event => { if (!event.currentTarget.matches(':popover-open')) setTarget(undefined) }}>
      <header className="queue-header">
        <h2>收藏到歌单</h2><span title={target?.title}>{target?.title}</span>
        <button className="icon-button" aria-label="关闭歌单选择" popoverTarget="save-playlist" popoverTargetAction="hide">
          <X size={18} />
        </button>
      </header>
      {target && <PlaylistChoices choose={playlist => save(playlist, target)} />}
    </section>}
  </>
}

createRoot(document.getElementById('root')!).render(<App />)
