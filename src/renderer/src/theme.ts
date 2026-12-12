import { useEffect, useLayoutEffect, useState } from 'react'

export const themePreferences = {
  system: '跟随系统',
  light: '浅色',
  dark: '深色',
} as const

export type ThemePreference = keyof typeof themePreferences
export type ResolvedTheme = 'light' | 'dark'

const themeStorageKey = 'youtiao-theme-preference'

export function parseThemePreference(value: unknown): ThemePreference {
  return typeof value === 'string' && Object.hasOwn(themePreferences, value)
    ? value as ThemePreference
    : 'system'
}

export function resolveTheme(preference: ThemePreference, systemPrefersLight: boolean): ResolvedTheme {
  if (preference === 'light' || preference === 'dark') return preference
  return systemPrefersLight ? 'light' : 'dark'
}

function readThemePreference(): ThemePreference {
  try {
    return parseThemePreference(localStorage.getItem(themeStorageKey))
  } catch {
    return 'system'
  }
}

function readSystemPrefersLight(): boolean {
  try {
    return typeof window !== 'undefined' && typeof window.matchMedia === 'function'
      && window.matchMedia('(prefers-color-scheme: light)').matches
  } catch {
    return false
  }
}

export function useColorScheme() {
  const [preference, setPreferenceState] = useState<ThemePreference>(readThemePreference)
  const [systemLight, setSystemLight] = useState<boolean>(readSystemPrefersLight)
  const resolved = resolveTheme(preference, systemLight)

  useEffect(() => {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return
    const query = window.matchMedia('(prefers-color-scheme: light)')
    const sync = () => setSystemLight(query.matches)
    sync()
    query.addEventListener('change', sync)
    return () => query.removeEventListener('change', sync)
  }, [])

  useLayoutEffect(() => {
    document.documentElement.dataset.theme = resolved
    document.documentElement.style.colorScheme = resolved
  }, [resolved])

  function setPreference(next: ThemePreference) {
    setPreferenceState(next)
    try { localStorage.setItem(themeStorageKey, next) } catch { /* 无法持久化时仍应用当前主题。 */ }
  }

  return { preference, resolved, setPreference }
}
