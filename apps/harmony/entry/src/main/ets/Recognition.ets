import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { audio } from '@kit.AudioKit'
import { fileIo, picker } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { webview } from '@kit.ArkWeb'
import capture from 'libcapture.so'

function wait(ms: number): Promise<void> {
  return new Promise<void>((resolve) => { setTimeout(resolve, ms) })
}

async function readUpTo(fd: number, limit: number): Promise<ArrayBuffer> {
  const chunks: Uint8Array[] = []
  let total = 0
  while (total < limit) {
    const step = Math.min(256 * 1024, limit - total)
    const buf = new ArrayBuffer(step)
    const count = await fileIo.read(fd, buf)
    if (count <= 0) break
    chunks.push(new Uint8Array(buf, 0, count))
    total += count
  }
  const out = new Uint8Array(total)
  let offset = 0
  for (let i = 0; i < chunks.length; i++) {
    out.set(chunks[i], offset)
    offset += chunks[i].byteLength
  }
  return out.buffer as ArrayBuffer
}

export async function audioCall(controller: webview.WebviewController, data: ArrayBuffer,
  callExpr: string, active: () => boolean): Promise<string> {
  if (data.byteLength <= 0) throw new Error('没有采集到声音')
  let ready = false
  for (let i = 0; i < 120 && active(); i++) {
    try {
      const kind = await controller.runJavaScript('typeof appendAudio')
      if (kind === '"function"') {
        ready = true
        break
      }
    } catch {
      // WebView may still be loading fingerprint.html.
    }
    await wait(50)
  }
  if (!ready) throw new Error('音频引擎未就绪')
  const encoder = new util.Base64Helper()
  const chunkBytes = 32768
  await controller.runJavaScript('chunks = []; answer = ""')
  for (let offset = 0; offset < data.byteLength; offset += chunkBytes) {
    if (!active()) throw new Error('已取消')
    const len = Math.min(chunkBytes, data.byteLength - offset)
    const b64 = encoder.encodeToStringSync(new Uint8Array(data, offset, len))
    await controller.runJavaScript("appendAudio('" + b64 + "')")
    await wait(0)
  }
  if (!active()) throw new Error('已取消')
  await controller.runJavaScript(callExpr)
  for (let i = 0; i < 200 && active(); i++) {
    await wait(80)
    const value = await controller.runJavaScript('answer')
    if (value && value !== 'null' && value !== '""') return value.replace(/^"|"$/g, '')
  }
  throw new Error('识别超时')
}

export async function audioScript(controller: webview.WebviewController, data: ArrayBuffer, rate: number,
  command: string, active: () => boolean): Promise<string> {
  return await audioCall(controller, data, command + '(' + rate + ')', active)
}

export async function audioEval(controller: webview.WebviewController, callExpr: string,
  active: () => boolean): Promise<string> {
  if (!active()) throw new Error('已取消')
  await controller.runJavaScript('answer = ""')
  await controller.runJavaScript(callExpr)
  for (let i = 0; i < 200 && active(); i++) {
    await wait(80)
    const value = await controller.runJavaScript('answer')
    if (value && value !== 'null' && value !== '""') return value.replace(/^"|"$/g, '')
  }
  throw new Error('处理超时')
}

export async function recognitionInput(context: common.UIAbilityContext, source: string,
  active: () => boolean): Promise<ArrayBuffer> {
  if (source === '本地文件') {
    const opts = new picker.AudioSelectOptions()
    opts.maxSelectNumber = 1
    const files = await new picker.AudioViewPicker(context).select(opts)
    if (!files.length) throw new Error('未选择文件')
    const file = await fileIo.open(files[0], fileIo.OpenMode.READ_ONLY)
    try {
      const size = Math.min(fileIo.statSync(file.fd).size, 6 * 1024 * 1024)
      return await readUpTo(file.fd, size)
    } finally {
      try { fileIo.closeSync(file.fd) } catch {}
    }
  }
  if (source === '系统声音') {
    if (!capture.start()) throw new Error('系统声音不可用')
    let state = 0
    let bytes = new ArrayBuffer(0)
    try {
      for (let i = 0; i < 300 && active(); i++) {
        await wait(100)
        state = capture.poll()
        if (state !== 0) break
      }
    } finally {
      bytes = capture.stop()
    }
    if (state !== 1 || bytes.byteLength < 48000 * 2 * 2) throw new Error('未授权或未采集到系统声音')
    return bytes
  }
  const result = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(context, ['ohos.permission.MICROPHONE'])
  if (result.authResults[0] !== 0 || !active()) throw new Error('未授权录音')
  const mic = await audio.createAudioCapturer({
    streamInfo: {
      samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_48000,
      channels: audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
    },
    capturerInfo: { source: audio.SourceType.SOURCE_TYPE_MIC, capturerFlags: 0 }
  })
  const pcm = new Uint8Array(12 * 48000 * 2)
  let pos = 0
  let accepting = true
  const onData = (buffer: ArrayBuffer): void => {
    if (!accepting || pos >= pcm.length || buffer.byteLength <= 0) return
    const n = Math.min(buffer.byteLength, pcm.length - pos)
    if (n <= 0) return
    pcm.set(new Uint8Array(buffer, 0, n), pos)
    pos += n
  }
  try {
    mic.on('readData', onData)
    await mic.start()
    for (let i = 0; i < 160 && pos < pcm.length && active(); i++) await wait(100)
    accepting = false
    try { mic.off('readData') } catch {}
    try {
      if (mic.state === audio.AudioState.STATE_RUNNING) await mic.stop()
    } catch {}
    return pcm.buffer.slice(0, pos) as ArrayBuffer
  } finally {
    accepting = false
    try { mic.off('readData') } catch {}
    try { await mic.release() } catch {}
  }
}
