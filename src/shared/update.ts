import type { UpdateInfo } from './music'

function versionParts(value: string): number[] {
  const match = value.trim().replace(/^v/i, '').match(/\d+(?:\.\d+)*/)
  return (match?.[0] ?? '0').split('.').map(part => Number(part) || 0)
}

export function compareVersions(left: string, right: string): number {
  const a = versionParts(left)
  const b = versionParts(right)
  const length = Math.max(a.length, b.length)
  for (let index = 0; index < length; index += 1) {
    const delta = (a[index] ?? 0) - (b[index] ?? 0)
    if (delta) return delta > 0 ? 1 : -1
  }
  return 0
}

export function parseGitHubRelease(value: unknown, currentVersion: string): UpdateInfo | null {
  if (!value || typeof value !== 'object') return null
  const release = value as Record<string, unknown>
  const tag = typeof release.tag_name === 'string' ? release.tag_name : ''
  const latestVersion = tag.replace(/^v/i, '').trim()
  const releaseUrl = typeof release.html_url === 'string' ? release.html_url : ''
  if (!latestVersion || !releaseUrl || compareVersions(latestVersion, currentVersion) <= 0) return null
  return {
    currentVersion,
    latestVersion,
    releaseUrl,
    releaseName: typeof release.name === 'string' && release.name.trim() ? release.name.trim() : `v${latestVersion}`,
    publishedAt: typeof release.published_at === 'string' ? release.published_at : null,
  }
}
