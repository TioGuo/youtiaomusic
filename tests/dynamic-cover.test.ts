import assert from 'node:assert/strict'
import test from 'node:test'
import { dynamicCoverOf } from '../src/shared/dynamic-cover.ts'
import { neteaseMedia } from '../src/shared/netease-media.ts'

test('dynamic cover extracts NetEase video URLs from supported response shapes', () => {
  const url = 'https://vodkgeyttp9.vod.126.net/cover/song.mp4'
  assert.equal(dynamicCoverOf({ data: { url } }), url)
  assert.equal(dynamicCoverOf({ result: { dynamicCoverUrl: url } }), url)
  assert.equal(dynamicCoverOf({ data: { cover: { videoUrl: url } } }), url)
})

test('dynamic cover rejects non-NetEase URLs', () => {
  assert.equal(dynamicCoverOf({ data: { url: 'https://example.com/song.mp4' } }), null)
  assert.equal(neteaseMedia('https://vodkgeyttp9.vod.126.net/cover/song.mp4'), 'https://vodkgeyttp9.vod.126.net/cover/song.mp4')
})
