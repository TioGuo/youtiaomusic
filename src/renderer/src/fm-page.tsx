import { useContext } from 'react'
import { LoaderCircle, Pause, Play, Radio, RefreshCw, SkipForward, ThumbsDown } from 'lucide-react'
import { personalFmChannels, type ArtistCredit, type PersonalFmChannel } from '../../shared/music'
import { ArtistLinks, artistNames, Cover, ExplicitBadge } from './components'
import type { Player } from './player'
import { LikedSongsContext, LikeSongButton } from './song-actions'
import { errorText } from './view-helpers'

export function PersonalFmPage({ player, signedIn, openArtist, notify }: {
  player: Player
  signedIn: boolean
  openArtist: (artist: ArtistCredit) => void
  notify: (message: string) => void
}) {
  const likes = useContext(LikedSongsContext)
  const activeChannel = player.fmChannel
  const current = player.fmActive ? player.selected : undefined
  const playing = player.fmActive && (player.status === 'playing' || player.status === 'loading')

  function selectChannel(channel: PersonalFmChannel) {
    if (player.fmLoading) return
    void player.switchPersonalFmChannel(channel).then(started => {
      if (started) notify(`私人 FM 已切换至「${channel.label}」`)
    }, reason => {
      notify(errorText(reason))
    })
  }

  function startOrToggle() {
    if (!player.fmActive) {
      void player.startPersonalFm(activeChannel).then(started => {
        if (started) notify(`已开启私人 FM · ${activeChannel.label}`)
      }, reason => {
        notify(errorText(reason))
      })
      return
    }
    player.toggle()
  }

  function trashCurrent() {
    if (!player.fmActive || !current) return
    void player.trashCurrentFmTrack().then(ok => {
      if (ok) notify(signedIn ? '已移入不喜欢并切到下一首' : '已跳过当前歌曲')
    }, reason => {
      notify(errorText(reason))
    })
  }

  const upcomingTracks = player.fmActive
    ? player.upcoming.slice(0, 6).map(idx => ({ index: idx, track: player.queue.entries[idx]?.track }))
      .filter((item): item is { index: number; track: NonNullable<typeof item.track> } => Boolean(item.track))
    : []

  return <section className="inner-page fm-page" aria-labelledby="fm-heading">
    <header className="page-heading fm-header">
      <div className="fm-header-copy">
        <span className="hero-kicker"><Radio size={15} /> 网易云私人漫游</span>
        <h1 id="fm-heading">私人 FM</h1>
        <p>{activeChannel.description}{!signedIn ? ' · 登录后可同步个人口味与不喜欢反馈' : ''}</p>
      </div>
      <button type="button" className="button secondary small" disabled={player.fmLoading}
        onClick={() => selectChannel(activeChannel)}>
        <RefreshCw size={14} className={player.fmLoading ? 'spin' : undefined} /> 换一批
      </button>
    </header>

    <div className="fm-scenes" role="group" aria-label="私人 FM 模式与场景">
      {personalFmChannels.map(channel => {
        const selected = channel.id === activeChannel.id
        return <button
          key={channel.id}
          type="button"
          className={'fm-scene-chip' + (selected ? ' is-selected' : '')}
          aria-pressed={selected}
          disabled={player.fmLoading}
          onClick={() => selectChannel(channel)}
        >
          <strong>{channel.label}</strong>
          <span>{channel.description}</span>
        </button>
      })}
    </div>

    <div className="fm-stage">
      <div className="fm-cover-wrap">
        <Cover url={current?.cover} size={320} eager />
      </div>
      <div className="fm-stage-info">
        <span className="fm-mode-badge"><Radio size={13} /> {player.fmActive ? `正在漫游 · ${activeChannel.label}` : `准备就绪 · ${activeChannel.label}`}</span>
        {current ? <>
          <h2 className="fm-track-title">
            <span title={current.title}>{current.title}</span>
            {current.explicit === true && <ExplicitBadge />}
          </h2>
          <p className="fm-track-artist">
            <ArtistLinks track={current} openArtist={openArtist} />
            {current.album ? ` · ${current.album}` : ''}
          </p>
        </> : <>
          <h2 className="fm-track-title">开启你的私人漫游</h2>
          <p className="fm-track-artist">点击下方播放或直接选择上方场景，持续为你推荐契合当下氛围的歌曲。</p>
        </>}

        <div className="fm-actions">
          <button type="button" className="button primary" disabled={player.fmLoading} onClick={startOrToggle}>
            {player.fmLoading ? <LoaderCircle size={17} className="spin" />
              : playing ? <Pause size={17} fill="currentColor" /> : <Play size={17} fill="currentColor" />}
            {player.fmLoading ? '正在加载' : playing ? '暂停播放' : player.fmActive ? '继续播放' : '开始私人 FM'}
          </button>
          {current && likes && <LikeSongButton track={current} likes={likes} />}
          {current && <button type="button" className="icon-button fm-action-btn" title="不喜欢并切歌" aria-label="不喜欢并切歌"
            onClick={trashCurrent}>
            <ThumbsDown size={18} />
          </button>}
          {current && <button type="button" className="icon-button fm-action-btn" title="下一首" aria-label="下一首"
            onClick={player.next}>
            <SkipForward size={18} fill="currentColor" />
          </button>}
        </div>
      </div>
    </div>

    {upcomingTracks.length > 0 && <section className="fm-upcoming" aria-label="即将播放">
      <h3>接下来播放</h3>
      <ul className="fm-upcoming-list">
        {upcomingTracks.map(item => (
          <li key={item.index + '-' + item.track.id}>
            <button type="button" className="fm-upcoming-row" onClick={() => player.select(item.index)}>
              <Cover url={item.track.cover} />
              <span className="fm-upcoming-copy">
                <span className="track-title-row">
                  <strong>{item.track.title}</strong>
                  {item.track.explicit === true && <ExplicitBadge />}
                </span>
                <small>{artistNames(item.track)}</small>
              </span>
            </button>
          </li>
        ))}
      </ul>
    </section>}
  </section>
}
