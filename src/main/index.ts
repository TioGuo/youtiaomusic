import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { app, BrowserWindow, ipcMain, Menu, nativeImage, nativeTheme, net, session as electronSession, shell, Tray, type IpcMainInvokeEvent } from 'electron'
import { BeatModelStore, MixStreams, stemModelBaseUrl, stemModels, streamSegment } from './mix-assets'
import { beatModelEvent, channels, PAGE_SIZE, stemModelEvent, syncCommandEvent, syncStatusEvent, type MusicApi, type PersonalFmMode, type PersonalFmSubMode, type ScrobblePayload, type SearchKind, type Track } from '../shared/music'
import { parseGitHubRelease } from '../shared/update'
import { dynamicCoverOf } from '../shared/dynamic-cover'
import { reportNcblScrobble } from './scrobble'
import { SyncManager } from './sync-server'
import { windowChannels } from '../shared/window'
import { recognizeAudio } from './audio-match'
import { writePlaylistTracks } from './playlist-edits'
import { catalogFor } from './catalog'
import { coverTheme } from './cover-theme'
import { downloads, downloadSong, openDownloads, repairDownloadTags, revealDownload } from './downloads'
import { CommunityIndex, fetchCommunityLyrics, isTimedText } from './lyrics'
import { day, DiskCache } from './disk-cache'
import { MemoryCache } from './memory-cache'
import {
  albumOf, artistOf, bodyOf, callNetease, commentsOf, list, number, playlistOf, playlistsOf, qualityOf, record, streamOf, string, trackOf, tracksOf, upstreamId,
} from './netease'
import { beginLogin, cancelLogin, checkLogin, currentAccount, currentCookie, loginWithCookie, loginWithSms, logout, requireSession, sendSmsCaptcha, session } from './session'

const rendererFile = join(__dirname, '../renderer/index.html')
const developmentUrl = !app.isPackaged ? process.env.ELECTRON_RENDERER_URL : undefined
let isQuitting = false
let tray: Tray | null = null
let backgroundPlayback = true
let allowLanQuickJoin = false

function desktopPrefsPath() {
  return join(app.getPath('userData'), 'desktop-prefs.json')
}

function loadDesktopPrefs() {
  try {
    const file = desktopPrefsPath()
    if (!existsSync(file)) return
    const parsed = JSON.parse(readFileSync(file, 'utf8')) as {
      backgroundPlayback?: unknown
      allowLanQuickJoin?: unknown
    }
    if (typeof parsed.backgroundPlayback === 'boolean') {
      backgroundPlayback = parsed.backgroundPlayback
    }
    if (typeof parsed.allowLanQuickJoin === 'boolean') {
      allowLanQuickJoin = parsed.allowLanQuickJoin
    }
  } catch { /* ignore */ }
}

function saveDesktopPrefs() {
  try {
    writeFileSync(desktopPrefsPath(), JSON.stringify({ backgroundPlayback, allowLanQuickJoin }), 'utf8')
  } catch { /* ignore */ }
}

function showMainWindow() {
  const win = BrowserWindow.getAllWindows()[0]
  if (win) {
    if (win.isMinimized()) win.restore()
    win.show()
    win.focus()
  } else {
    openWindow()
  }
}

function appIconPath(): string | undefined {
  const candidates = app.isPackaged
    ? [join(process.resourcesPath, 'icon.ico'), join(__dirname, '../../build/icon.ico')]
    : [join(__dirname, '../../build/icon.ico'), join(process.resourcesPath, 'icon.ico')]
  for (const candidate of candidates) {
    if (existsSync(candidate)) return candidate
  }
  return undefined
}

async function ensureTray() {
  if (tray) return
  try {
    const iconPath = appIconPath()
    let icon = iconPath ? nativeImage.createFromPath(iconPath) : nativeImage.createEmpty()
    if (icon.isEmpty()) {
      icon = await app.getFileIcon(process.execPath, { size: 'small' })
    }
    const created = new Tray(icon)
    created.setToolTip('油条音乐')
    created.setContextMenu(Menu.buildFromTemplate([
      { label: '打开油条音乐', click: () => showMainWindow() },
      { type: 'separator' },
      {
        label: '退出油条音乐',
        click: () => {
          isQuitting = true
          app.quit()
        },
      },
    ]))
    created.on('click', () => showMainWindow())
    created.on('double-click', () => showMainWindow())
    tray = created
  } catch { /* ignore */ }
}

function destroyTray() {
  if (tray) {
    tray.destroy()
    tray = null
  }
}

function offsetOf(value: unknown): number {
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < 0) {
    throw new Error('请求的页码无效。')
  }
  return value
}

function idOf(value: unknown): string {
  const id = upstreamId(value)
  if (!id) throw new Error('未找到该内容。')
  return id
}

