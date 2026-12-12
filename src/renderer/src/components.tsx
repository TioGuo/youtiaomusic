import { useCallback, useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react'
import {
  AudioLines, Captions, CaseSensitive, ChevronDown, ChevronRight, CircleAlert, Copy, Disc3, Headphones, Languages, ListMusic, LoaderCircle, LogOut,
  ArrowRight, Check, MicVocal, Minus, Music2, Pause, Play, Plus, RefreshCw, Repeat, Repeat1, Shuffle, SkipBack, SkipForward,
  Square, UserRound, Volume2, VolumeX, X,
} from 'lucide-react'
import { audioQualities, type Account, type ArtistCredit, type Playlist, type Track } from '../../shared/music'
import { sizedCoverUrl } from '../../shared/cover-color'
import type { WindowAction } from '../../shared/window'
import { playbackModes } from './player-logic'
import { lyricSources, useLyricHighlight, useLyrics, type LyricSource } from './lyrics'
import type { Player } from './player'
import { clockTime, errorText } from './view-helpers'

export function WindowTitleBar({ account, openAccount, children }: {
  account: Account | null
  openAccount: () => void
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
    <button className={'account-button' + (account ? ' signed-in' : '')} onClick={openAccount}>
      {account ? <Cover url={account.avatar} /> : <UserRound size={15} />}
      <span className="account-name">{account ? account.name : '扫码登录'}</span>
      {account?.isVip && <span className="account-vip">VIP</span>}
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

export function Cover({ url, size = 128, className = '', eager = false }: {
  url?: string | null
  size?: 128 | 320 | 640
  className?: string
  eager?: boolean
}) {
  const src = sizedCoverUrl(url, size)
  const [failedUrl, setFailedUrl] = useState<string>()
  return (
    <span className={'cover ' + className} aria-hidden="true">
      {src && failedUrl !== src
        ? <img src={src} alt="" loading={eager ? 'eager' : 'lazy'} draggable={false} referrerPolicy="no-referrer" onError={() => setFailedUrl(src)} />
        : <Disc3 size={24} strokeWidth={1.4} />}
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

function artistNames(track: Track) {
  return track.artists.map(artist => artist.name).join('、') || '未知艺人'
}

function ArtistLinks({ track, openArtist }: { track: Track; openArtist: (artist: ArtistCredit) => void }) {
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

export function TrackList({ tracks, player, onPlay, onForget, selection }: {
  tracks: Track[]
  player: Player
  onPlay?: (index: number) => void
  onForget?: (id: string) => void
  selection?: TrackSelection
}) {
  const playRow = onPlay ?? ((index: number) => player.playList(tracks, index))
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
                <span className="track-info"><strong>{track.title}</strong><small>{artistNames(track)}</small></span>
              </button>
            </span>
            <span role="cell" className="album-column" title={track.album}>{track.album || '—'}</span>
            <span role="cell" className="track-actions">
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

function NowPlaying({ player, toggleLyrics, openArtist, children }: {
  player: Player
  toggleLyrics: () => void
  openArtist: (artist: ArtistCredit) => void
  children: ReactNode
}) {
  const track = player.selected
  return <div className="now-playing">
    <button id="lyrics-toggle" className="lyrics-toggle" title="展开歌词" aria-label="展开歌词"
      aria-expanded={false} onClick={toggleLyrics}><Cover url={track?.cover} eager /></button>
    <div className="now-playing-info">
      <div className="now-title">
        <strong title={track?.title}>{track?.title || '暂无播放'}</strong>
        {player.trial && <span className="trial">试听</span>}
      </div>
      {track ? <ArtistLinks track={track} openArtist={openArtist} /> : <span>选择一首歌开始播放</span>}
      {player.error && <span className="play-error" role="alert" title={player.error}>{player.error}</span>}
    </div>
    {track && <div className="song-actions">{children}</div>}
  </div>
}

export function PlayerBar({ player, lyricsOpen, toggleLyrics, openArtist, songActions }: {
  player: Player
  lyricsOpen: boolean
  toggleLyrics: () => void
  openArtist: (artist: ArtistCredit) => void
  songActions: ReactNode
}) {
  const [queueOpen, setQueueOpen] = useState(false)
  const playing = player.status === 'playing' || player.status === 'loading'
  const PlaybackIcon = playbackIcons[player.mode]
  const nextMode = playbackOrder[(playbackOrder.indexOf(player.mode) + 1) % playbackOrder.length]
  const modeLabel = '播放方式 · ' + playbackModes[player.mode] + '（点击切换）'
  return (
    <footer className="player" aria-label="播放器">
      {!lyricsOpen && <NowPlaying player={player} toggleLyrics={toggleLyrics} openArtist={openArtist}>{songActions}</NowPlaying>}
      <div className="transport">
        <div className="transport-buttons">
          <button type="button" className={'icon-button playback-mode-toggle' + (player.mode === 'sequential' ? '' : ' is-active')}
            aria-label={modeLabel} title={modeLabel} onClick={() => player.changeMode(nextMode)}>
            <PlaybackIcon size={18} />
          </button>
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

function Lyrics({ player, lyrics, preference, translation, romanization }: {
  player: Player
  lyrics: ReturnType<typeof useLyrics>
  preference: LyricSource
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
    if (!scroll) return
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
    return <StatusView text={preference === 'amll' ? 'AMLL 未找到与当前版本匹配的歌词' : '这首歌暂无歌词'} icon={<Music2 size={24} />} />
  }

  return <div className="lyric-scroll" ref={scrollRef} tabIndex={0} aria-label="同步歌词"
    onTouchMove={takeOverScroll}
    onPointerDown={event => { if (event.target === event.currentTarget) takeOverScroll() }}
    onScroll={() => { if (!following) markManualScroll() }}
    onKeyDown={event => {
      if (['ArrowUp', 'ArrowDown', 'PageUp', 'PageDown', 'Home', 'End'].includes(event.key)) takeOverScroll()
    }}>
    <div className={'lyric-lines' + (lines.some(line => line.isDuet) ? ' has-duet' : '')}>
      {lines.map((line, index) =>
        <button key={index} ref={index === active ? activeRef : undefined}
          className={((index === active || index === harmony ? 'active ' : '') + (line.isDuet ? 'duet' : '')).trim()}
          aria-current={index === active ? 'true' : undefined}
          onClick={() => {
            player.seek(line.timeMs / 1000 - offset)
            setLastManualScroll(null)
          }}>
          <span>
            <span className="lyric-original">
              {line.words ? line.words.map((word, index) => word.timing
                ? <span className="lyric-word" data-word-start={word.timing.startMs} data-word-end={word.timing.endMs}
                    key={index}>{word.text}</span>
                : word.text) : line.text}
            </span>
            {romanization && line.romanization && <span className="lyric-roman">{line.romanization}</span>}
            {translation && line.translation && <span className="lyric-translation">{line.translation}</span>}
          </span>
        </button>,
      )}
    </div>
  </div>
}

export function LyricsView({ player, close, openArtist }: {
  player: Player
  close: () => void
  openArtist: (artist: ArtistCredit) => void
}) {
  const track = player.selected
  const [preference, setPreference] = useState<LyricSource>('auto')
  const [translation, setTranslation] = useState(true)
  const [romanization, setRomanization] = useState(true)
  const lyrics = useLyrics(track?.id, preference)

  return <section id="lyrics-view" className="lyrics-view" aria-labelledby="lyrics-title">
    <button id="lyrics-collapse" className="icon-button lyrics-collapse" aria-label="收起歌词" onClick={close}>
      <ChevronDown size={21} aria-hidden="true" />
    </button>
    <div className="lyrics-stage">
      <div className="lyrics-album">
        <Cover url={track?.cover} size={640} eager />
        <h1 id="lyrics-title">{track?.title || '歌词'}</h1>
        {track && <>
          <div className="lyrics-badges">
            <span>网易云音源</span>
            {player.actualQuality && <span><AudioLines size={14} aria-hidden="true" />{audioQualities[player.actualQuality]}</span>}
            {player.trial && <span>试听</span>}
            {lyrics.data?.lines.length ? <span>{lyrics.data.source === 'amll' ? 'AMLL TTML' : '网易云歌词'}</span> : null}
          </div>
          <div className="lyrics-metadata">
            <p><MicVocal aria-hidden="true" size={15} /><ArtistLinks track={track} openArtist={openArtist} /></p>
            {track.album && <p title={track.album}><Disc3 aria-hidden="true" size={15} /><span>{track.album}</span></p>}
            {player.playlistTitle && <p title={player.playlistTitle}><ListMusic aria-hidden="true" size={15} /><span>{player.playlistTitle}</span></p>}
          </div>
          <div className="lyrics-options" role="group" aria-label="歌词显示">
            <PlayerOptions id="lyric-source" label="歌词源" options={lyricSources} value={preference} change={setPreference}>
              <Captions size={16} aria-hidden="true" />
              {{ auto: '自动', netease: '网易云', amll: 'AMLL' }[preference]}
              <ChevronDown size={13} aria-hidden="true" />
            </PlayerOptions>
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
        lyrics={lyrics} preference={preference} translation={translation} romanization={romanization} /></div>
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
  const queueBody = useRef<HTMLDivElement>(null)
  const earlier = useRef<HTMLDivElement>(null)
  const currentKey = entries[index]?.key
  useLayoutEffect(() => {
    // 打开队列、切歌或切换播放模式时定位，播放进度更新不打断手动上翻。
    if (!open || !queueBody.current) return
    queueBody.current.scrollTop = earlier.current?.offsetHeight ?? 0
  }, [open, renderBody, currentKey, player.mode])
  useEffect(() => {
    if (open) return
    // 保留队列内容直到浮层退场结束，关闭后再卸载长列表。
    const id = setTimeout(() => setRenderBody(false), 280)
    return () => clearTimeout(id)
  }, [open])
  return (
    <section id="playback-queue" className="queue-popover" popover="auto" role="dialog" aria-labelledby="queue-title"
      onBeforeToggle={event => { if (event.newState === 'open') setRenderBody(true) }}
      onToggle={event => onOpenChange(event.currentTarget.matches(':popover-open'))}>
      <header className="queue-header">
        <h2 id="queue-title">播放队列</h2>
        <button className="icon-button" title="关闭播放队列" aria-label="关闭播放队列"
          popoverTarget="playback-queue" popoverTargetAction="hide"><X size={19} /></button>
      </header>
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

export function AccountDialog({ account, close, onAccount }: {
  account: Account | null
  close: () => void
  onAccount: (account: Account | null) => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const [version, setVersion] = useState(0)
  const [image, setImage] = useState('')
  const [message, setMessage] = useState('')
  const [phase, setPhase] = useState<'loading' | 'waiting' | 'scanned' | 'expired' | 'error'>('loading')
  const [busy, setBusy] = useState(false)
  const signedIn = account !== null

  useEffect(() => {
    const element = dialog.current
    element?.showModal()
    return () => element?.close()
  }, [])

  useEffect(() => {
    if (signedIn) return
    let current = true
    let timer: ReturnType<typeof setTimeout> | undefined
    let qrId: string | undefined
    setPhase('loading')
    setImage('')
    setMessage('')
    const failure = (error: unknown) => {
      if (!current) return
      setPhase('error')
      setMessage(errorText(error))
    }
    const poll = async (id: string) => {
      try {
        const result = await window.music.checkLogin(id)
        if (!current) return
        if (result.status === 'authorized') {
          onAccount(result.account)
          close()
        } else {
          setPhase(result.status)
          if (result.status !== 'expired') timer = setTimeout(() => { void poll(id) }, 1800)
        }
      } catch (error) { failure(error) }
    }
    void window.music.beginLogin().then(qr => {
      if (!current) {
        void window.music.cancelLogin(qr.id).catch(() => {})
        return
      }
      qrId = qr.id
      setImage(qr.image)
      setPhase('waiting')
      timer = setTimeout(() => { void poll(qr.id) }, 1200)
    }, failure)
    return () => {
      current = false
      clearTimeout(timer)
      if (qrId) void window.music.cancelLogin(qrId).catch(() => {})
    }
  }, [signedIn, version, close, onAccount])

  async function signOut() {
    setBusy(true)
    setMessage('')
    try {
      await window.music.logout()
      onAccount(null)
      close()
    } catch (error) {
      setMessage(errorText(error))
      setBusy(false)
    }
  }

  return (
    <dialog className="account-dialog" ref={dialog} aria-labelledby="account-heading"
      onCancel={event => { event.preventDefault(); close() }}
      onClick={event => { if (event.target === event.currentTarget) close() }}>
      <div className="dialog-content">
        <button className="icon-button modal-close" onClick={close} aria-label="关闭窗口" title="关闭窗口"><X size={20} /></button>
        {account ? <>
          <Cover url={account.avatar} className="account-avatar" />
          <h2 id="account-heading">{account.name}</h2>
          <button className="button secondary" disabled={busy} onClick={() => { void signOut() }}>
            <LogOut size={17} /> {busy ? '正在退出' : '退出登录'}
          </button>
          {message && <p role="alert">{message}</p>}
        </> : <>
          <Headphones size={27} className="dialog-icon" />
          <h2 id="account-heading">登录网易云音乐</h2>
          <p>使用网易云音乐 App 扫描二维码</p>
          <div className="qr-box" aria-live="polite">
            {phase === 'loading' ? <LoaderCircle size={26} className="spin" />
              : phase === 'expired' || phase === 'error' ? <CircleAlert size={27} />
              : <img src={image} alt="网易云音乐登录二维码" />}
          </div>
          <p className="qr-message" role="status">
            {phase === 'scanned' ? '已扫码，请在手机上确认' : phase === 'expired' ? '二维码已过期'
              : phase === 'error' ? message : phase === 'loading' ? '正在生成二维码' : '等待扫码'}
          </p>
          {phase !== 'loading' && <button className="button secondary small" onClick={() => setVersion(version + 1)}>
            <RefreshCw size={15} /> 刷新二维码
          </button>}
        </>}
      </div>
    </dialog>
  )
}
