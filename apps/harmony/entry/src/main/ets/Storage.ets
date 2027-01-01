import { embedAudioMetadata } from './AudioTagger'
import { diagnostics } from './Diagnostics'
import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { util } from '@kit.ArkTS'
import { asset } from '@kit.AssetStoreKit'
import { fileIo, picker } from '@kit.CoreFileKit'
import { http } from '@kit.NetworkKit'
import { AudioQuality, DownloadedItem, LyricSourcePref, ParsedLyrics, Song } from './Catalog'
import { TrackMixFeature } from './PlaylistLogic'

export interface OpenedLocalFile {
  fd: number
  url: string
}

export type ThemeMode = 'system' | 'light' | 'dark'

export interface UserPrefs {
  cookie: string
  playQuality: AudioQuality
  downloadQuality: AudioQuality
  lyricSource: LyricSourcePref
  showTranslation: boolean
  showRomanization: boolean
  recentTracks: Song[]
  localLikedSongs: Song[]
  downloads: DownloadedItem[]
  lastQueue: Song[]
  lastQueueIndex: number
  autoMix: boolean
  autoSmartOrder: boolean
  loudnessNorm: boolean
  scrobbleEnabled: boolean
  mixFeatures: Record<string, TrackMixFeature>
  fadeSeconds: number
  themeMode: ThemeMode
  syncAllowLanQuick: boolean
  fmChannelId: string
}

const PREFS_NAME = 'youtiaomusic_store'
const COOKIE_ASSET_ALIAS = 'youtiaomusic_netease_cookie_v1'
const TAG_PREFIX_LIMIT = 2 * 1024 * 1024
const IO_CHUNK_BYTES = 256 * 1024

function stringToUtf8(text: string): Uint8Array {
  return new util.TextEncoder().encodeInto(text)
}

function utf8ToString(bytes: Uint8Array): string {
  return util.TextDecoder.create('utf-8').decodeToString(bytes)
}

async function readUpToFd(fd: number, limit: number): Promise<ArrayBuffer> {
  const chunks: Uint8Array[] = []
  let total = 0
  while (total < limit) {
    const step = Math.min(IO_CHUNK_BYTES, limit - total)
    const buf = new ArrayBuffer(step)
    const n = await fileIo.read(fd, buf)
    if (n <= 0) break
    chunks.push(new Uint8Array(buf, 0, n))
    total += n
  }
  const out = new Uint8Array(total)
  let offset = 0
  for (let i = 0; i < chunks.length; i++) {
    out.set(chunks[i], offset)
    offset += chunks[i].byteLength
  }
  return out.buffer as ArrayBuffer
}

async function writeAllFd(fd: number, data: ArrayBuffer): Promise<void> {
  let offset = 0
  while (offset < data.byteLength) {
    const slice = offset === 0 && data.byteLength <= IO_CHUNK_BYTES
      ? data
      : data.slice(offset, Math.min(offset + IO_CHUNK_BYTES, data.byteLength))
    const written = await fileIo.write(fd, slice)
    if (written <= 0) throw new Error('写入文件失败')
    offset += written
  }
}

async function copyTaggedFd(srcFd: number, dstFd: number, ext: string, song: Song): Promise<number> {
  let total = 0
  const lower = ext.toLowerCase()
  if (lower === 'mp3' || lower === 'flac') {
    const prefix = await readUpToFd(srcFd, TAG_PREFIX_LIMIT)
    const tagged = await embedAudioMetadata(prefix, lower, song)
    await writeAllFd(dstFd, tagged)
    total += tagged.byteLength
  }
  const buf = new ArrayBuffer(IO_CHUNK_BYTES)
  while (true) {
    const n = await fileIo.read(srcFd, buf)
    if (n <= 0) break
    const chunk = n === buf.byteLength ? buf : buf.slice(0, n)
    await writeAllFd(dstFd, chunk)
    total += n
  }
  return total
}

