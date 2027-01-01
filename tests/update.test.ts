import assert from 'node:assert/strict'
import test from 'node:test'
import { compareVersions, parseGitHubRelease } from '../src/shared/update.ts'

test('update version comparison handles v prefixes and missing patch parts', () => {
  assert.equal(compareVersions('v0.2.42', '0.2.42'), 0)
  assert.equal(compareVersions('0.2.43', '0.2.42'), 1)
  assert.equal(compareVersions('0.2.4', '0.2.42'), -1)
})

test('GitHub releases are only surfaced when newer than the running version', () => {
  const release = parseGitHubRelease({
    tag_name: 'v0.2.43',
    html_url: 'https://github.com/TioGuo/youtiaomusic/releases/tag/v0.2.43',
    name: '油条音乐 v0.2.43',
    published_at: '2027-01-01T00:00:00Z',
  }, '0.2.42')
  assert.equal(release?.latestVersion, '0.2.43')
  assert.equal(parseGitHubRelease({ tag_name: 'v0.2.42', html_url: 'https://github.com/TioGuo/youtiaomusic/releases/tag/v0.2.42' }, '0.2.42'), null)
})
