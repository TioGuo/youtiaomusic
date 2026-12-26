import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import test from 'node:test'

// Load the ArkTS logic with platform services supplied by each test.
function arkSource(name: string) {
  return readFileSync(`apps/harmony/entry/src/main/ets/${name}.ets`, 'utf8')
    .replace(/^import \{[^}]*\} from '[^']+'\r?$/gm, '')
    .replace(/^export /gm, '')
}

test('Harmony diagnostics bound the history and keep error details private in HiLog', () => {
  const formats: string[] = []
  const hilog = { warn: (_domain: number, _tag: string, format: string) => formats.push(format) }
  const log = Function('hilog', stripTypeScriptTypes(arkSource('Diagnostics')) + '\nreturn diagnostics')(hilog)
  for (let i = 0; i < 201; i++) log.record('sync', String(i), new Error('detail'))
  const entries = log.list()
  assert.equal(entries.length, 200)
  assert.equal(entries[0].message, '1')
  assert.equal(entries[199].detail, 'detail')
  assert.match(formats[0], /%\{private\}s$/)
  log.clear()
  assert.deepEqual(log.list(), [])
})
