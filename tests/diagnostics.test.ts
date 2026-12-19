import assert from 'node:assert/strict'
import test from 'node:test'
import { DiagnosticLog } from '../src/shared/diagnostics.ts'

test('diagnostic log bounds entries and formats error details cleanly', () => {
  const log = new DiagnosticLog(12)
  assert.equal(log.exportText(), '暂无诊断记录')

  for (let i = 0; i < 16; i++) {
    log.record('player', `step-${i}`, i === 15 ? new Error('boom') : undefined)
  }

  assert.equal(log.entries().length, 12)
  assert.equal(log.entries()[0]?.message, 'step-4')
  assert.equal(log.entries()[11]?.detail, 'Error: boom')
  assert.match(log.exportText(), /\[player\] step-15 — Error: boom/)

  log.clear()
  assert.equal(log.entries().length, 0)
})
