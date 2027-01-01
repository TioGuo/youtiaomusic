import { contextBridge, ipcRenderer } from 'electron'
import {
  beatModelEvent,
  channels,
  stemModelEvent,
  syncCommandEvent,
  syncStatusEvent,
  type BeatModelStatus,
  type MusicBridge,
} from '../shared/music'
import type { SyncCommand, SyncPeer, SyncStatus } from '../shared/sync'
import { windowChannels, type WindowControls } from '../shared/window'

const music: MusicBridge = {
  discover: () => ipcRenderer.invoke(channels.discover),
  dailyRecommendations: () => ipcRenderer.invoke(channels.dailyRecommendations),
  heartbeatTracks: seedTrackId => ipcRenderer.invoke(channels.heartbeatTracks, seedTrackId),
  personalFmTracks: (mode, subMode) => ipcRenderer.invoke(channels.personalFmTracks, mode, subMode),
  personalFmTrash: id => ipcRenderer.invoke(channels.personalFmTrash, id),
  scrobble: payload => ipcRenderer.invoke(channels.scrobble, payload),
  search: (query, kind, offset) => ipcRenderer.invoke(channels.search, query, kind, offset),
  artist: id => ipcRenderer.invoke(channels.artist, id),
  artistTracks: (id, offset, order) => ipcRenderer.invoke(channels.artistTracks, id, offset, order),
  artistAlbums: (id, offset) => ipcRenderer.invoke(channels.artistAlbums, id, offset),
  album: id => ipcRenderer.invoke(channels.album, id),
  playlist: (id, offset) => ipcRenderer.invoke(channels.playlist, id, offset),
  playlistTracks: ids => ipcRenderer.invoke(channels.playlistTracks, ids),
  library: offset => ipcRenderer.invoke(channels.library, offset),
  session: () => ipcRenderer.invoke(channels.session),
  beginLogin: () => ipcRenderer.invoke(channels.beginLogin),
  checkLogin: id => ipcRenderer.invoke(channels.checkLogin, id),
  cancelLogin: id => ipcRenderer.invoke(channels.cancelLogin, id),
  sendSmsCaptcha: phone => ipcRenderer.invoke(channels.sendSmsCaptcha, phone),
  loginWithSms: (phone, captcha) => ipcRenderer.invoke(channels.loginWithSms, phone, captcha),
  loginWithCookie: rawCookie => ipcRenderer.invoke(channels.loginWithCookie, rawCookie),
  logout: () => ipcRenderer.invoke(channels.logout),
  likedIds: () => ipcRenderer.invoke(channels.likedIds),
  setLiked: (id, liked) => ipcRenderer.invoke(channels.setLiked, id, liked),
  createPlaylist: (name, isPrivate) => ipcRenderer.invoke(channels.createPlaylist, name, isPrivate),
  deletePlaylist: id => ipcRenderer.invoke(channels.deletePlaylist, id),
  subscribePlaylist: (id, subscribed) => ipcRenderer.invoke(channels.subscribePlaylist, id, subscribed),
  addTracksToPlaylist: (playlistId, trackIds) => ipcRenderer.invoke(channels.addTracksToPlaylist, playlistId, trackIds),
  removeTracksFromPlaylist: (playlistId, trackIds) => ipcRenderer.invoke(channels.removeTracksFromPlaylist, playlistId, trackIds),
  downloadSong: (id, quality) => ipcRenderer.invoke(channels.downloadSong, id, quality),
  downloads: () => ipcRenderer.invoke(channels.downloads),
  openDownloads: () => ipcRenderer.invoke(channels.openDownloads),
  revealDownload: file => ipcRenderer.invoke(channels.revealDownload, file),
  repairDownloadTags: file => ipcRenderer.invoke(channels.repairDownloadTags, file),
  stream: (id, quality) => ipcRenderer.invoke(channels.stream, id, quality),
  streamSegment: (url, edge, duration) => ipcRenderer.invoke(channels.streamSegment, url, edge, duration),
  beatModels: () => ipcRenderer.invoke(channels.beatModels),
  beatModelStatus: () => ipcRenderer.invoke(channels.beatModelStatus),
  downloadBeatModels: () => ipcRenderer.invoke(channels.downloadBeatModels),
  onBeatModelStatus(callback) {
    const listener = (_event: Electron.IpcRendererEvent, status: BeatModelStatus) => callback(status)
    ipcRenderer.on(beatModelEvent, listener)
    return () => ipcRenderer.removeListener(beatModelEvent, listener)
  },
  stemModels: () => ipcRenderer.invoke(channels.stemModels),
  stemModelStatus: () => ipcRenderer.invoke(channels.stemModelStatus),
  downloadStemModels: () => ipcRenderer.invoke(channels.downloadStemModels),
  onStemModelStatus(callback) {
    const listener = (_event: Electron.IpcRendererEvent, status: BeatModelStatus) => callback(status)
    ipcRenderer.on(stemModelEvent, listener)
    return () => ipcRenderer.removeListener(stemModelEvent, listener)
  },
  comments: (id, offset) => ipcRenderer.invoke(channels.comments, id, offset),
  postComment: (id, text, replyTo) => ipcRenderer.invoke(channels.postComment, id, text, replyTo),
  likeComment: (id, commentId, liked) => ipcRenderer.invoke(channels.likeComment, id, commentId, liked),
  lyrics: (id, refresh) => ipcRenderer.invoke(channels.lyrics, id, refresh),
  ttmlLyrics: (id, refresh) => ipcRenderer.invoke(channels.ttmlLyrics, id, refresh),
  coverTheme: cover => ipcRenderer.invoke(channels.coverTheme, cover),
  dynamicCover: id => ipcRenderer.invoke(channels.dynamicCover, id),
  recognizeAudio: (samples, durationSeconds) => ipcRenderer.invoke(channels.recognizeAudio, samples, durationSeconds),
  syncStatus: () => ipcRenderer.invoke(channels.syncStatus),
  syncStartHost: options => ipcRenderer.invoke(channels.syncStartHost, options),
  syncJoin: options => ipcRenderer.invoke(channels.syncJoin, options),
  syncStop: keepHost => ipcRenderer.invoke(channels.syncStop, keepHost),
  syncPublishState: state => ipcRenderer.invoke(channels.syncPublishState, state),
  syncSendCommand: command => ipcRenderer.invoke(channels.syncSendCommand, command),
  syncSetListenTogether: enabled => ipcRenderer.invoke(channels.syncSetListenTogether, enabled),
  syncInviteDevice: (targetWsUrl, listenTogether) => ipcRenderer.invoke(channels.syncInviteDevice, targetWsUrl, listenTogether),
  syncStartDiscovery: () => ipcRenderer.invoke(channels.syncStartDiscovery),
  syncStopDiscovery: () => ipcRenderer.invoke(channels.syncStopDiscovery),
  getBackgroundPlayback: () => ipcRenderer.invoke(channels.getBackgroundPlayback),
  setBackgroundPlayback: enabled => ipcRenderer.invoke(channels.setBackgroundPlayback, enabled),
  checkForUpdates: () => ipcRenderer.invoke(channels.checkForUpdates),
  openRelease: url => ipcRenderer.invoke(channels.openRelease, url),
  onSyncStatus(callback) {
    const listener = (_event: Electron.IpcRendererEvent, status: SyncStatus) => callback(status)
    ipcRenderer.on(syncStatusEvent, listener)
    return () => ipcRenderer.removeListener(syncStatusEvent, listener)
  },
  onSyncCommand(callback) {
    const listener = (_event: Electron.IpcRendererEvent, command: SyncCommand, peer: SyncPeer) => callback(command, peer)
    ipcRenderer.on(syncCommandEvent, listener)
    return () => ipcRenderer.removeListener(syncCommandEvent, listener)
  },
}
contextBridge.exposeInMainWorld('music', music)

const desktopWindow: WindowControls = {
  perform: action => ipcRenderer.invoke(windowChannels.action, action),
  isMaximized: () => ipcRenderer.invoke(windowChannels.status),
  onMaximizedChange(callback) {
    const listener = (_event: Electron.IpcRendererEvent, maximized: boolean) => callback(maximized)
    ipcRenderer.on(windowChannels.changed, listener)
    return () => ipcRenderer.removeListener(windowChannels.changed, listener)
  },
}
contextBridge.exposeInMainWorld('desktopWindow', desktopWindow)
