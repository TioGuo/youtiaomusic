import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { parseThemePreference, resolveTheme } from '../src/renderer/src/theme.ts'

test('parseThemePreference accepts valid options and falls back to system', () => {
  assert.equal(parseThemePreference('system'), 'system')
  assert.equal(parseThemePreference('light'), 'light')
  assert.equal(parseThemePreference('dark'), 'dark')
  assert.equal(parseThemePreference('sepia'), 'system')
  assert.equal(parseThemePreference(null), 'system')
})

test('resolveTheme follows system preference unless explicitly overridden', () => {
  assert.equal(resolveTheme('system', true), 'light')
  assert.equal(resolveTheme('system', false), 'dark')
  assert.equal(resolveTheme('light', false), 'light')
  assert.equal(resolveTheme('dark', true), 'dark')
})
