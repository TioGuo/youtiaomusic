import { http } from '@kit.NetworkKit'
import { image } from '@kit.ImageKit'
import { effectKit } from '@kit.ArkGraphics2D'
import { mediaUrl } from './Catalog'

export interface CoverPalette {
  accent: string
  glowTop: string
  glowMid: string
  glassTint: string
  dockTint: string
  sheetTint: string
  lightColor: string
  lightAccent: string
  lightGlowTop: string
  lightGlowMid: string
  lightGlassTint: string
  lightDockTint: string
  lightSheetTint: string
  lightGlowShadow: string
}

export const DEFAULT_PALETTE: CoverPalette = {
  accent: '#FF9EAD',
  glowTop: '#4A2438',
  glowMid: '#21121C',
  glassTint: '#CC231A26',
  dockTint: '#D817131D',
  sheetTint: '#EB16121C',
  lightColor: '#66FF9EAD',
  lightAccent: '#D63E62',
  lightGlowTop: '#F7E0E7',
  lightGlowMid: '#F6F0F3',
  lightGlassTint: '#E6FAF6F8',
  lightDockTint: '#EEFCFAFC',
  lightSheetTint: '#F7FCFBFC',
  lightGlowShadow: '#44D63E62'
}

const paletteCache = new Map<string, CoverPalette>()

function clampByte(value: number): number {
  return Math.max(0, Math.min(255, Math.round(value)))
}

function toHexByte(value: number): string {
  const hex = clampByte(value).toString(16)
  return hex.length < 2 ? '0' + hex : hex
}

function rgbHex(r: number, g: number, b: number): string {
  return '#' + toHexByte(r) + toHexByte(g) + toHexByte(b)
}

function argbHex(a: number, r: number, g: number, b: number): string {
  return '#' + toHexByte(a) + toHexByte(r) + toHexByte(g) + toHexByte(b)
}

function buildPaletteFromRgb(red: number, green: number, blue: number): CoverPalette {
  const maxC = Math.max(red, green, blue)
  const minC = Math.min(red, green, blue)
  const spread = maxC - minC

  if (spread < 18 && maxC < 52) {
    return DEFAULT_PALETTE
  }

  const avg = (red + green + blue) / 3
  const satBoost = spread < 40 ? 1.35 : 1.2
  let ar = avg + (red - avg) * satBoost
  let ag = avg + (green - avg) * satBoost
  let ab = avg + (blue - avg) * satBoost
  const peak = Math.max(ar, ag, ab, 1)
  if (peak < 215) {
    const scale = 225 / peak
    ar *= scale
    ag *= scale
    ab *= scale
  }
  ar = ar * 0.82 + 255 * 0.18
  ag = ag * 0.82 + 255 * 0.18
  ab = ab * 0.82 + 255 * 0.18

  const topScale = 0.42
  const midScale = 0.2
  const gr = red * topScale + 16
  const gg = green * topScale + 14
  const gb = blue * topScale + 20

  const mr = red * midScale + 11
  const mg = green * midScale + 10
  const mb = blue * midScale + 14

  let lar = avg + (red - avg) * 1.32
  let lag = avg + (green - avg) * 1.32
  let lab = avg + (blue - avg) * 1.32
  lar = clampByte(lar)
  lag = clampByte(lag)
  lab = clampByte(lab)
  const luma = 0.299 * lar + 0.587 * lag + 0.114 * lab
  if (luma > 136) {
    const scale = 126 / Math.max(luma, 1)
    lar *= scale
    lag *= scale
    lab *= scale
  } else if (luma < 64) {
    const boost = 76 / Math.max(luma, 1)
    lar = Math.min(220, lar * boost + 12)
    lag = Math.min(220, lag * boost + 12)
    lab = Math.min(220, lab * boost + 12)
  }

  const lgr = red * 0.16 + 255 * 0.84
  const lgg = green * 0.16 + 255 * 0.84
  const lgb = blue * 0.16 + 255 * 0.84

  const lmr = red * 0.06 + 246 * 0.94
  const lmg = green * 0.06 + 246 * 0.94
  const lmb = blue * 0.06 + 248 * 0.94

  return {
    accent: rgbHex(ar, ag, ab),
    glowTop: rgbHex(gr, gg, gb),
    glowMid: rgbHex(mr, mg, mb),
    glassTint: argbHex(206, gr * 0.65, gg * 0.65, gb * 0.65),
    dockTint: argbHex(218, mr * 0.8, mg * 0.8, mb * 0.8),
    sheetTint: argbHex(238, mr * 0.72, mg * 0.72, mb * 0.72),
    lightColor: argbHex(110, ar, ag, ab),
    lightAccent: rgbHex(lar, lag, lab),
    lightGlowTop: rgbHex(lgr, lgg, lgb),
    lightGlowMid: rgbHex(lmr, lmg, lmb),
    lightGlassTint: argbHex(230, red * 0.07 + 237, green * 0.07 + 237, blue * 0.07 + 239),
    lightDockTint: argbHex(238, red * 0.05 + 242, green * 0.05 + 242, blue * 0.05 + 244),
    lightSheetTint: argbHex(247, red * 0.03 + 247, green * 0.03 + 247, blue * 0.03 + 249),
    lightGlowShadow: argbHex(72, lar, lag, lab)
  }
}

export async function extractCoverPalette(rawCoverUrl: string): Promise<CoverPalette> {
  const sized = mediaUrl(rawCoverUrl, 120)
  if (!sized) return DEFAULT_PALETTE
  const cached = paletteCache.get(sized)
  if (cached) return cached

  const task = http.createHttp()
  let imageSource: image.ImageSource | undefined = undefined
  let pixelMap: image.PixelMap | undefined = undefined
  try {
    const response = await task.request(sized, {
      header: { 'Referer': 'https://music.163.com/' },
      connectTimeout: 5000,
      readTimeout: 6000,
      expectDataType: http.HttpDataType.ARRAY_BUFFER
    })
    if (response.responseCode !== 200) {
      return DEFAULT_PALETTE
    }
    const buffer = response.result as ArrayBuffer
    imageSource = image.createImageSource(buffer)
    pixelMap = await imageSource.createPixelMap({
      desiredSize: { width: 48, height: 48 }
    })
    const picker = await effectKit.createColorPicker(pixelMap)
    const color = picker.getMainColorSync()
    const palette = buildPaletteFromRgb(color.red, color.green, color.blue)
    if (paletteCache.size >= 64) {
      const firstKey = paletteCache.keys().next().value as string | undefined
      if (firstKey) paletteCache.delete(firstKey)
    }
    paletteCache.set(sized, palette)
    return palette
  } catch {
    return DEFAULT_PALETTE
  } finally {
    task.destroy()
    if (pixelMap) {
      pixelMap.release().catch(() => {})
    }
    if (imageSource) {
      imageSource.release().catch(() => {})
    }
  }
}
