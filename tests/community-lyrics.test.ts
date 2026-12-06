import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { fetchCommunityLyrics } from '../src/main/lyrics.ts'
import type { Track } from '../src/shared/music.ts'

const xml = '<tt><body><div><p begin="1s">test</p></div></body></tt>'
const album = 'Hamilton (Original Broadway Cast Recording)'
const original: Track = {
  id: '1343244644', title: 'Non-Stop', album, durationMs: 385438, cover: null,
  artists: [{ id: null, name: 'Renée Elise Goldsberry' }, { id: null, name: 'Leslie Odom Jr.' }],
}
const match = {
  musicNames: ['Non-Stop'], albumNames: [album],
  artistNames: ['Leslie Odom Jr.', 'Renee Elise Goldsberry'],
  ncmMusicIds: ['35804621'], filename: '1770746682697-42143735-NkOkard2.ttml',
}

test('AMLL exact ID skips fallback and track lookup', async t => {
  const handler = t.mock.method(globalThis, 'fetch', async (url: string) => {
    assert.match(url, /\/ncm-lyrics\/35804621\.ttml$/)
    return new Response(xml)
  })
  assert.equal(await fetchCommunityLyrics('35804621', async () => assert.fail('unexpected metadata lookup')), xml)
  assert.equal(handler.mock.callCount(), 1)
})

test('AMLL looks up the same recording under a different NetEase ID and rejects other editions', async t => {
  const expectedTitle = 'Non-Stop'
  let aliasDuration = 388438
  const lookups: string[][] = []
  async function tracksById(ids: string[]) {
    lookups.push(ids)
    return ids.map(id => id === original.id ? original : { ...original, id, durationMs: aliasDuration })
  }
  const handler = t.mock.method(globalThis, 'fetch', async (input: string) => {
    const url = new URL(input)
    if (url.pathname.includes('/ncm-lyrics/')) return new Response(null, { status: 404 })
    if (url.host === 'api.amll.dev') {
      assert.equal(url.searchParams.get('musicName'), expectedTitle)
      assert.equal(url.searchParams.has('albumName'), false)
      return Response.json({ data: { items: [
        { ...match, artistNames: ['Another performer'], ncmMusicIds: ['9'] },
        { ...match, albumNames: ['Reissue'] },
      ] } })
    }
    assert.ok(url.pathname.endsWith('/raw-lyrics/' + match.filename))
    return new Response(xml)
  })

  assert.equal(await fetchCommunityLyrics(original.id, tracksById), null)
  assert.equal(handler.mock.callCount(), 2)
  aliasDuration = original.durationMs
  assert.equal(await fetchCommunityLyrics(original.id, tracksById), xml)
  assert.deepEqual(lookups, [[original.id], ['35804621'], [original.id], ['35804621']])
})

test('AMLL uses a unique title and artist match when the lyric has no NetEase ID', async t => {
  let ambiguous = false
  const unlinked = { ...match, ncmMusicIds: [], albumNames: [] }
  t.mock.method(globalThis, 'fetch', async (input: string) => {
    if (input.includes('/ncm-lyrics/')) return new Response(null, { status: 404 })
    if (input.includes('/search?')) return Response.json({
      data: { items: ambiguous ? [unlinked, { ...unlinked, filename: 'alternate.ttml' }] : [unlinked] },
    })
    return new Response(xml)
  })
  assert.equal(await fetchCommunityLyrics(original.id, async () => [original]), xml)
  ambiguous = true
  assert.equal(await fetchCommunityLyrics(original.id, async () => [original]), null)
})
