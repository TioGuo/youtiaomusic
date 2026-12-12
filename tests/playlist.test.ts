import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { writePlaylistTracks } from '../src/main/playlist-edits.ts'
import { resolveSelection } from '../src/renderer/src/playlist-selection.ts'
import { appendQueue, emptyQueue, extendQueue, replaceQueue } from '../src/renderer/src/player-logic.ts'
import type { Track } from '../src/shared/music.ts'

const ids = Array.from({ length: 205 }, (_, index) => String(index + 1))

function song(id: string): Track {
  return { id, title: id, artists: [], album: '', cover: null, durationMs: 1000 }
}

test('save skips existing and duplicate tracks and writes in batches of 100', async () => {
  const batches: string[][] = []
  const result = await writePlaylistTracks([...ids, '10'], 'add', new Set(['1', '3']), async batch => {
    batches.push(batch)
    return 'ok'
  })
  assert.deepEqual(batches.map(batch => batch.length), [100, 100, 3])
  assert.deepEqual(batches.flat(), ids.filter(id => id !== '1' && id !== '3'))
  assert.deepEqual(result, { changed: 203, skipped: 2 })
})

test('a duplicate response only confirms a single song, never the entire batch', async () => {
  const write = async () => 'exists' as const
  assert.deepEqual(await writePlaylistTracks(['1'], 'add', new Set(), write), { changed: 0, skipped: 1 })
  await assert.rejects(writePlaylistTracks(ids, 'add', new Set(), write), /歌单内容已变化/)
})

test('a failed removal stops later batches and reports confirmed progress', async () => {
  let calls = 0
  await assert.rejects(writePlaylistTracks(ids, 'del', new Set(ids), async () => {
    if (++calls === 2) throw new Error('断网')
    return 'ok'
  }), /已移除 100 首.*断网/)
  assert.equal(calls, 2)
})

test('select all fetches missing pages in order and tolerates unavailable songs', async () => {
  const requests: string[][] = []
  const songs = await resolveSelection(ids, ids.slice(0, 30).map(song), async batch => {
    requests.push(batch)
    return batch.filter(id => id !== '45').map(song).reverse()
  })
  assert.deepEqual(requests, [ids.slice(30, 130), ids.slice(130)])
  assert.deepEqual(songs.map(track => track.id), ids.filter(id => id !== '45'))
})

test('batch enqueue preserves current playback, unique keys and source pagination', () => {
  const queue = replaceQueue(emptyQueue, [song('a')], 0)
  const result = extendQueue(appendQueue(queue, [song('1'), song('2')]), [song('b')])
  assert.deepEqual(result.entries.map(entry => entry.track.id), ['a', 'b', '1', '2'])
  assert.equal(result.entries[result.index], queue.entries[0])
  assert.equal(new Set(result.entries.map(entry => entry.key)).size, 4)
})
