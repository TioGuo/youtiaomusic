import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { setTimeout as sleep } from 'node:timers/promises'
import { createContext, runInContext } from 'node:vm'
import test from 'node:test'

const demo = 'node_modules/@neteasecloudmusicapienhanced/api/public/audio_match_demo'
function engine() {
  const context = createContext({ atob, btoa, setInterval, clearInterval, setTimeout, clearTimeout, TextDecoder })
  for (const path of [demo + '/afp.wasm.js', demo + '/afp.js', 'apps/shared/audio.js']) {
    runInContext(readFileSync(path, 'utf8'), context)
  }
  return context
}

test('mobile fingerprint accepts 48 kHz PCM in chunks and rejects silence', async () => {
  const context = engine()
  const bytes = Buffer.alloc(96000 * 8)
  const identify = async () => {
    for (let i = 0; i < bytes.length; i += 192000) {
      context.appendAudio(bytes.subarray(i, i + 192000).toString('base64'))
    }
    context.analyze(48000)
    for (let i = 0; i < 100; i++) {
      await sleep(20)
      const result = runInContext('answer', context)
      if (result) return result
    }
    throw Error('fingerprint timed out')
  }
  assert.equal(await identify(), 'silent')
  for (let i = 0; i < bytes.length / 2; i++) {
    bytes.writeInt16LE(Math.round(16000 * Math.sin(i * (0.03 + 0.000001 * i))), i * 2)
  }
  assert.match(await identify(), /^8:[a-zA-Z0-9+/]+=*$/)
})
