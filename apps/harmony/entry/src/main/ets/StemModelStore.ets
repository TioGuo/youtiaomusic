import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { fileIo } from '@kit.CoreFileKit'
import { http } from '@kit.NetworkKit'
import { diagnostics } from './Diagnostics'

export type StemModelState = 'missing' | 'downloading' | 'verifying' | 'ready' | 'failed'

export interface StemModelStatus {
  state: StemModelState
  received: number
  total: number
}

const STEM_FILE_NAME = 'UVR_MDXNET_3_9662.onnx'
const STEM_TOTAL_BYTES = 29704436
const STEM_SHA256 = 'e02220e80d8253f4c2209f8924298b2b686bbdf2868b788ff5500fb9bd94aadc'
const STEM_URLS: string[] = [
  'https://hf-mirror.com/notabilia/uvr5-models/resolve/main/' + STEM_FILE_NAME,
  'https://huggingface.co/notabilia/uvr5-models/resolve/main/' + STEM_FILE_NAME
]

function bytesToHex(data: Uint8Array): string {
  const hex = '0123456789abcdef'
  let out = ''
  for (let i = 0; i < data.byteLength; i++) {
    const b = data[i]
    out += hex.charAt((b >> 4) & 0x0f) + hex.charAt(b & 0x0f)
  }
  return out
}

export class StemModelStore {
  private filesDir: string = ''
  private statusVal: StemModelStatus = { state: 'missing', received: 0, total: STEM_TOTAL_BYTES }
  private downloading: boolean = false
  private verified: boolean = false

  setFilesDir(dir: string): void {
    this.filesDir = dir
  }

  modelDir(): string {
    return this.filesDir ? `${this.filesDir}/stem-mdx` : ''
  }

  modelPath(): string {
    const dir = this.modelDir()
    return dir ? `${dir}/${STEM_FILE_NAME}` : ''
  }

  currentStatus(): StemModelStatus {
    return {
      state: this.statusVal.state,
      received: this.statusVal.received,
      total: this.statusVal.total
    }
  }

  readyModelPath(): string {
    if (!this.verified) return ''
    const path = this.modelPath()
    if (!path) return ''
    try {
      if (fileIo.accessSync(path) && fileIo.statSync(path).size === STEM_TOTAL_BYTES) {
        return path
      }
    } catch {}
    this.verified = false
    return ''
  }

