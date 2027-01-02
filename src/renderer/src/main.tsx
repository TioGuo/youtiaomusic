import { useCallback, useEffect, useRef, useState, type CSSProperties } from 'react'
import { flushSync } from 'react-dom'
import { createRoot } from 'react-dom/client'
import { AudioWaveform, ChevronLeft, ChevronRight, MessageCircle, PanelLeftClose, PanelLeftOpen, Search, ThumbsDown, X } from 'lucide-react'
import type { Account, AlbumSummary, ArtistCredit, Playlist, Track, UpdateInfo } from '../../shared/music'
import { CommentsDialog } from './comments-dialog'
import { AccountDialog } from './account-dialog'
import { AlbumNavigationContext, Cover, LyricsView, PlayerBar, WindowTitleBar } from './components'
import { AlbumPage } from './album-page'
import { DownloadSongButton, DownloadsPage, useDownloads } from './downloads'
import { LaunchSplash } from './launch-splash'
import { usePreloadLyrics } from './lyrics'
import { usePlayer } from './player'
import { RecognizeDialog } from './recognize-dialog'
import { SettingsDialog } from './settings-dialog'
import { SponsorDialog } from './sponsor-dialog'
import { SyncDialog } from './sync-dialog'
import { useSync } from './use-sync'
import { useColorScheme } from './theme'
import { LikedSongsContext, LikeSongButton, useLikedSongs, useNotice } from './song-actions'
import { errorText } from './view-helpers'
import { type Route, useNavigation } from './navigation'
import {
  closeNarrowSidebar, createSidebarLayout, NARROW_WINDOW_BREAKPOINT, syncSidebarViewport, toggleSidebarLayout,
} from './responsive-layout'
import { DailyPage, Home, useRecommendations } from './recommendations'
import { ArtistPage, SearchPage } from './search'
import { LibrarySidebar, RecentPage } from './library'
import { CreatePlaylistDialog, SaveSongButton } from './playlist-dialogs'
import { PlaylistPage } from './playlist-page'
import { useCoverTheme } from './cover-theme'
import { useDynamicCover } from './dynamic-cover'
import { readDynamicCover, readSponsorEnabled, saveDynamicCover, saveSponsorEnabled } from './player-prefs'
import './styles.css'

