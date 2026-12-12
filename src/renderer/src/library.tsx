import { Heart, History, Plus } from 'lucide-react'
import type { Playlist } from '../../shared/music'
import { Cover, StatusView, TrackList } from './components'
import type { Player } from './player'
import { usePages, PageEnd } from './pagination'

export function RecentPage({ player }: { player: Player }) {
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

function SidebarPlaylistSection({ items, activeId, open }: {
  items: Playlist[]
  activeId: string | undefined
  open: (playlist: Playlist) => void
}) {
  return <ul className="playlist-links">
    {items.map(playlist => <li key={playlist.id}>
      <button className="playlist-link" title={playlist.title}
        aria-current={playlist.id === activeId ? 'page' : undefined} onClick={() => open(playlist)}>
        <Cover url={playlist.cover} />
        <span>{playlist.title}</span>
      </button>
    </li>)}
  </ul>
}

export function SidebarPlaylists({ activeId, open, openCreate, shortcut }: {
  activeId: string | undefined
  open: (playlist: Playlist) => void
  openCreate: () => void
  shortcut: React.ReactNode
}) {
  const { pages, loading, error, hasMore, retry, more } = usePages(window.music.library)
  const items = pages.flatMap(page => page.items)
  const liked = items.find(playlist => playlist.group === 'liked')
  const created = items.filter(playlist => playlist.group === 'created')
  const saved = items.filter(playlist => playlist.group === 'saved')

  return <>
    <nav className="sidebar-shortcuts" aria-label="音乐快捷入口">
      {liked && <button className={liked.id === activeId ? 'active' : ''} aria-current={liked.id === activeId ? 'page' : undefined}
        onClick={() => open(liked)}><Heart size={20} fill="currentColor" aria-hidden="true" /><span>我喜欢的音乐</span></button>}
      {shortcut}
    </nav>
    <section className="sidebar-library" aria-labelledby="sidebar-library-title">
      <div className="sidebar-heading">
        <h2 id="sidebar-library-title">创建的歌单</h2>
        <button className="icon-button sidebar-add" title="新建歌单" aria-label="新建歌单" onClick={openCreate}>
          <Plus size={15} />
        </button>
      </div>
      <div className="sidebar-playlists">
        <SidebarPlaylistSection items={created} activeId={activeId} open={open} />
        {!loading && !error && !created.length && <p className="sidebar-note">暂无自建歌单</p>}
        {saved.length > 0 && <>
          <h2 className="sidebar-subheading">收藏的歌单</h2>
          <SidebarPlaylistSection items={saved} activeId={activeId} open={open} />
        </>}
        {loading && <p className="sidebar-note" role="status">正在加载歌单</p>}
        {error && <div className="sidebar-note" role="alert">
          <p>{error}</p><button className="sidebar-action" onClick={retry}>重试</button>
        </div>}
        {!loading && !error && hasMore && <PageEnd more={more} />}
      </div>
    </section>
  </>
}
