import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { dirname } from 'node:path'

// Bundle the same pinned NetEase fingerprint engine used by the desktop app.
const demo = 'node_modules/@neteasecloudmusicapienhanced/api/public/audio_match_demo'
const scripts = [demo + '/afp.wasm.js', demo + '/afp.js', 'apps/shared/audio.js']
const html = '<!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'unsafe-inline\' \'wasm-unsafe-eval\' \'unsafe-eval\'">' +
  scripts.map(path => '<script>\n' + readFileSync(path, 'utf8') + '\n</script>').join('\n')
for (const target of ['android/app/src/main/assets', 'ios/Sources', 'harmony/entry/src/main/resources/rawfile']) {
  const path = 'apps/' + target + '/fingerprint.html'
  mkdirSync(dirname(path), { recursive: true })
  writeFileSync(path, html)
}
