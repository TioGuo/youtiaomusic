export function neteaseMedia(value: unknown): string | null {
  if (typeof value !== 'string' || value.length > 4096) return null
  try {
    const url = new URL(value)
    const allowedHost = ['music.126.net', 'music.163.com'].some(
      host => url.hostname === host || url.hostname.endsWith('.' + host),
    ) || url.hostname.endsWith('.126.net') || url.hostname.endsWith('.127.net') || url.hostname.endsWith('.163.com')
    if (!allowedHost || !['http:', 'https:'].includes(url.protocol) || url.username || url.password || url.port) return null
    url.protocol = 'https:'
    return url.href
  } catch {
    return null
  }
}