function App() {
  const [account, setAccount] = useState<Account | null>(null)
  const accountId = account?.id
  const localPlayer = usePlayer(accountId)
  const { notice, notify } = useNotice()
  const [commentTrack, setCommentTrack] = useState<Track | null>(null)
  const [accountOpen, setAccountOpen] = useState(false)
  const openLogin = useCallback(() => setAccountOpen(true), [])
  const syncLikeNotifierRef = useRef<((trackId: string, liked: boolean, syncedToCloud: boolean) => void) | null>(null)
  const likes = useLikedSongs(accountId, openLogin, notify, (trackId, liked, syncedToCloud) => {
    syncLikeNotifierRef.current?.(trackId, liked, syncedToCloud)
  })
  const sync = useSync(localPlayer, notify, likes)
  syncLikeNotifierRef.current = sync.notifyLocalLike
  const player = sync.effectivePlayer
  usePreloadLyrics(player.selected?.id, player.upNext?.id)
  const cover = player.selected?.cover
  const nextCover = player.upNext?.cover
  const {
    navigation, route, go, moveHistory, setSearchKind, setPlaylistGroup,
    keyword, setKeyword, searchInput, main, clearSearch, submitSearch,
  } = useNavigation()
  const [lyricsOpen, setLyricsOpen] = useState(false)
  const colorScheme = useColorScheme()
  const theme = useCoverTheme(cover, nextCover, lyricsOpen)
  const [sidebarLayout, setSidebarLayout] = useState(() =>
    createSidebarLayout(typeof window !== 'undefined' && window.innerWidth <= NARROW_WINDOW_BREAKPOINT),
  )
  const sidebarCollapsed = sidebarLayout.collapsed
  const isNarrow = sidebarLayout.narrow
  const requestedLyrics = useRef(false)
  const searchInputRef = useRef(searchInput)
  searchInputRef.current = searchInput
  const [saving, setSaving] = useState(false)
  const [libraryRevision, setLibraryRevision] = useState(0)
  const [createPlaylistOpen, setCreatePlaylistOpen] = useState(false)
  const [recognizeOpen, setRecognizeOpen] = useState(false)
  const [syncOpen, setSyncOpen] = useState(false)
  const [settingsOpen, setSettingsOpen] = useState(false)
  const [sponsorOpen, setSponsorOpen] = useState(false)
  const [sponsorEnabled, setSponsorEnabledState] = useState(readSponsorEnabled)
  const openSponsor = useCallback(() => {
    setSidebarLayout(closeNarrowSidebar)
    setSponsorOpen(true)
  }, [])
  const setSponsorEnabled = useCallback((enabled: boolean) => {
    setSponsorEnabledState(enabled)
    saveSponsorEnabled(enabled)
    if (!enabled) setSponsorOpen(false)
  }, [])
  const [dynamicCover, setDynamicCoverState] = useState(readDynamicCover)
  const dynamicCoverUrl = useDynamicCover(player.selected?.id, dynamicCover, accountId)
  const [updateInfo, setUpdateInfo] = useState<UpdateInfo | null>(null)
  const [checkingUpdate, setCheckingUpdate] = useState(false)
  const [splashVisible, setSplashVisible] = useState(true)
  const closeSplash = useCallback(() => setSplashVisible(false), [])
  const [playlistRevision, setPlaylistRevision] = useState({ id: '', version: 0 })

  const setDynamicCover = useCallback((enabled: boolean) => {
    setDynamicCoverState(enabled)
    saveDynamicCover(enabled)
  }, [])

  const checkForUpdates = useCallback(async (notifyResult = false) => {
    if (checkingUpdate) return null
    setCheckingUpdate(true)
    try {
      const next = await window.music.checkForUpdates()
      setUpdateInfo(next)
      if (notifyResult) notify(next ? `发现新版本 v${next.latestVersion}` : '当前已是最新版本')
      return next
    } catch (reason) {
      if (notifyResult) notify(`检查更新失败：${errorText(reason)}`)
      return null
    } finally {
      setCheckingUpdate(false)
    }
  }, [checkingUpdate, notify])

  useEffect(() => {
    const timer = window.setTimeout(() => { void checkForUpdates() }, 2_500)
    const interval = window.setInterval(() => { void checkForUpdates() }, 6 * 60 * 60 * 1000)
    return () => {
      window.clearTimeout(timer)
      window.clearInterval(interval)
    }
  }, [checkForUpdates])

  function libraryChanged(id: string, nextGroup?: Playlist['group']) {
    setLibraryRevision(value => value + 1)
    setPlaylistRevision(previous => ({ id, version: previous.version + 1 }))
    if (nextGroup !== undefined) setPlaylistGroup(id, nextGroup)
  }

  async function saveSong(playlist: Playlist, track: Track) {
    if (saving) return
    setSaving(true)
    try {
      const { added } = await window.music.addTracksToPlaylist(playlist.id, [track.id])
      notify(added === 0 ? '歌曲已在「' + playlist.title + '」中' : '已收藏到「' + playlist.title + '」')
      libraryChanged(playlist.id)
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setSaving(false)
    }
  }
  const downloads = useDownloads(accountId, openLogin, notify, player.quality)
  const { daily, discovery, retryDaily, retryDiscovery } = useRecommendations(accountId, route.kind)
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
    void sessionAttempt
    let current = true
    setSessionError('')
    void window.music.session().then(
      next => { if (current && next) setAccount(next) },
      reason => { if (current) setSessionError(errorText(reason)) },
    )
    return () => { current = false }
  }, [sessionAttempt])

  useEffect(() => {
    const query = window.matchMedia(`(max-width: ${NARROW_WINDOW_BREAKPOINT}px)`)
    const apply = (narrow: boolean) => setSidebarLayout(current => syncSidebarViewport(current, narrow))
    apply(query.matches)
    const onChange = (event: MediaQueryListEvent) => apply(event.matches)
    query.addEventListener('change', onChange)
    return () => query.removeEventListener('change', onChange)
  }, [])

  useEffect(() => {
    void navigation.index
    setSidebarLayout(closeNarrowSidebar)
  }, [navigation.index])

  useEffect(() => {
    function onKey(event: KeyboardEvent) {
      if (accountOpen || document.querySelector('dialog[open]')) return
      if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'k') {
        event.preventDefault()
        const focusSearch = () => {
          searchInputRef.current.current?.focus()
        }
        if (requestedLyrics.current) changeLyrics(false, focusSearch)
        else focusSearch()
      } else if (event.code === 'Space' && event.target instanceof HTMLElement
        && !event.target.closest('input, textarea, button, a, select, [contenteditable]')) {
        event.preventDefault()
        player.toggle()
      } else if (event.key === 'Escape' && isNarrow && !sidebarCollapsed && !lyricsOpen) {
        setSidebarLayout(closeNarrowSidebar)
      } else if (event.key === 'Escape' && lyricsOpen && !document.querySelector(':popover-open')) {
        closeLyrics()
      }
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [accountOpen, changeLyrics, closeLyrics, isNarrow, lyricsOpen, player.toggle, sidebarCollapsed])

  const open = (playlist: Playlist) => go({ kind: 'playlist', id: playlist.id, summary: playlist })
  function openArtist(artist: ArtistCredit) {
    if (!artist.id) return
    const next: Route = { kind: 'artist', id: artist.id, name: artist.name }
    if (requestedLyrics.current) changeLyrics(false, () => go(next, { animate: false }))
    else go(next)
  }
  function openAlbum(album: AlbumSummary) {
    if (!album.id) return
    const next: Route = { kind: 'album', id: album.id, summary: album }
    if (requestedLyrics.current) changeLyrics(false, () => go(next, { animate: false }))
    else go(next)
  }
  function toggleHeartbeat() {
    if (!account) {
      openLogin()
      return
    }
    if (player.heartbeat) {
      player.exitHeartbeat()
      notify('已退出心动模式')
      return
    }
    if (player.heartbeatLoading) return
    const seedTrackId = player.selected && likes.isLiked(player.selected.id) ? player.selected.id : undefined
    void player.startHeartbeat(seedTrackId).then(started => {
      if (started) notify('已开启心动模式')
    }, reason => {
      notify(errorText(reason))
    })
  }
  const heartbeat = { active: player.heartbeat, loading: player.heartbeatLoading, toggle: toggleHeartbeat }
  function openPersonalFm() {
    setSidebarLayout(closeNarrowSidebar)
    if (player.fmActive) {
      if (player.status !== 'playing' && player.status !== 'loading') player.toggle()
      changeLyrics(true)
      return
    }
    if (player.fmLoading) return
    const channel = player.fmChannel
    void player.startPersonalFm(channel).then(started => {
      if (started) {
        notify(`私人 FM · ${channel.label}`)
        changeLyrics(true)
      }
    }, reason => {
      notify(errorText(reason))
    })
  }
  const fm = { active: player.fmActive, loading: player.fmLoading, label: player.fmChannel.label, open: openPersonalFm }

  const themeStyle = theme ? { '--theme-tone': theme, '--theme-seed': theme } as CSSProperties : undefined
  const sidebarLabel = sidebarCollapsed ? '展开侧栏' : '收起侧栏'
  const viewClass = 'application'
    + (lyricsOpen ? ' lyrics-open' : '')
    + (sidebarCollapsed ? ' sidebar-collapsed' : '')
    + (isNarrow ? ' is-narrow' : '')
  return <AlbumNavigationContext value={openAlbum}><div className={viewClass} style={themeStyle}>
    <WindowTitleBar account={account} openAccount={openLogin}
      openSync={() => setSyncOpen(true)} syncOpen={syncOpen}
      syncActive={(sync.status.role === 'client' && sync.status.connected) || sync.status.peers.length > 0}
      syncPeers={sync.status.peers.length}
      openSettings={() => setSettingsOpen(true)} settingsOpen={settingsOpen}>
      <div className="navigation-tools">
        <button className="icon-button sidebar-toggle" title={sidebarLabel} aria-label={sidebarLabel}
          aria-expanded={!sidebarCollapsed} aria-controls="app-sidebar"
          onClick={() => setSidebarLayout(toggleSidebarLayout)}>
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
        <button type="button" className={'icon-button recognize-toggle' + (recognizeOpen ? ' is-active' : '')}
          title="听歌识曲" aria-label="听歌识曲" onClick={() => setRecognizeOpen(true)}>
          <AudioWaveform size={19} />
        </button>
      </div>
    </WindowTitleBar>
    {isNarrow && !sidebarCollapsed && !lyricsOpen && (
      <div className="sidebar-backdrop" aria-hidden="true" onClick={() => setSidebarLayout(closeNarrowSidebar)} />
    )}
    <aside id="app-sidebar" className="sidebar" aria-label="主导航" inert={lyricsOpen} hidden={sidebarCollapsed}>
      <LibrarySidebar key={accountId + ':' + libraryRevision} route={route} go={go} signedIn={!!account}
        openCreate={() => setCreatePlaylistOpen(true)} openLogin={openLogin} sessionError={sessionError}
        retrySession={() => setSessionAttempt(attempt => attempt + 1)} heartbeat={heartbeat} fm={fm}
        openSponsor={openSponsor} sponsorEnabled={sponsorEnabled} />
    </aside>

    <div className="workspace" inert={lyricsOpen}>
      <div className="workspace-body">
        <LikedSongsContext value={likes}>
        <main ref={main} className="main-content">
          <div className="page-view" data-route={route.kind} key={route.kind === 'playlist' ? 'playlist-' + route.id : navigation.index}>
            {route.kind === 'home' && <Home {...discovery} open={open} retry={retryDiscovery}
              daily={daily} signedIn={!!account} openDaily={() => go({ kind: 'daily' })} openLogin={openLogin}
              heartbeat={heartbeat} fm={fm} />}
            {route.kind === 'daily' && <DailyPage daily={daily} signedIn={!!account} player={player} openLogin={openLogin}
              back={() => moveHistory(-1)} retry={retryDaily} />}
            {route.kind === 'search' && <SearchPage query={route.query} kind={route.type} setKind={setSearchKind}
              player={player} open={open} openArtist={openArtist} />}
            {route.kind === 'playlist' && <PlaylistPage key={route.summary?.group === 'liked' ? likes.revision
              : route.id === playlistRevision.id ? playlistRevision.version : undefined}
              route={route} player={player} signedIn={!!account} openLogin={openLogin}
              downloads={downloads} onLikesChanged={likes.reload} notify={notify}
              onLibraryChanged={libraryChanged}
              onCountSync={() => setLibraryRevision(value => value + 1)}
              onDeleted={deleted => {
                notify('已删除歌单「' + deleted.title + '」')
                setLibraryRevision(value => value + 1)
                go({ kind: 'home' })
              }}
              back={() => moveHistory(-1)} />}
            {route.kind === 'artist' && <ArtistPage route={route} player={player} openAlbum={openAlbum} back={() => moveHistory(-1)} />}
            {route.kind === 'album' && <AlbumPage route={route} player={player} openArtist={openArtist} notify={notify} back={() => moveHistory(-1)} />}
            {route.kind === 'recent' && <RecentPage player={player} />}
            {route.kind === 'downloads' && <DownloadsPage downloads={downloads} notify={notify} />}
          </div>
        </main>
        </LikedSongsContext>
      </div>
    </div>
    {lyricsOpen && <>
      <div className="lyrics-backdrop" aria-hidden="true"><Cover url={cover} videoUrl={dynamicCoverUrl} playing={player.status === 'playing'} size={640} eager animated={dynamicCover && player.status === 'playing'} /></div>
      <LyricsView player={player} close={closeLyrics} openArtist={openArtist} dynamicCover={dynamicCover} dynamicCoverUrl={dynamicCoverUrl} notify={notify} />
    </>}
    <PlayerBar player={player} lyricsOpen={lyricsOpen} toggleLyrics={() => changeLyrics(!requestedLyrics.current)} openArtist={openArtist}
      openDevices={() => setSyncOpen(true)}
      activeDeviceName={sync.status.role === 'client' && sync.status.connected ? (sync.status.hostName || '其他设备') : undefined}
      syncOpen={syncOpen}
      dynamicCover={dynamicCover}
      dynamicCoverUrl={dynamicCoverUrl}
      signedIn={!!account}
      notify={notify}
      songActions={<>
        <span className="song-action-secondary">
          <button className="icon-button" title="歌曲评论" aria-label="歌曲评论" onClick={() => setCommentTrack(player.selected ?? null)}>
            <MessageCircle size={17} />
          </button>
        </span>
        <LikeSongButton track={player.selected} likes={likes} />
        {player.fmActive && player.selected && (
          <button className="icon-button" title="不喜欢并切歌" aria-label="不喜欢并切歌" onClick={() => {
            void player.trashCurrentFmTrack().then(ok => {
              if (ok) notify(accountId ? '已移入不喜欢并切到下一首' : '已跳过当前歌曲')
            }, reason => notify(errorText(reason)))
          }}>
            <ThumbsDown size={17} />
          </button>
        )}
        <span className="song-action-secondary">
          {player.selected && <SaveSongButton key={accountId + ':' + libraryRevision} track={player.selected} signedIn={!!accountId}
            openLogin={openLogin} openCreate={() => setCreatePlaylistOpen(true)} saving={saving} save={saveSong} />}
        </span>
        <span className="song-action-secondary">
          <DownloadSongButton track={player.selected} signedIn={!!accountId} openLogin={openLogin} downloads={downloads} />
        </span>
      </>} />
    <div className="song-notice" role="status" hidden={!notice}>{notice}</div>
    {commentTrack && <CommentsDialog key={commentTrack.id + ':' + accountId} track={commentTrack}
      signedIn={!!accountId} openLogin={openLogin} close={() => setCommentTrack(null)} />}
    {accountOpen && <AccountDialog account={account} close={closeAccount} onAccount={updateAccount} />}
    {createPlaylistOpen && account && <CreatePlaylistDialog close={() => setCreatePlaylistOpen(false)}
      onCreated={created => {
        setCreatePlaylistOpen(false)
        setLibraryRevision(value => value + 1)
        notify('已创建歌单「' + created.title + '」')
        go({ kind: 'playlist', id: created.id, summary: created }, { fromHome: true })
      }} />}
    {recognizeOpen && <RecognizeDialog player={player} notify={notify} close={() => setRecognizeOpen(false)} />}
    {syncOpen && <SyncDialog sync={sync} notify={notify} close={() => setSyncOpen(false)} />}
    {settingsOpen && <SettingsDialog player={localPlayer} downloads={downloads}
      theme={colorScheme.preference} setTheme={colorScheme.setPreference}
      notify={notify} close={() => setSettingsOpen(false)} dynamicCover={dynamicCover} setDynamicCover={setDynamicCover}
      updateInfo={updateInfo} checkingUpdate={checkingUpdate} checkForUpdates={() => void checkForUpdates(true)}
      openUpdate={url => void window.music.openRelease(url).catch(reason => notify(errorText(reason)))}
      sponsorEnabled={sponsorEnabled} setSponsorEnabled={setSponsorEnabled} />}
    {sponsorOpen && <SponsorDialog close={() => setSponsorOpen(false)} />}
    {updateInfo && <div className="update-banner" role="status">
      <span>发现新版本 <strong>v{updateInfo.latestVersion}</strong></span>
      <button type="button" onClick={() => void window.music.openRelease(updateInfo.releaseUrl)}>查看更新</button>
      <button type="button" className="update-dismiss" aria-label="关闭更新提示" onClick={() => setUpdateInfo(null)}>×</button>
    </div>}
    {splashVisible && <LaunchSplash onDone={closeSplash} />}
  </div></AlbumNavigationContext>
}

createRoot(document.getElementById('root')!).render(<App />)