  private async verifyFileSha256(path: string): Promise<boolean> {
    let file: fileIo.File | null = null
    try {
      if (!fileIo.accessSync(path)) return false
      const stat = fileIo.statSync(path)
      if (stat.size !== STEM_TOTAL_BYTES) return false
      const md = cryptoFramework.createMd('SHA256')
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY)
      const buf = new ArrayBuffer(256 * 1024)
      while (true) {
        const n = fileIo.readSync(file.fd, buf)
        if (n <= 0) break
        const view = n === buf.byteLength ? new Uint8Array(buf) : new Uint8Array(buf, 0, n)
        await md.update({ data: view })
      }
      const digest = await md.digest()
      return bytesToHex(digest.data) === STEM_SHA256
    } catch (err) {
      diagnostics.record('stem', 'verifyFileSha256 failed', err)
      return false
    } finally {
      if (file) {
        try { fileIo.closeSync(file.fd) } catch {}
      }
    }
  }

  async refreshStatus(onStatus?: (status: StemModelStatus) => void): Promise<StemModelStatus> {
    if (this.downloading) return this.currentStatus()
    const path = this.modelPath()
    if (!path) {
      this.verified = false
      this.statusVal = { state: 'missing', received: 0, total: STEM_TOTAL_BYTES }
      if (onStatus) onStatus(this.currentStatus())
      return this.currentStatus()
    }
    const ok = await this.verifyFileSha256(path)
    this.verified = ok
    this.statusVal = {
      state: ok ? 'ready' : 'missing',
      received: ok ? STEM_TOTAL_BYTES : 0,
      total: STEM_TOTAL_BYTES
    }
    if (onStatus) onStatus(this.currentStatus())
    return this.currentStatus()
  }

  deleteModel(onStatus?: (status: StemModelStatus) => void): void {
    if (this.downloading) return
    const path = this.modelPath()
    if (path) {
      try {
        if (fileIo.accessSync(path)) fileIo.unlinkSync(path)
      } catch {}
    }
    this.verified = false
    this.statusVal = { state: 'missing', received: 0, total: STEM_TOTAL_BYTES }
    if (onStatus) onStatus(this.currentStatus())
  }

  private async downloadFromUrl(url: string, partPath: string, onStatus: (status: StemModelStatus) => void): Promise<boolean> {
    const task = http.createHttp()
    let file: fileIo.File | null = null
    let received = 0
    let writeFailed = false
    let lastEmit = 0
    try {
      file = fileIo.openSync(partPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC)
      const fd = file.fd
      task.on('dataReceive', (chunk: ArrayBuffer) => {
        if (writeFailed || chunk.byteLength === 0) return
        try {
          let offset = 0
          while (offset < chunk.byteLength) {
            const slice = offset === 0 ? chunk : chunk.slice(offset)
            const n = fileIo.writeSync(fd, slice)
            if (n <= 0) {
              writeFailed = true
              break
            }
            offset += n
          }
          received += chunk.byteLength
          const now = Date.now()
          if (now - lastEmit >= 160 || received >= STEM_TOTAL_BYTES) {
            lastEmit = now
            this.statusVal = {
              state: 'downloading',
              received: Math.min(received, STEM_TOTAL_BYTES),
              total: STEM_TOTAL_BYTES
            }
            onStatus(this.currentStatus())
          }
        } catch (err) {
          diagnostics.record('stem', 'download chunk write failed', err)
          writeFailed = true
        }
      })
      const code = await task.requestInStream(url, {
        connectTimeout: 12000,
        readTimeout: 120000
      })
      fileIo.closeSync(file.fd)
      file = null
      return code === 200 && !writeFailed && received === STEM_TOTAL_BYTES
    } catch (err) {
      diagnostics.record('stem', `downloadFromUrl failed (${url})`, err)
      return false
    } finally {
      try { task.off('dataReceive') } catch {}
      task.destroy()
      if (file) {
        try { fileIo.closeSync(file.fd) } catch {}
      }
    }
  }

  async download(onStatus: (status: StemModelStatus) => void): Promise<boolean> {
    if (this.downloading) return false
    const dir = this.modelDir()
    const path = this.modelPath()
    if (!dir || !path) return false
    if (this.readyModelPath().length > 0) {
      this.statusVal = { state: 'ready', received: STEM_TOTAL_BYTES, total: STEM_TOTAL_BYTES }
      onStatus(this.currentStatus())
      return true
    }

    this.downloading = true
    try {
      try {
        if (!fileIo.accessSync(dir)) fileIo.mkdirSync(dir)
      } catch {
        try { fileIo.mkdirSync(dir) } catch {}
      }
      const partPath = `${path}.part`
      this.statusVal = { state: 'downloading', received: 0, total: STEM_TOTAL_BYTES }
      onStatus(this.currentStatus())

      let downloaded = false
      for (let i = 0; i < STEM_URLS.length; i++) {
        downloaded = await this.downloadFromUrl(STEM_URLS[i], partPath, onStatus)
        if (downloaded) break
      }
      if (!downloaded) {
        try { if (fileIo.accessSync(partPath)) fileIo.unlinkSync(partPath) } catch {}
        this.verified = false
        this.statusVal = { state: 'failed', received: 0, total: STEM_TOTAL_BYTES }
        onStatus(this.currentStatus())
        return false
      }

      this.statusVal = { state: 'verifying', received: STEM_TOTAL_BYTES, total: STEM_TOTAL_BYTES }
      onStatus(this.currentStatus())
      const valid = await this.verifyFileSha256(partPath)
      if (!valid) {
        try { if (fileIo.accessSync(partPath)) fileIo.unlinkSync(partPath) } catch {}
        this.verified = false
        this.statusVal = { state: 'failed', received: 0, total: STEM_TOTAL_BYTES }
        onStatus(this.currentStatus())
        return false
      }

      try { if (fileIo.accessSync(path)) fileIo.unlinkSync(path) } catch {}
      fileIo.renameSync(partPath, path)
      this.verified = true
      this.statusVal = { state: 'ready', received: STEM_TOTAL_BYTES, total: STEM_TOTAL_BYTES }
      onStatus(this.currentStatus())
      return true
    } finally {
      this.downloading = false
    }
  }
}
