import { useCallback } from 'react'
import { ArrowLeft, Search, UserRound } from 'lucide-react'
import type { ArtistCredit, Playlist, SearchKind } from '../../shared/music'
import { Cover, PlaylistGrid, StatusView, TrackList } from './components'
import type { Player } from './player'
import { usePages, PageFooter } from './pagination'
import type { Route } from './navigation'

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

export function ArtistPage({ route, player, back }: {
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
