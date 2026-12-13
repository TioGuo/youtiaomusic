import { fileIo } from '@kit.CoreFileKit'
import { media } from '@kit.MediaKit'
import { http } from '@kit.NetworkKit'
import { webview } from '@kit.ArkWeb'
import { AudioQuality } from './Catalog'
import { audioScript } from './Recognition'

export class MixDeck {
  index: number
  id: number
  player: media.AVPlayer
  quality: AudioQuality
  fd: number = -1
  url: string = ''
  shift: number = 0
  window: number = 0
  rate: number = 1

  constructor(index: number, id: number, player: media.AVPlayer, quality: AudioQuality) {
    this.index = index
    this.id = id
    this.player = player
    this.quality = quality
  }
}

export async function beatGrid(controller: webview.WebviewController, path: string, active: () => boolean): Promise<number[]> {
  const limit = 2097152
  let bytes: ArrayBuffer
  if (path.startsWith('https://')) {
    const task = http.createHttp()
    try {
      const response = await task.request(path, {
        header: { 'Range': 'bytes=0-2097151', 'Referer': 'https://music.163.com/' },
        connectTimeout: 4000, readTimeout: 5000, maxLimit: limit,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      })
      if (response.responseCode !== 206) return []
      bytes = response.result as ArrayBuffer
    } finally {
      task.destroy()
    }
  } else {
    const file = await fileIo.open(path, fileIo.OpenMode.READ_ONLY)
    try {
      const buffer = new ArrayBuffer(Math.min(limit, fileIo.statSync(file.fd).size))
      bytes = buffer.slice(0, await fileIo.read(file.fd, buffer))
    } finally {
      fileIo.closeSync(file.fd)
    }
  }
  if (!active()) return []
  const result = await audioScript(controller, bytes, 0, 'beats', active)
  return result.split(',').map((s: string) => Number(s))
}
