import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import { dirname } from 'node:path'

// Bundle the pinned NetEase fingerprint engine and shared AutoMix planner used by the desktop app.
const demo = 'node_modules/@mf-creations/neteasecloudmusicapi/public/audio_match_demo'
const automixJs = stripTypeScriptTypes(readFileSync('src/shared/automix.ts', 'utf8'), { mode: 'transform' })
  .replace(/^export\s+(?=(?:const|function|class|let|var)\s)/gm, '')
const automixBundle = 'globalThis.AutoMixCore = (function() {\n' + automixJs + '\nreturn { analyzeTrackSegment, planAutoMix, mixLoudnessGains, foldTempoRatio, estimateMusicalKey, camelotDistance, mixCompatibilityScore, orderQueueForAutoMix };\n})();'
const stemFourJs = stripTypeScriptTypes(readFileSync('src/shared/stem-four.ts', 'utf8'), { mode: 'transform' })
  .replace(/^export\s+(?=(?:const|function|class|let|var)\s)/gm, '')
const stemFourBundle = 'globalThis.StemFourCore = (function() {\n' + stemFourJs + '\nreturn { computeFourStemHandoverGains, separateFourStemsDsp, wsolaTimeStretchStereo, renderFourStemBridgePcm, encodeStereoWav16 };\n})();'
const scripts = [
  readFileSync(demo + '/afp.wasm.js', 'utf8'),
  readFileSync(demo + '/afp.js', 'utf8'),
  automixBundle,
  stemFourBundle,
  readFileSync('apps/shared/audio.js', 'utf8'),
]
const html = '<!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'unsafe-inline\' \'wasm-unsafe-eval\' \'unsafe-eval\'">' +
  scripts.map(code => '<script>\n' + code + '\n</script>').join('\n')
for (const target of ['android/app/src/main/assets', 'ios/Sources', 'harmony/entry/src/main/resources/rawfile']) {
  const path = 'apps/' + target + '/fingerprint.html'
  mkdirSync(dirname(path), { recursive: true })
  writeFileSync(path, html)
}
