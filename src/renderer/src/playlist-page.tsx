import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { ArrowLeft, Check, Download, Heart, ListChecks, ListMusic, ListPlus, LoaderCircle, Play, Plus, Trash2 } from 'lucide-react'
import { PAGE_SIZE, type AudioQuality, type Playlist } from '../../shared/music'
import { Cover, StatusView, TrackList } from './components'
import { DownloadQualityDialog, type useDownloads } from './downloads'
import { resolveSelection } from './playlist-selection'
import type { Player } from './player'
import { startTrackIndex } from './player-logic'
import { errorText } from './view-helpers'
import { usePages, PageFooter } from './pagination'
import type { Route } from './navigation'
import { BatchSaveDialog, ConfirmDialog, CreatePlaylistDialog } from './playlist-dialogs'
import { usePlaylistSelection } from './use-playlist-selection'

export function PlaylistPage({ route, player, signedIn, openLogin, downloads, onLikesChanged, notify, onLibraryChanged, onCountSync, onDeleted, back }: {
  route: Extract<Route, { kind: 'playlist' }>
  player: Player
  signedIn: boolean
  openLogin: () => void
  downloads: ReturnType<typeof useDownloads>
  onLikesChanged: () => void
  notify: (message: string) => void
  onLibraryChanged: (playlistId: string, nextGroup?: Playlist['group']) => void
  onCountSync?: () => void
  onDeleted: (playlist: Playlist) => void
  back: () => void
}) {
  const fetch = useCallback((offset: number) => window.music.playlist(route.id, offset), [route.id])
  const state = usePages(fetch)
  const loadedPlaylist = state.pages[0]?.playlist
  const playlist = loadedPlaylist ?? route.summary
  const syncedCountFor = useRef('')
  useEffect(() => {
    if (!onCountSync || !loadedPlaylist || loadedPlaylist.trackCount == null || route.summary?.trackCount == null) return
    if (loadedPlaylist.trackCount !== route.summary.trackCount && syncedCountFor.current !== loadedPlaylist.id) {
      syncedCountFor.current = loadedPlaylist.id
      onCountSync()
    }
  }, [loadedPlaylist, onCountSync, route.summary?.trackCount])
  const tracks = useMemo(() => state.pages.flatMap(page => page.items), [state.pages])
  const [busyAction, setBusyAction] = useState<'play' | 'subscribe' | 'delete' | 'batch-save' | 'batch-remove' | 'resolve' | null>(null)
  const [dialog, setDialog] = useState<'create' | 'save' | 'download' | 'remove' | 'delete' | null>(null)
  const closeDialog = () => setDialog(null)

  const remainingIds = state.pages[0]?.trackIds.slice(state.pages.length * PAGE_SIZE) ?? []
  const playlistName = playlist?.group === 'liked' ? '我喜欢的音乐' : playlist?.title
  const play = (index: number) => player.playList(tracks, index, remainingIds, playlistName)

  async function playAll() {
    if (!tracks.length || busyAction) return
    if (player.mode !== 'shuffle' || !remainingIds.length) {
      player.playList(tracks, undefined, remainingIds, playlistName)
      return
    }
    const allIds = [...tracks.map(track => track.id), ...remainingIds]
    const avoidIndex = player.selected ? allIds.indexOf(player.selected.id) : -1
    const pick = startTrackIndex(allIds.length, 'shuffle', Math.random, avoidIndex)
    if (pick < tracks.length) {
      player.playList(tracks, pick, remainingIds, playlistName)
      return
    }
    const offset = pick - tracks.length
    const pickedId = remainingIds[offset]
    setBusyAction('play')
    try {
      const [picked] = await window.music.playlistTracks([pickedId])
      if (!mounted.current) return
      if (picked) {
        const rest = remainingIds.filter((_, index) => index !== offset)
        player.playList([picked, ...tracks], 0, rest, playlistName)
      } else {
        player.playList(tracks, undefined, remainingIds, playlistName)
      }
    } catch {
      if (mounted.current) player.playList(tracks, undefined, remainingIds, playlistName)
    } finally {
      if (mounted.current) setBusyAction(null)
    }
  }
  const canSubscribe = !!playlist && playlist.group !== 'liked' && playlist.group !== 'created'
  const editable = playlist?.group === 'created' || playlist?.group === 'liked'
  const saved = playlist?.group === 'saved'
  const trackIds = state.pages[0]?.trackIds
  const {
    selecting, startSelection, exitSelection, selected, selectedIds, allSelected, toggleTrack, toggleAll,
  } = usePlaylistSelection(tracks, trackIds, !!busyAction)
  const selectionDisabled = !selected.length || busyAction !== null
  const mounted = useRef(true)
  useEffect(() => {
    mounted.current = true
    return () => { mounted.current = false }
  }, [])

  async function processSelection(action: 'enqueue' | 'download', downloadQuality?: AudioQuality) {
    if (!selected.length || busyAction) return
    if (action === 'download' && !signedIn) {
      openLogin()
      return
    }
    setBusyAction('resolve')
    try {
      const songs = await resolveSelection(selected, tracks, window.music.playlistTracks)
      if (!mounted.current) return
      if (!songs.length) {
        notify('暂时无法读取所选歌曲。')
        return
      }
      if (action === 'enqueue') {
        player.enqueue(songs)
        notify('已将 ' + songs.length + ' 首歌曲加入队列')
      } else {
        void downloads.add(songs, downloadQuality ?? downloads.quality)
      }
      exitSelection()
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusyAction(null)
    }
  }

  async function batchSaveTo(target: Playlist) {
    if (!selected.length || busyAction) return
    setBusyAction('batch-save')
    try {
      const result = await window.music.addTracksToPlaylist(target.id, selected)
      exitSelection()
      notify(result.added === 0
        ? '所选歌曲已在「' + target.title + '」中'
        : '已收藏 ' + result.added + ' 首歌曲到「' + target.title + '」')
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      closeDialog()
      onLibraryChanged(target.id)
      setBusyAction(null)
    }
  }

  async function removeSelectedTracks() {
    if (!playlist || !selected.length || busyAction) return
    setBusyAction('batch-remove')
    try {
      const count = await window.music.removeTracksFromPlaylist(playlist.id, selected)
      exitSelection()
      notify('已从歌单移除 ' + count + ' 首歌曲')
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      closeDialog()
      if (playlist.group === 'liked') onLikesChanged()
      onLibraryChanged(playlist.id)
      setBusyAction(null)
    }
  }

  async function toggleSubscribe() {
    if (!playlist || busyAction) return
    if (!signedIn) {
      openLogin()
      return
    }
    const nextSaved = !saved
    setBusyAction('subscribe')
    try {
      await window.music.subscribePlaylist(playlist.id, nextSaved)
      notify(nextSaved ? '已收藏歌单「' + playlist.title + '」' : '已取消收藏「' + playlist.title + '」')
      onLibraryChanged(playlist.id, nextSaved ? 'saved' : null)
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setBusyAction(null)
    }
  }

  async function removePlaylist() {
    if (!playlist || busyAction) return
    setBusyAction('delete')
    try {
      await window.music.deletePlaylist(playlist.id)
      closeDialog()
      onDeleted(playlist)
    } catch (reason) {
      notify(errorText(reason))
      setBusyAction(null)
    }
  }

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
    {playlist && (selecting ? (
      <div className="playlist-toolbar batch-toolbar" role="toolbar" aria-label="歌曲批量管理">
        <button type="button" className="button secondary small" disabled={!!busyAction} onClick={toggleAll}>
          <Check size={15} /> {allSelected ? '取消全选' : state.hasMore && !trackIds?.length ? '全选已加载' : '全选'}
        </button>
        <span className="batch-count" role="status">{busyAction === 'resolve' ? '正在加载歌曲…' : '已选 ' + selected.length + ' 首'}</span>
        <button type="button" className="button secondary small" disabled={selectionDisabled}
          onClick={() => void processSelection('enqueue')}>
          <Plus size={15} /> 加入队列
        </button>
        <button type="button" className="button secondary small" disabled={selectionDisabled}
          onClick={() => signedIn ? setDialog('save') : openLogin()}>
          <ListPlus size={15} /> 收藏到歌单
        </button>
        <button type="button" className="button secondary small" disabled={selectionDisabled}
          onClick={() => signedIn ? setDialog('download') : openLogin()}>
          <Download size={15} /> 下载
        </button>
        {editable && <button type="button" className="button secondary small danger-outline"
          disabled={selectionDisabled} onClick={() => setDialog('remove')}>
          <Trash2 size={14} /> 从歌单移除
        </button>}
        <button type="button" className="button secondary small batch-done" disabled={busyAction !== null} onClick={exitSelection}>
          完成
        </button>
      </div>
    ) : (
      <div className="playlist-toolbar">
        <button className="button primary" disabled={!tracks.length || busyAction !== null} onClick={() => { void playAll() }}>
          {busyAction === 'play' ? <LoaderCircle size={17} className="spin" /> : <Play size={17} fill="currentColor" />} 播放歌单
        </button>
        {canSubscribe && <button className={'button secondary' + (saved ? ' is-saved' : '')}
          disabled={busyAction !== null} onClick={() => { void toggleSubscribe() }}>
          {busyAction === 'subscribe'
            ? <LoaderCircle size={16} className="spin" />
            : <Heart size={16} fill={saved ? 'currentColor' : 'none'} />}
          {saved ? '取消收藏' : '收藏歌单'}
        </button>}
        {tracks.length > 0 && <button className="button secondary" disabled={busyAction !== null}
          onClick={startSelection}>
          <ListChecks size={16} /> 批量管理
        </button>}
        {playlist.group === 'created' && <button className="button secondary danger-outline"
          disabled={busyAction !== null} onClick={() => setDialog('delete')}>
          <Trash2 size={15} /> 删除歌单
        </button>}
      </div>
    ))}
    {tracks.length > 0
      ? <TrackList tracks={tracks} player={player} onPlay={play}
          selection={selecting ? { selected: selectedIds, onToggle: toggleTrack } : undefined} />
      : !state.error && !state.loading && !state.hasMore && <StatusView text="这个歌单里还没有歌曲" icon={<ListMusic size={24} />} />}
    <PageFooter {...state} />
    {dialog === 'save' && <BatchSaveDialog count={selected.length} busy={busyAction === 'batch-save'}
      openCreate={() => setDialog('create')} choose={target => { void batchSaveTo(target) }} close={closeDialog} />}
    {dialog === 'create' && <CreatePlaylistDialog close={closeDialog}
      onCreated={created => {
        setDialog('save')
        void batchSaveTo(created)
      }} />}
    {dialog === 'download' && <DownloadQualityDialog count={selected.length} quality={downloads.quality}
      busy={busyAction === 'resolve'}
      choose={quality => {
        closeDialog()
        void processSelection('download', quality)
      }} close={closeDialog} />}
    {dialog === 'remove' && playlist && <ConfirmDialog title="从歌单移除歌曲"
      description={'确定从「' + (playlist.group === 'liked' ? '我喜欢的音乐' : playlist.title) + '」移除选中的 ' + selected.length + ' 首歌曲吗？'}
      confirmLabel="移除" danger busy={busyAction === 'batch-remove'}
      onConfirm={() => { void removeSelectedTracks() }} onClose={closeDialog} />}
    {dialog === 'delete' && playlist && <ConfirmDialog title="删除歌单"
      description={'确定删除歌单「' + playlist.title + '」吗？删除后无法恢复。'}
      confirmLabel="删除歌单" danger busy={busyAction === 'delete'}
      onConfirm={() => { void removePlaylist() }} onClose={closeDialog} />}
  </section>
}
