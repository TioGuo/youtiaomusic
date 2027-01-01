import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync } from 'node:fs'
import { setTimeout as sleep } from 'node:timers/promises'
import { createContext, runInContext } from 'node:vm'
import test from 'node:test'

const demo = 'node_modules/@mf-creations/neteasecloudmusicapi/public/audio_match_demo'
function engine() {
  const context = createContext({ atob, btoa, setInterval, clearInterval, setTimeout, clearTimeout, TextDecoder })
  for (const path of [demo + '/afp.wasm.js', demo + '/afp.js', 'apps/shared/audio.js']) {
    runInContext(readFileSync(path, 'utf8'), context)
  }
  return context
}

test('mobile fingerprint uses all 12 seconds of 48 kHz PCM in chunks and rejects silence', async () => {
  const context = engine()
  const bytes = Buffer.alloc(48000 * 2 * 12)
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
  assert.match(await identify(), /^12:[a-zA-Z0-9+/]+=*$/)
})

test('AutoMix finds the phase of a 120 BPM click track and skips short or silent clips', () => {
  const context = engine()
  const samples = new Float32Array(80000)
  assert.equal(context.beatGrid(samples), null)
  for (let i = 1000; i < samples.length; i += 4000) samples[i] = 1
  assert.deepEqual(Array.from(context.beatGrid(samples)), [500, 125])
  assert.equal(context.beatGrid(samples.slice(0, 2000)), null)
})

test('AutoMix refines quantized attack times across multiple measures', () => {
  const samples = new Float32Array(80000)
  for (let i = 0; i < 20; i++) samples[Math.round(i * 4000 / 186) * 186] = 1
  const grid = engine().beatGrid(samples)
  assert.ok(grid && Math.abs(grid[0] - 500) <= 1)
})

test('samplesAt8k tolerates odd-length PCM buffers without RangeError', async () => {
  const context = engine()
  const bytes = Buffer.alloc(48000 * 2 + 1)
  for (let i = 0; i < 48000; i++) bytes.writeInt16LE(16384, i * 2)
  context.appendAudio(bytes.toString('base64'))
  const samples = await context.samplesAt8k(48000)
  assert.equal(samples.length, 8000)
  assert.ok(Math.abs(samples[0] - 0.5) < 0.01)
})

test('samplesAt8k mixes down stereo audio instead of dropping the right channel', async () => {
  const left = new Float32Array(16000)
  const right = new Float32Array(16000).fill(0.8)
  const context = createContext({
    atob, btoa, setInterval, clearInterval, setTimeout, clearTimeout, TextDecoder,
    OfflineAudioContext: class {
      async decodeAudioData() {
        return {
          numberOfChannels: 2,
          length: 16000,
          getChannelData: (c: number) => (c === 0 ? left : right),
        }
      }
    },
  })
  for (const path of [demo + '/afp.wasm.js', demo + '/afp.js', 'apps/shared/audio.js']) {
    runInContext(readFileSync(path, 'utf8'), context)
  }
  context.appendAudio(Buffer.from([1, 2, 3, 4]).toString('base64'))
  const mono = await context.samplesAt8k(0)
  assert.equal(mono.length, 16000)
  assert.ok(Math.abs(mono[0] - 0.4) < 0.001)
})

test('mobile fingerprint bundle runs shared AutoMix planner and 4-stem core end-to-end', async () => {
  execFileSync(process.execPath, ['scripts/mobile-audio.mjs'])
  const html = readFileSync('apps/harmony/entry/src/main/resources/rawfile/fingerprint.html', 'utf8')
  const scripts = [...html.matchAll(/<script>\n([\s\S]*?)\n<\/script>/g)].map(m => m[1])
  assert.equal(scripts.length, 5)
  const makeBeatSignal = (bpm: number, seconds: number, amp = 0.7) => {
    const rate = 22050
    const samples = new Float32Array(rate * seconds)
    const step = Math.round((60 / bpm) * rate)
    for (let beat = 0; beat * step < samples.length; beat++) {
      const start = beat * step
      for (let i = 0; i < 600 && start + i < samples.length; i++) {
        samples[start + i] += amp * Math.exp(-i / 180) * Math.sin((2 * Math.PI * 110 * i) / rate)
      }
    }
    return samples
  }
  const signals = [makeBeatSignal(120, 24, 0.7), makeBeatSignal(122, 24, 0.5)]
  let decodeIdx = 0
  const context = createContext({
    atob, btoa, setInterval, clearInterval, setTimeout, clearTimeout, TextDecoder,
    OfflineAudioContext: class {
      async decodeAudioData() {
        const data = signals[decodeIdx++]
        return { numberOfChannels: 1, length: data.length, duration: data.length / 22050, getChannelData: () => data }
      }
    },
  })
  for (const script of scripts) runInContext(script, context)
  assert.equal(typeof runInContext('globalThis.StemFourCore.separateFourStemsDsp', context), 'function')
  assert.equal(typeof runInContext('globalThis.StemFourCore.renderFourStemBridgePcm', context), 'function')
  assert.equal(typeof runInContext('renderFourStemBridgeWav', context), 'function')
  const waitAnswer = async () => {
    for (let i = 0; i < 100; i++) {
      await sleep(10)
      const val = runInContext('answer', context)
      if (val) return val
    }
    throw new Error('planMix timed out')
  }
  context.appendAudio(Buffer.from([1, 2, 3, 4]).toString('base64'))
  context.storeOutgoing(156, 180)
  assert.equal(await waitAnswer(), 'ok')
  context.appendAudio(Buffer.from([5, 6, 7, 8]).toString('base64'))
  context.planMix(180, 4)
  const plan = (await waitAnswer()).split(',')
  assert.equal(plan.length, 14)
  assert.ok(['beatmatch', 'bridge', 'crossfade'].includes(plan[0]))
  assert.ok(Number(plan[3]) >= 2)
  assert.ok(Number(plan[5]) > 0.5 && Number(plan[5]) < 2)
  assert.match(plan[8], /^(\d{1,2}[AB])?$/)
  assert.match(plan[9], /^(\d{1,2}[AB])?$/)
  assert.ok(Number(plan[10]) >= 0.25 && Number(plan[10]) <= 0.75)
})
