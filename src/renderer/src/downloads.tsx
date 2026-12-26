import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { Check, Download, FolderOpen, LoaderCircle, Tags, X } from 'lucide-react'
import { audioQualities, type AudioQuality, type DownloadedSong, type Track } from '../../shared/music'
import { StatusView } from './components'
import { ModalDialog } from './modal-dialog'
import { errorText } from './view-helpers'

const downloadQualityKey = 'youtiao-download-quality'
const qualityOrder = Object.keys(audioQualities) as AudioQuality[]

function readDownloadQuality(): AudioQuality | null {
  try {
    const value = localStorage.getItem(downloadQualityKey)
    if (value && Object.hasOwn(audioQualities, value)) return value as AudioQuality
  } catch { /* 无法读取存储时沿用当前播放音质。 */ }
  return null
}

export function useDownloads(
  accountId: string | undefined,
  openLogin: () => void,
  notify: (message: string) => void,
  fallbackQuality: AudioQuality,
) {
  const active = useRef(new Set<string>())
  const currentAccount = useRef(accountId)
  useLayoutEffect(() => { currentAccount.current = accountId }, [accountId])
  const [jobs, setJobs] = useState<Track[]>([])
  const [revision, setRevision] = useState(0)
  const [preferredQuality, setPreferredQuality] = useState<AudioQuality | null>(readDownloadQuality)
  const quality = preferredQuality ?? fallbackQuality

  function setQuality(next: AudioQuality) {
    setPreferredQuality(next)
    try { localStorage.setItem(downloadQualityKey, next) } catch { /* 无法持久化时仍继续使用当前选择。 */ }
  }

  async function add(tracks: Track[], selectedQuality: AudioQuality = quality) {
    if (!accountId) {
      openLogin()
      return
    }
    setQuality(selectedQuality)
    const pending: Track[] = []
    for (const track of tracks) {
      if (active.current.has(track.id)) continue
      active.current.add(track.id)
      pending.push(track)
    }
    if (!pending.length) {
      notify('所选歌曲已在下载队列中')
      return
    }
    const qualityLabel = audioQualities[selectedQuality]
    setJobs(current => [...current, ...pending])
    if (tracks.length > 1) notify('已开始以「' + qualityLabel + '」下载 ' + pending.length + ' 首歌曲')
    let succeeded = 0
    let lastError = ''
    for (const [index, track] of pending.entries()) {
      if (currentAccount.current !== accountId) {
        const remaining = new Set(pending.slice(index).map(song => song.id))
        for (const id of remaining) active.current.delete(id)
        setJobs(current => current.filter(job => !remaining.has(job.id)))
        notify('账号已切换，已停止批量下载')
        return
      }
      try {
        await window.music.downloadSong(track.id, selectedQuality)
        succeeded++
        setRevision(value => value + 1)
      } catch (reason) {
        lastError = errorText(reason)
      } finally {
        active.current.delete(track.id)
        setJobs(current => current.filter(job => job.id !== track.id))
      }
    }
    if (tracks.length === 1) {
      notify(succeeded ? '已按「' + qualityLabel + '」保存到「下载 › 油条音乐」' : lastError)
      return
    }
    notify(succeeded === pending.length
      ? '已按「' + qualityLabel + '」下载 ' + succeeded + ' 首歌曲到「下载 › 油条音乐」'
      : succeeded > 0
        ? '已下载 ' + succeeded + '/' + pending.length + ' 首（' + lastError + '）'
        : lastError || '下载失败')
  }

  return { jobs, revision, quality, setQuality, add }
}

export function DownloadSongButton({ track, signedIn, openLogin, downloads }: {
  track: Track | undefined
  signedIn: boolean
  openLogin: () => void
  downloads: ReturnType<typeof useDownloads>
}) {
  // 打开时固定要下载的歌曲，选音质途中切歌不改变下载目标。
  const [target, setTarget] = useState<Track>()
  const pending = !!track && downloads.jobs.some(job => job.id === track.id)
  const label = pending ? '正在下载' : '下载这首歌（选择音质）'
  return <>
    <button className="icon-button download-song" title={label} aria-label={label} disabled={!track || pending}
      popoverTarget={signedIn && track ? 'download-quality' : undefined}
      onClick={signedIn ? undefined : openLogin}>
      {pending ? <LoaderCircle size={17} className="spin" /> : <Download size={17} />}
    </button>
    {signedIn && <section id="download-quality" className="player-options" popover="auto" aria-label="下载音质" role="group"
      onBeforeToggle={event => { if (event.newState === 'open') setTarget(track) }}
      onToggle={event => { if (!event.currentTarget.matches(':popover-open')) setTarget(undefined) }}>
      <h2>下载音质</h2>
      {qualityOrder.map(option => <button key={option} aria-pressed={option === downloads.quality}
        popoverTarget="download-quality" popoverTargetAction="hide"
        onClick={() => target && void downloads.add([target], option)}>
        {audioQualities[option]}{option === downloads.quality && <Check size={15} aria-hidden="true" />}
      </button>)}
    </section>}
  </>
}

