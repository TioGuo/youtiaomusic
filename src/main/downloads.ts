import { randomUUID } from 'node:crypto'
import { constants, createWriteStream } from 'node:fs'
import { copyFile, link, lstat, mkdir, readdir, rename, rm, stat } from 'node:fs/promises'
import { extname, join } from 'node:path'
import { Readable } from 'node:stream'
import { pipeline } from 'node:stream/promises'
import { app, shell } from 'electron'
import type { AudioQuality, DownloadedSong } from '../shared/music'
import { readSongTags, writeSongTags } from './download-tags'
import { bodyOf, callNetease, neteaseMedia, record, streamOf, string } from './netease'

const folder = () => join(app.getPath('downloads'), '油条音乐')
const filePattern = /^([1-9]\d{0,19}) - (.+)\.(mp3|flac|m4a|aac|ogg|opus|wav|ape)$/i
const extensions = new Set(['mp3', 'flac', 'm4a', 'aac', 'ogg', 'opus', 'wav', 'ape'])
const pending = new Set<string>()

async function localFiles() {
  const directory = folder()
  await mkdir(directory, { recursive: true })
  const entries = await readdir(directory, { withFileTypes: true })
  return entries.flatMap(entry => {
    const match = entry.isFile() && filePattern.exec(entry.name)
    return match ? [{ id: match[1], name: match[2], file: entry.name }] : []
  })
}

export async function downloads(): Promise<DownloadedSong[]> {
  const directory = folder()
  const files = await Promise.all((await localFiles()).map(async file => {
    const info = await stat(join(directory, file.file)).catch(error => {
      if (error?.code === 'ENOENT') return null
      throw error
    })
    return info ? { ...file, size: info.size, time: info.mtimeMs } : null
  }))
  return files.filter(file => file !== null).sort((a, b) => b.time - a.time)
    .map(({ id, name, file, size }) => ({ id, name, file, size }))
}

export async function openDownloads() {
  const directory = folder()
  await mkdir(directory, { recursive: true })
  if (await shell.openPath(directory)) throw new Error('无法打开下载目录。')
}

export async function revealDownload(file: unknown) {
  const entry = await localDownload(file)
  shell.showItemInFolder(join(folder(), entry.file))
}

async function localDownload(file: unknown) {
  // 只允许操作下载目录中由应用识别的普通文件。
  const entry = typeof file === 'string' ? (await localFiles()).find(entry => entry.file === file) : undefined
  if (!entry) throw new Error('下载文件已移动或删除。')
  return entry
}

export async function repairDownloadTags(file: unknown, auth?: string) {
  const entry = await localDownload(file)
  const { id } = entry
  if (pending.has(id)) throw new Error('这首歌已有正在进行的操作。')
  pending.add(id)
  const directory = folder()
  const original = join(directory, entry.file)
  const temporary = join(directory, randomUUID() + '.part')
  try {
    const metadata = await readSongTags(id, auth)
    const previous = await lstat(original)
    if (!previous.isFile()) throw new Error('下载文件已移动或删除。')
    // 在副本上改完标签再替换，写入失败或文件发生变化时保留旧文件。
    await copyFile(original, temporary, constants.COPYFILE_EXCL)
    if (!writeSongTags(temporary, extname(entry.file).slice(1).toLowerCase(), metadata)) return false
    const current = await lstat(original)
    if (!current.isFile() || current.ino !== previous.ino || current.size !== previous.size
      || current.mtimeMs !== previous.mtimeMs || current.ctimeMs !== previous.ctimeMs) {
      throw new Error('文件已被其他程序修改，请刷新下载列表后重试。')
    }
    try {
      await rename(temporary, original)
    } catch (reason) {
      if (['EBUSY', 'EPERM', 'EACCES'].includes(record(reason).code as string)) {
        throw new Error('无法更新标签，请关闭正在使用此文件的程序后重试。')
      }
      throw reason
    }
    return true
  } finally {
    await rm(temporary, { force: true }).catch(() => {})
    pending.delete(id)
  }
}

async function fetchAudio(url: string, signal: AbortSignal): Promise<Response> {
  // 跳转也需经过相同的媒体域名验证。
  for (let step = 0; step < 4; step++) {
    const response = await fetch(url, { redirect: 'manual', headers: { 'Accept-Encoding': 'identity' }, signal })
    if (response.ok) return response
    await response.body?.cancel()
    if (![301, 302, 303, 307, 308].includes(response.status)) break
    const location = response.headers.get('location')
    if (!location) break
    const next = neteaseMedia(new URL(location, url).href)
    if (!next) break
    url = next
  }
  throw new Error('下载服务器未返回可用音频。')
}

function safeFileName(name: string) {
  return name.replace(/[<>:"/\\|?*\x00-\x1f]/g, ' ').replace(/\s+/g, ' ').slice(0, 110).replace(/[. ]+$/, '') || '歌曲'
}

export async function downloadSong(id: string, quality: AudioQuality, auth: string): Promise<DownloadedSong> {
  if (pending.has(id)) throw new Error('这首歌正在下载。')
  pending.add(id)
  const directory = folder()
  const temporary = join(directory, randomUUID() + '.part')
  try {
    const existing = (await localFiles()).find(file => file.id === id)
    if (existing) return { ...existing, size: (await stat(join(directory, existing.file))).size }
    const response = await callNetease('song_download_url_v1', { id, level: quality }, auth)
    const data = record(bodyOf(response, '当前账号无法下载这首歌。').data)
    const stream = streamOf(data)
    const type = string(data.type).toLowerCase()
    if (!stream || stream.trial || !extensions.has(type)) throw new Error('网易云未提供可下载的完整音源。')

    const metadata = await readSongTags(id, auth)
    const name = safeFileName([metadata.artists.join('、'), metadata.track.title].filter(Boolean).join(' - '))
    const file = id + ' - ' + name + '.' + type
    const signal = AbortSignal.timeout(5 * 60_000)
    const audio = await fetchAudio(stream.url, signal)
    const mime = audio.headers.get('content-type')?.split(';')[0]
    if (audio.status !== 200 || !audio.body || (mime && !mime.startsWith('audio/') && mime !== 'application/octet-stream')) {
      await audio.body?.cancel()
      throw new Error('下载服务器未返回完整音频。')
    }
    // 校验临时文件后才建立最终文件名，这样中断时列表不会出现半首歌。
    await pipeline(Readable.fromWeb(audio.body as import('node:stream/web').ReadableStream), createWriteStream(temporary, { flags: 'wx' }), { signal })
    const { size } = await stat(temporary)
    const expected = Number(audio.headers.get('content-length'))
    if (!size || (expected > 0 && expected !== size)) throw new Error('音频下载不完整，请重试。')
    writeSongTags(temporary, type, metadata)
    await link(temporary, join(directory, file))
    return { id, name, file, size: (await stat(temporary)).size }
  } finally {
    await rm(temporary, { force: true }).catch(() => {})
    pending.delete(id)
  }
}
