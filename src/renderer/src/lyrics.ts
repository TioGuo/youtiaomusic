import { useEffect, useLayoutEffect, useMemo, useState, type RefObject } from 'react'
import type { NeteaseLyrics } from '../../shared/music'
import type { Player } from './player'
import { activeLyricRows, alignLyricLines, isLyricMetadata, lyricWordProgress, parseLyrics, type LyricLine, type LyricWord } from './player-logic'
import { errorText } from './view-helpers'

const lyricSources = { auto: '自动 · AMLL 优先', netease: '网易云', amll: 'AMLL TTML' } as const
export type LyricSource = keyof typeof lyricSources

interface SongLyrics {
  lines: LyricLine[]
  plain?: string
  source: Exclude<LyricSource, 'auto'>
}

function neteaseLines(input: NeteaseLyrics): SongLyrics {
  const lines = parseLyrics(input.original)
  const translations = alignLyricLines(lines, parseLyrics(input.translation))
  const romanizations = alignLyricLines(lines, parseLyrics(input.romanization))
  return {
    lines: lines.map((line, index) => ({
      ...line, translation: translations.get(index)?.text, romanization: romanizations.get(index)?.text,
    })),
    plain: lines.length ? undefined : input.original.split(/\r?\n/).map(line => line.trim())
      .filter(line => line && !/\[\d{1,3}:[0-5]\d/.test(line) && !isLyricMetadata(line)).join('\n') || undefined,
    source: 'netease',
  }
}

function ttmlTime(value: string | null): number | null {
  if (!value) return null
  const clock = value.match(/^(?:(\d+):)?(\d+):(\d+(?:\.\d+)?)$/)
  if (clock) return 1000 * (Number(clock[1] ?? 0) * 3600 + Number(clock[2]) * 60 + Number(clock[3]))
  const offset = value.match(/^(\d+(?:\.\d+)?)(ms|s|m|h)?$/)
  if (!offset) return null
  const factor = { ms: 1, s: 1000, m: 60_000, h: 3_600_000 }[offset[2] as 'ms' | 's' | 'm' | 'h'] ?? 1000
  return Number(offset[1]) * factor
}

function ttmlMetadata(element: Element, key: string) {
  return element.getAttributeNS('http://www.w3.org/ns/ttml#metadata', key) ?? element.getAttribute('ttm:' + key)
}

const role = (element: Element) => ttmlMetadata(element, 'role')

function lineAgents(line: Element) {
  // 行级演唱者可覆盖段落或正文上的演唱者标记。
  for (let element: Element | null = line; element; element = element.parentElement) {
    const agents = ttmlMetadata(element, 'agent')?.trim()
    if (agents) return agents.split(/\s+/)
  }
  return []
}

const auxiliaryRoles = ['x-translation', 'x-roman']
type WordTiming = NonNullable<LyricWord['timing']>

function timedRange(element: Element): WordTiming | undefined {
  const startMs = ttmlTime(element.getAttribute('begin'))
  if (startMs === null || !Number.isFinite(startMs)) return
  const duration = ttmlTime(element.getAttribute('dur'))
  const endMs = ttmlTime(element.getAttribute('end')) ?? (duration === null ? null : startMs + duration)
  if (endMs !== null && Number.isFinite(endMs) && endMs > startMs) return { startMs, endMs }
}

function wordsOf(line: Element, skipBackground = true) {
  const words: LyricWord[] = []
  function append(input: string, timing?: WordTiming) {
    const previous = words.at(-1)
    let text = input.replace(/\s+/g, ' ')
    if (!previous || previous.text.endsWith(' ')) text = text.trimStart()
    if (!text) return
    if (previous && previous.timing === timing) previous.text += text
    else words.push({ text, timing })
  }
  function walk(node: Node, inherited?: WordTiming, root = false) {
    if (node instanceof Text) {
      if (!/^\s*\n\s*$/.test(node.data)) append(node.data, inherited)
      return
    }
    if (!(node instanceof Element)) return
    const kind = role(node)
    const ruby = node.getAttributeNS('http://www.w3.org/ns/ttml#styling', 'ruby')
    if ((kind && auxiliaryRoles.includes(kind)) || ruby === 'text' || ruby === 'textContainer') return
    if (skipBackground && !root && kind === 'x-bg') return
    const timing = node.localName === 'span' ? timedRange(node) ?? inherited : inherited
    for (const child of node.childNodes) walk(child, timing)
  }
  walk(line, undefined, true)
  const last = words.at(-1)
  if (last) last.text = last.text.trimEnd()
  return words.some(word => word.timing) ? words.filter(word => word.text) : undefined
}

function textOf(element: Element, hideBackground = false): string {
  function collect(node: Node): string {
    if (node instanceof Text) return /^\s*\n\s*$/.test(node.data) ? '' : node.data
    if (node instanceof Element) {
      const kind = role(node)
      if (kind && (auxiliaryRoles.includes(kind) || (hideBackground && kind === 'x-bg'))) return ''
      if (kind === 'x-bg') return ' ' + [...node.childNodes].map(collect).join('') + ' '
    }
    return [...node.childNodes].map(collect).join('')
  }
  return [...element.childNodes].map(collect).join('').replace(/\s+/g, ' ').trim()
}

function languageRank(language: string | null) {
  if (/^zh-(Hans|CN)/i.test(language ?? '')) return 2
  return /^zh(?:-|$)/i.test(language ?? '') ? 1 : 0
}

function preferredText(nodes: Element[]) {
  return nodes.map(node => ({ text: textOf(node, true), rank: languageRank(node.getAttribute('xml:lang')) }))
    .filter(entry => entry.text).sort((a, b) => b.rank - a.rank)[0]?.text
}

function linkedAuxiliary(document: Document, name: 'translation' | 'transliteration') {
  const linked = new Map<string, { text: string; rank: number }>()
  for (const track of document.getElementsByTagNameNS('*', name)) {
    const rank = languageRank(track.getAttribute('xml:lang'))
    for (const element of track.getElementsByTagNameNS('*', 'text')) {
      const id = element.getAttribute('for')
      const text = textOf(element, true)
      if (id && text && rank > (linked.get(id)?.rank ?? -1)) linked.set(id, { text, rank })
    }
  }
  return linked
}

function parseCommunityLyrics(xml: string): LyricLine[] {
  if (!xml || /<!DOCTYPE/i.test(xml)) return []
  const document = new DOMParser().parseFromString(xml, 'application/xml')
  if (document.documentElement.localName !== 'tt' || document.getElementsByTagName('parsererror').length) return []
  const body = document.getElementsByTagNameNS('*', 'body')[0]
  if (!body) return []
  const translations = linkedAuxiliary(document, 'translation')
  const romanizations = linkedAuxiliary(document, 'transliteration')
  const groups = new Set([...document.getElementsByTagNameNS('*', 'agent')]
    .filter(agent => agent.getAttribute('type') === 'group')
    .map(agent => agent.getAttribute('xml:id')))

  // AMLL 兼容行内附加歌词、背景人声（x-bg）以及由 itunes:key 关联的头部轨道。
  const lines = [...body.getElementsByTagNameNS('*', 'p')].flatMap(line => {
    const timeMs = ttmlTime(line.getAttribute('begin'))
    if (timeMs === null || !Number.isFinite(timeMs)) return []
    const spans = [...line.getElementsByTagNameNS('*', 'span')]
    const backgrounds = spans.filter(span => role(span) === 'x-bg'
      && !spans.some(other => other !== span && role(other) === 'x-bg' && other.contains(span)))
    const key = line.getAttributeNS('http://music.apple.com/lyric-ttml-internal', 'key') ?? line.getAttribute('itunes:key') ?? ''
    const agents = lineAgents(line)
    const inline = (kind: string) => preferredText(spans.filter(span => role(span) === kind
      && !backgrounds.some(background => background.contains(span))))

    const rows: (LyricLine & { agents: string[] })[] = []
    const words = wordsOf(line, true)
    const text = words?.map(word => word.text).join('') ?? textOf(line, true)
    const lastMainWordEnd = words?.findLast(word => word.timing)?.timing?.endMs
    const lineEndMs = timedRange(line)?.endMs
    if (text && !isLyricMetadata(text)) {
      rows.push({
        timeMs, text, words,
        endMs: backgrounds.length && lastMainWordEnd ? lastMainWordEnd : (lineEndMs ?? lastMainWordEnd),
        agents,
        translation: inline('x-translation') ?? translations.get(key)?.text,
        romanization: inline('x-roman') ?? romanizations.get(key)?.text,
      })
    }

    for (const bg of backgrounds) {
      const bgWords = wordsOf(bg, false)
      const bgText = bgWords?.map(word => word.text).join('') ?? textOf(bg, false)
      if (!bgText || isLyricMetadata(bgText)) continue
      const bgRange = timedRange(bg)
      const bgStart = bgRange?.startMs ?? ttmlTime(bg.getAttribute('begin'))
        ?? bgWords?.find(word => word.timing)?.timing?.startMs ?? timeMs
      const bgEnd = bgRange?.endMs ?? bgWords?.findLast(word => word.timing)?.timing?.endMs ?? lineEndMs
      const bgSpans = [...bg.getElementsByTagNameNS('*', 'span')]
      rows.push({
        timeMs: bgStart,
        text: bgText,
        words: bgWords,
        endMs: bgEnd,
        agents,
        isBackground: true,
        translation: preferredText(bgSpans.filter(span => role(span) === 'x-translation')),
        romanization: preferredText(bgSpans.filter(span => role(span) === 'x-roman')),
      })
    }
    return rows
  }).sort((a, b) => a.timeMs - b.timeMs || Number(!!a.isBackground) - Number(!!b.isBackground))

  // v1 是常见的主声部；自定义 ID 则以第一个独唱声部为主。
  const voices = lines.flatMap(line => line.agents.length === 1 && !groups.has(line.agents[0]) ? line.agents : [])
  const lead = voices.includes('v1') ? 'v1' : voices[0]
  return lines.map(({ agents, ...line }) => ({
    ...line,
    isDuet: !!lead && agents.length === 1 && agents[0] !== lead && !groups.has(agents[0]),
  }))
}

export function lyricInterludeRange(lines: LyricLine[], index: number): [number, number] | null {
  if (index === -1) {
    const first = lines[0]
    if (!first || first.timeMs < 3000) return null
    const end = first.timeMs - 380
    return end - 300 >= 1200 ? [300, end] : null
  }
  const line = lines[index]
  const next = lines[index + 1]
  if (!line || !next || next.timeMs <= line.timeMs) return null
  const lastWordEnd = line.words?.findLast(word => word.timing)?.timing?.endMs
  const hasRealEnd = !!line.words?.length || (line.endMs !== undefined && line.endMs > line.timeMs && line.endMs < next.timeMs - 300)
  const singEnd = hasRealEnd
    ? Math.max(line.endMs ?? line.timeMs, lastWordEnd ?? line.timeMs)
    : line.timeMs + Math.min(5200, Math.max(2200, line.text.length * 250))
  if (next.timeMs - singEnd < 3000) return null
  const start = singEnd + 200
  const end = next.timeMs - 380
  return end - start >= 1200 ? [start, end] : null
}

function paintInterludeDots(container: Element, timeMs: number) {
  for (const el of container.querySelectorAll<HTMLElement>('[data-interlude-start]')) {
    const start = Number(el.dataset.interludeStart)
    const end = Number(el.dataset.interludeEnd)
    const active = timeMs >= start && timeMs < end
    if (active) {
      if (el.dataset.waiting !== 'true') el.dataset.waiting = 'true'
      const p = Math.max(0, Math.min(1, (timeMs - start) / Math.max(end - start, 1)))
      const dots = el.children
      for (let i = 0; i < dots.length; i++) {
        const dot = dots[i] as HTMLElement
        const fill = Math.max(0, Math.min(1, (p - i / 3) * 3))
        const sinFill = Math.sin(fill * Math.PI)
        dot.style.opacity = (0.22 + 0.78 * fill).toFixed(3)
        dot.style.transform = `translateY(${(fill > 0 ? -3.2 * sinFill - fill : 0).toFixed(2)}px) scale(${(0.85 + 0.22 * fill + 0.14 * sinFill).toFixed(3)})`
        dot.style.boxShadow = fill > 0.02
          ? `0 0 ${(10 * sinFill + 4 * fill).toFixed(1)}px color-mix(in srgb, var(--accent) ${fill < 0.96 ? 88 : 35}%, transparent)`
          : 'none'
      }
    } else if (el.dataset.waiting === 'true') {
      delete el.dataset.waiting
    }
  }
}

function paintWordProgress(scroll: HTMLDivElement | null, rows: [number, number], timeMs: number) {
  const container = scroll?.firstElementChild
  if (!container) return
  for (const index of rows) {
    const row = container.children[index]
    if (!row) continue
    for (const word of row.querySelectorAll<HTMLElement>('[data-word-start]')) {
      const progress = lyricWordProgress(timeMs, Number(word.dataset.wordStart), Number(word.dataset.wordEnd))
      const fill = (progress * 100).toFixed(1) + '%'
      if (word.style.getPropertyValue('--word-fill') !== fill) word.style.setProperty('--word-fill', fill)
    }
  }
  paintInterludeDots(container, timeMs)
}

export function useLyricHighlight(lines: LyricLine[], player: Player, scroll: RefObject<HTMLDivElement | null>) {
  const { readLyricTime } = player
  const playing = lines.length > 0 && player.status === 'playing'
  const [live, setLive] = useState<{ lines: LyricLine[]; rows: [number, number] }>()
  const fallbackTime = (player.position + (player.trial?.startSeconds ?? 0)) * 1000
  const rows = playing && live?.lines === lines ? live.rows : activeLyricRows(lines, fallbackTime)

  useLayoutEffect(() => {
    if (lines.length > 0) paintWordProgress(scroll.current, rows, playing ? readLyricTime() ?? fallbackTime : fallbackTime)
  }, [lines.length, playing, scroll, rows, readLyricTime, fallbackTime])

  useEffect(() => {
    if (!playing) return
    let frame = 0
    let previous: [number, number] | undefined
    function update() {
      const time = readLyricTime()
      if (time !== null) {
        const rows = activeLyricRows(lines, time)
        // 每帧只更新高亮进度，换句时才重渲染和滚动歌词。
        if (!previous || previous[0] !== rows[0] || previous[1] !== rows[1]) {
          previous = rows
          setLive({ lines, rows })
        }
        paintWordProgress(scroll.current, rows, time)
      }
      frame = requestAnimationFrame(update)
    }
    frame = requestAnimationFrame(update)
    return () => cancelAnimationFrame(frame)
  }, [playing, lines, readLyricTime, scroll])
  return rows
}

function comparable(text: string) {
  return text.normalize('NFKC').toLowerCase().replace(/[\p{P}\p{Z}\s]/gu, '')
}

function fillCommunityLyrics(community: SongLyrics, netease: SongLyrics): SongLyrics {
  // 只有时间接近且原文一致时才借用网易云的译文或罗马音。
  const matches = alignLyricLines(community.lines, netease.lines, (a, b) => comparable(a.text) === comparable(b.text))
  return {
    ...community,
    lines: community.lines.map((line, i) => ({
      ...line, translation: line.translation ?? matches.get(i)?.translation,
      romanization: line.romanization ?? matches.get(i)?.romanization,
    })),
  }
}

type Result = { data?: SongLyrics; error?: string }

// 让主进程提前取回并缓存歌词，打开歌词页时复用同一个请求。
export function usePreloadLyrics(current: string | undefined, next: string | undefined) {
  useEffect(() => {
    if (!current) return
    void window.music.lyrics(current).catch(() => {})
    void window.music.ttmlLyrics(current).catch(() => {})
  }, [current])
  useEffect(() => {
    if (!next || next === current) return
    // 稍后再取下一首，不和当前歌曲的播放地址抢网络。
    const timer = setTimeout(() => {
      void window.music.lyrics(next).catch(() => {})
      void window.music.ttmlLyrics(next).catch(() => {})
    }, 4000)
    return () => clearTimeout(timer)
  }, [current, next])
}

export function useLyrics(id: string | undefined, preference: LyricSource) {
  const [{ attempt, refresh }, setRequest] = useState<{ attempt: number; refresh?: string }>({ attempt: 0 })
  const [result, setResult] = useState<{ id: string; attempt: number; netease?: Result; amll?: Result }>()
  useEffect(() => {
    if (!id) return
    let current = true
    const skipCache = refresh === id
    function update(source: 'netease' | 'amll', entry: Result) {
      if (!current || !id) return
      setResult(previous => ({
        ...(previous?.id === id && previous.attempt === attempt ? previous : { id, attempt }),
        [source]: entry,
      }))
    }
    void window.music.lyrics(id, skipCache).then(neteaseLines).then(
      data => update('netease', { data }), error => update('netease', { error: errorText(error) }),
    )
    void window.music.ttmlLyrics(id, skipCache).then(
      xml => {
        if (xml === null) {
          update('amll', {})
          return
        }
        try {
          const lines = parseCommunityLyrics(xml)
          if (lines.length) {
            update('amll', { data: { lines, source: 'amll' } })
            return
          }
        } catch { /* 文件存在，但内容无法解析。 */ }
        update('amll', { error: '已找到 AMLL 文件，但没有可解析的歌词时间轴。' })
      },
      () => update('amll', { error: '暂时无法读取 AMLL 歌词，请重试。' }),
    )
    return () => { current = false }
  }, [id, attempt, refresh])

  const active = result?.id === id && result?.attempt === attempt ? result : undefined
  const netease = active?.netease
  const amll = active?.amll
  const data = useMemo(() => {
    if (preference === 'netease') return netease?.data
    // 自动模式先显示网易云歌词，AMLL 到达后再替换。
    if (!amll?.data) return preference === 'auto' ? netease?.data : undefined
    return netease?.data ? fillCommunityLyrics(amll.data, netease.data) : amll.data
  }, [amll, netease, preference])
  const loading = preference === 'auto' ? !amll || !netease : !(preference === 'amll' ? amll : netease)
  return {
    data,
    loading,
    error: preference === 'amll' ? amll?.error : netease?.error,
    retry: () => setRequest(({ attempt }) => ({ attempt: attempt + 1 })),
    reload: () => setRequest(({ attempt }) => ({ attempt: attempt + 1, refresh: id })),
  }
}