async function tracksById(ids: string[], auth = currentCookie(), cache = catalogFor(currentAccount())) {
  if (!ids.length) return []
  const key = ids.join(',')
  return cache.batches.load(key, async () => {
    const data = bodyOf(await callNetease('song_detail', { ids: key }, auth))
    const tracks = new Map(tracksOf(data.songs).map(track => [track.id, track]))
    return cache.remember(ids.flatMap(id => {
      const track = tracks.get(id)
      return track ? [track] : []
    }))
  })
}

async function editPlaylist(pid: string, trackIds: string[], op: 'add' | 'del') {
  const { auth, account, assertCurrent } = requireSession()
  if (!Array.isArray(trackIds) || !trackIds.length || trackIds.length > 10000) {
    throw new Error('每次请选择 1 至 10000 首歌曲。')
  }
  const ids = trackIds.map(idOf)
  const cache = catalogFor(account)
  const info = await callNetease('playlist_detail', { id: pid, timestamp: Date.now() }, auth)
  const raw = record(bodyOf(info).playlist)
  const playlist = playlistOf(raw, account.id)
  if (playlist?.id !== pid || (playlist.group !== 'created' && !(op === 'del' && playlist.group === 'liked'))) {
    throw new Error(op === 'add' ? '只能添加到自己创建的歌单。' : '只能从自己的歌单移除歌曲。')
  }
  const existing = new Set(list(raw.trackIds ?? raw.tracks).map(item => upstreamId(record(item).id)))
  try {
    return await writePlaylistTracks(ids, op, existing, async batch => {
      assertCurrent()
      const response = await callNetease('playlist_tracks', {
        op, pid, tracks: batch.join(','), timestamp: Date.now(),
      }, auth)
      // API Enhanced 成功时可能在 body 中再包装一层请求结果。
      const outer = record(response.body)
      const body = record(outer.body ?? outer)
      if (response.status === 200 && body.code === 200) return 'ok'
      if (op === 'add' && body.code === 502 && /已存在|已经在/.test(string(body.message ?? body.msg))) {
        return 'exists'
      }
      throw new Error(op === 'add' ? '收藏到歌单失败，请稍后重试。' : '从歌单移除歌曲失败，请稍后重试。')
    })
  } finally {
    // 即使后一批断网，之前提交的歌曲也可能已经生效。
    cache.playlistsChanged()
  }
}

const dayInChina = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Shanghai' })
const lyricFiles = new DiskCache(join(app.getPath('userData'), 'lyrics-v1'), 64 * 1024 * 1024)
const modelFiles = new DiskCache(join(app.getPath('userData'), 'beat-this'), 20 * 1024 * 1024)
const stemModelFiles = new DiskCache(join(app.getPath('userData'), 'stem-mdx'), 40 * 1024 * 1024)
const mixStreams = new MixStreams()
const fetchAsset = (url: string, init: RequestInit) => net.fetch(url, init)
const beatModels = new BeatModelStore(modelFiles, fetchAsset, status => {
  for (const window of BrowserWindow.getAllWindows()) {
    if (isTrustedFrame(window.webContents.getURL())) window.webContents.send(beatModelEvent, status)
  }
})
const stemModelStore = new BeatModelStore(stemModelFiles, fetchAsset, status => {
  for (const window of BrowserWindow.getAllWindows()) {
    if (isTrustedFrame(window.webContents.getURL())) window.webContents.send(stemModelEvent, status)
  }
}, stemModels, stemModelBaseUrl)
const syncManager = new SyncManager(
  status => {
    for (const window of BrowserWindow.getAllWindows()) {
      if (isTrustedFrame(window.webContents.getURL())) window.webContents.send(syncStatusEvent, status)
    }
  },
  (command, peer) => {
    for (const window of BrowserWindow.getAllWindows()) {
      if (isTrustedFrame(window.webContents.getURL())) window.webContents.send(syncCommandEvent, command, peer)
    }
  },
  () => currentAccount()?.id ?? '',
)
const community = new CommunityIndex()
// 空字符串表示 AMLL 没有匹配的歌词，避免每次播放都重新检索。
const ttml = new MemoryCache<string>(64, 60 * 60_000)