export function DownloadQualityDialog({ count, quality, busy, choose, close }: {
  count: number
  quality: AudioQuality
  busy: boolean
  choose: (quality: AudioQuality) => void
  close: () => void
}) {
  return (
    <ModalDialog heading="download-quality-heading" className="download-quality-dialog" close={close} busy={busy}>
      <div className="dialog-content dialog-form">
        <button type="button" className="icon-button modal-close" disabled={busy} onClick={close} aria-label="关闭窗口">
          <X size={20} />
        </button>
        <h2 id="download-quality-heading">选择下载音质</h2>
        <p>将为选中的 {count} 首歌曲下载所选音质</p>
        <div className="download-quality-choices" role="group" aria-label="下载音质">
          {qualityOrder.map(option => <button key={option} type="button" disabled={busy}
            aria-pressed={option === quality} onClick={() => choose(option)}>
            <span>{audioQualities[option]}</span>
            {option === quality && <Check size={15} aria-hidden="true" />}
          </button>)}
        </div>
      </div>
    </ModalDialog>
  )
}

function fileSize(bytes: number) {
  return new Intl.NumberFormat('zh-CN', { maximumFractionDigits: 1 }).format(bytes / 1024 ** 2) + ' MB'
}

export function DownloadsPage({ downloads, notify }: {
  downloads: ReturnType<typeof useDownloads>
  notify: (message: string) => void
}) {
  const [files, setFiles] = useState<DownloadedSong[] | null>(null)
  const [error, setError] = useState('')
  const [attempt, setAttempt] = useState(0)
  const [repairing, setRepairing] = useState<string | null>(null)

  useEffect(() => {
    void attempt
    void downloads.revision
    let current = true
    setError('')
    void window.music.downloads().then(
      next => { if (current) setFiles(next) },
      reason => { if (current) setError(errorText(reason)) },
    )
    return () => { current = false }
  }, [attempt, downloads.revision])

  function reveal(file: string) {
    void window.music.revealDownload(file).catch(reason => {
      notify(errorText(reason))
      setAttempt(value => value + 1)
    })
  }

  async function repair(file: string) {
    setRepairing(file)
    try {
      const changed = await window.music.repairDownloadTags(file)
      notify(changed ? '已写入可用的歌曲标签' : '歌曲已包含可用的标签')
      if (changed) setAttempt(value => value + 1)
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      setRepairing(null)
    }
  }

  return <section className="inner-page" aria-labelledby="downloads-heading">
    <header className="page-heading">
      <h1 id="downloads-heading">下载</h1>
      <p>保存到此电脑的歌曲</p>
    </header>
    <button className="button secondary playlist-play" onClick={() => void window.music.openDownloads().catch(reason => notify(errorText(reason)))}>
      <FolderOpen size={17} /> 打开下载目录
    </button>
    <ul className="download-list">
      {downloads.jobs.map(track => <li key={track.id}>
        <LoaderCircle size={18} className="spin" />
        <span title={track.title}>{track.title}</span>
        <small role="status">正在下载</small>
      </li>)}
      {files?.map(file => <li key={file.file}>
        <Download size={18} />
        <span title={file.name}>{file.name}</span>
        <small>{file.file.split('.').at(-1)?.toUpperCase()} · {fileSize(file.size)}</small>
        <div className="download-actions">
          <button className="icon-button" aria-label={'补全标签 ' + file.name} title="补全标签"
            disabled={repairing !== null} onClick={() => void repair(file.file)}>
            {repairing === file.file ? <LoaderCircle size={17} className="spin" /> : <Tags size={17} />}
          </button>
          <button className="icon-button" aria-label={'定位文件 ' + file.name} title="定位文件"
            onClick={() => reveal(file.file)}><FolderOpen size={17} /></button>
        </div>
      </li>)}
    </ul>
    {error ? <StatusView text={error} retry={() => setAttempt(value => value + 1)} />
      : !files ? <StatusView text="正在读取下载目录" loading />
        : !files.length && !downloads.jobs.length && <StatusView text="暂无下载" icon={<Download size={24} />} />}
  </section>
}
