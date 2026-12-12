import { useEffect, useState } from 'react'
import { sizedCoverUrl } from '../../shared/cover-color'

const rememberedThemes = new Map<string, string>()
function rememberTheme(cover: string, color: string) {
  rememberedThemes.delete(cover)
  rememberedThemes.set(cover, color)
  if (rememberedThemes.size > 128) rememberedThemes.delete(rememberedThemes.keys().next().value!)
}

export function useCoverTheme(cover: string | null | undefined, nextCover: string | null | undefined, lyricsOpen: boolean) {
  const [theme, setTheme] = useState<string | null>(null)

  useEffect(() => {
    if (!cover) {
      setTheme(null)
      return
    }
    const cached = rememberedThemes.get(cover)
    if (cached) {
      setTheme(cached)
      return
    }
    let current = true
    void window.music.coverTheme(cover).then(
      color => {
        if (color) rememberTheme(cover, color)
        if (current) setTheme(color)
      },
      () => { if (current) setTheme(null) },
    )
    return () => { current = false }
  }, [cover])

  useEffect(() => {
    if (!nextCover || nextCover === cover) return
    const timer = setTimeout(() => {
      void window.music.coverTheme(nextCover).then(color => {
        if (color) rememberTheme(nextCover, color)
      }).catch(() => {})
      for (const size of lyricsOpen ? [128, 640] as const : [128] as const) {
        const src = sizedCoverUrl(nextCover, size)
        if (src) new Image().src = src
      }
    }, 4000)
    return () => clearTimeout(timer)
  }, [cover, lyricsOpen, nextCover])

  return theme
}
