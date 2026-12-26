import { strict as assert } from 'node:assert'
import { mkdtemp, readdir, rm, utimes, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { DiskCache } from '../src/main/disk-cache.ts'
import { CommunityIndex, fetchCommunityLyrics, parseIndex } from '../src/main/lyrics.ts'
import type { Track } from '../src/shared/music.ts'

const xml = '<tt><body><div><p begin="1s">test</p></div></body></tt>'
const track: Track = {
  id: '1343244644', title: 'Non-Stop', album: 'Hamilton', durationMs: 385438, cover: null,
  artists: [{ id: null, name: 'Leslie Odom Jr.' }],
}

function line(file: string, meta: Record<string, string[]>) {
  return JSON.stringify({ rawLyricFile: file, metadata: Object.entries(meta) })
}

const indexText = [
  line('100-a.ttml', { musicName: ['Non-Stop'], artists: ['Leslie Odom Jr.'], album: ['Hamilton'], ncmMusicId: ['35804621'] }),
  line('200-b.ttml', { musicName: ['Non-Stop'], artists: ['Leslie Odom Jr.'], album: ['Hamilton'], ncmMusicId: ['35804621'] }),
  line('../escape.ttml', { musicName: ['Bad'], artists: ['Nobody'] }),
  line('300-c.ttml', { musicName: ['Unlinked (feat. Someone)'], artists: ['Leslie Odom Jr.'], album: ['Hamilton'] }),
].join('\n')

async function temporaryCache(t: { after: (fn: () => Promise<void>) => void }, maxBytes = 1024 * 1024) {
  const directory = await mkdtemp(join(tmpdir(), 'youtiao-cache-'))
  t.after(() => rm(directory, { recursive: true, force: true }))
  return { directory, cache: new DiskCache(directory, maxBytes) }
}

test('the AMLL index keeps the newest file per ID, groups titles and rejects unsafe filenames', () => {
  const index = parseIndex(indexText)
  assert.equal(index.byId.get('35804621')?.filename, '200-b.ttml')
  assert.deepEqual(index.byTitle.get('nonstop')?.map(entry => entry.filename), ['100-a.ttml', '200-b.ttml'])
  assert.equal(index.byTitle.get('unlinked')?.[0].filename, '300-c.ttml')
  assert.equal(index.byTitle.has('bad'), false)
  assert.throws(() => parseIndex('\n'))
})

test('disk cache reads fresh entries, ignores expired or oversized ones and prunes the oldest', async t => {
  const { directory, cache } = await temporaryCache(t)
  await cache.write('a', '123456')
  assert.equal((await cache.read('a', 60_000, 100))?.toString(), '123456')
  assert.equal(await cache.read('a', 60_000, 3), undefined)
  assert.equal(await cache.read('a', 0, 100), undefined)
  assert.equal(await cache.read('missing', 60_000, 100), undefined)
  const [older] = await readdir(directory)
  const old = new Date(Date.now() - 120_000)
  await utimes(join(directory, older), old, old)
  await cache.write('b', '7890ab')
  // 另开一个容量更小的实例，避免和写入时触发的后台清理竞争。
  // biome-ignore lint/complexity/useLiteralKeys: unit test invokes private prune helper directly
  await new DiskCache(directory, 10)['prune']()
  const remaining = await readdir(directory)
  assert.equal(remaining.length, 1)
  assert.equal(remaining.includes(older), false)
  assert.equal(await cache.read('a', 60_000, 100), undefined)
  assert.equal((await cache.read('b', 60_000, 100))?.toString(), '7890ab')
})

test('a zero TTL bypasses disk even when the file timestamp is ahead of the clock', async t => {
  const { directory, cache } = await temporaryCache(t)
  await cache.write('a', 'fresh')
  const [file] = await readdir(directory)
  const ahead = new Date(Date.now() + 10_000)
  await utimes(join(directory, file), ahead, ahead)
  assert.equal(await cache.read('a', 0, 100), undefined)
  assert.equal((await cache.read('a', 60_000, 100))?.toString(), 'fresh')
})

test('the AMLL index loads from disk on later launches without downloading again', async t => {
  const { cache } = await temporaryCache(t)
  const handler = t.mock.method(globalThis, 'fetch', async (url: string) => {
    assert.match(url, /raw-lyrics-index\.jsonl$/)
    return new Response(indexText)
  })
  const first = new CommunityIndex()
  await first.refresh(cache)
  assert.equal(first.current?.byId.get('35804621')?.filename, '200-b.ttml')
  assert.equal(handler.mock.callCount(), 1)

  const later = new CommunityIndex()
  await later.refresh(cache)
  assert.equal(later.current?.byId.size, 1)
  assert.equal(handler.mock.callCount(), 1)
})

test('a damaged index on disk is downloaded again', async t => {
  const { directory, cache } = await temporaryCache(t)
  await cache.write('amll-index-v1', 'not json')
  const [file] = await readdir(directory)
  await writeFile(join(directory, file), 'not json')
  t.mock.method(globalThis, 'fetch', async () => new Response(indexText))
  const index = new CommunityIndex()
  await index.refresh(cache)
  assert.equal(index.current?.byTitle.size, 2)
})

test('local index matches skip the AMLL search API', async t => {
  const { cache } = await temporaryCache(t)
  await cache.write('amll-index-v1', indexText)
  const index = new CommunityIndex()
  await index.refresh(cache)
  const requests: string[] = []
  t.mock.method(globalThis, 'fetch', async (input: string) => {
    requests.push(new URL(input).pathname)
    if (input.includes('/ncm-lyrics/')) return new Response(null, { status: 404 })
    if (input.includes('/raw-lyrics/')) return new Response(xml)
    assert.fail('unexpected request ' + input)
  })
  // ID 已在索引中，直接读取对应文件。
  assert.equal(await fetchCommunityLyrics('35804621', async () => assert.fail('unexpected lookup'), index), xml)
  assert.ok(requests.at(-1)?.endsWith('/raw-lyrics/200-b.ttml'))
  // 没有网易云 ID 的投稿按歌名和艺人唯一匹配。
  const unlinked = { ...track, title: 'Unlinked' }
  assert.equal(await fetchCommunityLyrics(track.id, async () => [unlinked], index, unlinked), xml)
  assert.ok(requests.at(-1)?.endsWith('/raw-lyrics/300-c.ttml'))
  assert.equal(requests.some(path => path.includes('/search')), false)
})
