import assert from 'node:assert/strict'
import test from 'node:test'
import { activeDynamicCover, crossfadeAlpha, dynamicCoverOf, loopCrossfadeWindow } from '../src/shared/dynamic-cover.ts'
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

test('dynamic cover loop crossfade window and cosine curve stay bounded', () => {
  assert.equal(loopCrossfadeWindow(1.2), 0)
  assert.equal(loopCrossfadeWindow(Number.NaN), 0)
  assert.equal(loopCrossfadeWindow(2.0), 0.85)
  assert.equal(loopCrossfadeWindow(8.0), 2.2)
  assert.equal(crossfadeAlpha(2.3, 2.2), 0)
  assert.equal(Math.round(crossfadeAlpha(1.1, 2.2) * 1000) / 1000, 0.5)
  assert.equal(crossfadeAlpha(0, 2.2), 1)
})
