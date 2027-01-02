import { useEffect, useState } from 'react'
import { ArrowLeft, CalendarDays, ChevronRight, Disc3, HeartPulse, LoaderCircle, Play, Radio } from 'lucide-react'
import type { Playlist, Track } from '../../shared/music'
import { Cover, PlaylistGrid, StatusView, TrackList } from './components'
import type { HeartbeatControl, PersonalFmControl } from './library'
import type { Player } from './player'
import { errorText } from './view-helpers'
import type { Route } from './navigation'

interface DailyRecommendations {
  tracks: Track[]
  loading: boolean
  error: string
}

const waitingForDaily: DailyRecommendations = { tracks: [], loading: true, error: '' }
const recommendationDate = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai' })

export function useRecommendations(accountId: string | undefined, page: Route['kind']) {
  const [dailyResult, setDailyResult] = useState<(DailyRecommendations & { accountId: string }) | null>(null)
  const [dailyAttempt, setDailyAttempt] = useState(0)
  const [dailyDate, setDailyDate] = useState(() => recommendationDate.format())
  const daily = dailyResult && dailyResult.accountId === accountId ? dailyResult : waitingForDaily
  const [discovery, setDiscovery] = useState<{ playlists: Playlist[]; error: string; loading: boolean }>({
    playlists: [], error: '', loading: true,
  })
  const [discoverAttempt, setDiscoverAttempt] = useState(0)

  useEffect(() => {
    void page
    // 网易云日推按北京时间更新，回到窗口或切页时重新检查日期。
    const refreshDate = () => setDailyDate(recommendationDate.format())
    refreshDate()
    window.addEventListener('focus', refreshDate)
    return () => window.removeEventListener('focus', refreshDate)
  }, [page])

  useEffect(() => {
    void dailyAttempt
    void dailyDate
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
    void discoverAttempt
    void accountId
    let current = true
    setDiscovery({ playlists: [], error: '', loading: true })
    void window.music.discover().then(
      playlists => { if (current) setDiscovery({ playlists, error: '', loading: false }) },
      reason => { if (current) setDiscovery({ playlists: [], error: errorText(reason), loading: false }) },
    )
    return () => { current = false }
  }, [discoverAttempt, accountId])

  return {
    daily, discovery,
    retryDaily: () => setDailyAttempt(attempt => attempt + 1),
    retryDiscovery: () => setDiscoverAttempt(attempt => attempt + 1),
  }
}

export function Home({ open, playlists, loading, error, retry, daily, signedIn, openDaily, openLogin, heartbeat, fm }: {
  open: (playlist: Playlist) => void
  playlists: Playlist[]
  loading: boolean
  error: string
  retry: () => void
  daily: DailyRecommendations
  signedIn: boolean
  openDaily: () => void
  openLogin: () => void
  heartbeat: HeartbeatControl
  fm: PersonalFmControl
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
        <div className="hero-actions">
          <button className="button primary" onClick={signedIn ? openDaily : openLogin}>
            {signedIn ? '查看每日推荐' : '登录查看'} <ChevronRight size={17} />
          </button>
          {signedIn && <button type="button"
            className={'button secondary hero-heartbeat' + (heartbeat.active ? ' is-active' : '')}
            aria-pressed={heartbeat.active} disabled={heartbeat.loading} onClick={heartbeat.toggle}>
            {heartbeat.loading ? <LoaderCircle size={16} className="spin" /> : <HeartPulse size={17} />}
            {heartbeat.loading ? '正在开启' : heartbeat.active ? '心动模式中' : '心动模式'}
          </button>}
          <button type="button"
            className={'button secondary hero-heartbeat' + (fm.active ? ' is-active' : '')}
            aria-pressed={fm.active} disabled={fm.loading} onClick={fm.open}>
            {fm.loading ? <LoaderCircle size={16} className="spin" /> : <Radio size={17} />}
            {fm.loading ? '正在开启' : fm.active ? `私人 FM · ${fm.label}` : '私人 FM'}
          </button>
        </div>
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

export function DailyPage({ daily, signedIn, player, retry, back, openLogin }: {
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
            <button className="button primary playlist-play" onClick={() => player.playList(daily.tracks, undefined, [], '每日推荐')}>
              <Play size={17} fill="currentColor" /> 播放全部
            </button>
            <TrackList tracks={daily.tracks} player={player} onPlay={play} />
          </> : <StatusView text="今天暂时没有推荐歌曲" icon={<CalendarDays size={24} />} />}
  </section>
}