export function defaultUserPrefs(): UserPrefs {
  return {
    cookie: '',
    playQuality: 'exhigh',
    downloadQuality: 'lossless',
    lyricSource: 'auto',
    showTranslation: true,
    showRomanization: false,
    recentTracks: [],
    localLikedSongs: [],
    downloads: [],
    lastQueue: [],
    lastQueueIndex: -1,
    autoMix: false,
    autoSmartOrder: false,
    loudnessNorm: false,
    scrobbleEnabled: false,
    mixFeatures: {},
    fadeSeconds: 2,
    themeMode: 'system',
    syncAllowLanQuick: false,
    fmChannelId: 'default'
  }
}

export class LocalStore {
  private pref?: preferences.Preferences
  private filesDir: string = ''
  private cacheDir: string = ''

  getFilesDir(): string {
    return this.filesDir
  }

  getCacheDir(): string {
    return this.cacheDir
  }

  async init(context: common.UIAbilityContext): Promise<UserPrefs> {
    this.filesDir = context.filesDir
    this.cacheDir = context.cacheDir
    try {
      this.pref = await preferences.getPreferences(context, PREFS_NAME)
      const defaults = defaultUserPrefs()
      let cookie = await this.readSecureCookie()
      if (cookie) {
        if (await this.pref.has('cookie')) {
          await this.pref.delete('cookie')
          await this.pref.flush()
        }
      } else {
        const legacy = (await this.pref.get('cookie', '')) as string
        if (legacy) {
          cookie = legacy
          await this.saveCookie(legacy)
        }
      }
      const playQuality = (await this.pref.get('playQuality', defaults.playQuality)) as AudioQuality
      const downloadQuality = (await this.pref.get('downloadQuality', defaults.downloadQuality)) as AudioQuality
      const lyricSource = (await this.pref.get('lyricSource', defaults.lyricSource)) as LyricSourcePref
      const showTranslation = (await this.pref.get('showTranslation', true)) as boolean
      const showRomanization = (await this.pref.get('showRomanization', false)) as boolean
      const recentRaw = (await this.pref.get('recentTracks', '[]')) as string
      const likedRaw = (await this.pref.get('localLikedSongs', '[]')) as string
      const downloadsRaw = (await this.pref.get('downloads', '[]')) as string
      const lastQueueRaw = (await this.pref.get('lastQueue', '[]')) as string
      const lastQueueIndexRaw = (await this.pref.get('lastQueueIndex', '-1')) as string
      const fadeRaw = (await this.pref.get('fadeSeconds', '2')) as string
      const parsedFade = Number(fadeRaw)
      const fadeSeconds = (!isNaN(parsedFade) && parsedFade >= 0 && parsedFade <= 6) ? parsedFade : 2
      const themeRaw = (await this.pref.get('themeMode', 'system')) as string
      const themeMode: ThemeMode = (themeRaw === 'light' || themeRaw === 'dark' || themeRaw === 'system') ? themeRaw : 'system'

      let recentTracks: Song[] = []
      let localLikedSongs: Song[] = []
      let downloads: DownloadedItem[] = []
      let lastQueue: Song[] = []
      let lastQueueIndex = -1
      try {
        recentTracks = JSON.parse(recentRaw) as Song[]
      } catch {
        recentTracks = []
      }
      try {
        localLikedSongs = JSON.parse(likedRaw) as Song[]
      } catch {
        localLikedSongs = []
      }
      try {
        const parsed = JSON.parse(downloadsRaw) as DownloadedItem[]
        downloads = parsed.filter((item: DownloadedItem) => this.fileExists(item.filePath))
      } catch {
        downloads = []
      }
      try {
        lastQueue = JSON.parse(lastQueueRaw) as Song[]
        const parsedIdx = Number(lastQueueIndexRaw)
        if (!isNaN(parsedIdx) && parsedIdx >= 0 && parsedIdx < lastQueue.length) {
          lastQueueIndex = parsedIdx
        }
      } catch {
        lastQueue = []
        lastQueueIndex = -1
      }

      const mixFeaturesRaw = (await this.pref.get('mixFeatures', '{}')) as string
      let mixFeatures: Record<string, TrackMixFeature> = {}
      try {
        const parsed = JSON.parse(mixFeaturesRaw) as Record<string, TrackMixFeature>
        if (parsed && typeof parsed === 'object') {
          const keys = Object.keys(parsed)
          for (let i = 0; i < keys.length; i++) {
            const k = keys[i]
            const f = parsed[k]
            if (f && typeof f.bpm === 'number' && f.bpm > 0 && typeof f.camelotNumber === 'number') {
              mixFeatures[k] = {
                bpm: f.bpm,
                camelotNumber: f.camelotNumber,
                camelotMode: f.camelotMode === 'A' ? 'A' : 'B'
              }
            }
          }
        }
      } catch {
        mixFeatures = {}
      }

      return {
        cookie: cookie,
        playQuality: playQuality,
        downloadQuality: downloadQuality,
        lyricSource: lyricSource,
        showTranslation: showTranslation,
        showRomanization: showRomanization,
        recentTracks: recentTracks,
        localLikedSongs: localLikedSongs,
        downloads: downloads,
        lastQueue: lastQueue,
        lastQueueIndex: lastQueueIndex,
        autoMix: (await this.pref.get('autoMix', '0')) === '1',
        autoSmartOrder: (await this.pref.get('autoSmartOrder', '0')) === '1',
        loudnessNorm: (await this.pref.get('loudnessNorm', '0')) === '1',
        scrobbleEnabled: (await this.pref.get('scrobbleEnabled', '0')) === '1',
        mixFeatures: mixFeatures,
        fadeSeconds: fadeSeconds,
        themeMode: themeMode,
        syncAllowLanQuick: (await this.pref.get('syncAllowLanQuick', false)) as boolean,
        fmChannelId: (await this.pref.get('fmChannelId', 'default')) as string
      }
    } catch (err) {
      diagnostics.record('storage', 'init preferences failed', err)
      return defaultUserPrefs()
    }
  }

