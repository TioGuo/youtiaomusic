export interface ThemeColors {
  bgPrimary: string
  bgSecondary: string
  bgModal: string
  bgBanner: string
  bgGlassCard: string
  bgGlassDock: string
  bgGlassPill: string
  bgScrimTop: string
  bgScrimMid: string
  bgScrimBottom: string
  surfaceSubtle: string
  surfaceCard: string
  surfaceElevated: string
  surfaceStrong: string
  surfaceSolid: string
  borderSubtle: string
  borderStrong: string
  textPrimary: string
  textBody: string
  textSecondary: string
  textMuted: string
  textFaint: string
  textLyricInactive: string
  textLyricSubtle: string
  onAccent: string
  scrimLight: string
  scrimMedium: string
  scrimHeavy: string
  shadowColor: string
  statusSuccess: string
  statusDanger: string
  statusDangerBg: string
  statusWarning: string
  statusWarningBg: string
  brandAccentFallback: string
}

export const DARK_THEME_COLORS: ThemeColors = {
  bgPrimary: '#0B0A0E',
  bgSecondary: '#0E0C13',
  bgModal: '#EB16131D',
  bgBanner: '#DF181520',
  bgGlassCard: '#B8231E2C',
  bgGlassDock: '#C4211D2B',
  bgGlassPill: '#99221D2B',
  bgScrimTop: '#000B0A0E',
  bgScrimMid: '#CC0B0A0E',
  bgScrimBottom: '#F50B0A0E',
  surfaceSubtle: '#14FFFFFF',
  surfaceCard: '#1CFFFFFF',
  surfaceElevated: '#26FFFFFF',
  surfaceStrong: '#44FFFFFF',
  surfaceSolid: '#221E2A',
  borderSubtle: '#22FFFFFF',
  borderStrong: '#38FFFFFF',
  textPrimary: '#FFFFFF',
  textBody: '#EAE6F2',
  textSecondary: '#C6C0D2',
  textMuted: '#9E98AA',
  textFaint: '#8A8497',
  textLyricInactive: '#78FFFFFF',
  textLyricSubtle: '#56FFFFFF',
  onAccent: '#141018',
  scrimLight: '#55000000',
  scrimMedium: '#99000000',
  scrimHeavy: '#C4000000',
  shadowColor: '#80000000',
  statusSuccess: '#5EDB99',
  statusDanger: '#FF9E9E',
  statusDangerBg: '#28FF5252',
  statusWarning: '#FFD180',
  statusWarningBg: '#28FFB74D',
  brandAccentFallback: '#6E2D4C'
}

export const LIGHT_THEME_COLORS: ThemeColors = {
  bgPrimary: '#F6F6F7',
  bgSecondary: '#F3F2F6',
  bgModal: '#F7FCFBFC',
  bgBanner: '#F2FFFFFF',
  bgGlassCard: '#E4FFFFFF',
  bgGlassDock: '#E8FFFFFF',
  bgGlassPill: '#D6FFFFFF',
  bgScrimTop: '#00F6F6F7',
  bgScrimMid: '#D0F6F6F7',
  bgScrimBottom: '#F6F6F6F7',
  surfaceSubtle: '#0D16161A',
  surfaceCard: '#1216161A',
  surfaceElevated: '#1816161A',
  surfaceStrong: '#2A16161A',
  surfaceSolid: '#E8E6EE',
  borderSubtle: '#1516161A',
  borderStrong: '#2416161A',
  textPrimary: '#16161A',
  textBody: '#1C1A24',
  textSecondary: '#565262',
  textMuted: '#6E6A7A',
  textFaint: '#807C8D',
  textLyricInactive: '#6E16161A',
  textLyricSubtle: '#5816161A',
  onAccent: '#FFFFFF',
  scrimLight: '#1C000000',
  scrimMedium: '#48000000',
  scrimHeavy: '#54000000',
  shadowColor: '#22000000',
  statusSuccess: '#137D4B',
  statusDanger: '#C62828',
  statusDangerBg: '#1FD32F2F',
  statusWarning: '#B26A00',
  statusWarningBg: '#22E69500',
  brandAccentFallback: '#E06D8D'
}

export function resolveThemeColors(isLight: boolean): ThemeColors {
  return isLight ? LIGHT_THEME_COLORS : DARK_THEME_COLORS
}
