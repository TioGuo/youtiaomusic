import { strict as assert } from 'node:assert'
import { createHash } from 'node:crypto'
import { test } from 'node:test'
import { BeatModelStore, MixStreams, streamSegment } from '../src/main/mix-assets.ts'
import type { BeatModelStatus } from '../src/shared/music'

function modelFixture() {
  const files = ['abc', '1234567'].map(data => [
    data, data.length, createHash('sha256').update(data).digest('hex'),
  ] as const)
  const saved = new Map<string, Buffer<ArrayBuffer>>()
  const cache = {
    async read(key: string) { return saved.get(key) },
    async write(key: string, data: Buffer | string) { saved.set(key, Buffer.from(data)) },
  }
  const history: BeatModelStatus[] = []
  const requests: string[] = []
  const store = (respond: (file: string) => Response) => new BeatModelStore(cache, async url => {
    const file = url.split('/').at(-1)!
    requests.push(file)
    return respond(file)
  }, status => history.push(status), files)
  return { files, cache, saved, history, requests, store }
}

test('settings checks real model hashes offline and counts only valid cached files', async () => {
  const { files, saved, requests, store } = modelFixture()
  const models = store(() => assert.fail('unexpected network access'))
  assert.deepEqual(await models.status(), { state: 'missing', received: 0, total: 10 })
  saved.set(files[0][2], Buffer.from('bad'))
  saved.set(files[1][2], Buffer.from('1234567'))
  assert.deepEqual(await models.status(), { state: 'missing', received: 7, total: 10 })
  saved.set(files[0][2], Buffer.from('abc'))
  assert.deepEqual(await models.status(), { state: 'ready', received: 10, total: 10 })
  assert.deepEqual(requests, [])
})

test('cachedOnly returns null offline when missing and returns verified files once cached', async () => {
  const { files, saved, requests, store } = modelFixture()
  const models = store(() => assert.fail('cachedOnly must never fetch from network'))
  assert.equal(await models.cachedOnly(), null)
  saved.set(files[0][2], Buffer.from('abc'))
  assert.equal(await models.cachedOnly(), null)
  saved.set(files[1][2], Buffer.from('1234567'))
  assert.deepEqual((await models.cachedOnly())?.map(file => file.toString()), ['abc', '1234567'])
  assert.deepEqual(requests, [])
})

test('manual and playback downloads share byte progress and verify both files before reporting ready', async () => {
  const { store, requests, history } = modelFixture()
  let finish!: () => void
  const pending = new Promise<void>(resolve => { finish = resolve })
  let started!: () => void
  const streaming = new Promise<void>(resolve => { started = resolve })
  const models = store(file => new Response(new ReadableStream({
    async start(controller) {
      controller.enqueue(Buffer.from(file.slice(0, 2)))
      if (file.length > 3) {
        started()
        await pending
      }
      controller.enqueue(Buffer.from(file.slice(2)))
      controller.close()
    },
  })))
  const first = models.load()
  assert.equal(first, models.load())
  await streaming
  await new Promise(resolve => setImmediate(resolve))
  assert.deepEqual(await models.status(), { state: 'downloading', received: 5, total: 10 })
  finish()
  assert.deepEqual((await first)?.map(file => file.toString()), ['abc', '1234567'])
  assert.deepEqual(history.slice(-2).map(entry => entry.state), ['verifying', 'ready'])
  assert.deepEqual(history.map(entry => entry.received), [0, 2, 4, 5, 10, 10])
  const reopened = store(() => assert.fail('already downloaded'))
  assert.equal((await reopened.status()).state, 'ready')
  await reopened.load()
  assert.deepEqual(requests, ['abc', '1234567'])
})

test('a corrupt transfer can retry without fetching the verified file again', async () => {
  const { store, requests, history } = modelFixture()
  let corrupt = true
  const models = store(file => new Response(file === 'abc' && corrupt ? 'bad' : file))
  assert.equal(await models.load(), null)
  assert.equal(history.some(status => status.state === 'ready'), false)
  assert.deepEqual(await models.status(), { state: 'failed', received: 7, total: 10 })
  corrupt = false
  await models.load()
  assert.equal((await models.status()).state, 'ready')
  assert.deepEqual(requests, ['abc', '1234567', 'abc'])
})

test('a failed disk write never shows a downloaded model', async () => {
  const { store, cache, history } = modelFixture()
  cache.write = async () => {}
  const models = store(file => new Response(file))
  assert.equal(await models.load(), null)
  assert.equal(history.at(-1)?.state, 'failed')
  assert.equal(history.some(status => status.state === 'ready'), false)
})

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