  private fileExists(path: string): boolean {
    if (!path) return false
    try {
      return fileIo.accessSync(path)
    } catch {
      return false
    }
  }

  private async readSecureCookie(): Promise<string> {
    try {
      const query: asset.AssetMap = new Map()
      query.set(asset.Tag.ALIAS, stringToUtf8(COOKIE_ASSET_ALIAS))
      query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL)
      const rows = await asset.query(query)
      if (rows.length > 0) {
        const secret = rows[0].get(asset.Tag.SECRET) as Uint8Array | undefined
        if (secret && secret.byteLength > 0) {
          return utf8ToString(secret)
        }
      }
    } catch {
      // Asset not found or unavailable.
    }
    return ''
  }

  async saveCookie(value: string): Promise<void> {
    if (this.pref) {
      try {
        if (await this.pref.has('cookie')) {
          await this.pref.delete('cookie')
          await this.pref.flush()
        }
      } catch {
        // Ignore legacy cleanup error.
      }
    }
    const clean = value.trim()
    if (!clean) {
      try {
        const query: asset.AssetMap = new Map()
        query.set(asset.Tag.ALIAS, stringToUtf8(COOKIE_ASSET_ALIAS))
        await asset.remove(query)
      } catch {
        // Asset may not exist.
      }
      return
    }
    try {
      const attr: asset.AssetMap = new Map()
      attr.set(asset.Tag.ALIAS, stringToUtf8(COOKIE_ASSET_ALIAS))
      attr.set(asset.Tag.SECRET, stringToUtf8(clean))
      attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED)
      attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE)
      await asset.add(attr)
    } catch (err) {
      diagnostics.record('storage', 'saveCookie secure asset failed', err)
    }
  }

  async saveString(key: string, value: string): Promise<void> {
    if (key === 'cookie') {
      await this.saveCookie(value)
      return
    }
    if (!this.pref) return
    try {
      await this.pref.put(key, value)
      await this.pref.flush()
    } catch (err) {
      diagnostics.record('storage', `saveString(${key}) failed`, err)
    }
  }

  async saveBool(key: string, value: boolean): Promise<void> {
    if (!this.pref) return
    try {
      await this.pref.put(key, value)
      await this.pref.flush()
    } catch (err) {
      diagnostics.record('storage', `saveBool(${key}) failed`, err)
    }
  }

  async saveMixFeatures(features: Record<string, TrackMixFeature>): Promise<void> {
    if (!this.pref) return
    try {
      const keys = Object.keys(features)
      const trimmed: Record<string, TrackMixFeature> = {}
      const start = Math.max(0, keys.length - 500)
      for (let i = start; i < keys.length; i++) {
        const k = keys[i]
        trimmed[k] = features[k]
      }
      await this.pref.put('mixFeatures', JSON.stringify(trimmed))
      await this.pref.flush()
    } catch (err) {
      diagnostics.record('storage', 'saveMixFeatures failed', err)
    }
  }

  async downloadTrack(song: Song, streamUrl: string, quality: AudioQuality): Promise<DownloadedItem> {
    const dir = this.filesDir + '/downloads'
    try {
      if (!fileIo.accessSync(dir)) {
        fileIo.mkdirSync(dir)
      }
    } catch {
      try {
        fileIo.mkdirSync(dir)
      } catch {
        // Directory may already exist.
      }
    }

    const ext = streamUrl.toLowerCase().includes('.flac') ? 'flac'
      : streamUrl.toLowerCase().includes('.m4a') ? 'm4a' : 'mp3'
    const filePath = `${dir}/${song.id}.${ext}`
    const rawPath = `${dir}/${song.id}.${ext}.dl`
    const partPath = `${dir}/${song.id}.${ext}.part`

    const task = http.createHttp()
    let rawFile: fileIo.File | null = null
    let srcFile: fileIo.File | null = null
    let dstFile: fileIo.File | null = null
    let writeFailed = false
    try {
      rawFile = fileIo.openSync(rawPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC)
      const activeRawFd = rawFile.fd
      task.on('dataReceive', (chunk: ArrayBuffer) => {
        if (writeFailed || chunk.byteLength === 0) return
        try {
          let writtenTotal = 0
          while (writtenTotal < chunk.byteLength) {
            const slice = writtenTotal === 0 ? chunk : chunk.slice(writtenTotal)
            const n = fileIo.writeSync(activeRawFd, slice)
            if (n <= 0) {
              writeFailed = true
              break
            }
            writtenTotal += n
          }
        } catch (err) {
          diagnostics.record('storage', 'download chunk write failed', err)
          writeFailed = true
        }
      })
      const responseCode = await task.requestInStream(streamUrl, {
        header: { 'Referer': 'https://music.163.com/' },
        connectTimeout: 10000,
        readTimeout: 60000
      })
      fileIo.closeSync(rawFile.fd)
      rawFile = null
      if (responseCode !== 200 || writeFailed) {
        throw new Error('下载音频流失败')
      }
      srcFile = fileIo.openSync(rawPath, fileIo.OpenMode.READ_ONLY)
      dstFile = fileIo.openSync(partPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC)
      const finalSize = await copyTaggedFd(srcFile.fd, dstFile.fd, ext, song)
      fileIo.closeSync(srcFile.fd)
      srcFile = null
      fileIo.closeSync(dstFile.fd)
      dstFile = null
      if (finalSize <= 0) throw new Error('下载文件为空')
      try {
        if (fileIo.accessSync(filePath)) fileIo.unlinkSync(filePath)
      } catch {
        // Target may not exist yet.
      }
      fileIo.renameSync(partPath, filePath)
      return {
        song: song,
        filePath: filePath,
        quality: quality,
        sizeBytes: finalSize
      }
    } finally {
      try { task.off('dataReceive') } catch {}
      task.destroy()
      if (rawFile) { try { fileIo.closeSync(rawFile.fd) } catch {} }
      if (srcFile) { try { fileIo.closeSync(srcFile.fd) } catch {} }
      if (dstFile) { try { fileIo.closeSync(dstFile.fd) } catch {} }
      this.removeDownloadFile(rawPath)
      this.removeDownloadFile(partPath)
    }
  }

  removeDownloadFile(filePath: string): void {
    try {
      if (fileIo.accessSync(filePath)) {
        fileIo.unlinkSync(filePath)
      }
    } catch {
      // Ignore unlink error.
    }
  }

  async exportDownloadFile(context: common.UIAbilityContext, item: DownloadedItem, displayName: string): Promise<boolean> {
    if (!this.fileExists(item.filePath)) return false
    const ext = item.filePath.toLowerCase().endsWith('.flac') ? 'flac'
      : item.filePath.toLowerCase().endsWith('.m4a') ? 'm4a' : 'mp3'
    const safeName = displayName.replace(/[\\/:*?"<>|]/g, '_').trim() || String(item.song.id)
    const opts = new picker.DocumentSaveOptions()
    opts.newFileNames = [`${safeName}.${ext}`]
    const viewPicker = new picker.DocumentViewPicker(context)
    const uris = await viewPicker.save(opts)
    if (!uris || uris.length === 0) return false
    let src: fileIo.File | null = null
    let dst: fileIo.File | null = null
    try {
      src = fileIo.openSync(item.filePath, fileIo.OpenMode.READ_ONLY)
      dst = fileIo.openSync(uris[0], fileIo.OpenMode.WRITE_ONLY)
      const written = await copyTaggedFd(src.fd, dst.fd, ext, item.song)
      return written > 0
    } finally {
      if (src) { try { fileIo.closeSync(src.fd) } catch {} }
      if (dst) { try { fileIo.closeSync(dst.fd) } catch {} }
    }
  }

  openLocalFdUrl(filePath: string): OpenedLocalFile | null {
    try {
      if (!fileIo.accessSync(filePath)) return null
      const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY)
      const opened: OpenedLocalFile = { fd: file.fd, url: `fd://${file.fd}` }
      return opened
    } catch (err) {
      diagnostics.record('storage', 'openLocalFdUrl failed', err)
      return null
    }
  }

  private ensureLyricCacheDir(): string {
    const base = this.cacheDir || this.filesDir
    if (!base) return ''
    const dir = base + '/lyrics_cache'
    try {
      if (!fileIo.accessSync(dir)) fileIo.mkdirSync(dir)
    } catch {
      try { fileIo.mkdirSync(dir) } catch { /* ignore */ }
    }
    return dir
  }

  readCachedLyrics(songId: number, pref: LyricSourcePref): ParsedLyrics | null {
    try {
      const dir = this.ensureLyricCacheDir()
      if (!dir) return null
      const path = `${dir}/${songId}_${pref}.json`
      if (!fileIo.accessSync(path)) return null
      const raw = fileIo.readTextSync(path)
      if (!raw) return null
      const parsed = JSON.parse(raw) as ParsedLyrics
      if (parsed && (parsed.lines.length > 0 || parsed.plain.length > 0)) {
        return parsed
      }
      return null
    } catch (err) {
      diagnostics.record('storage', 'readCachedLyrics failed', err)
      return null
    }
  }

  writeCachedLyrics(songId: number, pref: LyricSourcePref, parsed: ParsedLyrics): void {
    try {
      if (parsed.lines.length === 0 && !parsed.plain) return
      const dir = this.ensureLyricCacheDir()
      if (!dir) return
      const path = `${dir}/${songId}_${pref}.json`
      const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC)
      try {
        fileIo.writeSync(file.fd, JSON.stringify(parsed))
      } finally {
        fileIo.closeSync(file.fd)
      }
    } catch (err) {
      diagnostics.record('storage', 'writeCachedLyrics failed', err)
    }
  }

  lyricCacheBytes(): number {
    try {
      const dir = this.ensureLyricCacheDir()
      if (!dir || !fileIo.accessSync(dir)) return 0
      const names = fileIo.listFileSync(dir)
      let total = 0
      for (let i = 0; i < names.length; i++) {
        try {
          total += fileIo.statSync(`${dir}/${names[i]}`).size
        } catch {
          // Skip unreadable file.
        }
      }
      return total
    } catch {
      return 0
    }
  }

  clearLyricCache(): void {
    try {
      const dir = this.ensureLyricCacheDir()
      if (!dir || !fileIo.accessSync(dir)) return
      const names = fileIo.listFileSync(dir)
      for (let i = 0; i < names.length; i++) {
        try { fileIo.unlinkSync(`${dir}/${names[i]}`) } catch { /* ignore */ }
      }
    } catch (err) {
      diagnostics.record('storage', 'clearLyricCache failed', err)
    }
  }

  closeFd(fd: number): void {
    if (fd < 0) return
    try {
      fileIo.closeSync(fd)
    } catch {
      // Ignore close error.
    }
  }
}
