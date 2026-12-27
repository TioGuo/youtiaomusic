import { useCallback, useEffect, useRef, useState } from 'react'
import { RefreshCw, Send, ThumbsUp, X } from 'lucide-react'
import type { CommentPage, SongComment, Track } from '../../shared/music'
import { Cover } from './components'
import { ModalDialog } from './modal-dialog'
import { errorText } from './view-helpers'

const date = new Intl.DateTimeFormat('zh-CN', { year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' })

export function CommentsDialog({ track, signedIn, openLogin, close }: {
  track: Track
  signedIn: boolean
  openLogin: () => void
  close: () => void
}) {
  const [page, setPage] = useState<CommentPage>()
  const [latest, setLatest] = useState(false)
  const [loading, setLoading] = useState(true)
  const [failed, setFailed] = useState<{ text: string; offset: number }>()
  const [message, setMessage] = useState('')
  const [pending, setPending] = useState('')
  const [reply, setReply] = useState<SongComment>()
  const [draft, setDraft] = useState('')
  const editor = useRef<HTMLTextAreaElement>(null)
  const list = useRef<HTMLDivElement>(null)
  const locked = loading || !!pending

  const load = useCallback(async (offset = 0) => {
    setLoading(true)
    setFailed(undefined)
    try {
      const data = await window.music.comments(track.id, offset)
      if (!offset) {
        setPage(data)
        if (!data.hot.length) setLatest(true)
        list.current?.scrollTo(0, 0)
      } else {
        setPage(old => {
          if (!old) return data
          const ids = new Set(old.latest.map(item => item.id))
          const more = data.latest.filter(item => !ids.has(item.id))
          return { ...old, latest: old.latest.concat(more), next: more.length ? data.next : null }
        })
      }
    } catch (error) {
      setFailed({ text: errorText(error), offset })
    } finally {
      setLoading(false)
    }
  }, [track.id])

  useEffect(() => { void load() }, [load])

  async function like(item: SongComment) {
    if (!signedIn) return openLogin()
    setPending(item.id)
    setMessage('')
    try {
      await window.music.likeComment(track.id, item.id, !item.liked)
      const update = (row: SongComment) => row.id === item.id
        ? { ...row, liked: !item.liked, likes: Math.max(0, item.likes + (item.liked ? -1 : 1)) } : row
      setPage(old => old && { ...old, hot: old.hot.map(update), latest: old.latest.map(update) })
    } catch (error) {
      setMessage(errorText(error))
    } finally {
      setPending('')
    }
  }

  async function submit() {
    if (locked || !draft.trim()) return
    setPending('send')
    setMessage('')
    try {
      await window.music.postComment(track.id, draft.trim(), reply?.id)
      setDraft('')
      setReply(undefined)
      setMessage('已发送，评论审核通过后可见')
      setLatest(true)
      await load()
    } catch (error) {
      setMessage(errorText(error))
    } finally {
      setPending('')
    }
  }

  const nextOffset = page?.next
  const rows = latest ? page?.latest : page?.hot
  return <ModalDialog heading="comments-title" className="comments-dialog" busy={!!pending} close={close}>
    <div className="comments-panel">
      <header>
        <Cover url={track.cover} />
        <div>
          <h2 id="comments-title">评论 {page && <small>{page.total.toLocaleString('zh-CN')}</small>}</h2>
          <p title={track.title}>{track.title} · {track.artists.map(a => a.name).join(' / ')}</p>
        </div>
        <button className="icon-button" aria-label="刷新评论" disabled={locked}
          onClick={() => { setMessage(''); void load() }}><RefreshCw size={16} className={loading ? 'spin' : ''} /></button>
        <button className="icon-button" aria-label="关闭评论" disabled={!!pending} onClick={close}><X size={20} /></button>
      </header>
      <nav aria-label="评论排序">
        {['热门', '最新'].map((label, i) => <button key={label} aria-pressed={latest === (i === 1)}
          disabled={!i && !page?.hot.length} onClick={() => { setLatest(i === 1); list.current?.scrollTo(0, 0) }}>{label}</button>)}
      </nav>
      <div className="comments-list" ref={list} aria-busy={loading}>
        {rows?.map(item => <article key={item.id}>
          <Cover url={item.avatar} />
          <div>
            <div className="comment-meta">
              <strong>{item.author}</strong>
              <button aria-label={item.liked ? '取消点赞' : '点赞'} aria-pressed={item.liked}
                disabled={locked} onClick={() => void like(item)}>
                <ThumbsUp size={14} fill={item.liked ? 'currentColor' : 'none'} />{item.likes.toLocaleString('zh-CN')}
              </button>
            </div>
            <p>{item.text}</p>
            {item.quote && <blockquote>@{item.quote.author}　{item.quote.text}</blockquote>}
            <div className="comment-meta">
              <time>{item.time > 0 && item.time < 8.64e15 ? date.format(item.time) : ''}</time>
              <button disabled={!!pending} onClick={() => {
                if (!signedIn) return openLogin()
                setReply(item)
                editor.current?.focus()
              }}>回复</button>
            </div>
          </div>
        </article>)}
        <div className="comments-end">
          {loading ? '正在加载评论…' : failed ? <button onClick={() => void load(failed.offset)}>{failed.text} 点击重试</button>
            : latest && nextOffset ? <button disabled={locked} onClick={() => void load(nextOffset)}>加载更多</button>
            : rows?.length ? '已显示全部' : '还没有评论，来聊聊这首歌吧'}
        </div>
      </div>
      <footer>
        {message && <p role="status">{message}</p>}
        {signedIn ? <>
          {reply && <button className="comment-reply" disabled={!!pending} onClick={() => setReply(undefined)}>回复 @{reply.author} <X size={14} /></button>}
          <form onSubmit={event => { event.preventDefault(); void submit() }}>
            <textarea ref={editor} rows={2} aria-label="评论内容" placeholder="说说你听这首歌时的感受…"
              value={draft} disabled={pending === 'send'} maxLength={140} onChange={e => setDraft(e.currentTarget.value)} />
            <span>{draft.length}/140</span>
            <button className="button primary small" disabled={locked || !draft.trim()}><Send size={14} />{pending === 'send' ? '发送中' : '发送'}</button>
          </form>
        </> : <button className="button secondary" onClick={openLogin}>登录后参与评论</button>}
      </footer>
    </div>
  </ModalDialog>
}
