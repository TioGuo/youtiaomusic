import { useEffect, useState } from 'react'
import { ArrowLeft, Disc3, Play, Plus } from 'lucide-react'
import type { AlbumDetail, ArtistCredit } from '../../shared/music'
import { Cover, StatusView, TrackList } from './components'
import type { Route } from './navigation'
import type { Player } from './player'
import { errorText } from './view-helpers'

function formatPublishDate(timestamp: number): string {
  if (!timestamp || !Number.isFinite(timestamp)) return ''
  const date = new Date(timestamp + 8 * 3600_000)
  const year = date.getUTCFullYear()
  const month = String(date.getUTCMonth() + 1).padStart(2, '0')
  const day = String(date.getUTCDate()).padStart(2, '0')
  return year >= 1900 && year <= 2100 ? `${year}-${month}-${day}` : ''
}

export function AlbumPage({ route, player, openArtist, notify, back }: {
  route: Extract<Route, { kind: 'album' }>
  player: Player
  openArtist: (artist: ArtistCredit) => void
  notify: (message: string) => void
  back: () => void
}) {
  const [detail, setDetail] = useState<AlbumDetail | null>(null)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState('')
  const [attempt, setAttempt] = useState(0)

  useEffect(() => {
    void attempt
    let active = true
    setLoading(true)
    setError('')
    void window.music.album(route.id).then(
      data => {
        if (!active) return
        setDetail(data)
        setLoading(false)
      },
      reason => {
        if (!active) return
        setError(errorText(reason))
        setLoading(false)
      },
    )
    return () => { active = false }
  }, [route.id, attempt])

  const summary = detail?.album ?? route.summary
  const tracks = detail?.tracks ?? []
  const pubDate = formatPublishDate(summary?.publishTime ?? 0)
  const metaParts = [
    pubDate,
    summary?.size ? `${summary.size} 首歌曲` : '',
    summary?.subType || '',
  ].filter(Boolean)

  return <section className="inner-page" aria-labelledby="album-heading">
    <button className="back-link" onClick={back}><ArrowLeft size={16} /> 返回</button>
    <header className="playlist-heading album-heading">
      <Cover url={summary?.cover} size={320} eager />
      <div>
        <span className="context-label"><Disc3 size={16} /> 专辑</span>
        <h1 id="album-heading">{summary?.name || '专辑'}</h1>
        <div className="album-meta-row">
          {summary?.artist && (
            summary.artist.id
              ? <button type="button" className="album-artist-link" onClick={() => openArtist(summary.artist!)}>
                  {summary.artist.name}
                </button>
              : <span>{summary.artist.name}</span>
          )}
          {metaParts.length > 0 && <small>{metaParts.join(' · ')}</small>}
        </div>
        {detail?.description && <p title={detail.description}>{detail.description}</p>}
        {tracks.length > 0 && <div className="playlist-actions">
          <button type="button" className="button primary" onClick={() => player.playList(tracks, undefined, [], summary?.name)}>
            <Play size={16} fill="currentColor" /> 播放专辑
          </button>
          <button type="button" className="button secondary" onClick={() => {
            player.enqueue(tracks)
            notify(`已将 ${tracks.length} 首歌曲加入队列`)
          }}>
            <Plus size={16} /> 全部加入队列
          </button>
        </div>}
      </div>
    </header>

    {loading && !detail ? (
      <StatusView text="正在加载专辑…" loading />
    ) : error && !detail ? (
      <StatusView text={error} retry={() => setAttempt(value => value + 1)} />
    ) : tracks.length > 0 ? (
      <TrackList tracks={tracks} player={player} playlistTitle={summary?.name} />
    ) : (
      <StatusView text="该专辑暂无可播放曲目" icon={<Disc3 size={24} />} />
    )}
  </section>
}
