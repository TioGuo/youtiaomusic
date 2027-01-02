import { createContext, useCallback, useContext, useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import {
  AudioLines, CaseSensitive, ChevronDown, ChevronRight, CircleAlert, Copy, Disc3, Languages, ListMusic, LoaderCircle,
  ArrowRight, Check, MicVocal, Minus, MonitorSpeaker, Music2, Pause, Play, Plus, Radio, RefreshCw, Repeat, Repeat1, Settings, Shuffle, SkipBack, SkipForward,
  Square, UserRound, Volume2, VolumeX, X,
} from 'lucide-react'
import { audioQualities, findPersonalFmChannel, personalFmChannels, type Account, type AlbumSummary, type ArtistCredit, type Playlist, type Track } from '../../shared/music'
import { sizedCoverUrl } from '../../shared/cover-color'
import { crossfadeAlpha, loopCrossfadeWindow } from '../../shared/dynamic-cover'
import type { WindowAction } from '../../shared/window'
import { playbackModes } from './player-logic'
import { lyricInterludeRange, useLyricHighlight, useLyrics } from './lyrics'
import type { Player } from './player'
import { clockTime, errorText } from './view-helpers'
import { LikedSongsContext, LikeSongButton } from './song-actions'

export function WindowTitleBar({ account, openAccount, openSync, syncOpen, syncActive, syncPeers, openSettings, settingsOpen, children }: {
  account: Account | null
  openAccount: () => void
  openSync: () => void
  syncOpen: boolean
  syncActive: boolean
  syncPeers: number
  openSettings: () => void
  settingsOpen: boolean
  children: ReactNode
}) {
  const [maximized, setMaximized] = useState(false)
  useEffect(() => {
    let current = true
    let changed = false
    const unsubscribe = window.desktopWindow.onMaximizedChange(value => {
      changed = true
      setMaximized(value)
    })
    void window.desktopWindow.isMaximized().then(value => {
      if (current && !changed) setMaximized(value)
    }).catch(() => {})
    return () => { current = false; unsubscribe() }
  }, [])

  const act = (action: WindowAction) => { void window.desktopWindow.perform(action).catch(() => {}) }
  const maximizeLabel = maximized ? '还原窗口' : '最大化'
  return <header className="titlebar">
    {children}
    <button className={'account-button' + (account ? ' signed-in' : '')}
      title={account ? account.name + (account.isVip ? ' · VIP' : '') : '扫码登录'}
      aria-label={account ? account.name : '扫码登录'}
      onClick={openAccount}>
      {account ? <Cover url={account.avatar} /> : <UserRound size={17} />}
      <span className="account-name">{account ? account.name : '扫码登录'}</span>
      {account?.isVip && <span className="account-vip">VIP</span>}
    </button>
    <button type="button"
      className={'icon-button sync-toggle' + (syncOpen ? ' is-active' : '') + (syncActive ? ' is-live' : '')}
      title={syncActive ? `多端协同中（${syncPeers} 台设备）` : '多端协同播放'}
      aria-label="多端协同播放"
      onClick={openSync}>
      <Radio size={18} />
      {syncActive && <span className="sync-toggle-dot" aria-hidden="true" />}
    </button>
    <button type="button" className={'icon-button settings-toggle' + (settingsOpen ? ' is-active' : '')}
      title="设置" aria-label="设置" onClick={openSettings}>
      <Settings size={18} />
    </button>
    <div className="window-controls" role="group" aria-label="窗口控制">
      <button aria-label="最小化" title="最小化" onClick={() => act('minimize')}><Minus size={17} /></button>
      <button aria-label={maximizeLabel} title={maximizeLabel} onClick={() => act('toggle-maximized')}>
        {maximized ? <Copy size={15} /> : <Square size={14} />}
      </button>
      <button className="window-close" aria-label="关闭窗口" title="关闭窗口" onClick={() => act('close')}><X size={18} /></button>
    </div>
  </header>
}

export function BrandMark() {
  return <span className="brand-mark" aria-hidden="true"><AudioLines size={23} strokeWidth={2.5} /></span>
}

function DynamicCoverStage({ videoUrl, poster, playing, onError }: {
  videoUrl: string
  poster?: string
  playing: boolean
  onError: () => void
}) {
  const deckARef = useRef<HTMLVideoElement | null>(null)
  const deckBRef = useRef<HTMLVideoElement | null>(null)
  const [readyUrl, setReadyUrl] = useState<string>()
  const stateRef = useRef({ active: 0 as 0 | 1, crossfading: false, ready: false })
  const stageVisible = playing && readyUrl === videoUrl

  useEffect(() => {
    const decks = [deckARef.current, deckBRef.current]
    stateRef.current = { active: 0, crossfading: false, ready: false }
    setReadyUrl(undefined)
    for (let i = 0; i < 2; i++) {
      const el = decks[i]
      if (!el) continue
      el.pause()
      el.currentTime = 0
      el.playbackRate = 1
      el.style.zIndex = i === 0 ? '1' : '0'
      el.style.opacity = i === 0 ? '1' : '0'
    }
    const primary = decks[0]
    if (!primary) return
    let cancelled = false
    const markReady = () => {
      if (cancelled || stateRef.current.ready) return
      stateRef.current.ready = true
      setReadyUrl(videoUrl)
    }
    const rvfc = (primary as HTMLVideoElement & {
      requestVideoFrameCallback?: (cb: () => void) => number
      cancelVideoFrameCallback?: (id: number) => void
    })
    let frameHandle: number | null = null
    if (typeof rvfc.requestVideoFrameCallback === 'function') {
      frameHandle = rvfc.requestVideoFrameCallback(() => {
        if (cancelled) return
        frameHandle = rvfc.requestVideoFrameCallback!(() => markReady())
      })
    }
    const onTime = () => {
      if (primary.readyState >= 2 && primary.currentTime > 0.04) markReady()
    }
    primary.addEventListener('timeupdate', onTime)
    return () => {
      cancelled = true
      primary.removeEventListener('timeupdate', onTime)
      if (frameHandle !== null && typeof rvfc.cancelVideoFrameCallback === 'function') {
        rvfc.cancelVideoFrameCallback(frameHandle)
      }
    }
  }, [videoUrl])

  useEffect(() => {
    const decks = [deckARef.current, deckBRef.current]
    if (!videoUrl || !decks[0] || !decks[1]) return
    const state = stateRef.current
    let raf = 0
    const startedAt = performance.now()
    const startRates = [decks[0].playbackRate, decks[1].playbackRate]

    const getDecks = () => {
      const activeIdx = state.active
      const otherIdx = activeIdx === 0 ? 1 : 0
      return { activeIdx, otherIdx, activeEl: decks[activeIdx]!, otherEl: decks[otherIdx]! }
    }

    const completeSwap = () => {
      const { otherIdx, activeEl, otherEl } = getDecks()
      otherEl.style.zIndex = '1'
      otherEl.style.opacity = '1'
      activeEl.style.zIndex = '0'
      activeEl.style.opacity = '0'
      activeEl.pause()
      try { activeEl.currentTime = 0 } catch { /* ignore */ }
      state.active = otherIdx as 0 | 1
      state.crossfading = false
    }

    if (playing) {
      const { activeEl, otherEl } = getDecks()
      if (state.ready) {
        activeEl.playbackRate = 0.65
        if (state.crossfading) otherEl.playbackRate = 0.65
      } else {
        activeEl.playbackRate = 1
      }
      void activeEl.play().catch(() => {})
      if (state.crossfading) void otherEl.play().catch(() => {})

      const tick = (now: number) => {
        const { activeEl: cur, otherEl: next } = getDecks()
        if (state.ready) {
          const ramp = Math.min(1, (now - startedAt) / 360)
          const eased = 1 - (1 - ramp) * (1 - ramp)
          const rate = 0.65 + 0.35 * eased
          cur.playbackRate = rate
          if (state.crossfading) next.playbackRate = rate
        }
        const duration = cur.duration
        const fadeSec = loopCrossfadeWindow(duration)
        if (fadeSec > 0) {
          const remaining = duration - cur.currentTime
          if (remaining <= fadeSec) {
            if (!state.crossfading) {
              state.crossfading = true
              try { next.currentTime = 0 } catch { /* ignore */ }
              next.playbackRate = cur.playbackRate
              next.style.zIndex = '2'
              next.style.opacity = '0'
              void next.play().catch(() => {})
            }
            const alpha = next.readyState >= 2 ? crossfadeAlpha(remaining, fadeSec) : 0
            next.style.opacity = alpha.toFixed(4)
            if ((remaining <= 0.04 || cur.ended) && next.readyState >= 2) {
              completeSwap()
            } else if (cur.ended) {
              try { cur.currentTime = 0 } catch { /* ignore */ }
              void cur.play().catch(() => {})
            }
          }
        } else if (cur.ended) {
          try { cur.currentTime = 0 } catch { /* ignore */ }
          void cur.play().catch(() => {})
        }
        raf = requestAnimationFrame(tick)
      }
      raf = requestAnimationFrame(tick)
      return () => cancelAnimationFrame(raf)
    }

    const fadeOutMs = 580
    const tickPause = (now: number) => {
      const progress = Math.min(1, (now - startedAt) / fadeOutMs)
      const eased = progress * progress * (3 - 2 * progress)
      for (let i = 0; i < 2; i++) {
        const el = decks[i]!
        if (!el.paused) {
          const base = Math.max(0.4, Math.min(1, startRates[i]))
          el.playbackRate = base - (base - 0.38) * eased
        }
      }
      if (progress < 1) {
        raf = requestAnimationFrame(tickPause)
        return
      }
      for (const el of decks) {
        el?.pause()
        if (el) el.playbackRate = 1
      }
    }
    raf = requestAnimationFrame(tickPause)
    return () => cancelAnimationFrame(raf)
  }, [playing, videoUrl])

  return (
    <span className={'cover-video-stage' + (stageVisible ? ' is-visible' : '')}>
      <video ref={deckARef} src={videoUrl} poster={poster} muted playsInline preload="auto" aria-hidden="true" onError={onError} />
      <video ref={deckBRef} src={videoUrl} muted playsInline preload="auto" aria-hidden="true" onError={onError} />
    </span>
  )
}

export function Cover({ url, videoUrl, playing = true, size = 128, className = '', eager = false, animated = false }: {
  url?: string | null
  videoUrl?: string | null
  playing?: boolean
  size?: 128 | 320 | 640
  className?: string
  eager?: boolean
  animated?: boolean
}) {
  const src = sizedCoverUrl(url, size)
  const [failedUrl, setFailedUrl] = useState<string>()
  const [failedVideo, setFailedVideo] = useState<string>()
  const hasVideo = Boolean(videoUrl && failedVideo !== videoUrl)
  const handleVideoError = useCallback(() => {
    if (videoUrl) setFailedVideo(videoUrl)
  }, [videoUrl])

  return (
    <span className={'cover ' + className + (animated && !hasVideo ? ' cover-motion' : '')} aria-hidden="true">
      {src && failedUrl !== src
        ? <img src={src} alt="" loading={eager ? 'eager' : 'lazy'} draggable={false} referrerPolicy="no-referrer" onError={() => setFailedUrl(src)} />
        : !hasVideo && <Disc3 size={24} strokeWidth={1.4} />}
      {hasVideo && videoUrl && (
        <DynamicCoverStage videoUrl={videoUrl} poster={src ?? undefined} playing={playing} onError={handleVideoError} />
      )}
    </span>
  )
}

export function StatusView({ text, retry, loading = false, icon }: {
  text: string
  retry?: () => void
  loading?: boolean
  icon?: ReactNode
}) {
  return (
    <div className="status-view" role={loading ? 'status' : retry ? 'alert' : undefined}>
      <div className="status-icon">{loading ? <LoaderCircle className="spin" size={24} /> : icon ?? <CircleAlert size={24} />}</div>
      <p>{text}</p>
      {retry && <button className="button secondary small" onClick={retry}><RefreshCw size={14} /> 重试</button>}
    </div>
  )
}

export function PlaylistGrid({ playlists, open }: { playlists: Playlist[]; open: (playlist: Playlist) => void }) {
  return <div className="playlist-grid">
    {playlists.map(playlist =>
      <button className="playlist-card" key={playlist.id} onClick={() => open(playlist)}
        aria-label={'打开歌单 ' + playlist.title}>
        <span className="card-art">
          <Cover url={playlist.cover} size={320} />
          <span className="card-play"><ChevronRight size={20} /></span>
        </span>
        <span className="card-title" title={playlist.title}>{playlist.title}</span>
        <span className="card-meta">
          {playlist.trackCount === null ? (playlist.description || '网易云歌单') : playlist.trackCount + ' 首歌曲'}
        </span>
      </button>,
    )}
  </div>
}

export function artistNames(track: Track) {
  return track.artists.map(artist => artist.name).join('、') || '未知艺人'
}

export function ArtistLinks({ track, openArtist }: { track: Track; openArtist: (artist: ArtistCredit) => void }) {
  return <span className="artist-links">{track.artists.length ? track.artists.map((artist, index) =>
    <span key={index}>
      {index > 0 && '、'}
      {artist.id ? <button type="button" title={artist.name} onClick={() => openArtist(artist)}>{artist.name}</button> : artist.name}
    </span>,
  ) : '未知艺人'}</span>
}

export interface TrackSelection {
  selected: Set<string>
  onToggle: (id: string, index: number, shiftKey: boolean) => void
}

export function ExplicitBadge() {
  return <svg className="explicit-badge" viewBox="0 0 16 16" role="img" aria-label="Explicit">
    <title>Explicit / 脏版</title>
    <path
      fill="currentColor"
      fillRule="evenodd"
      d="M3.4 0h9.2A3.4 3.4 0 0 1 16 3.4v9.2a3.4 3.4 0 0 1-3.4 3.4H3.4A3.4 3.4 0 0 1 0 12.6V3.4A3.4 3.4 0 0 1 3.4 0Zm1.7 4v8h5.8v-1.5H6.75V8.75h3.7v-1.5h-3.7V5.5h4.15V4H5.1Z"
    />
  </svg>
}

export const AlbumNavigationContext = createContext<((album: AlbumSummary) => void) | null>(null)

export function TrackList({ tracks, player, onPlay, onForget, selection, playlistTitle }: {
  tracks: Track[]
  player: Player
  onPlay?: (index: number) => void
  onForget?: (id: string) => void
  selection?: TrackSelection
  playlistTitle?: string
}) {
  const likes = useContext(LikedSongsContext)
  const openAlbum = useContext(AlbumNavigationContext)
  const playRow = onPlay ?? ((index: number) => player.playList(tracks, index, [], playlistTitle))
  return (
    <div className="track-table" role="table" aria-label="歌曲列表">
      <div className="track-heading" role="row">
        <span role="columnheader" aria-label={selection ? '选择' : '序号'}>#</span><span role="columnheader">歌曲</span>
        <span role="columnheader" className="album-column">专辑</span>
        <span role="columnheader" aria-label="操作"></span><span role="columnheader">时长</span>
      </div>
      {tracks.map((track, index) => {
        const selected = player.selected?.id === track.id
        const recent = selected && player.status === 'playing'
        const checked = !!selection?.selected.has(track.id)
        const play = () => selected && player.status !== 'error' ? player.toggle() : playRow(index)
        return (
          <div role="row" className={'track-row' + (selected ? ' selected' : '') + (checked ? ' is-checked' : '')}
            key={track.id + ':' + index}>
            <span role="cell" className="track-position">
              {selection ? (
                <button type="button" className="icon-button track-select" role="checkbox" aria-checked={checked}
                  aria-label={'选择 ' + track.title}
                  onClick={event => selection.onToggle(track.id, index, event.shiftKey)}>
                  <span className={'track-checkbox' + (checked ? ' checked' : '')}>
                    {checked && <Check size={12} strokeWidth={3} />}
                  </span>
                </button>
              ) : (
                <button className="icon-button track-play" onClick={play} aria-label={(recent ? '暂停 ' : '播放 ') + track.title}>
                  {!selected && <span className="track-number">{index + 1}</span>}
                  {recent ? <AudioLines size={15} /> : <Play size={14} fill="currentColor" className="track-play-icon" />}
                  {recent && <Pause size={14} fill="currentColor" className="track-hover-pause" />}
                </button>
              )}
            </span>
            <span role="cell" className="track-main-cell">
              <button type="button" className="track-main"
                onClick={event => selection ? selection.onToggle(track.id, index, event.shiftKey) : play()}
                aria-label={(selection ? (checked ? '取消选择歌曲 ' : '选择歌曲 ') : (recent ? '暂停歌曲 ' : '播放歌曲 ')) + track.title}>
                <Cover url={track.cover} />
                <span className="track-info"><span className="track-title-row"><strong>{track.title}</strong>{track.explicit === true && <ExplicitBadge />}</span><small>{artistNames(track)}</small></span>
              </button>
            </span>
            <span role="cell" className="album-column" title={track.album}>
              {track.album && track.albumId && openAlbum ? (
                <button type="button" className="album-link" onClick={() => openAlbum({
                  id: track.albumId!,
                  name: track.album,
                  cover: track.cover,
                  artist: track.artists[0] ?? null,
                  publishTime: 0,
                  size: 0,
                  subType: '',
                })}>
                  {track.album}
                </button>
              ) : (track.album || '—')}
            </span>
            <span role="cell" className="track-actions">
              {!selection && likes && <LikeSongButton track={track} likes={likes} inList />}
              {!selection && <button className="icon-button queue-add" title="添加到队列" aria-label={'添加到队列 ' + track.title}
                onClick={() => player.enqueue(track)}><Plus size={17} /></button>}
              {onForget && <button className="icon-button" title="从最近播放移除" aria-label={'从最近播放移除 ' + track.title}
                onClick={() => onForget(track.id)}><X size={16} /></button>}
            </span>
            <span role="cell" className="track-duration">{clockTime(track.durationMs / 1000)}</span>
          </div>
        )
      })}
    </div>
  )
}

function FilledRange({ label, value, max, disabled, step, onChange }: {
  label: string
  value: number
  max: number
  disabled?: boolean
  step: number
  onChange: (value: number) => void
}) {
  const percentage = max ? Math.max(0, Math.min(100, value / max * 100)) : 0
  return <input type="range" className="range" aria-label={label} min={0} max={max || 1} step={step}
    value={Math.max(0, Math.min(max, value))} disabled={disabled} onChange={event => onChange(Number(event.currentTarget.value))}
    style={{ background: 'linear-gradient(to right, var(--accent) ' + percentage + '%, var(--range) ' + percentage + '%)' }} />
}

function PlayerOptions<Option extends string>({ id, label, options, value, change, children }: {
  id: string
  label: string
  options: Record<Option, string>
  value: Option
  change: (option: Option) => void
  children: ReactNode
}) {
  return <>
    <button className={'icon-button ' + id + '-toggle'} aria-label={label + ' · ' + options[value]}
      title={label + ' · ' + options[value]} popoverTarget={id}>{children}</button>
    <section id={id} className="player-options" popover="auto" aria-label={label} role="group">
      <h2>{label}</h2>
      {(Object.keys(options) as Option[]).map(option => <button key={option} aria-pressed={option === value}
        popoverTarget={id} popoverTargetAction="hide" onClick={() => change(option)}>
        {options[option]}{option === value && <Check size={15} aria-hidden="true" />}
      </button>)}
    </section>
  </>
}

const playbackIcons = { sequential: ArrowRight, loop: Repeat, repeat: Repeat1, shuffle: Shuffle }
const playbackOrder = Object.keys(playbackModes) as (keyof typeof playbackModes)[]

function HeartbeatIcon() {
  return <svg width="21" height="21" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
    <path fillRule="evenodd" d="M12 22C10 20.5 1 14 1 8.5A6 6 0 0 1 12 5.2A6 6 0 0 1 23 8.5C23 14 14 20.5 12 22Z
      M12 6.5Q12.9 10.6 17 11.5Q12.9 12.4 12 16.5Q11.1 12.4 7 11.5Q11.1 10.6 12 6.5Z" />
  </svg>
}

function NowPlaying({ player, toggleLyrics, openArtist, children, dynamicCover, dynamicCoverUrl }: {
  player: Player
  toggleLyrics: () => void
  openArtist: (artist: ArtistCredit) => void
  children: ReactNode
  dynamicCover: boolean
  dynamicCoverUrl: string | null
}) {
  const track = player.selected
  return <div className="now-playing">
    <button id="lyrics-toggle" className="lyrics-toggle" title="展开歌词" aria-label="展开歌词"
      aria-expanded={false} onClick={toggleLyrics}><Cover url={track?.cover} videoUrl={dynamicCoverUrl} playing={player.status === 'playing'} eager animated={dynamicCover && player.status === 'playing'} /></button>
    <div className="now-playing-info">
      <div className="now-title">
        <strong title={track?.title}>{track?.title || '暂无播放'}</strong>
        {track?.explicit === true && <ExplicitBadge />}
        {player.trial && <span className="trial">试听</span>}
      </div>
      {track ? <ArtistLinks track={track} openArtist={openArtist} /> : <span>选择一首歌开始播放</span>}
      {player.error && <span className="play-error" role="alert" title={player.error}>{player.error}</span>}
    </div>
    {track && <div className="song-actions">{children}</div>}
  </div>
}

export function PlayerBar({ player, lyricsOpen, toggleLyrics, openArtist, openDevices, activeDeviceName, syncOpen, songActions, dynamicCover, dynamicCoverUrl, signedIn, notify }: {
  player: Player
  lyricsOpen: boolean
  toggleLyrics: () => void
  openArtist: (artist: ArtistCredit) => void
  openDevices: () => void
  activeDeviceName?: string
  syncOpen: boolean
  songActions: ReactNode
  dynamicCover: boolean
  dynamicCoverUrl: string | null
  signedIn: boolean
  notify: (message: string) => void
}) {
  const [queueOpen, setQueueOpen] = useState(false)
  const playing = player.status === 'playing' || player.status === 'loading'
  const PlaybackIcon = playbackIcons[player.mode]
  const nextMode = playbackOrder[(playbackOrder.indexOf(player.mode) + 1) % playbackOrder.length]
  const modeLocked = player.heartbeat || player.fmActive
  const modeLabel = player.fmActive
    ? `私人 FM · ${player.fmChannel.label}（点击切换模式/场景）`
    : player.heartbeat
      ? '播放方式 · 心动模式（退出后可切换）'
      : '播放方式 · ' + playbackModes[player.mode] + '（点击切换）'
  function switchFmChannel(channelId: string, refresh = false) {
    if (player.fmLoading) return
    const target = findPersonalFmChannel(channelId)
    void player.switchPersonalFmChannel(target).then(started => {
      if (started) notify(refresh ? `私人 FM 已换一批 · ${target.label}` : `私人 FM 已切换至「${target.label}」`)
    }, reason => {
      notify(errorText(reason))
    })
  }
  return (
    <footer className="player" aria-label="播放器">
      {!lyricsOpen
        ? <NowPlaying player={player} toggleLyrics={toggleLyrics} openArtist={openArtist} dynamicCover={dynamicCover} dynamicCoverUrl={dynamicCoverUrl}>{songActions}</NowPlaying>
        : player.selected && <div className="song-actions lyrics-song-actions">{songActions}</div>}
      <div className={'transport' + (player.mixing ? ' is-mixing' : '')}>
        <div className="transport-buttons">
          {player.fmActive ? (
            <button type="button"
              className="icon-button playback-mode-toggle fm-channel-toggle is-active"
              aria-label={modeLabel} title={modeLabel} popoverTarget="fm-channel">
              <Radio size={18} />
            </button>
          ) : (
            <button type="button"
              className={'icon-button playback-mode-toggle' + (modeLocked || player.mode !== 'sequential' ? ' is-active' : '')}
              aria-label={modeLabel} title={modeLabel} disabled={modeLocked}
              onClick={() => player.changeMode(nextMode)}>
              {player.heartbeat ? <HeartbeatIcon /> : <PlaybackIcon size={18} />}
            </button>
          )}
          <button className="icon-button" aria-label="上一首" title="上一首" disabled={!player.canPrevious}
            onClick={player.previous}><SkipBack size={18} fill="currentColor" /></button>
          <button className="main-play" aria-label={playing ? '暂停' : '播放'} title={playing ? '暂停' : '播放'}
            disabled={!player.queue.entries.length} onClick={player.toggle}>
            {player.status === 'loading' ? <LoaderCircle size={19} className="spin" />
              : playing ? <Pause size={18} fill="currentColor" /> : <Play size={18} fill="currentColor" />}
          </button>
          <button className="icon-button" aria-label="下一首" title="下一首"
            disabled={!player.canNext} onClick={player.next}>
            <SkipForward size={18} fill="currentColor" />
          </button>
        </div>
        <section id="fm-channel" className="player-options fm-channel-popover" popover="auto" aria-label="私人 FM 模式与场景" role="group">
          <div className="fm-popover-header">
            <h2>私人 FM 模式与场景</h2>
            <button type="button" className="fm-popover-refresh" disabled={player.fmLoading}
              popoverTarget="fm-channel" popoverTargetAction="hide"
              onClick={() => switchFmChannel(player.fmChannel.id, true)}>
              <RefreshCw size={13} className={player.fmLoading ? 'spin' : undefined} aria-hidden="true" /> 换一批
            </button>
          </div>
          <div className="fm-popover-list">
            {personalFmChannels.map(channel => (
              <button key={channel.id} type="button" className="fm-popover-option"
                aria-pressed={channel.id === player.fmChannel.id}
                disabled={player.fmLoading}
                popoverTarget="fm-channel" popoverTargetAction="hide"
                onClick={() => switchFmChannel(channel.id)}>
                <span className="fm-popover-copy">
                  <strong>{channel.label}</strong>
                  <small>{channel.description}</small>
                </span>
                {channel.id === player.fmChannel.id && <Check size={15} aria-hidden="true" />}
              </button>
            ))}
          </div>
          {!signedIn && <p className="fm-popover-note">登录后可同步个人口味与不喜欢反馈</p>}
        </section>
        <div className="progress">
          <span>{clockTime(player.position)}</span>
          <FilledRange label="播放进度" value={player.position} max={player.duration} step={0.1}
            disabled={!player.selected || player.status === 'error' || !player.duration} onChange={player.seek} />
          <span>{clockTime(player.duration)}</span>
        </div>
      </div>
      <div className="player-tools">
        <PlayerOptions id="playback-quality" label="音质" options={audioQualities} value={player.quality} change={player.changeQuality}>
          {audioQualities[player.actualQuality ?? player.quality]}
        </PlayerOptions>
        <button type="button"
          className={'icon-button device-connect-toggle' + (syncOpen ? ' is-active' : '') + (activeDeviceName ? ' is-remote' : '')}
          title={activeDeviceName ? `当前在「${activeDeviceName}」上播放 · 点击切换设备` : '选择播放设备'}
          aria-label={activeDeviceName ? `当前在 ${activeDeviceName} 上播放，点击切换设备` : '选择播放设备'}
          onClick={openDevices}>
          <MonitorSpeaker size={19} />
          {activeDeviceName && <span className="device-connect-label">{activeDeviceName}</span>}
        </button>
        <button className={'icon-button queue-toggle' + (queueOpen ? ' is-active' : '')}
          title="播放队列" aria-label="播放队列" aria-expanded={queueOpen} aria-controls="playback-queue" popoverTarget="playback-queue">
          <ListMusic size={20} />
          {!!player.upcoming.length && <span className="queue-dot" />}
        </button>
        <QueuePopover player={player} open={queueOpen} onOpenChange={setQueueOpen} />
        <span className="player-divider" />
        <button className="icon-button volume-button" aria-label={player.muted ? '取消静音' : '静音'}
          title={player.muted ? '取消静音' : '静音'} onClick={player.toggleMute}>
          {player.muted || player.volume === 0 ? <VolumeX size={19} /> : <Volume2 size={19} />}
        </button>
        <FilledRange label="音量" value={player.muted ? 0 : player.volume} max={1} step={0.01} onChange={value => {
          player.setVolume(value)
          if (player.muted) player.toggleMute()
        }} />
      </div>
    </footer>
  )
}

const lyricFollowDelay = 2_000

const emptyLyricLines: NonNullable<ReturnType<typeof useLyrics>['data']>['lines'] = []

function Lyrics({ player, lyrics, translation, romanization }: {
  player: Player
  lyrics: ReturnType<typeof useLyrics>
  translation: boolean
  romanization: boolean
}) {
  const activeRef = useRef<HTMLButtonElement>(null)
  const scrollRef = useRef<HTMLDivElement>(null)
  const scrollMotion = useRef<{ frame: number; target: number; mode: 'follow' | 'wheel' } | null>(null)
  const [lastManualScroll, setLastManualScroll] = useState<number | null>(null)
  const following = lastManualScroll === null
  const playing = player.status === 'playing'

  const markManualScroll = useCallback(() => setLastManualScroll(Date.now()), [])
  const stopScroll = useCallback(() => {
    if (scrollMotion.current) cancelAnimationFrame(scrollMotion.current.frame)
    scrollMotion.current = null
  }, [])

  const slideTo = useCallback((scroll: HTMLDivElement, top: number, mode: 'follow' | 'wheel') => {
    const target = Math.max(0, Math.min(top, scroll.scrollHeight - scroll.clientHeight))
    const start = scroll.scrollTop
    const distance = target - start
    stopScroll()
    if (Math.abs(distance) < 1) return

    // 手动滚轮优先响应，自动跟随按距离调整时长，跨多行时仍平滑。
    const duration = mode === 'wheel' ? 165 : Math.min(590, 280 + Math.sqrt(Math.abs(distance)) * 8)
    const startedAt = performance.now()
    const motion = { frame: 0, target, mode }
    const update = (now: number) => {
      const progress = Math.max(0, Math.min(1, (now - startedAt) / duration))
      const eased = mode === 'wheel' ? 1 - (1 - progress) ** 3 : progress * progress * (3 - 2 * progress)
      scroll.scrollTop = start + distance * eased
      if (progress < 1) motion.frame = requestAnimationFrame(update)
      else scrollMotion.current = null
    }
    motion.frame = requestAnimationFrame(update)
    scrollMotion.current = motion
  }, [stopScroll])

  function takeOverScroll() {
    stopScroll()
    markManualScroll()
  }

  useEffect(() => {
    if (lastManualScroll === null || !playing) return
    const timer = setTimeout(() => setLastManualScroll(null), lyricFollowDelay)
    return () => clearTimeout(timer)
  }, [lastManualScroll, playing])

  const lines = lyrics.data?.lines ?? emptyLyricLines
  const offset = player.trial?.startSeconds ?? 0
  const [active, harmony] = useLyricHighlight(lines, player, scrollRef)
  useEffect(() => {
    const scroll = scrollRef.current
    if (!scroll || !lines.length) return
    const wheel = (event: WheelEvent) => {
      if (!event.deltaY || event.ctrlKey || event.metaKey) return
      event.preventDefault()
      const scale = event.deltaMode === WheelEvent.DOM_DELTA_LINE
        ? 32 : event.deltaMode === WheelEvent.DOM_DELTA_PAGE ? scroll.clientHeight : 1
      const motion = scrollMotion.current
      const start = motion?.mode === 'wheel' ? motion.target : scroll.scrollTop
      markManualScroll()
      slideTo(scroll, start + event.deltaY * scale, 'wheel')
    }
    scroll.addEventListener('wheel', wheel, { passive: false })
    return () => {
      scroll.removeEventListener('wheel', wheel)
      stopScroll()
    }
  }, [lines.length, markManualScroll, slideTo, stopScroll])

  useEffect(() => {
    void active
    void lines
    void translation
    void romanization
    const scroll = scrollRef.current
    if (!following || !scroll) return
    const line = activeRef.current
    slideTo(scroll, line ? line.offsetTop + line.offsetHeight / 2 - scroll.clientHeight * 0.42 : 0, 'follow')
    return () => {
      if (scrollMotion.current?.mode === 'follow') stopScroll()
    }
  }, [active, following, lines, translation, romanization, slideTo, stopScroll])

  if (!player.selected) return <StatusView text="播放一首歌后在这里查看歌词" icon={<Music2 size={24} />} />
  if (!lines.length) {
    if (lyrics.data?.plain) return <p className="plain-lyrics">{lyrics.data.plain}</p>
    if (lyrics.loading) return <StatusView text="正在加载歌词" loading />
    if (lyrics.error) return <StatusView text={lyrics.error} retry={lyrics.retry} />
    return <StatusView text="这首歌暂无歌词" icon={<Music2 size={24} />} />
  }

  const introInterlude = lyricInterludeRange(lines, -1)

  return <div className="lyric-scroll" ref={scrollRef} tabIndex={0} aria-label="同步歌词"
    onTouchMove={takeOverScroll}
    onPointerDown={event => { if (event.target === event.currentTarget) takeOverScroll() }}
    onScroll={() => { if (!following) markManualScroll() }}
    onKeyDown={event => {
      if (['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End'].includes(event.key)) takeOverScroll()
    }}>
    <div className={'lyric-lines' + (lines.some(line => line.isDuet) ? ' has-duet' : '')}>
      {lines.map((line, index) => {
        const postInterlude = lyricInterludeRange(lines, index)
        return <button key={index} ref={index === active ? activeRef : undefined}
          className={[
            index === active || index === harmony ? 'active' : '',
            line.isDuet ? 'duet' : '',
            line.isBackground ? 'background' : '',
          ].filter(Boolean).join(' ')}
          aria-current={index === active ? 'true' : undefined}
          onClick={() => {
            player.seek(line.timeMs / 1000 - offset)
            setLastManualScroll(null)
          }}>
          <span>
            {index === 0 && introInterlude &&
              <span className="lyric-interlude" data-interlude-start={introInterlude[0]} data-interlude-end={introInterlude[1]} aria-hidden="true">
                <i /><i /><i />
              </span>}
            <span className="lyric-original">
              {line.words ? line.words.map((word, index) => word.timing
                ? <span className="lyric-word" data-word-start={word.timing.startMs} data-word-end={word.timing.endMs}
                    key={index}>{word.text}</span>
                : word.text) : line.text}
            </span>
            {romanization && line.romanization && <span className="lyric-roman">{line.romanization}</span>}
            {translation && line.translation && <span className="lyric-translation">{line.translation}</span>}
            {postInterlude &&
              <span className="lyric-interlude" data-interlude-start={postInterlude[0]} data-interlude-end={postInterlude[1]} aria-hidden="true">
                <i /><i /><i />
              </span>}
          </span>
        </button>
      })}
    </div>
  </div>
}

export function LyricsView({ player, close, openArtist, dynamicCover, dynamicCoverUrl, notify }: {
  player: Player
  close: () => void
  openArtist: (artist: ArtistCredit) => void
  dynamicCover: boolean
  dynamicCoverUrl: string | null
  notify: (message: string) => void
}) {
  const openAlbum = useContext(AlbumNavigationContext)
  const track = player.selected
  const [translation, setTranslation] = useState(true)
  const [romanization, setRomanization] = useState(true)
  const lyrics = useLyrics(track?.id, 'auto')

  return <section id="lyrics-view" className="lyrics-view" aria-labelledby="lyrics-title">
    <button id="lyrics-collapse" className="icon-button lyrics-collapse" aria-label="收起歌词" onClick={close}>
      <ChevronDown size={21} aria-hidden="true" />
    </button>
    <div className="lyrics-stage">
      <div className="lyrics-album">
        <Cover url={track?.cover} videoUrl={dynamicCoverUrl} playing={player.status === 'playing'}
          className={player.status === 'playing' ? '' : 'is-paused'}
          size={640} eager animated={dynamicCover && player.status === 'playing'} />
        <h1 id="lyrics-title">{track?.title || '歌词'}{track?.explicit === true && <ExplicitBadge />}</h1>
        {track && <>
          {(player.actualQuality || player.trial || player.heartbeat || player.fmActive) && <div className="lyrics-badges">
            {player.actualQuality && <span><AudioLines size={13} aria-hidden="true" />{audioQualities[player.actualQuality]}</span>}
            {player.heartbeat && <span className="lyrics-badge-accent">心动模式</span>}
            {player.fmActive && <>
              <button type="button" className="lyrics-badge-btn" popoverTarget="fm-channel"
                title="点击切换私人 FM 模式与场景">
                <Radio size={12} aria-hidden="true" />私人 FM · {player.fmChannel.label} ▾
              </button>
              <button type="button" className="lyrics-badge-btn lyrics-badge-ghost" disabled={player.fmLoading}
                title="换一批私人 FM 推荐"
                onClick={() => {
                  if (player.fmLoading) return
                  const target = player.fmChannel
                  void player.switchPersonalFmChannel(target).then(started => {
                    if (started) notify(`私人 FM 已换一批 · ${target.label}`)
                  }, reason => notify(errorText(reason)))
                }}>
                <RefreshCw size={12} className={player.fmLoading ? 'spin' : undefined} aria-hidden="true" />换一批
              </button>
            </>}
            {player.trial && <span>试听</span>}
          </div>}
          <div className="lyrics-metadata">
            <p><MicVocal aria-hidden="true" size={15} /><ArtistLinks track={track} openArtist={openArtist} /></p>
            {track.album && <p title={track.album}><Disc3 aria-hidden="true" size={15} />
              {track.albumId && openAlbum ? (
                <button type="button" className="album-link" onClick={() => openAlbum({
                  id: track.albumId!,
                  name: track.album,
                  cover: track.cover,
                  artist: track.artists[0] ?? null,
                  publishTime: 0,
                  size: 0,
                  subType: '',
                })}>
                  {track.album}
                </button>
              ) : <span>{track.album}</span>}
            </p>}
            {player.playlistTitle && <p title={player.playlistTitle}><ListMusic aria-hidden="true" size={15} /><span>{player.playlistTitle}</span></p>}
          </div>
          <div className="lyrics-options" role="group" aria-label="歌词显示">
            <button aria-pressed={translation} onClick={() => setTranslation(value => !value)}>
              <Languages size={15} aria-hidden="true" />翻译
            </button>
            <button aria-pressed={romanization} onClick={() => setRomanization(value => !value)}>
              <CaseSensitive size={18} aria-hidden="true" />罗马音
            </button>
            <button className="lyric-reload" aria-label="重新获取歌词" title="重新获取歌词"
              disabled={lyrics.loading} onClick={lyrics.reload}>
              <RefreshCw size={14} className={lyrics.loading ? 'spin' : undefined} aria-hidden="true" />
            </button>
          </div>
        </>}
      </div>
      <div className="lyrics-content"><Lyrics key={track?.id} player={player}
        lyrics={lyrics} translation={translation} romanization={romanization} /></div>
    </div>
  </section>
}

function QueueItem({ track, play, remove }: {
  track: Track
  play: () => void
  remove?: () => void
}) {
  return <div className="queued-track">
    <button className="queued-main" onClick={play} aria-label={'播放 ' + track.title}>
      <Cover url={track.cover} />
      <span><strong>{track.title}</strong><small>{artistNames(track)}</small></span>
    </button>
    {remove && <button className="icon-button" title="从队列移除" aria-label={'从队列移除 ' + track.title}
      onClick={remove}><X size={15} /></button>}
  </div>
}

function QueuePopover({ player, open, onOpenChange }: {
  player: Player
  open: boolean
  onOpenChange: (open: boolean) => void
}) {
  const { entries, index } = player.queue
  const [renderBody, setRenderBody] = useState(false)
  const [sortHint, setSortHint] = useState('')
  const queueBody = useRef<HTMLDivElement>(null)
  const earlier = useRef<HTMLDivElement>(null)
  const currentKey = entries[index]?.key
  useLayoutEffect(() => {
    // 打开队列、切歌或切换播放模式时定位，播放进度更新不打断手动上翻。
    void currentKey
    void player.mode
    void player.heartbeat
    if (!open || !renderBody || !queueBody.current) return
    queueBody.current.scrollTop = earlier.current?.offsetHeight ?? 0
  }, [open, renderBody, currentKey, player.mode, player.heartbeat])
  useEffect(() => {
    if (open) return
    setSortHint('')
    // 保留队列内容直到浮层退场结束，关闭后再卸载长列表。
    const id = setTimeout(() => setRenderBody(false), 280)
    return () => clearTimeout(id)
  }, [open])
  function onToggleSmartSort() {
    const next = !player.autoSmartOrder
    const count = player.setAutoSmartOrder(next)
    if (next) {
      setSortHint(count >= 2 ? `已开启自动顺滑 · 已优化 ${count} 首` : '已开启自动顺滑 · 听歌积累节拍后自动重排')
    } else {
      setSortHint('已关闭自动顺滑排歌')
    }
  }
  return (
    <section id="playback-queue" className="queue-popover" popover="auto" role="dialog" aria-labelledby="queue-title"
      onBeforeToggle={event => { if (event.newState === 'open') setRenderBody(true) }}
      onToggle={event => onOpenChange(event.currentTarget.matches(':popover-open'))}>
      <header className="queue-header">
        <h2 id="queue-title">{player.heartbeat ? '心动模式' : '播放队列'}</h2>
        <div className="queue-header-actions">
          {!player.heartbeat && (player.upcoming.length >= 2 || player.autoSmartOrder) && (
            <button type="button"
              className={'queue-smart-sort' + (player.autoSmartOrder ? ' is-active' : '')}
              aria-pressed={player.autoSmartOrder}
              title={player.autoSmartOrder ? '自动顺滑排歌已开启（点击关闭）' : '开启自动顺滑排歌：按已分析的 BPM 与 Camelot 调性自动重排待播歌曲'}
              onClick={onToggleSmartSort}>
              <AudioLines size={13} aria-hidden="true" />{player.autoSmartOrder ? '自动顺滑' : '顺滑排歌'}
            </button>
          )}
          <button className="icon-button" title="关闭播放队列" aria-label="关闭播放队列"
            popoverTarget="playback-queue" popoverTargetAction="hide"><X size={19} /></button>
        </div>
      </header>
      {sortHint && <p className="queue-sort-hint" role="status">{sortHint}</p>}
      {renderBody && <div className="queue-body" ref={queueBody}>
        {entries.length ? <>
          {player.earlier.length > 0 && <div className="queue-earlier" ref={earlier}>
            <h3>之前的歌曲</h3>
            {player.earlier.map(position => {
              const { key, track } = entries[position]
              return <QueueItem key={key} track={track} play={() => player.select(position)} />
            })}
          </div>}
          {index >= 0 && <><h3>正在播放</h3>
            <div className="queued-track current"><Cover url={entries[index].track.cover} />
              <div><strong>{entries[index].track.title}</strong><small>{artistNames(entries[index].track)}</small></div>
            </div></>}
          <h3>接下来播放</h3>
          {player.queueError && <StatusView text={player.queueError} retry={player.retryQueue} />}
          {player.upcoming.map(position => {
            const { key, track } = entries[position]
            return <QueueItem key={key} track={track} play={() => player.select(position)}
              remove={() => player.remove(key)} />
          })}
          {!player.upcoming.length && <p className="queue-empty">本轮没有其他曲目</p>}
        </> : <StatusView text="从搜索结果或歌单添加歌曲" icon={<ListMusic size={24} />} />}
      </div>}
    </section>
  )
}
