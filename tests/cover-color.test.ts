import assert from 'node:assert/strict'
import { test } from 'node:test'
import { coverColorFromBitmap } from '../src/shared/cover-color.ts'

function pixels(...groups: [count: number, red: number, green: number, blue: number, alpha?: number][]) {
  return Uint8Array.from(groups.flatMap(([count, red, green, blue, alpha = 255]) =>
    Array.from({ length: count }, () => [blue, green, red, alpha]).flat(),
  ))
}

test('cover colors follow dominant color and ignore grayscale backgrounds', () => {
  assert.equal(coverColorFromBitmap(pixels([90, 14, 14, 14], [12, 20, 90, 230], [4, 240, 35, 20])), '#145ae6')
  assert.equal(coverColorFromBitmap(pixels([60, 240, 240, 240], [17, 222, 35, 60], [5, 30, 170, 100])), '#de233c')
})

test('monochrome, transparent and nearly black covers keep the default theme', () => {
  assert.equal(coverColorFromBitmap(pixels([80, 170, 170, 170], [8, 230, 10, 25, 10], [6, 22, 36, 12])), null)
  assert.equal(coverColorFromBitmap(new Uint8Array()), null)
})
