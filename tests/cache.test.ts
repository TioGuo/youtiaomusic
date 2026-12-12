import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { MemoryCache } from '../src/main/memory-cache.ts'
import { catalogFor } from '../src/main/catalog.ts'

test('share in-flight work, retry failed loads, expire and evict least recently used data', async t => {
  t.mock.timers.enable({ apis: ['Date'], now: 1000 })
  const cache = new MemoryCache<number | null>(2, 100)
  const first = cache.load('a', async () => 1)
  assert.equal(first, cache.load('a', async () => 2))
  await first
  await cache.load('b', async () => 3)
  assert.equal(await cache.get('a'), 1)
  await cache.load('c', async () => 4)
  assert.equal(cache.get('b'), undefined)
  t.mock.timers.tick(101)
  assert.equal(cache.get('a'), undefined)
  await assert.rejects(cache.load('a', async () => { throw Error('offline') }))
  await cache.load('a', async () => null)
  assert.equal(await cache.load('a', async () => 5), 5)
})

test('edits invalidate playlist pages and late responses cannot cross accounts', async () => {
  const user = { id: '1', name: 'Test', avatar: null, isVip: false }
  const cache = catalogFor(user)
  const page = { items: [], hasMore: false }
  const pending = cache.library.load('0', async () => page)
  cache.playlistsChanged()
  await pending
  assert.equal(cache.library.get('0'), undefined)
  await cache.library.load('0', async () => page)
  assert.equal(await catalogFor(user).library.get('0'), page)
  assert.equal(catalogFor({ ...user, id: '2' }).library.get('0'), undefined)
  assert.equal(catalogFor(null).library.get('0'), undefined)
})
