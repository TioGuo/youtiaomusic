import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { Download, FolderOpen, LoaderCircle, Tags } from 'lucide-react'
import type { AudioQuality, DownloadedSong, Track } from '../../shared/music'
import { StatusView } from './components'
import { errorText } from './view-helpers'

export function useDownloads(accountId: string | undefined, openLogin: () => void, notify: (message: string) => void) {
  const active = useRef(new Set<string>())
  const currentAccount = useRef(accountId)
  useLayoutEffect(() => { currentAccount.current = accountId }, [accountId])
  const [jobs, setJobs] = useState<Track[]>([])
  const [revision, setRevision] = useState(0)

  async function add(track: Track, quality: AudioQuality) {
    if (!accountId) {
      openLogin()
      return
    }
    if (active.current.has(track.id)) return
    active.current.add(track.id)
    setJobs(current => [...current, track])
    try {
      await window.music.downloadSong(track.id, quality)
      setRevision(value => value + 1)
      notify('已保存到「下载 › 油条音乐」')
    } catch (reason) {
      notify(errorText(reason))
    } finally {
      active.current.delete(track.id)
      setJobs(current => current.filter(job => job.id !== track.id))
    }
  }

  async function addBatch(tracks: Track[], quality: AudioQuality) {
    if (!accountId) {
      openLogin()
      return
    }
    const pending = tracks.filter(track => !active.current.has(track.id))
    if (!pending.length) {
      notify('所选歌曲已在下载队列中')
      return
    }
    for (const track of pending) active.current.add(track.id)
    setJobs(current => [...current, ...pending])
    notify('已开始下载 ' + pending.length + ' 首歌曲')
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
        await window.music.downloadSong(track.id, quality)
        succeeded++
        setRevision(value => value + 1)
      } catch (reason) {
        lastError = errorText(reason)
      } finally {
        active.current.delete(track.id)
        setJobs(current => current.filter(job => job.id !== track.id))
      }
    }
    notify(succeeded === pending.length
      ? '已下载 ' + succeeded + ' 首歌曲到「下载 › 油条音乐」'
      : succeeded > 0
        ? '已下载 ' + succeeded + '/' + pending.length + ' 首（' + lastError + '）'
        : lastError || '下载失败')
  }

  return { jobs, revision, add, addBatch }
}

export function DownloadSongButton({ track, quality, downloads }: {
  track: Track | undefined
  quality: AudioQuality
  downloads: ReturnType<typeof useDownloads>
}) {
  const pending = !!track && downloads.jobs.some(job => job.id === track.id)
  const label = pending ? '正在下载' : '下载这首歌'
  return <button className="icon-button download-song" title={label} aria-label={label} disabled={!track || pending}
    onClick={() => track && void downloads.add(track, quality)}>
    {pending ? <LoaderCircle size={17} className="spin" /> : <Download size={17} />}
  </button>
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
