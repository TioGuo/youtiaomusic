import { useCallback, useEffect, useRef, useState } from 'react'
import { LoaderCircle } from 'lucide-react'
import { PAGE_SIZE } from '../../shared/music'
import { StatusView } from './components'
import { errorText } from './view-helpers'

export function usePages<Page extends { hasMore: boolean }>(fetchPage: (offset: number) => Promise<Page>) {
  const [pages, setPages] = useState<Page[]>([])
  const [request, setRequest] = useState({ offset: 0 })
  const [settled, setSettled] = useState<typeof request>()
  const [error, setError] = useState('')
  const loading = settled !== request

  useEffect(() => {
    // 切歌单、换搜索词或重试时作废上一轮结果，防止旧响应覆盖当前页。
    let current = true
    setError('')
    void fetchPage(request.offset).then(
      page => {
        if (!current) return
        setPages(previous => request.offset ? [...previous, page] : [page])
        setSettled(request)
      },
      reason => {
        if (!current) return
        setError(errorText(reason))
        setSettled(request)
      },
    )
    return () => { current = false }
  }, [fetchPage, request])

  const more = useCallback(() => {
    const offset = pages.length * PAGE_SIZE
    setRequest(previous => previous.offset < offset ? { offset } : previous)
  }, [pages.length])

  return {
    pages,
    loading,
    error: loading ? '' : error,
    hasMore: pages.at(-1)?.hasMore === true,
    retry: () => setRequest({ offset: request.offset }),
    more,
  }
}

export function PageEnd({ more }: { more: () => void }) {
  const marker = useRef<HTMLDivElement>(null)
  useEffect(() => {
    const element = marker.current
    if (!element) return
    // 在各自的滚动区内提前约四行加载。下一页渲染后若仍未填满，会继续触发。
    const observer = new IntersectionObserver(entries => {
      if (!entries.some(entry => entry.isIntersecting)) return
      observer.disconnect()
      more()
    }, {
      root: element.closest('.main-content, .sidebar-playlists, .queue-body'),
      rootMargin: '0px 0px 200px',
    })
    observer.observe(element)
    return () => observer.disconnect()
  }, [more])
  return <div ref={marker} aria-hidden="true" style={{ height: 1 }} />
}

export function PageFooter({ loading, error, hasMore, retry, more }: ReturnType<typeof usePages>) {
  if (error) return <StatusView text={error} retry={retry} />
  if (loading) return <div className="load-footer" role="status"><LoaderCircle size={18} className="spin" /> 正在加载</div>
  return hasMore ? <PageEnd more={more} /> : null
}