const endpoints: MusicApi = {
  async discover() {
    return catalogFor(currentAccount()).discovery.load('home', async () => {
      const response = await callNetease('personalized', { limit: 10 }, currentCookie())
      return playlistsOf(bodyOf(response).result)
    })
  },
  async dailyRecommendations() {
    const { auth, account } = requireSession()
    const cache = catalogFor(account)
    return cache.daily.load(dayInChina.format(), async () => {
      const response = await callNetease('recommend_songs', {}, auth)
      const body = bodyOf(response, '暂时无法加载每日推荐，请重试。')
      const tracks = tracksOf(record(body.data).dailySongs ?? body.recommend)
      const first = tracks[0]
      if (first && !first.cover) {
        try {
          first.cover = (await tracksById([first.id], auth, cache))[0]?.cover ?? null
        } catch { /* 缺少封面不影响日推列表。 */ }
      }
      return cache.remember(tracks)
    })
  },
  async heartbeatTracks(seedTrackId) {
    const { auth, account } = requireSession('登录后即可开启心动模式。')
    const cache = catalogFor(account)
    const firstPage = await cache.library.load('0', async () => {
      const response = await callNetease('user_playlist', { uid: account.id, limit: PAGE_SIZE, offset: 0, timestamp: Date.now() }, auth)
      const body = bodyOf(response, '暂时无法加载音乐库，请重试或重新登录。')
      return { items: playlistsOf(body.playlist, account.id, true), hasMore: body.more === true && list(body.playlist).length > 0 }
    })
    const likedPlaylist = firstPage.items.find(playlist => playlist.group === 'liked')
    if (!likedPlaylist) throw new Error('未找到「我喜欢的音乐」歌单。')
    const likedResponse = await callNetease('likelist', { uid: account.id }, auth)
    const likedIds = list(bodyOf(likedResponse, '暂时无法读取喜欢的歌曲。').ids).map(upstreamId).filter(Boolean)
    if (!likedIds.length) throw new Error('请先喜欢至少一首歌曲后再开启心动模式。')
    const requestedSeed = upstreamId(seedTrackId)
    const seedId = requestedSeed && likedIds.includes(requestedSeed)
      ? requestedSeed
      : likedIds[Math.floor(Math.random() * likedIds.length)]
    const response = await callNetease('playmode_intelligence_list', {
      id: seedId, pid: likedPlaylist.id, sid: seedId,
    }, auth)
    const body = bodyOf(response, '暂时无法开启心动模式，请稍后重试。')
    const seen = new Set<string>()
    const tracks = list(body.data).flatMap(item => {
      const entry = record(item)
      const track = trackOf(entry.songInfo ?? entry)
      if (!track || seen.has(track.id)) return []
      seen.add(track.id)
      return [track]
    })
    if (!tracks.length) throw new Error('暂时无法生成心动歌单，请稍后重试。')
    return cache.remember(tracks)
  },
  async personalFmTracks(mode = 'DEFAULT', subMode) {
    const validModes = new Set<PersonalFmMode>(['DEFAULT', 'FAMILIAR', 'EXPLORE', 'SCENE_RCMD'])
    const validSubModes = new Set<PersonalFmSubMode>(['FOCUS', 'EXERCISE', 'NIGHT_EMO'])
    const safeMode: PersonalFmMode = typeof mode === 'string' && validModes.has(mode as PersonalFmMode)
      ? mode as PersonalFmMode
      : 'DEFAULT'
    const safeSubMode: PersonalFmSubMode | undefined = safeMode === 'SCENE_RCMD'
      ? (typeof subMode === 'string' && validSubModes.has(subMode as PersonalFmSubMode) ? subMode as PersonalFmSubMode : 'FOCUS')
      : undefined
    const auth = currentCookie()
    const cache = catalogFor(currentAccount())
    const seen = new Set<string>()
    const collected: Track[] = []

    const fetchBatch = async (endpoint: 'personal_fm_mode' | 'personal_fm') => {
      const query: Record<string, unknown> = endpoint === 'personal_fm_mode'
        ? { mode: safeMode, ...(safeSubMode ? { submode: safeSubMode } : {}), limit: 6 }
        : {}
      const response = await callNetease(endpoint, query, auth)
      const body = bodyOf(response, '暂时无法获取私人 FM 推荐，请稍后重试。')
      for (const item of list(body.data)) {
        const entry = record(item)
        const track = trackOf(entry.songInfo ?? entry)
        if (!track || seen.has(track.id)) continue
        seen.add(track.id)
        collected.push(track)
      }
    }

    await fetchBatch('personal_fm_mode')
    if (collected.length < 3) {
      await fetchBatch('personal_fm_mode').catch(() => {})
    }
    if (!collected.length && safeMode === 'DEFAULT') {
      await fetchBatch('personal_fm').catch(() => {})
    }
    if (!collected.length) throw new Error('暂时无法获取私人 FM 推荐，请稍后重试。')
    return cache.remember(collected)
  },
  async personalFmTrash(id) {
    const { auth } = requireSession('登录后可使用私人 FM 不喜欢反馈。')
    const songId = idOf(id)
    const response = await callNetease('fm_trash', { id: songId, time: 25 }, auth)
    bodyOf(response, '提交不喜欢反馈失败，请稍后重试。')
  },
  async scrobble(payload: ScrobblePayload) {
    const auth = currentCookie()
    if (!auth) return false
    const trackId = upstreamId(payload?.id)
    if (!trackId) return false
    const action = payload.action === 'startPlay' ? 'startPlay' : 'play'
    const playedSec = Math.max(0, Math.round(Number(payload.playedSec) || 0))
    if (action === 'play' && playedSec <= 0) return false
    const mode = payload.mode === 'legacy' ? 'legacy' : 'ncbl'
    if (mode === 'ncbl') {
      if (action === 'startPlay') return true
      return reportNcblScrobble({ ...payload, id: trackId, playedSec, mode: 'ncbl' }, auth)
    }
    const sourceId = upstreamId(payload.sourceId) || trackId
    const response = await callNetease('scrobble', {
      id: trackId,
      sourceid: sourceId,
      ...(action === 'play' ? { time: playedSec } : {}),
    }, auth)
    const body = record(response.body)
    return response.status === 200 && (body.code === 200 || body.data === 'success')
  },
  async search(query, kind: SearchKind, offset) {
    if (typeof query !== 'string' || !query.trim() || query.length > 100) throw new Error('请输入有效的搜索词。')
    if (kind !== 'tracks' && kind !== 'artists' && kind !== 'playlists') throw new Error('无效的搜索类型。')
    const cache = catalogFor(currentAccount())
    return cache.search.load(JSON.stringify([kind, offsetOf(offset), query.trim()]), async () => {
      const response = await callNetease('cloudsearch', {
        keywords: query.trim(), type: { tracks: 1, artists: 100, playlists: 1000 }[kind], limit: PAGE_SIZE, offset,
      }, currentCookie())
      const result = record(bodyOf(response).result)
      const source = list(result[kind === 'tracks' ? 'songs' : kind])
      const total = number(result[{ tracks: 'songCount', artists: 'artistCount', playlists: 'playlistCount' }[kind]])
      return {
        tracks: kind === 'tracks' ? cache.remember(tracksOf(source)) : [],
        artists: kind === 'artists' ? source.map(artistOf).filter(artist => artist !== null) : [],
        playlists: kind === 'playlists' ? playlistsOf(source) : [],
        hasMore: source.length > 0 && offset + source.length < total,
      }
    })
  },
  async artist(id) {
    const artistId = idOf(id)
    return catalogFor(currentAccount()).artists.load(artistId, async () => {
      const response = await callNetease('artists', { id: artistId }, currentCookie())
      const artist = artistOf(bodyOf(response).artist)
      if (!artist) throw new Error('该艺人主页暂不可用。')
      return artist
    })
  },
  async artistTracks(id, offset, order = 'hot') {
    const cache = catalogFor(currentAccount())
    const artistId = idOf(id)
    const safeOrder = order === 'time' ? 'time' : 'hot'
    return cache.artistTracks.load(artistId + ':' + safeOrder + ':' + offsetOf(offset), async () => {
      const response = await callNetease('artist_songs', {
        id: artistId, offset, limit: PAGE_SIZE, order: safeOrder,
      }, currentCookie())
      const body = bodyOf(response)
      return { items: cache.remember(tracksOf(body.songs)), hasMore: body.more === true && list(body.songs).length > 0 }
    })
  },
  async artistAlbums(id, offset) {
    const cache = catalogFor(currentAccount())
    const artistId = idOf(id)
    return cache.artistAlbums.load(artistId + ':' + offsetOf(offset), async () => {
      const response = await callNetease('artist_album', {
        id: artistId, offset, limit: PAGE_SIZE,
      }, currentCookie())
      const body = bodyOf(response)
      const items = list(body.hotAlbums).map(albumOf).filter(item => item !== null)
      return { items, hasMore: body.more === true && items.length > 0 }
    })
  },
  async album(id) {
    const cache = catalogFor(currentAccount())
    const albumId = idOf(id)
    return cache.albums.load(albumId, async () => {
      const response = await callNetease('album', { id: albumId }, currentCookie())
      const body = bodyOf(response)
      const rawAlbum = record(body.album)
      const summary = albumOf(rawAlbum)
      if (!summary) throw new Error('该专辑暂不可用。')
      const tracks = cache.remember(tracksOf(body.songs).map(track => ({
        ...track,
        album: track.album || summary.name,
        albumId: track.albumId || summary.id,
        cover: track.cover || summary.cover,
      })))
      return {
        album: { ...summary, size: tracks.length || summary.size },
        description: string(rawAlbum.description).replace(/\s+/g, ' ').trim(),
        tracks,
      }
    })
  },
  async playlist(id, offset) {
    const start = offsetOf(offset)
    const account = currentAccount()
    const auth = currentCookie()
    const cache = catalogFor(account)
    const pid = idOf(id)
    const { playlist, trackIds, tracks } = await cache.playlists.load(pid, async () => {
      const info = await callNetease('playlist_detail', { id: pid, timestamp: Date.now() }, auth)
      const raw = record(bodyOf(info).playlist)
      const playlist = playlistOf(raw, account?.id)
      if (!playlist) throw new Error('该歌单暂不可用。')
      const trackIds = list(raw.trackIds).map(entry => upstreamId(record(entry).id)).filter(Boolean)
      const tracks = trackIds.length ? [] : cache.remember(tracksOf(raw.tracks))
      const actualCount = trackIds.length || tracks.length
      const syncedPlaylist = actualCount > 0 && playlist.trackCount !== actualCount
        ? { ...playlist, trackCount: actualCount }
        : playlist
      if (actualCount > 0 && playlist.trackCount !== actualCount) {
        cache.libraryChanged()
      }
      return { playlist: syncedPlaylist, trackIds, tracks }
    })
    const end = start + PAGE_SIZE
    const items = trackIds.length
      ? await tracksById(trackIds.slice(start, end), auth, cache)
      : tracks.slice(start, end)
    const total = trackIds.length || tracks.length
    return { playlist, items, hasMore: end < total, trackIds: start === 0 ? trackIds : [] }
  },
  async playlistTracks(ids) {
    if (!Array.isArray(ids) || ids.length > 100) throw new Error('无效的歌曲列表。')
    return tracksById(ids.map(idOf))
  },
  async library(offset) {
    const { auth, account } = requireSession('登录后即可查看音乐库。')
    return catalogFor(account).library.load(String(offsetOf(offset)), async () => {
      const response = await callNetease('user_playlist', { uid: account.id, limit: PAGE_SIZE, offset, timestamp: Date.now() }, auth)
      const body = bodyOf(response, '暂时无法加载音乐库，请重试或重新登录。')
      return { items: playlistsOf(body.playlist, account.id, true), hasMore: body.more === true && list(body.playlist).length > 0 }
    })
  },
  async session() {
    const account = await session()
    syncManager.refreshAccount()
    return account
  },
  beginLogin,
  async checkLogin(id) {
    if (typeof id !== 'string' || !/^[a-f\d-]{36}$/.test(id)) return { status: 'expired' }
    const result = await checkLogin(id)
    if (result.status === 'authorized') syncManager.refreshAccount()
    return result
  },
  cancelLogin,
  sendSmsCaptcha(phone) {
    if (typeof phone !== 'string') throw new Error('请输入有效的手机号。')
    return sendSmsCaptcha(phone)
  },
  async loginWithSms(phone, captcha) {
    if (typeof phone !== 'string' || typeof captcha !== 'string') throw new Error('请输入手机号和验证码。')
    const account = await loginWithSms(phone, captcha)
    syncManager.refreshAccount()
    return account
  },
  async loginWithCookie(rawCookie) {
    if (typeof rawCookie !== 'string') throw new Error('请输入 Cookie。')
    const account = await loginWithCookie(rawCookie)
    syncManager.refreshAccount()
    return account
  },
  async logout() {
    await logout()
    catalogFor(null)
    syncManager.refreshAccount()
  },
  async likedIds() {
    const { auth, account } = requireSession()
    const response = await callNetease('likelist', { uid: account.id }, auth)
    return list(bodyOf(response, '暂时无法读取喜欢的歌曲。').ids).map(upstreamId).filter(Boolean)
  },
  async setLiked(id, liked) {
    const { auth, account } = requireSession()
    const cache = catalogFor(account)
    if (typeof liked !== 'boolean') throw new Error('无效的喜欢状态。')
    const response = await callNetease('like', { id: idOf(id), like: String(liked) }, auth)
    bodyOf(response, '更新喜欢状态失败，请稍后重试。')
    cache.playlistsChanged()
  },
  async createPlaylist(name, isPrivate) {
    const { auth, account } = requireSession()
    const cache = catalogFor(account)
    const title = typeof name === 'string' ? name.trim() : ''
    if (!title || title.length > 40) throw new Error('请输入 1 至 40 个字符的歌单名称。')
    const response = await callNetease('playlist_create', {
      name: title, privacy: isPrivate === true ? '10' : '0',
    }, auth)
    const body = bodyOf(response, '创建歌单失败，请稍后重试。')
    const raw = record(body.playlist)
    const created = playlistOf(
      {
        ...raw,
        id: raw.id ?? body.id,
        name: string(raw.name) || title,
        trackCount: raw.trackCount ?? 0,
        userId: raw.userId ?? account.id,
      },
      account.id,
    )
    if (!created) throw new Error('创建歌单失败，请稍后重试。')
    cache.playlistsChanged()
    return created
  },
  async deletePlaylist(id) {
    const { auth, account, assertCurrent } = requireSession()
    const cache = catalogFor(account)
    const pid = idOf(id)
    const info = await callNetease('playlist_detail', { id: pid, timestamp: Date.now() }, auth)
    const playlist = playlistOf(record(bodyOf(info).playlist), account.id)
    if (playlist?.id !== pid || playlist.group !== 'created') throw new Error('只能删除自己创建的歌单。')
    assertCurrent()
    const response = await callNetease('playlist_delete', { id: pid }, auth)
    bodyOf(response, '删除歌单失败，请稍后重试。')
    cache.playlistsChanged()
  },
  async subscribePlaylist(id, subscribed) {
    const { auth, account } = requireSession()
    const cache = catalogFor(account)
    if (typeof subscribed !== 'boolean') throw new Error('无效的收藏状态。')
    const pid = idOf(id)
    const response = await callNetease('playlist_subscribe', { id: pid, t: subscribed ? 1 : 2 }, auth)
    bodyOf(response, subscribed ? '收藏歌单失败，请稍后重试。' : '取消收藏失败，请稍后重试。')
    cache.playlistsChanged()
  },
  async addTracksToPlaylist(playlistId, trackIds) {
    const { changed, skipped } = await editPlaylist(idOf(playlistId), trackIds, 'add')
    return { added: changed, skipped }
  },
  async removeTracksFromPlaylist(playlistId, trackIds) {
    const { changed } = await editPlaylist(idOf(playlistId), trackIds, 'del')
    return changed
  },
  downloads,
  openDownloads,
  revealDownload,
  repairDownloadTags: file => repairDownloadTags(file, currentCookie()),
  async downloadSong(id, quality) {
    const { auth } = requireSession()
    if (!qualityOf(quality)) throw new Error('无效的下载音质。')
    return downloadSong(idOf(id), quality, auth)
  },
  coverTheme,
  async dynamicCover(id) {
    const { auth } = requireSession()
    const response = await callNetease('song_dynamic_cover', { id: idOf(id) }, auth)
    return dynamicCoverOf(bodyOf(response, 'Unable to fetch dynamic cover'))
  },
  async stream(id, quality) {
    const songId = idOf(id)
    const account = currentAccount()?.id
    if (!qualityOf(quality)) throw new Error('无效的音质选项。')
    const auth = currentCookie()
    if (quality !== 'standard') {
      // 使用现有会话向网易云请求音质，服务端没有可播链接时再请求标准音源。
      const response = await callNetease('song_url_v1', { id: songId, level: quality, crypto: 'weapi' }, auth)
      const stream = streamOf(list(record(response.body).data)[0])
      if (stream) return mixStreams.remember(stream, account)
    }
    const response = await callNetease('song_url', { id: songId, br: 128000 }, auth)
    const stream = streamOf(list(bodyOf(response).data)[0])
    return stream ? mixStreams.remember({ ...stream, quality: stream.quality ?? 'standard' }, account) : null
  },
  async streamSegment(url, edge, duration) {
    if (!mixStreams.allows(url, currentAccount()?.id)) return null
    const segment = await streamSegment(url, edge, duration, fetchAsset).catch(() => null)
    return mixStreams.allows(url, currentAccount()?.id) ? segment : null
  },
  beatModels: () => beatModels.load(),
  beatModelStatus: () => beatModels.status(),
  async downloadBeatModels() { await beatModels.load() },
  stemModels: () => stemModelStore.cachedOnly(),
  stemModelStatus: () => stemModelStore.status(),
  async downloadStemModels() { await stemModelStore.load() },
  async comments(id, offset) {
    const response = await callNetease('comment_music', {
      id: idOf(id), offset: offsetOf(offset), limit: 20,
    }, currentCookie())
    const body = bodyOf(response, '评论加载失败，请稍后重试。')
    const count = list(body.comments).length
    return {
      hot: commentsOf(body.hotComments), latest: commentsOf(body.comments),
      total: Math.max(0, number(body.total)),
      next: body.more === true && count ? offset + count : null,
    }
  },
  async postComment(id, text, replyTo) {
    const { auth } = requireSession()
    const content = typeof text === 'string' ? text.trim() : ''
    if (!content || content.length > 140) throw new Error('请输入 1 到 140 字的评论。')
    const target = replyTo === undefined ? { t: 1 } : { t: 2, commentId: idOf(replyTo) }
    bodyOf(await callNetease('comment', { type: 0, id: idOf(id), content, ...target }, auth),
      '评论未发送，请检查登录状态和评论内容。')
  },
  async likeComment(id, commentId, liked) {
    const { auth } = requireSession()
    if (typeof liked !== 'boolean') throw new Error('点赞状态无效。')
    bodyOf(await callNetease('comment_like', { type: 0, id: idOf(id), cid: idOf(commentId), t: liked ? 1 : 0 }, auth),
      '点赞操作失败，请稍后重试。')
  },
  async lyrics(id, refresh) {
    const key = idOf(id)
    const account = currentAccount()
    const auth = currentCookie()
    const cache = catalogFor(account).lyrics
    const file = 'netease:' + (account?.id ?? 'guest') + ':' + key
    if (refresh) cache.delete(key)
    return cache.load(key, async () => {
      if (!refresh) {
        const saved = await lyricFiles.read(file, day, 2 * 1024 * 1024)
        if (saved) {
          try {
            const parsed = JSON.parse(saved.toString())
            if (typeof parsed.original === 'string' && typeof parsed.translation === 'string'
              && typeof parsed.romanization === 'string') return parsed
          } catch { /* 缓存损坏时按正常流程重新获取。 */ }
        }
      }
      const body = bodyOf(await callNetease('lyric', { id: key }, auth))
      const lyrics = {
        original: string(record(body.lrc).lyric),
        translation: string(record(body.tlyric).lyric),
        romanization: string(record(body.romalrc).lyric),
      }
      if (lyrics.original.trim()) void lyricFiles.write(file, JSON.stringify(lyrics))
      else cache.delete(key)
      return lyrics
    })
  },
  ttmlLyrics(id, refresh) {
    const key = idOf(id)
    const auth = currentCookie()
    const cache = catalogFor(currentAccount())
    void community.refresh(lyricFiles)
    if (refresh) ttml.delete(key)
    return ttml.load(key, async () => {
      const file = 'amll:' + key
      const miss = 'amll-miss:' + key
      if (!refresh) {
        const saved = await lyricFiles.read(file, 7 * day, 1024 * 1024)
        const xml = saved?.toString()
        if (isTimedText(xml)) return xml
        if (await lyricFiles.read(miss, day, 16)) return ''
      }
      const xml = await fetchCommunityLyrics(key, ids => tracksById(ids, auth, cache), community, await cache.songs.get(key))
      if (xml) void lyricFiles.write(file, xml)
      // 索引未就绪时只能依赖在线检索，未命中不写入磁盘。
      else if (community.current) void lyricFiles.write(miss, '1')
      return xml ?? ''
    }).then(xml => xml || null)
  },
  recognizeAudio(samples, durationSeconds) {
    const auth = currentCookie()
    const cache = catalogFor(currentAccount())
    return recognizeAudio(samples, durationSeconds, ids => tracksById(ids, auth, cache))
  },
  async syncStatus() {
    return syncManager.getStatus()
  },
  async syncStartHost(options) {
    if (typeof options?.allowLanQuickJoin === 'boolean') {
      allowLanQuickJoin = options.allowLanQuickJoin
      saveDesktopPrefs()
    }
    return syncManager.startHost({ ...options, allowLanQuickJoin })
  },
  async syncJoin(options) {
    return syncManager.joinRoom(options)
  },
  async syncStop(keepHost) {
    return syncManager.stopSession(keepHost === true)
  },
  async syncPublishState(state) {
    syncManager.publishHostState(state)
  },
  async syncSendCommand(command) {
    return syncManager.sendCommand(command)
  },
  async syncSetListenTogether(enabled) {
    return syncManager.setListenTogether(Boolean(enabled))
  },
  async syncInviteDevice(targetWsUrl, listenTogether) {
    return syncManager.inviteDevice(String(targetWsUrl ?? ''), Boolean(listenTogether))
  },
  async syncStartDiscovery() {
    syncManager.startDiscovery()
  },
  async syncStopDiscovery() {
    syncManager.stopDiscovery()
  },
  async getBackgroundPlayback() {
    return backgroundPlayback
  },
  async setBackgroundPlayback(enabled) {
    backgroundPlayback = Boolean(enabled)
    saveDesktopPrefs()
    if (backgroundPlayback) void ensureTray()
    else destroyTray()
    return backgroundPlayback
  },
  async checkForUpdates() {
    const response = await net.fetch('https://api.github.com/repos/TioGuo/youtiaomusic/releases/latest', {
      headers: {
        Accept: 'application/vnd.github+json',
        'User-Agent': `youtiaomusic/${app.getVersion()}`,
      },
      signal: AbortSignal.timeout(10_000),
    })
    if (!response.ok) throw new Error(`GitHub release check failed (${response.status})`)
    return parseGitHubRelease(await response.json(), app.getVersion())
  },
  async openRelease(url) {
    const parsed = new URL(String(url ?? ''))
    if (parsed.protocol !== 'https:' || parsed.hostname !== 'github.com'
      || !parsed.pathname.startsWith('/TioGuo/youtiaomusic/releases')) {
      throw new Error('Invalid release URL')
    }
    await shell.openExternal(parsed.toString())
  },
}

