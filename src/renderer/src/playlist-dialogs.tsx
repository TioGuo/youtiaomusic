import { useEffect, useRef, useState, type FormEvent } from 'react'
import { ListPlus, LoaderCircle, Plus, X } from 'lucide-react'
import type { Playlist, Track } from '../../shared/music'
import { Cover } from './components'
import { errorText } from './view-helpers'
import { usePages, PageFooter } from './pagination'

export function ConfirmDialog({ title, description, confirmLabel, danger = false, busy = false, onConfirm, onClose }: {
  title: string
  description: string
  confirmLabel: string
  danger?: boolean
  busy?: boolean
  onConfirm: () => void
  onClose: () => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const element = dialog.current
    element?.showModal()
    return () => element?.close()
  }, [])
  return (
    <dialog className="account-dialog" ref={dialog} aria-labelledby="confirm-heading"
      onCancel={event => { event.preventDefault(); if (!busy) onClose() }}
      onClick={event => { if (!busy && event.target === event.currentTarget) onClose() }}>
      <div className="dialog-content">
        <button className="icon-button modal-close" disabled={busy} onClick={onClose} aria-label="关闭窗口"><X size={20} /></button>
        <h2 id="confirm-heading">{title}</h2>
        <p>{description}</p>
        <div className="dialog-actions">
          <button type="button" className="button secondary small" disabled={busy} onClick={onClose}>取消</button>
          <button type="button" className={'button small ' + (danger ? 'danger' : 'primary')} disabled={busy} onClick={onConfirm}>
            {busy ? <LoaderCircle size={15} className="spin" /> : null}
            {confirmLabel}
          </button>
        </div>
      </div>
    </dialog>
  )
}

