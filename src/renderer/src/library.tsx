import { Download, Heart, HeartHandshake, HeartPulse, History, House, LoaderCircle, Plus, Radio } from 'lucide-react'
import type { Playlist } from '../../shared/music'
import type { Route, useNavigation } from './navigation'
import { BrandMark, Cover, StatusView, TrackList } from './components'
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

export interface HeartbeatControl {
  active: boolean
  loading: boolean
  toggle: () => void
}

export interface PersonalFmControl {
  active: boolean
  loading: boolean
  label: string
  open: () => void
}

export function LibrarySidebar({ route, go, signedIn, openCreate, openLogin, sessionError, retrySession, heartbeat, fm, openSponsor, sponsorEnabled }: {
  route: Route
  go: ReturnType<typeof useNavigation>['go']
  signedIn: boolean
  openCreate: () => void
  openLogin: () => void
  sessionError: string
  retrySession: () => void
  heartbeat: HeartbeatControl
  fm: PersonalFmControl
  openSponsor: () => void
  sponsorEnabled: boolean
}) {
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

  return <>
    <button className="brand" onClick={() => go({ kind: 'home' })} aria-label="油条音乐首页">
      <BrandMark /><span>油条音乐</span>
    </button>
    <nav>
      <button aria-label="首页" className={route.kind === 'home' ? 'active' : ''} aria-current={route.kind === 'home' ? 'page' : undefined}
        onClick={() => go({ kind: 'home' })}><House size={20} /><span>首页</span></button>
      <button aria-label="私人 FM" title={fm.active ? `私人 FM · ${fm.label}` : '点击直接开启私人 FM'}
        className={fm.active ? 'active' : ''} aria-pressed={fm.active} disabled={fm.loading}
        onClick={fm.open}>
        {fm.loading ? <LoaderCircle size={20} className="spin" /> : <Radio size={20} />}
        <span>{fm.loading ? '开启中…' : '私人 FM'}</span>
      </button>
    </nav>
    {signedIn ? <SidebarPlaylists activeId={route.kind === 'playlist' ? route.id : undefined}
      open={playlist => go({ kind: 'playlist', id: playlist.id, summary: playlist }, { fromHome: true })}
      openCreate={openCreate}
      heartbeat={heartbeat}
      shortcut={shortcuts}
      openSponsor={openSponsor}
      sponsorEnabled={sponsorEnabled} />
      : <><nav className="sidebar-shortcuts" aria-label="音乐快捷入口">{shortcuts}{sponsorEnabled && <SponsorButton onClick={openSponsor} />}</nav>
      <section className="sidebar-library" aria-labelledby="sidebar-library-title">
        <h2 id="sidebar-library-title">个人歌单</h2>
        {sessionError ? <div className="sidebar-note" role="alert">
          <p>{sessionError}</p>
          <button className="sidebar-action" onClick={retrySession}>重试</button>
        </div> : <button className="sidebar-action" onClick={openLogin}>登录查看歌单</button>}
      </section></>}
  </>
}

function SponsorButton({ onClick }: { onClick: () => void }) {
  return <button aria-label="求赞助" title="求赞助" onClick={onClick}>
    <HeartHandshake size={19} aria-hidden="true" /><span>求赞助</span>
  </button>
}

function SidebarPlaylists({ activeId, open, openCreate, heartbeat, shortcut, openSponsor, sponsorEnabled }: {
  activeId: string | undefined
  open: (playlist: Playlist) => void
  openCreate: () => void
  heartbeat: HeartbeatControl
  shortcut: React.ReactNode
  openSponsor: () => void
  sponsorEnabled: boolean
}) {
  const { pages, loading, error, hasMore, retry, more } = usePages(window.music.library)
  const items = pages.flatMap(page => page.items)
  const liked = items.find(playlist => playlist.group === 'liked')
  const created = items.filter(playlist => playlist.group === 'created')
  const saved = items.filter(playlist => playlist.group === 'saved')
  const heartbeatLabel = heartbeat.loading ? '正在开启心动模式' : heartbeat.active ? '退出心动模式' : '开启心动模式'

  return <>
    <nav className="sidebar-shortcuts" aria-label="音乐快捷入口">
      {liked && <div className="sidebar-liked-row">
        <button className={liked.id === activeId ? 'active' : ''} aria-current={liked.id === activeId ? 'page' : undefined}
          onClick={() => open(liked)}>
          <Heart size={20} fill="currentColor" aria-hidden="true" />
          <span>我喜欢的音乐</span>
        </button>
        <button type="button"
          className={'icon-button sidebar-heartbeat' + (heartbeat.active ? ' is-active' : '')}
          title={heartbeatLabel} aria-label={heartbeatLabel} aria-pressed={heartbeat.active}
          disabled={heartbeat.loading} onClick={heartbeat.toggle}>
          {heartbeat.loading ? <LoaderCircle size={15} className="spin" /> : <HeartPulse size={16} />}
        </button>
      </div>}
      {shortcut}
      {sponsorEnabled && <SponsorButton onClick={openSponsor} />}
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