function isTrustedFrame(address: string): boolean {
  try {
    const url = new URL(address)
    if (developmentUrl && url.origin === new URL(developmentUrl).origin) return true
    return url.protocol === 'file:' && fileURLToPath(url).toLowerCase() === rendererFile.toLowerCase()
  } catch {
    return false
  }
}

function assertTrustedRequest(event: IpcMainInvokeEvent): void {
  // 账号、音源与下载能力只接受本地应用主框架发起的调用。
  if (!event.senderFrame || event.senderFrame !== event.sender.mainFrame || !isTrustedFrame(event.senderFrame.url)) {
    throw new Error('无效的调用来源。')
  }
}

function register<Name extends keyof MusicApi>(name: Name): void {
  const method = endpoints[name] as (...args: unknown[]) => Promise<unknown>
  ipcMain.handle(channels[name], async (event, ...args: unknown[]) => {
    assertTrustedRequest(event)
    return method(...args)
  })
}

function windowFor(event: IpcMainInvokeEvent): BrowserWindow {
  assertTrustedRequest(event)
  const window = BrowserWindow.fromWebContents(event.sender)
  if (!window) throw new Error('找不到当前窗口。')
  return window
}

function registerWindowControls(): void {
  ipcMain.handle(windowChannels.status, event => windowFor(event).isMaximized())
  ipcMain.handle(windowChannels.action, (event, action: unknown) => {
    const window = windowFor(event)
    switch (action) {
      case 'minimize': window.minimize(); return
      case 'toggle-maximized':
        if (window.isMaximized()) window.unmaximize()
        else window.maximize()
        return
      case 'close': window.close(); return
      default: throw new Error('无效的窗口操作。')
    }
  })
}

