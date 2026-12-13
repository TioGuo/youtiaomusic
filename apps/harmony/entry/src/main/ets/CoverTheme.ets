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
  lightColor: string
}

export const DEFAULT_PALETTE: CoverPalette = {
  accent: '#FF9EAD',
  glowTop: '#4A2438',
  glowMid: '#21121C',
  glassTint: '#5A2C1D28',
  dockTint: '#7A1A151D',
  lightColor: '#66FF9EAD'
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

  // Keep monochrome or very dim covers refined with warm rose-plum highlights.
  if (spread < 18 && maxC < 52) {
    return DEFAULT_PALETTE
  }

  // Boost saturation and luminance gently for high-contrast dark glass accent.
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

  // Deep atmospheric tones for background aurora & liquid glass tint.
  const topScale = 0.42
  const midScale = 0.2
  const gr = red * topScale + 16
  const gg = green * topScale + 14
  const gb = blue * topScale + 20

  const mr = red * midScale + 11
  const mg = green * midScale + 10
  const mb = blue * midScale + 14

  return {
    accent: rgbHex(ar, ag, ab),
    glowTop: rgbHex(gr, gg, gb),
    glowMid: rgbHex(mr, mg, mb),
    glassTint: argbHex(102, gr * 0.85, gg * 0.85, gb * 0.85),
    dockTint: argbHex(132, mr * 0.9, mg * 0.9, mb * 0.9),
    lightColor: argbHex(110, ar, ag, ab)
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
