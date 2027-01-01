import type {
  SyncCommand,
  SyncHostStartOptions,
  SyncInviteResult,
  SyncJoinOptions,
  SyncPeer,
  SyncRoomState,
  SyncStatus,
} from './sync'

export const PAGE_SIZE = 30

export interface ArtistCredit {
  id: string | null
  name: string
}

export interface Artist {
  id: string
  name: string
  cover: string | null
  description: string
}

export interface Track {
  id: string
  title: string
  artists: ArtistCredit[]
  album: string
  albumId?: string | null
  cover: string | null
  durationMs: number
  /** NetEase mark bit 1048576, shown as the 🅴 badge. */
  explicit?: boolean
}

export type ArtistTrackOrder = 'hot' | 'time'

export interface AlbumSummary {
  id: string
  name: string
  cover: string | null
  artist: ArtistCredit | null
  publishTime: number
  size: number
  subType: string
}

export interface AlbumDetail {
  album: AlbumSummary
  description: string
  tracks: Track[]
}

export interface Playlist {
  id: string
  title: string
  description: string
  cover: string | null
  trackCount: number | null
  group: 'liked' | 'created' | 'saved' | null
}

export interface Account {
  id: string
  name: string
  avatar: string | null
  isVip: boolean
}

export interface Page<Item> {
  items: Item[]
  hasMore: boolean
}

export type SearchKind = 'tracks' | 'artists' | 'playlists'

export const audioQualities = {
  standard: '标准',
  exhigh: '极高',
  lossless: '无损',
  hires: 'Hi-Res',
} as const

export type AudioQuality = keyof typeof audioQualities
export type PersonalFmMode = 'DEFAULT' | 'FAMILIAR' | 'EXPLORE' | 'SCENE_RCMD'
export type PersonalFmSubMode = 'FOCUS' | 'EXERCISE' | 'NIGHT_EMO'

export interface PersonalFmChannel {
  id: string
  label: string
  description: string
  mode: PersonalFmMode
  subMode?: PersonalFmSubMode
}

export const personalFmChannels: readonly PersonalFmChannel[] = [
  { id: 'default', label: '默认推荐', description: '结合听歌偏好持续推荐', mode: 'DEFAULT' },
  { id: 'familiar', label: '熟悉', description: '多放你常听和熟悉的歌', mode: 'FAMILIAR' },
  { id: 'explore', label: '探索', description: '发现更多新歌与小众曲目', mode: 'EXPLORE' },
  { id: 'focus', label: '专注', description: '学习与工作场景', mode: 'SCENE_RCMD', subMode: 'FOCUS' },
  { id: 'exercise', label: '运动', description: '节奏感与活力场景', mode: 'SCENE_RCMD', subMode: 'EXERCISE' },
  { id: 'night', label: '深夜', description: '夜间氛围与情绪场景', mode: 'SCENE_RCMD', subMode: 'NIGHT_EMO' },
]

export function findPersonalFmChannel(id?: string): PersonalFmChannel {
  return personalFmChannels.find(channel => channel.id === id) ?? personalFmChannels[0]
}

export interface DownloadedSong {
  id: string
  name: string
  file: string
  size: number
}

export interface RecognizedTrack {
  track: Track
  startTimeMs: number
}

export interface SearchPage {
  tracks: Track[]
  artists: Artist[]
  playlists: Playlist[]
  hasMore: boolean
}

export interface PlaylistPage extends Page<Track> {
  playlist: Playlist
  trackIds: string[]
}

export interface Stream {
  url: string
  quality: AudioQuality | null
  trial: { startSeconds: number; endSeconds: number } | null
  gainDb?: number
  peak?: number
}

export type ScrobbleMode = 'ncbl' | 'legacy'

export const scrobbleModes: Record<ScrobbleMode, string> = {
  ncbl: 'NCBL 加密接口',
  legacy: '标准打卡接口',
}

export interface ScrobblePayload {
  id: string
  title: string
  artist: string
  durationSec: number
  playedSec: number
  action: 'startPlay' | 'play'
  mode: ScrobbleMode
  quality?: AudioQuality
  sourceId?: string
  sourceType?: 'playlist' | 'album' | 'fm' | 'song'
}

export interface NeteaseLyrics {
  original: string
  translation: string
  romanization: string
}

