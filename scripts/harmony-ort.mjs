import { execFileSync } from 'node:child_process'
import { copyFileSync, cpSync, existsSync, mkdirSync, rmSync } from 'node:fs'
import { join } from 'node:path'

// Downloads prebuilt OHOS arm64-v8a ONNX Runtime (v1.27.0) into apps/harmony for native AI Stem separation.
const VERSION = '1.27.0'
const ARCHIVE = `onnxruntime-ohos-arm64-v8a-${VERSION}.zip`
const URL = `https://github.com/csukuangfj/onnxruntime-libs/releases/download/v${VERSION}/${ARCHIVE}`
const LIB_DEST = 'apps/harmony/entry/libs/arm64-v8a/libonnxruntime.so'
const INC_DEST = 'apps/harmony/entry/src/main/cpp/onnxruntime/include'

if (existsSync(LIB_DEST) && existsSync(join(INC_DEST, 'onnxruntime_cxx_api.h'))) {
  console.log('HarmonyOS ONNX Runtime already prepared:', LIB_DEST)
  process.exit(0)
}

const tmpDir = 'apps/harmony/.ort-tmp'
mkdirSync(tmpDir, { recursive: true })
const zipPath = join(tmpDir, ARCHIVE)
try {
  console.log('Downloading', URL)
  const response = await fetch(URL)
  if (!response.ok) throw new Error(`HTTP ${response.status} downloading ${URL}`)
  const { writeFileSync } = await import('node:fs')
  writeFileSync(zipPath, Buffer.from(await response.arrayBuffer()))

  const extractDir = join(tmpDir, 'out')
  mkdirSync(extractDir, { recursive: true })
  if (process.platform === 'win32') {
    execFileSync('powershell.exe', [
      '-NoProfile', '-Command',
      `Expand-Archive -Path '${zipPath}' -DestinationPath '${extractDir}' -Force`,
    ], { stdio: 'inherit' })
  } else {
    execFileSync('unzip', ['-q', '-o', zipPath, '-d', extractDir], { stdio: 'inherit' })
  }
  const root = join(extractDir, `onnxruntime-ohos-arm64-v8a-${VERSION}`)
  mkdirSync('apps/harmony/entry/libs/arm64-v8a', { recursive: true })
  mkdirSync(INC_DEST, { recursive: true })
  copyFileSync(join(root, 'lib', 'libonnxruntime.so'), LIB_DEST)
  cpSync(join(root, 'include'), INC_DEST, { recursive: true })
  console.log('Installed HarmonyOS ONNX Runtime:', LIB_DEST)
} finally {
  rmSync(tmpDir, { recursive: true, force: true })
}
