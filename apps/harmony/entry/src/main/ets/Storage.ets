import { embedAudioMetadata } from './AudioTagger'
import { common } from '@kit.AbilityKit'
import { preferences } from '@kit.ArkData'
import { fileIo, picker } from '@kit.CoreFileKit'
import { http } from '@kit.NetworkKit'
import { AudioQuality, DownloadedItem, LyricSourcePref, ParsedLyrics, Song } from './Catalog'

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
  fadeSeconds: number
  themeMode: ThemeMode
}

const PREFS_NAME = 'youtiaomusic_store'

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
    fadeSeconds: 2,
    themeMode: 'system'
  }
}

export class LocalStore {
  private pref?: preferences.Preferences
  private filesDir: string = ''
  private cacheDir: string = ''

  async init(context: common.UIAbilityContext): Promise<UserPrefs> {
    this.filesDir = context.filesDir
    this.cacheDir = context.cacheDir
    try {
      this.pref = await preferences.getPreferences(context, PREFS_NAME)
      const defaults = defaultUserPrefs()
      const cookie = (await this.pref.get('cookie', '')) as string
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
        fadeSeconds: fadeSeconds,
        themeMode: themeMode
      }
    } catch {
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

  async saveString(key: string, value: string): Promise<void> {
    if (!this.pref) return
    try {
      await this.pref.put(key, value)
      await this.pref.flush()
    } catch {
      // Ignore persistence write error.
    }
  }

  async saveBool(key: string, value: boolean): Promise<void> {
    if (!this.pref) return
    try {
      await this.pref.put(key, value)
      await this.pref.flush()
    } catch {
      // Ignore persistence write error.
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

    const task = http.createHttp()
    try {
      const response = await task.request(streamUrl, {
        header: { 'Referer': 'https://music.163.com/' },
        connectTimeout: 10000,
        readTimeout: 60000,
        maxLimit: 100 * 1024 * 1024,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      })
      if (response.responseCode !== 200) {
        throw new Error('下载音频流失败')
      }
      const buffer = await embedAudioMetadata(response.result as ArrayBuffer, ext, song)
      const file = fileIo.openSync(filePath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC)
      try {
        fileIo.writeSync(file.fd, buffer)
      } finally {
        fileIo.closeSync(file.fd)
      }
      return {
        song: song,
        filePath: filePath,
        quality: quality,
        sizeBytes: buffer.byteLength
      }
    } finally {
      task.destroy()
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
    const src = fileIo.openSync(item.filePath, fileIo.OpenMode.READ_ONLY)
    const dst = fileIo.openSync(uris[0], fileIo.OpenMode.WRITE_ONLY)
    try {
      if (ext === 'm4a') {
        fileIo.copyFileSync(src.fd, dst.fd)
      } else {
        const bytes = new ArrayBuffer(fileIo.statSync(src.fd).size)
        if (await fileIo.read(src.fd, bytes) !== bytes.byteLength) return false
        const tagged = await embedAudioMetadata(bytes, ext, item.song)
        if (await fileIo.write(dst.fd, tagged) !== tagged.byteLength) return false
      }
      return true
    } finally {
      try { fileIo.closeSync(src.fd) } catch {}
      try { fileIo.closeSync(dst.fd) } catch {}
    }
  }

  openLocalFdUrl(filePath: string): OpenedLocalFile | null {
    try {
      if (!fileIo.accessSync(filePath)) return null
      const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY)
      const opened: OpenedLocalFile = { fd: file.fd, url: `fd://${file.fd}` }
      return opened
    } catch {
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
    } catch {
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
    } catch {
      // Ignore cache write errors.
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
    } catch {
      // Ignore clear errors.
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