export type LoginCheck =
  | { status: 'waiting' | 'scanned' | 'expired' }
  | { status: 'authorized'; account: Account }

export interface BeatModelStatus {
  state: 'missing' | 'downloading' | 'verifying' | 'ready' | 'failed'
  received: number
  total: number
}

export interface UpdateInfo {
  currentVersion: string
  latestVersion: string
  releaseUrl: string
  releaseName: string
  publishedAt: string | null
}

export const beatModelEvent = 'music:beat-model-status-changed'
export const stemModelEvent = 'music:stem-model-status-changed'
export const syncStatusEvent = 'music:sync-status-changed'
export const syncCommandEvent = 'music:sync-command'

export interface MusicBridge extends MusicApi {
  onBeatModelStatus(listener: (status: BeatModelStatus) => void): () => void
  onStemModelStatus(listener: (status: BeatModelStatus) => void): () => void
  onSyncStatus(listener: (status: SyncStatus) => void): () => void
  onSyncCommand(listener: (command: SyncCommand, peer: SyncPeer) => void): () => void
}

export interface SongComment {
  id: string
  author: string
  avatar: string | null
  text: string
  time: number
  liked: boolean
  likes: number
  quote: { author: string; text: string } | null
}

export interface CommentPage {
  hot: SongComment[]
  latest: SongComment[]
  total: number
  next: number | null
}

export interface MusicApi {
  discover(): Promise<Playlist[]>
  dailyRecommendations(): Promise<Track[]>
  heartbeatTracks(seedTrackId?: string): Promise<Track[]>
  personalFmTracks(mode?: PersonalFmMode, subMode?: PersonalFmSubMode): Promise<Track[]>
  personalFmTrash(id: string): Promise<void>
  scrobble(payload: ScrobblePayload): Promise<boolean>
  search(query: string, kind: SearchKind, offset: number): Promise<SearchPage>
  artist(id: string): Promise<Artist>
  artistTracks(id: string, offset: number, order?: ArtistTrackOrder): Promise<Page<Track>>
  artistAlbums(id: string, offset: number): Promise<Page<AlbumSummary>>
  album(id: string): Promise<AlbumDetail>
  playlist(id: string, offset: number): Promise<PlaylistPage>
  playlistTracks(ids: string[]): Promise<Track[]>
  library(offset: number): Promise<Page<Playlist>>
  session(): Promise<Account | null>
  beginLogin(): Promise<{ id: string; image: string }>
  checkLogin(id: string): Promise<LoginCheck>
  cancelLogin(id: string): Promise<void>
  sendSmsCaptcha(phone: string): Promise<void>
  loginWithSms(phone: string, captcha: string): Promise<Account>
  loginWithCookie(rawCookie: string): Promise<Account>
  logout(): Promise<void>
  likedIds(): Promise<string[]>
  setLiked(id: string, liked: boolean): Promise<void>
  createPlaylist(name: string, isPrivate?: boolean): Promise<Playlist>
  deletePlaylist(id: string): Promise<void>
  subscribePlaylist(id: string, subscribed: boolean): Promise<void>
  addTracksToPlaylist(playlistId: string, trackIds: string[]): Promise<{ added: number; skipped: number }>
  removeTracksFromPlaylist(playlistId: string, trackIds: string[]): Promise<number>
  downloadSong(id: string, quality: AudioQuality): Promise<DownloadedSong>
  downloads(): Promise<DownloadedSong[]>
  openDownloads(): Promise<void>
  revealDownload(file: string): Promise<void>
  repairDownloadTags(file: string): Promise<boolean>
  stream(id: string, quality: AudioQuality): Promise<Stream | null>
  streamSegment(url: string, edge: 'head' | 'tail', duration: number): Promise<Uint8Array | null>
  beatModels(): Promise<Uint8Array[] | null>
  beatModelStatus(): Promise<BeatModelStatus>
  downloadBeatModels(): Promise<void>
  stemModels(): Promise<Uint8Array[] | null>
  stemModelStatus(): Promise<BeatModelStatus>
  downloadStemModels(): Promise<void>
  comments(id: string, offset: number): Promise<CommentPage>
  postComment(id: string, text: string, replyTo?: string): Promise<void>
  likeComment(id: string, commentId: string, liked: boolean): Promise<void>
  lyrics(id: string, refresh?: boolean): Promise<NeteaseLyrics>
  ttmlLyrics(id: string, refresh?: boolean): Promise<string | null>
  coverTheme(cover: string): Promise<string | null>
  dynamicCover(id: string): Promise<string | null>
  recognizeAudio(samples: Float32Array, durationSeconds: number): Promise<RecognizedTrack[]>
  syncStatus(): Promise<SyncStatus>
  syncStartHost(options?: SyncHostStartOptions): Promise<SyncStatus>
  syncJoin(options: SyncJoinOptions): Promise<SyncStatus>
  syncStop(keepHost?: boolean): Promise<SyncStatus>
  syncPublishState(state: SyncRoomState): Promise<void>
  syncSendCommand(command: SyncCommand): Promise<boolean>
  syncSetListenTogether(enabled: boolean): Promise<SyncStatus>
  syncInviteDevice(targetWsUrl: string, listenTogether?: boolean): Promise<SyncInviteResult>
  syncStartDiscovery(): Promise<void>
  syncStopDiscovery(): Promise<void>
  getBackgroundPlayback(): Promise<boolean>
  setBackgroundPlayback(enabled: boolean): Promise<boolean>
  checkForUpdates(): Promise<UpdateInfo | null>
  openRelease(url: string): Promise<void>
}

