import { contextBridge, ipcRenderer } from 'electron'
import { channels, type MusicApi } from '../shared/music'

const music: MusicApi = {
  discover: () => ipcRenderer.invoke(channels.discover),
  search: (query, kind, offset) => ipcRenderer.invoke(channels.search, query, kind, offset),
  playlist: (id, offset) => ipcRenderer.invoke(channels.playlist, id, offset),
  playlistTracks: ids => ipcRenderer.invoke(channels.playlistTracks, ids),
  library: offset => ipcRenderer.invoke(channels.library, offset),
  session: () => ipcRenderer.invoke(channels.session),
  beginLogin: () => ipcRenderer.invoke(channels.beginLogin),
  checkLogin: id => ipcRenderer.invoke(channels.checkLogin, id),
  cancelLogin: id => ipcRenderer.invoke(channels.cancelLogin, id),
  logout: () => ipcRenderer.invoke(channels.logout),
  stream: id => ipcRenderer.invoke(channels.stream, id),
  lyrics: id => ipcRenderer.invoke(channels.lyrics, id),
  coverTheme: cover => ipcRenderer.invoke(channels.coverTheme, cover),
}
contextBridge.exposeInMainWorld('music', music)
