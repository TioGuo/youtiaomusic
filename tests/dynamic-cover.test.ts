import assert from 'node:assert/strict'
import test from 'node:test'
import { activeDynamicCover, dynamicCoverOf } from '../src/shared/dynamic-cover.ts'
import { neteaseMedia } from '../src/shared/netease-media.ts'

test('dynamic cover extracts NetEase video URLs from supported response shapes', () => {
  const url = 'https://vodkgeyttp9.vod.126.net/cover/song.mp4'
  const dcover = 'http://dcover.music.126.net/cover/2112196350.mp4?wsSecret=abc&wsTime=123'
  assert.equal(dynamicCoverOf({ code: 200, data: { height: 0, width: 0, needTransition: true, videoPlayUrl: dcover } }), 'https://dcover.music.126.net/cover/2112196350.mp4?wsSecret=abc&wsTime=123')
  assert.equal(dynamicCoverOf({ data: { url } }), url)
  assert.equal(dynamicCoverOf({ result: { dynamicCoverUrl: url } }), url)
  assert.equal(dynamicCoverOf({ data: { cover: { videoUrl: url } } }), url)
})

test('dynamic cover rejects non-NetEase URLs', () => {
  assert.equal(dynamicCoverOf({ data: { url: 'https://example.com/song.mp4' } }), null)
  assert.equal(neteaseMedia('https://vodkgeyttp9.vod.126.net/cover/song.mp4'), 'https://vodkgeyttp9.vod.126.net/cover/song.mp4')
  assert.equal(neteaseMedia('http://nosdn.127.net/cover/song.mp4'), 'https://nosdn.127.net/cover/song.mp4')
})

test('dynamic cover reverts to static artwork when paused', () => {
  const url = 'https://dcover.music.126.net/cover/2112196350.mp4'
  assert.equal(activeDynamicCover(url, true), url)
  assert.equal(activeDynamicCover(url, false), null)
  assert.equal(activeDynamicCover(null, true), null)
})