export const channels = {
  discover: 'music:discover',
  dailyRecommendations: 'music:daily-recommendations',
  heartbeatTracks: 'music:heartbeat-tracks',
  personalFmTracks: 'music:personal-fm-tracks',
  personalFmTrash: 'music:personal-fm-trash',
  scrobble: 'music:scrobble',
  search: 'music:search',
  artist: 'music:artist',
  artistTracks: 'music:artist-tracks',
  artistAlbums: 'music:artist-albums',
  album: 'music:album',
  playlist: 'music:playlist',
  playlistTracks: 'music:playlist-tracks',
  library: 'music:library',
  session: 'music:session',
  beginLogin: 'music:login-begin',
  checkLogin: 'music:login-check',
  cancelLogin: 'music:login-cancel',
  sendSmsCaptcha: 'music:login-sms-send',
  loginWithSms: 'music:login-sms-verify',
  loginWithCookie: 'music:login-cookie',
  logout: 'music:logout',
  likedIds: 'music:liked-ids',
  setLiked: 'music:set-liked',
  createPlaylist: 'music:create-playlist',
  deletePlaylist: 'music:delete-playlist',
  subscribePlaylist: 'music:subscribe-playlist',
  addTracksToPlaylist: 'music:add-tracks-to-playlist',
  removeTracksFromPlaylist: 'music:remove-tracks-from-playlist',
  downloadSong: 'music:download-song',
  downloads: 'music:downloads',
  openDownloads: 'music:open-downloads',
  revealDownload: 'music:reveal-download',
  repairDownloadTags: 'music:repair-download-tags',
  stream: 'music:stream',
  streamSegment: 'music:stream-segment',
  beatModels: 'music:beat-models',
  beatModelStatus: 'music:beat-model-status',
  downloadBeatModels: 'music:download-beat-models',
  stemModels: 'music:stem-models',
  stemModelStatus: 'music:stem-model-status',
  downloadStemModels: 'music:download-stem-models',
  comments: 'music:comments',
  postComment: 'music:post-comment',
  likeComment: 'music:like-comment',
  lyrics: 'music:lyrics',
  ttmlLyrics: 'music:ttml-lyrics',
  coverTheme: 'music:cover-theme',
  dynamicCover: 'music:dynamic-cover',
  recognizeAudio: 'music:recognize-audio',
  syncStatus: 'music:sync-status',
  syncStartHost: 'music:sync-start-host',
  syncJoin: 'music:sync-join',
  syncStop: 'music:sync-stop',
  syncPublishState: 'music:sync-publish-state',
  syncSendCommand: 'music:sync-send-command',
  syncSetListenTogether: 'music:sync-set-listen-together',
  syncInviteDevice: 'music:sync-invite-device',
  syncStartDiscovery: 'music:sync-start-discovery',
  syncStopDiscovery: 'music:sync-stop-discovery',
  getBackgroundPlayback: 'music:get-background-playback',
  setBackgroundPlayback: 'music:set-background-playback',
  checkForUpdates: 'music:check-for-updates',
  openRelease: 'music:open-release',
} satisfies Record<keyof MusicApi, string>