export function CreatePlaylistDialog({ close, onCreated }: {
  close: () => void
  onCreated: (playlist: Playlist) => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  const [name, setName] = useState('')
  const [isPrivate, setIsPrivate] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  useEffect(() => {
    const element = dialog.current
    element?.showModal()
    return () => element?.close()
  }, [])

  async function submit(event: FormEvent) {
    event.preventDefault()
    if (!name.trim() || busy) return
    setBusy(true)
    setError('')
    try {
      const playlist = await window.music.createPlaylist(name, isPrivate)
      onCreated(playlist)
    } catch (reason) {
      setError(errorText(reason))
      setBusy(false)
    }
  }

  return (
    <dialog className="account-dialog" ref={dialog} aria-labelledby="create-playlist-heading"
      onCancel={event => { event.preventDefault(); if (!busy) close() }}
      onClick={event => { if (!busy && event.target === event.currentTarget) close() }}>
      <form className="dialog-content dialog-form" onSubmit={event => { void submit(event) }}>
        <button type="button" className="icon-button modal-close" disabled={busy} onClick={close} aria-label="关闭窗口"><X size={20} /></button>
        <h2 id="create-playlist-heading">新建歌单</h2>
        <input className="dialog-input" aria-label="歌单名称" placeholder="输入歌单名称" maxLength={40}
          value={name} onChange={event => setName(event.currentTarget.value)} autoFocus />
        <label className="dialog-checkbox">
          <input type="checkbox" checked={isPrivate} onChange={event => setIsPrivate(event.currentTarget.checked)} />
          <span>设为隐私歌单</span>
        </label>
        {error && <p role="alert">{error}</p>}
        <div className="dialog-actions">
          <button type="button" className="button secondary small" disabled={busy} onClick={close}>取消</button>
          <button type="submit" className="button primary small" disabled={!name.trim() || busy}>
            {busy ? <LoaderCircle size={15} className="spin" /> : null}
            创建
          </button>
        </div>
      </form>
    </dialog>
  )
}

export function BatchSaveDialog({ count, busy, openCreate, choose, close }: {
  count: number
  busy: boolean
  openCreate: () => void
  choose: (playlist: Playlist) => void
  close: () => void
}) {
  const dialog = useRef<HTMLDialogElement>(null)
  useEffect(() => {
    const element = dialog.current
    element?.showModal()
    return () => element?.close()
  }, [])
  return (
    <dialog className="account-dialog playlist-picker-dialog" ref={dialog} aria-labelledby="batch-save-heading"
      onCancel={event => { event.preventDefault(); if (!busy) close() }}
      onClick={event => { if (!busy && event.target === event.currentTarget) close() }}>
      <header className="queue-header">
        <h2 id="batch-save-heading">收藏到歌单</h2>
        <span role="status">{busy ? '正在收藏…' : '已选 ' + count + ' 首'}</span>
        <button className="icon-button" disabled={busy} aria-label="关闭歌单选择" onClick={close}><X size={18} /></button>
      </header>
      <div inert={busy}><PlaylistChoices openCreate={() => { close(); openCreate() }} choose={choose} /></div>
    </dialog>
  )
}

function PlaylistChoices({ choose, openCreate, popoverId }: {
  choose: (playlist: Playlist) => void
  openCreate?: () => void
  popoverId?: string
}) {
  const library = usePages(window.music.library)
  const created = library.pages.flatMap(page => page.items).filter(playlist => playlist.group === 'created')
  return <div className="queue-body">
    {openCreate && <div className="queued-track">
      <button className="queued-main create-playlist-choice" popoverTarget={popoverId}
        popoverTargetAction={popoverId ? 'hide' : undefined} onClick={openCreate}>
        <span className="cover"><Plus size={17} /></span>
        <span><strong>新建歌单</strong><small>创建一张新的网易云歌单</small></span>
      </button>
    </div>}
    {created.map(playlist => <div className="queued-track" key={playlist.id}>
      <button className="queued-main" title={playlist.title} popoverTarget={popoverId}
        popoverTargetAction={popoverId ? 'hide' : undefined} onClick={() => choose(playlist)}>
        <Cover url={playlist.cover} />
        <span><strong>{playlist.title}</strong>
          {playlist.trackCount !== null && <small>{playlist.trackCount} 首歌曲</small>}
        </span>
      </button>
    </div>)}
    {!created.length && !library.loading && !library.error && !library.hasMore &&
      <p className="queue-empty">还没有自建歌单</p>}
    <PageFooter {...library} />
  </div>
}

export function SaveSongButton({ track, signedIn, openLogin, openCreate, saving, save }: {
  track: Track
  signedIn: boolean
  openLogin: () => void
  openCreate: () => void
  saving: boolean
  save: (playlist: Playlist, track: Track) => void
}) {
  // 打开时固定要收藏的歌曲，选歌单途中自动切歌也不改变收藏目标。
  const [target, setTarget] = useState<Track>()
  return <>
    <button className="icon-button" title="收藏到歌单" aria-label="收藏到歌单" disabled={saving}
      popoverTarget={signedIn ? 'save-playlist' : undefined} onClick={signedIn ? undefined : openLogin}>
      {saving ? <LoaderCircle size={17} className="spin" /> : <ListPlus size={18} />}
    </button>
    {signedIn && <section id="save-playlist" className="queue-popover" popover="auto" role="dialog" aria-label="收藏到歌单"
      onBeforeToggle={event => { if (event.newState === 'open') setTarget(track) }}
      onToggle={event => { if (!event.currentTarget.matches(':popover-open')) setTarget(undefined) }}>
      <header className="queue-header">
        <h2>收藏到歌单</h2><span title={target?.title}>{target?.title}</span>
        <button className="icon-button" aria-label="关闭歌单选择" popoverTarget="save-playlist" popoverTargetAction="hide">
          <X size={18} />
        </button>
      </header>
      {target && <PlaylistChoices popoverId="save-playlist" openCreate={openCreate} choose={playlist => save(playlist, target)} />}
    </section>}
  </>
}
