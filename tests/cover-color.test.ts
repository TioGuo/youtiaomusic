import assert from 'node:assert/strict'
import { mkdtemp, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { createCoverStore } from '../src/main/cover-theme.ts'
import { DiskCache } from '../src/main/disk-cache.ts'
import { coverColorFromBitmap, sizedCoverUrl } from '../src/shared/cover-color.ts'

function pixels(...groups: [count: number, red: number, green: number, blue: number, alpha?: number][]) {
  return Uint8Array.from(groups.flatMap(([count, red, green, blue, alpha = 255]) =>
    Array.from({ length: count }, () => [blue, green, red, alpha]).flat(),
  ))
}

test('cover colors follow dominant color and ignore grayscale backgrounds', () => {
  assert.equal(coverColorFromBitmap(pixels([90, 14, 14, 14], [12, 20, 90, 230], [4, 240, 35, 20])), '#145ae6')
  assert.equal(coverColorFromBitmap(pixels([60, 240, 240, 240], [17, 222, 35, 60], [5, 30, 170, 100])), '#de233c')
})

test('monochrome, transparent and nearly black covers keep the default theme', () => {
  assert.equal(coverColorFromBitmap(pixels([80, 170, 170, 170], [8, 230, 10, 25, 10], [6, 22, 36, 12])), null)
  assert.equal(coverColorFromBitmap(new Uint8Array()), null)
})

test('cover URLs request matching NetEase thumbnail dimensions over HTTPS', () => {
  assert.equal(sizedCoverUrl('http://p3.music.126.net/abc/123.jpg#frag', 128), 'https://p3.music.126.net/abc/123.jpg?param=128y128')
  assert.equal(sizedCoverUrl('https://p4.music.126.net/abc/123.jpg?param=50y50', 640), 'https://p4.music.126.net/abc/123.jpg?param=640y640')
  assert.equal(sizedCoverUrl('data:image/png;base64,AAAA', 128), 'data:image/png;base64,AAAA')
  assert.equal(sizedCoverUrl(null, 128), null)
})

test('cover store persists theme colors, monochrome results and album artwork on disk without caching failures', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'youtiao-covers-'))
  t.after(() => rm(directory, { recursive: true, force: true }))
  const disk = new DiskCache(directory, 1024 * 1024)

  let online = false
  let monochrome = false
  let requests = 0
  const fetcher = async (url: string) => {
    requests++
    if (!online) throw new Error('offline')
    return new Response(Buffer.from(url), { headers: { 'content-type': 'image/jpeg' } })
  }
  const decode = () => ({
    smallBitmap: () => monochrome ? pixels([80, 160, 160, 160]) : pixels([90, 14, 14, 14], [12, 20, 90, 230]),
    toArtworkJpeg: () => Buffer.from('jpeg-640'),
  })

  const first = createCoverStore(disk, decode, fetcher)
  const blueCover = 'https://p3.music.126.net/blue/cover.jpg'
  const grayCover = 'https://p3.music.126.net/gray/cover.jpg'

  // 离线失败不写入缓存，恢复联网后可正常获取。
  assert.equal(await first.coverTheme(blueCover), null)
  assert.equal(await first.albumArtwork(blueCover), null)
  assert.equal(requests, 2)

  online = true
  assert.equal(await first.coverTheme(blueCover), '#145ae6')
  assert.deepEqual(await first.albumArtwork(blueCover), Buffer.from('jpeg-640'))
  monochrome = true
  assert.equal(await first.coverTheme(grayCover), null)
  assert.equal(requests, 5)

  // 重启后的新实例直接命中磁盘缓存，不再发起网络请求。
  online = false
  const restarted = createCoverStore(disk, () => assert.fail('unexpected decode'), async () => assert.fail('unexpected fetch'))
  assert.equal(await restarted.coverTheme('https://p1.music.126.net/blue/cover.jpg'), '#145ae6')
  assert.equal(await restarted.coverTheme(grayCover), null)
  assert.deepEqual(await restarted.albumArtwork(blueCover), Buffer.from('jpeg-640'))
})
