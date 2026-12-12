import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { MixStreams, streamSegment } from '../src/main/mix-assets.ts'

test('only unrestricted streams returned to the same account can be segmented', () => {
  const registry = new MixStreams()
  const url = 'https://example.music.126.net/audio.mp3'
  assert.equal(registry.allows(url), false)
  registry.remember({ url, quality: null, trial: null }, '1')
  assert.equal(registry.allows(url, '1'), true)
  assert.equal(registry.allows(url, '2'), false)
  assert.equal(registry.allows(url + '?other', '1'), false)
  registry.remember({ url, quality: null, trial: { startSeconds: 10, endSeconds: 30 } }, '1')
  assert.equal(registry.allows(url, '1'), false)
})

test('segment ranges cover only the requested edge, preserving FLAC stream information', async () => {
  const source = Buffer.alloc(4000000)
  source.write('fLaC')
  source.writeUInt32BE(34, 4)
  source[source.length - 1] = 123
  const requests: string[] = []
  const read = async (_url: string, init: RequestInit) => {
    const range = new Headers(init.headers).get('Range')!
    requests.push(range)
    const [start, end] = range.slice(6).split('-').map(Number)
    return new Response(source.subarray(start, end + 1), {
      status: 206, headers: { 'Content-Range': 'bytes ' + range.slice(6) + '/' + source.length },
    })
  }
  const head = await streamSegment('audio', 'head', 180, read)
  assert.deepEqual(head, source.subarray(0, 1000000))
  const tail = await streamSegment('audio', 'tail', 180, read)
  assert.equal(tail?.length, 1000042)
  assert.equal(tail?.[4], 128)
  assert.equal(tail?.at(-1), 123)
  assert.deepEqual(requests, ['bytes=0-65535', 'bytes=65536-999999', 'bytes=0-65535', 'bytes=3000000-3999999'])
})

test('ignore short songs and refuse complete, incorrect or truncated responses', async () => {
  const complete = async () => new Response('full')
  assert.equal(await streamSegment('audio', 'head', 20, complete), null)
  await assert.rejects(streamSegment('audio', 'tail', 180, complete), /range/)
  for (const start of [0, 1]) {
    const read = async () => new Response('partial', {
      status: 206, headers: { 'Content-Range': 'bytes ' + start + '-65535/4000000' },
    })
    await assert.rejects(streamSegment('audio', 'head', 180, read), /range|Incomplete/)
  }
})
