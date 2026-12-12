import { useCallback, useEffect, useRef, useState, type CSSProperties } from 'react'
import { flushSync } from 'react-dom'
import { createRoot } from 'react-dom/client'
import { ChevronLeft, ChevronRight, Download, History, House, PanelLeftClose, PanelLeftOpen, Search, X } from 'lucide-react'
import type { Account, ArtistCredit, Playlist, Track } from '../../shared/music'
import { AccountDialog } from './account-dialog'
import { BrandMark, Cover, LyricsView, PlayerBar, WindowTitleBar } from './components'
import { DownloadSongButton, DownloadsPage, useDownloads } from './downloads'
import { usePreloadLyrics } from './lyrics'
import { usePlayer } from './player'
import { LikeSongButton, useLikedSongs, useNotice } from './song-actions'
import { errorText } from './view-helpers'
import { type Route, useNavigation } from './navigation'
import { DailyPage, Home, useRecommendations } from './recommendations'
import { ArtistPage, SearchPage } from './search'
import { RecentPage, SidebarPlaylists } from './library'
import { CreatePlaylistDialog, SaveSongButton } from './playlist-dialogs'
import { PlaylistPage } from './playlist-page'
import { useCoverTheme } from './cover-theme'
import './styles.css'

function App() {
  const [account, setAccount] = useState<Account | null>(null)
  const accountId = account?.id
  const player = usePlayer(accountId)
  usePreloadLyrics(player.selected?.id, player.upNext?.id)
  const cover = player.selected?.cover
  const nextCover = player.upNext?.cover
  const {
    navigation, route, go, moveHistory, setSearchKind, setPlaylistGroup,
    keyword, setKeyword, searchInput, main, clearSearch, submitSearch,
  } = useNavigation()
  const [lyricsOpen, setLyricsOpen] = useState(false)
  const theme = useCoverTheme(cover, nextCover, lyricsOpen)
  const [sidebarCollapsed, setSidebarCollapsed] = useState(false)
  const requestedLyrics = useRef(false)
  const { notice, notify } = useNotice()
  const likes = useLikedSongs(accountId, openLogin, notify)
  const [saving, setSaving] = useState(false)
  const [libraryRevision, setLibraryRevision] = useState(0)
  const [createPlaylistOpen, setCreatePlaylistOpen] = useState(false)
  const [playlistRevision, setPlaylistRevision] = useState({ id: '', version: 0 })
  async function saveSong(playlist: Playlist, track: Track) {
    if (saving) return
    setSaving(true)
    try {
      const { added } = await window.music.addTracksToPlaylist(playlist.id, [track.id])
      notify(added === 0 ? '歌曲已在「' + playlist.title + '」中' : '已收藏到「' + playlist.title + '」')
      setPlaylistRevision(previous => ({ id: playlist.id, version: previous.version + 1 }))
      setLibraryRevision(value => value + 1)
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setSaving(false)
    }
  }
  const downloads = useDownloads(accountId, openLogin, notify)
  const { daily, discovery, retryDaily, retryDiscovery } = useRecommendations(accountId, route.kind)
  const [accountOpen, setAccountOpen] = useState(false)
  const [sessionError, setSessionError] = useState('')
  const [sessionAttempt, setSessionAttempt] = useState(0)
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
    let current = true
    setSessionError('')
    void window.music.session().then(
      next => { if (current && next) setAccount(next) },
      reason => { if (current) setSessionError(errorText(reason)) },
    )
    return () => { current = false }
  }, [sessionAttempt])

  useEffect(() => {
    function onKey(event: KeyboardEvent) {
      if (accountOpen || document.querySelector('dialog[open]')) return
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

  const open = (playlist: Playlist) => go({ kind: 'playlist', id: playlist.id, summary: playlist })
  function openArtist(artist: ArtistCredit) {
    if (!artist.id) return
    const next: Route = { kind: 'artist', id: artist.id, name: artist.name }
    if (requestedLyrics.current) changeLyrics(false, () => go(next, { animate: false }))
    else go(next)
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
      {account ? <SidebarPlaylists key={account.id + ':' + libraryRevision} activeId={route.kind === 'playlist' ? route.id : undefined}
        open={playlist => go({ kind: 'playlist', id: playlist.id, summary: playlist }, { fromHome: true })}
        openCreate={() => setCreatePlaylistOpen(true)}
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
            {route.kind === 'home' && <Home {...discovery} open={open} retry={retryDiscovery}
              daily={daily} signedIn={!!account} openDaily={() => go({ kind: 'daily' })} openLogin={openLogin} />}
            {route.kind === 'daily' && <DailyPage daily={daily} signedIn={!!account} player={player} openLogin={openLogin}
              back={() => moveHistory(-1)} retry={retryDaily} />}
            {route.kind === 'search' && <SearchPage query={route.query} kind={route.type} setKind={setSearchKind}
              player={player} open={open} openArtist={openArtist} />}
            {route.kind === 'playlist' && <PlaylistPage key={route.summary?.group === 'liked' ? likes.revision
              : route.id === playlistRevision.id ? playlistRevision.version : undefined}
              route={route} player={player} signedIn={!!account} openLogin={openLogin}
              downloads={downloads} onLikesChanged={likes.reload} notify={notify}
              onLibraryChanged={(playlistId, nextGroup) => {
                setLibraryRevision(value => value + 1)
                setPlaylistRevision(previous => ({ id: playlistId, version: previous.version + 1 }))
                if (nextGroup !== undefined) {
                  setPlaylistGroup(playlistId, nextGroup)
                }
              }}
              onDeleted={deleted => {
                notify('已删除歌单「' + deleted.title + '」')
                setLibraryRevision(value => value + 1)
                go({ kind: 'home' })
              }}
              back={() => moveHistory(-1)} />}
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
        {player.selected && <SaveSongButton key={accountId + ':' + libraryRevision} track={player.selected} signedIn={!!accountId}
          openLogin={openLogin} openCreate={() => setCreatePlaylistOpen(true)} saving={saving} save={saveSong} />}
        <DownloadSongButton track={player.selected} quality={player.quality} downloads={downloads} />
      </>} />
    <div className="song-notice" role="status" hidden={!notice}>{notice}</div>
    {accountOpen && <AccountDialog account={account} close={closeAccount} onAccount={updateAccount} />}
    {createPlaylistOpen && account && <CreatePlaylistDialog close={() => setCreatePlaylistOpen(false)}
      onCreated={created => {
        setCreatePlaylistOpen(false)
        setLibraryRevision(value => value + 1)
        notify('已创建歌单「' + created.title + '」')
        go({ kind: 'playlist', id: created.id, summary: created }, { fromHome: true })
      }} />}
  </div>
}

createRoot(document.getElementById('root')!).render(<App />)
