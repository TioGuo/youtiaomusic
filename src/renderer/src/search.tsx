import { useCallback, useEffect, useState } from 'react'
import { ArrowLeft, Disc3, Search, UserRound } from 'lucide-react'
import type { AlbumSummary, Artist, ArtistCredit, Playlist, SearchKind } from '../../shared/music'
import { Cover, PlaylistGrid, StatusView, TrackList } from './components'
import type { Player } from './player'
import { usePages, PageFooter } from './pagination'
import type { Route } from './navigation'

function albumYear(timestamp: number): string {
  if (!timestamp || !Number.isFinite(timestamp)) return ''
  const year = new Date(timestamp + 8 * 3600_000).getUTCFullYear()
  return year >= 1900 && year <= 2100 ? String(year) : ''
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

export function SearchPage({ query, kind, setKind, player, open, openArtist }: {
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

type ArtistTab = 'hot' | 'songs' | 'albums'
const artistTabs: Record<ArtistTab, string> = { hot: '热门歌曲', songs: '全部歌曲', albums: '专辑' }

function ArtistTracksPanel({ artistId, order, player, emptyText }: {
  artistId: string
  order: 'hot' | 'time'
  player: Player
  emptyText: string
}) {
  const fetch = useCallback((offset: number) => window.music.artistTracks(artistId, offset, order), [artistId, order])
  const state = usePages(fetch)
  const tracks = state.pages.flatMap(page => page.items)
  if (state.loading && !state.pages.length) return <StatusView text="正在加载歌曲…" loading />
  if (state.error && !state.pages.length) return <StatusView text={state.error} retry={state.retry} />
  return <>
    {tracks.length > 0
      ? <TrackList tracks={tracks} player={player} />
      : !state.error && !state.loading && !state.hasMore && <StatusView text={emptyText} icon={<UserRound size={24} />} />}
    <PageFooter {...state} />
  </>
}

function ArtistAlbumsPanel({ artistId, openAlbum }: {
  artistId: string
  openAlbum: (album: AlbumSummary) => void
}) {
  const fetch = useCallback((offset: number) => window.music.artistAlbums(artistId, offset), [artistId])
  const state = usePages(fetch)
  const albums = state.pages.flatMap(page => page.items)
  if (state.loading && !state.pages.length) return <StatusView text="正在加载专辑…" loading />
  if (state.error && !state.pages.length) return <StatusView text={state.error} retry={state.retry} />
  return <>
    {albums.length > 0 ? <div className="playlist-grid">
      {albums.map(album => {
        const year = albumYear(album.publishTime)
        const subtitle = [year, album.size > 0 ? `${album.size} 首` : '', album.subType].filter(Boolean).join(' · ')
        return <button className="playlist-card" key={album.id} title={album.name} onClick={() => openAlbum(album)}>
          <span className="card-art"><Cover url={album.cover} size={320} /></span>
          <span className="card-title">{album.name}</span>
          {subtitle && <span className="card-meta">{subtitle}</span>}
        </button>
      })}
    </div> : !state.error && !state.loading && !state.hasMore && <StatusView text="这位艺人暂时没有专辑" icon={<Disc3 size={24} />} />}
    <PageFooter {...state} />
  </>
}

export function ArtistPage({ route, player, openAlbum, back }: {
  route: Extract<Route, { kind: 'artist' }>
  player: Player
  openAlbum: (album: AlbumSummary) => void
  back: () => void
}) {
  const [tab, setTab] = useState<ArtistTab>('hot')
  const [artist, setArtist] = useState<Artist | null>(null)

  useEffect(() => {
    let active = true
    setArtist(null)
    setTab('hot')
    void window.music.artist(route.id).then(
      data => { if (active) setArtist(data) },
      () => {},
    )
    return () => { active = false }
  }, [route.id])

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
    <div className="tabs content-tabs" aria-label="艺人作品">
      {(Object.keys(artistTabs) as ArtistTab[]).map(key => (
        <button key={key} className={tab === key ? 'active' : ''} aria-pressed={tab === key}
          onClick={() => setTab(key)}>
          {artistTabs[key]}
        </button>
      ))}
    </div>
    {tab === 'hot' && <ArtistTracksPanel key={route.id + ':hot'} artistId={route.id} order="hot" player={player} emptyText="这位艺人暂时没有热门歌曲" />}
    {tab === 'songs' && <ArtistTracksPanel key={route.id + ':time'} artistId={route.id} order="time" player={player} emptyText="这位艺人暂时没有全部歌曲" />}
    {tab === 'albums' && <ArtistAlbumsPanel key={route.id + ':albums'} artistId={route.id} openAlbum={openAlbum} />}
  </section>
}
