import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { restoreAccount } from '../src/main/restore-account.ts'

const cached = { id: '7', name: '测试', avatar: null, isVip: false }
const current = () => true
const noDelay = async () => {}
const unavailable = { code: 503, profile: null }

test('503 then offline stops at two requests with or without cached details', async () => {
  for (const profile of [cached, null]) {
    let calls = 0
    const result = restoreAccount(async () => {
      if (++calls === 1) return unavailable
      throw new Error('offline')
    }, profile, current, noDelay)
    if (profile) assert.equal(await result, cached)
    else await assert.rejects(result, /offline/)
    assert.equal(calls, 2)
  }
})

test('a transient network error can recover with fresh account details', async () => {
  let calls = 0
  const profile = { ...cached, isVip: true }
  assert.equal(await restoreAccount(async () => {
    if (++calls === 1) throw new Error('offline')
    return { code: 200, profile }
  }, cached, current, noDelay), profile)
  assert.equal(calls, 2)
})

test('expired credentials and missing profiles invalidate the cached account without retry', async () => {
  for (const code of [301, 302, 401, 403, 200]) {
    let calls = 0
    assert.equal(await restoreAccount(async () => {
      calls++
      return { code, profile: null }
    }, cached, current, noDelay), null)
    assert.equal(calls, 1)
  }
})

test('a login change during backoff cancels retry and late expiration is ignored', async () => {
  let active = true
  let calls = 0
  await restoreAccount(async () => {
    calls++
    return unavailable
  }, cached, () => active, async () => { active = false })
  assert.equal(calls, 1)
  active = true
  assert.equal(await restoreAccount(async () => {
    active = false
    return { code: 401, profile: null }
  }, cached, () => active, noDelay), cached)
})
