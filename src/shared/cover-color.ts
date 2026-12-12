export function coverColorFromBitmap(bitmap: Uint8Array): string | null {
  const groups = Array.from({ length: 12 }, () => ({ weight: 0, red: 0, green: 0, blue: 0 }))

  // Windows nativeImage exposes BGRA pixels.
  for (let index = 0; index + 3 < bitmap.length; index += 4) {
    const blue = bitmap[index]
    const green = bitmap[index + 1]
    const red = bitmap[index + 2]
    const high = Math.max(red, green, blue)
    const spread = high - Math.min(red, green, blue)
    if (bitmap[index + 3] < 192 || high < 45 || spread < 24) continue

    const hue = high === red ? (green - blue) / spread
      : high === green ? 2 + (blue - red) / spread
        : 4 + (red - green) / spread
    const group = groups[(Math.round(hue * 2) + 12) % 12]
    const weight = Math.min(1, spread / 100) * Math.min(1, high / 130)
    group.weight += weight
    group.red += red * weight
    group.green += green * weight
    group.blue += blue * weight
  }

  const strongest = groups.reduce((best, group) => group.weight > best.weight ? group : best)
  if (strongest.weight < 2) return null
  const channel = (sum: number) => Math.round(sum / strongest.weight).toString(16).padStart(2, '0')
  return '#' + channel(strongest.red) + channel(strongest.green) + channel(strongest.blue)
}

export function sizedCoverUrl(input: string | null | undefined, size: number): string | null {
  if (!input || input.length > 2048) return null
  try {
    const url = new URL(input)
    if (url.hostname === 'music.126.net' || url.hostname.endsWith('.music.126.net')) {
      url.protocol = 'https:'
      url.searchParams.set('param', size + 'y' + size)
      url.hash = ''
      return url.href
    }
    return input
  } catch {
    return null
  }
}
