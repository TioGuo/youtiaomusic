import { useEffect, useMemo, useState } from 'react'
import type { NeteaseLyrics } from '../../shared/music'
import { alignLyricLines, parseLyrics, type LyricLine } from './player-logic'
import { errorText } from './view-helpers'

export const lyricSources = { auto: '自动 · AMLL 优先', netease: '网易云', amll: 'AMLL TTML' } as const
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
    plain: lines.length ? undefined : input.original.trim(),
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

export function parseCommunityLyrics(xml: string): LyricLine[] {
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

  // AMLL 兼容行内附加歌词以及由 itunes:key 关联的头部轨道。
  const lines = [...body.getElementsByTagNameNS('*', 'p')].flatMap(line => {
    const timeMs = ttmlTime(line.getAttribute('begin'))
    const text = textOf(line)
    if (timeMs === null || !Number.isFinite(timeMs) || !text) return []
    const key = line.getAttributeNS('http://music.apple.com/lyric-ttml-internal', 'key') ?? line.getAttribute('itunes:key') ?? ''
    const spans = [...line.getElementsByTagNameNS('*', 'span')]
    const backgrounds = spans.filter(span => role(span) === 'x-bg')
    const inline = (kind: string) => preferredText(spans.filter(span => role(span) === kind
      && !backgrounds.some(background => background.contains(span))))
    return [{
      timeMs, text, agents: lineAgents(line),
      translation: inline('x-translation') ?? translations.get(key)?.text,
      romanization: inline('x-roman') ?? romanizations.get(key)?.text,
    }]
  }).sort((a, b) => a.timeMs - b.timeMs)

  // v1 是常见的主声部；自定义 ID 则以第一个独唱声部为主。
  const voices = lines.flatMap(line => line.agents.length === 1 && !groups.has(line.agents[0]) ? line.agents : [])
  const lead = voices.includes('v1') ? 'v1' : voices[0]
  return lines.map(({ agents, ...line }) => ({
    ...line,
    isDuet: !!lead && agents.length === 1 && agents[0] !== lead && !groups.has(agents[0]),
  }))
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

export function useLyrics(id: string | undefined, preference: LyricSource) {
  const [attempt, setAttempt] = useState(0)
  const [result, setResult] = useState<{ id: string; attempt: number; netease?: Result; amll?: Result }>()
  useEffect(() => {
    if (!id) return
    let current = true
    function update(source: 'netease' | 'amll', entry: Result) {
      if (!current || !id) return
      setResult(previous => ({
        ...(previous?.id === id && previous.attempt === attempt ? previous : { id, attempt }),
        [source]: entry,
      }))
    }
    void window.music.lyrics(id).then(neteaseLines).then(
      data => update('netease', { data }), error => update('netease', { error: errorText(error) }),
    )
    void window.music.ttmlLyrics(id).then(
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
  }, [id, attempt])

  const active = result?.id === id && result?.attempt === attempt ? result : undefined
  const netease = active?.netease
  const amll = active?.amll
  const data = useMemo(() => {
    if (preference === 'netease') return netease?.data
    if (!amll?.data) return preference === 'auto' && amll ? netease?.data : undefined
    return netease?.data ? fillCommunityLyrics(amll.data, netease.data) : amll.data
  }, [amll, netease, preference])
  const loading = preference === 'auto' ? !amll || !netease : !(preference === 'amll' ? amll : netease)
  return {
    data,
    loading,
    error: preference === 'amll' ? amll?.error : netease?.error,
    retry: () => setAttempt(value => value + 1),
  }
}