function openWindow() {
  const icon = appIconPath()
  const window = new BrowserWindow({
    title: '油条音乐',
    icon,
    frame: false,
    width: 1440,
    height: 920,
    minWidth: 700,
    minHeight: 560,
    backgroundColor: nativeTheme.shouldUseDarkColors ? '#080808' : '#f6f6f7',
    autoHideMenuBar: true,
    webPreferences: {
      preload: join(__dirname, '../preload/index.js'),
      contextIsolation: true,
      sandbox: true,
      nodeIntegration: false,
    },
  })
  window.on('maximize', () => window.webContents.send(windowChannels.changed, true))
  window.on('unmaximize', () => window.webContents.send(windowChannels.changed, false))
  window.on('close', event => {
    if (!isQuitting && backgroundPlayback) {
      event.preventDefault()
      window.hide()
      void ensureTray()
    }
  })
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }))
  window.webContents.on('will-navigate', event => event.preventDefault())
  if (developmentUrl) void window.loadURL(developmentUrl)
  else void window.loadFile(rendererFile)
}

if (process.platform === 'win32') {
  app.setAppUserModelId('com.youtiaomusic.app')
}

if (!app.requestSingleInstanceLock()) {
  app.quit()
} else {
  app.on('second-instance', () => {
    showMainWindow()
  })
  void app.whenReady().then(() => {
    loadDesktopPrefs()
    const browserSession = electronSession.defaultSession
    // Anonymous media elements need CORS for MediaElementAudioSourceNode.
    browserSession.webRequest.onHeadersReceived({
      urls: ['https://*.music.126.net/*', 'https://*.music.163.com/*'],
    }, (details, done) => {
      if (details.resourceType !== 'media' || !details.webContents || !isTrustedFrame(details.webContents.getURL())) {
        done({})
        return
      }
      const headers = { ...details.responseHeaders }
      for (const name of Object.keys(headers)) {
        if (name.toLowerCase() === 'access-control-allow-origin') delete headers[name]
      }
      headers['Access-Control-Allow-Origin'] = ['*']
      done({ responseHeaders: headers })
    })
    browserSession.setPermissionRequestHandler((webContents, permission, callback, details) => {
      if (!isTrustedFrame(webContents.getURL())) {
        callback(false)
        return
      }
      if (permission === 'display-capture') {
        callback(true)
        return
      }
      const types = 'mediaTypes' in details && Array.isArray(details.mediaTypes) ? details.mediaTypes : []
      callback(permission === 'media' && types.length > 0 && types.every(type => type === 'audio'))
    })
    browserSession.setPermissionCheckHandler((webContents, permission, _origin, details) => {
      if (!webContents || !isTrustedFrame(webContents.getURL())) return false
      if (permission === 'display-capture') return true
      return permission === 'media' && (!details.mediaType || details.mediaType === 'audio')
    })
    browserSession.setDisplayMediaRequestHandler((request, callback) => {
      if (!request.frame || !isTrustedFrame(request.frame.url)) {
        callback({})
        return
      }
      // 使用自身主框架作为占位视频源，仅配合 Windows WASAPI loopback 采集系统音频。
      callback({ video: request.frame, audio: 'loopback' })
    })
    for (const name of Object.keys(channels) as (keyof MusicApi)[]) register(name)
    registerWindowControls()
    openWindow()
    if (backgroundPlayback) void ensureTray()
    syncManager.startDiscovery()
    void syncManager.startHost({ allowLanQuickJoin }).catch(() => {})
    // 错开首屏会话校验与推荐请求，避免冷启动大索引下载挤占代理连接。
    setTimeout(() => void community.refresh(lyricFiles), 5_000).unref()
    app.on('activate', () => {
      showMainWindow()
    })
  })
  app.on('before-quit', () => {
    isQuitting = true
    destroyTray()
    syncManager.dispose()
  })
  app.on('window-all-closed', () => {
    if (isQuitting || !backgroundPlayback) app.quit()
  })
}
