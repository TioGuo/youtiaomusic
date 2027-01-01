import assert from 'node:assert/strict'
import test from 'node:test'
import { EXPLICIT_MARK, isExplicitMark } from '../src/shared/explicit.ts'

test('NetEase explicit mark uses the documented 1048576 bit', () => {
  assert.equal(isExplicitMark(EXPLICIT_MARK), true)
  assert.equal(isExplicitMark(EXPLICIT_MARK + 8192), true)
  assert.equal(isExplicitMark(String(EXPLICIT_MARK)), true)
  assert.equal(isExplicitMark(17179869184), false)
  assert.equal(isExplicitMark(270336), false)
  assert.equal(isExplicitMark(undefined), false)
})
