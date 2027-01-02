import { http } from '@kit.NetworkKit'

export type AudioQuality = 'standard' | 'exhigh' | 'lossless' | 'hires'
export type LyricSourcePref = 'auto' | 'netease'
export type SearchKind = 'tracks' | 'artists' | 'playlists'
export type PersonalFmMode = 'DEFAULT' | 'FAMILIAR' | 'EXPLORE' | 'SCENE_RCMD'
export type PersonalFmSubMode = 'FOCUS' | 'EXERCISE' | 'NIGHT_EMO'

export interface FmChannelOption {
  id: string
  label: string
  description: string
  mode: PersonalFmMode
  subMode?: PersonalFmSubMode
}

export const FM_CHANNELS: FmChannelOption[] = [
  { id: 'default', label: '默认推荐', description: '日常随心漫游', mode: 'DEFAULT' },
  { id: 'familiar', label: '熟悉', description: '常听的红心口味', mode: 'FAMILIAR' },
  { id: 'explore', label: '探索', description: '发现新歌与小众好曲', mode: 'EXPLORE' },
  { id: 'focus', label: '专注', description: '学习与工作背景音', mode: 'SCENE_RCMD', subMode: 'FOCUS' },
  { id: 'exercise', label: '运动', description: '高能量节奏驱动', mode: 'SCENE_RCMD', subMode: 'EXERCISE' },
  { id: 'night', label: '深夜', description: '夜间氛围与情绪电台', mode: 'SCENE_RCMD', subMode: 'NIGHT_EMO' }
]

export function findFmChannel(id?: string): FmChannelOption {
  if (id) {
    for (let i = 0; i < FM_CHANNELS.length; i++) {
      if (FM_CHANNELS[i].id === id) return FM_CHANNELS[i]
    }
  }
  return FM_CHANNELS[0]
}

export interface QualityOption {
  key: AudioQuality
  label: string
  bitrate: number
}

export const QUALITY_OPTIONS: QualityOption[] = [
  { key: 'standard', label: '标准', bitrate: 128000 },
  { key: 'exhigh', label: '极高', bitrate: 320000 },
  { key: 'lossless', label: '无损', bitrate: 999000 },
  { key: 'hires', label: 'Hi-Res', bitrate: 999000 }
]

export function qualityLabel(key: AudioQuality): string {
  for (let i = 0; i < QUALITY_OPTIONS.length; i++) {
    if (QUALITY_OPTIONS[i].key === key) return QUALITY_OPTIONS[i].label
  }
  return '标准'
}

export function isExplicitMark(value: number | string | undefined): boolean {
  const mark = typeof value === 'number' ? value : Number(value ?? 0)
  if (!Number.isFinite(mark) || mark < 0) return false
  return Math.floor(mark / 1048576) % 2 === 1
}

export interface Artist {
  id?: number
  name: string
  cover?: string
  description?: string
}

export interface Album {
  id?: number
  name: string
  picUrl: string
}

export interface AlbumSummary {
  id: number
  name: string
  cover: string
  artistId: number
  artistName: string
  publishTime: number
  size: number
  subType: string
}

export interface AlbumDetail {
  id: number
  name: string
  cover: string
  artistId: number
  artistName: string
  publishTime: number
  size: number
  subType: string
  description: string
  tracks: Song[]
}

export interface ArtistSongsPage {
  songs: Song[]
  hasMore: boolean
}

export interface ArtistAlbumsPage {
  albums: AlbumSummary[]
  hasMore: boolean
}

export interface Song {
  id: number
  name: string
  ar: Artist[]
  al: Album
  dt: number
  explicit?: boolean
}

interface DynamicCoverNode {
  videoPlayUrl?: string
  url?: string
  videoUrl?: string
  dynamicCover?: string
  dynamicCoverUrl?: string
  mp4?: string
  video?: string
  data?: DynamicCoverNode
  result?: DynamicCoverNode
  resource?: DynamicCoverNode
  cover?: DynamicCoverNode
}

export interface PlaylistSummary {
  id: number
  name: string
  cover: string
  subtitle: string
  playCount: number
  group?: 'liked' | 'created' | 'saved'
}

export interface PlaylistDetail {
  id: number
  name: string
  cover: string
  description: string
  tracks: Song[]
}

export interface ArtistDetail {
  id: number
  name: string
  cover: string
  description: string
  songs: Song[]
}

export interface AccountInfo {
  id: number
  nickname: string
  avatar: string
  isVip: boolean
}

export interface QrCheckResult {
  status: 'waiting' | 'scanned' | 'expired' | 'authorized'
  cookie: string
  nickname: string
  message: string
}

export interface SmsLoginResult {
  ok: boolean
  cookie: string
  message: string
}

export interface CookieLoginResult {
  ok: boolean
  cookie: string
  account: AccountInfo | null
  message: string
}

export interface StreamResolution {
  url: string
  quality: AudioQuality
  isTrial: boolean
  trialStartSec: number
  trialEndSec: number
  gainDb?: number
  peak?: number
}

export interface DownloadedItem {
  song: Song
  filePath: string
  quality: AudioQuality
  sizeBytes: number
}

export interface LyricWord {
  startMs: number
  endMs: number
  text: string
}

export interface LyricLine {
  timeMs: number
  endMs: number
  text: string
  translation: string
  romanization: string
  agent: 'v1' | 'v2'
  words: LyricWord[]
  isBackground?: boolean
}

export interface ParsedLyrics {
  lines: LyricLine[]
  plain: string
  synced: boolean
  source: 'amll' | 'netease'
}

export interface BrowseCategory {
  title: string
  subtitle: string
  query: string
  startColor: string
  endColor: string
}

export const BROWSE_CATEGORIES: BrowseCategory[] = [
  { title: '华语流行', subtitle: '热门金曲与新声', query: '华语流行', startColor: '#A93A5C', endColor: '#561E36' },
  { title: '欧美热单', subtitle: '节奏与旋律精选', query: '欧美流行', startColor: '#2B5B84', endColor: '#172F4B' },
  { title: '深夜民谣', subtitle: '木吉他与故事感', query: '民谣', startColor: '#6C4B3B', endColor: '#35221B' },
  { title: '电子律动', subtitle: 'Synthwave & House', query: '电子', startColor: '#4E3A8E', endColor: '#231A4A' },
  { title: '日韩精选', subtitle: 'J-Pop / K-Pop', query: '日语', startColor: '#9C4B38', endColor: '#4C211A' },
  { title: '说唱节奏', subtitle: '中文与海外 Hip-Hop', query: '说唱', startColor: '#7B5A23', endColor: '#3B2A10' },
  { title: '轻音乐', subtitle: '专注与放松时刻', query: '纯音乐', startColor: '#246B62', endColor: '#123834' },
  { title: '影视原声', subtitle: '经典电影与动漫', query: 'OST', startColor: '#6F346B', endColor: '#331736' }
]

interface RawArtist {
  id?: number
  name?: string
  picUrl?: string
  img1v1Url?: string
  briefDesc?: string
}

interface RawTrack {
  id?: number
  name?: string
  ar?: Artist[]
  artists?: Artist[]
  al?: Album
  album?: Album
  dt?: number
  duration?: number
  mark?: number | string
}

interface SearchContainer {
  songs?: RawTrack[]
  artists?: RawArtist[]
  playlists?: RawSearchPlaylist[]
}

interface RawSearchPlaylist {
  id?: number
  name?: string
  coverImgUrl?: string
  playCount?: number
  trackCount?: number
  specialType?: number
  userId?: number
  creator?: RawCreator
}

interface RawCreator {
  userId?: number
  nickname?: string
}

interface SearchResult {
  result?: SearchContainer
}

interface FreeTrialInfo {
  start?: number
  end?: number
}

interface AudioSource {
  url?: string
  level?: string
  br?: number
  gain?: number
  peak?: number
  freeTrialInfo?: FreeTrialInfo
}

interface StreamResult {
  data?: AudioSource[]
}

interface LyricBlock {
  lyric?: string
}

interface LyricResult {
  lrc?: LyricBlock
  tlyric?: LyricBlock
  romalrc?: LyricBlock
}

interface RawPersonalizedPlaylist {
  id?: number
  name?: string
  picUrl?: string
  copywriter?: string
  playCount?: number
}

interface PersonalizedPlaylistResult {
  result?: RawPersonalizedPlaylist[]
}

interface RawChartItem {
  id?: number
  name?: string
  coverImgUrl?: string
  updateFrequency?: string
  playCount?: number
}

interface TopListResult {
  list?: RawChartItem[]
}

interface RawNewSongItem {
  id?: number
  name?: string
  picUrl?: string
  song?: RawTrack
}

interface NewSongResult {
  result?: RawNewSongItem[]
}

interface RawTrackId {
  id?: number
}

interface RawPlaylistBody {
  id?: number
  name?: string
  coverImgUrl?: string
  description?: string
  tracks?: RawTrack[]
  trackIds?: RawTrackId[]
}

interface PlaylistCreateResponse {
  code?: number
  id?: number
  playlist?: RawSearchPlaylist
  message?: string
}

interface PlaylistTracksResponse {
  code?: number
  body?: GenericCodeResponse
  message?: string
}

interface SongDetailResult {
  songs?: RawTrack[]
}

interface PlaylistDetailV6Result {
  playlist?: RawPlaylistBody
  result?: RawPlaylistBody
}

interface QrKeyResponse {
  code?: number
  unikey?: string
}

interface QrCheckResponse {
  code?: number
  nickname?: string
  message?: string
  cookie?: string
}

interface GenericCodeResponse {
  code?: number
  msg?: string
  message?: string
  cookie?: string
}

interface AccountProfile {
  userId?: number
  nickname?: string
  avatarUrl?: string
  vipType?: number
}

interface AccountInner {
  vipType?: number
}

interface AccountResponse {
  profile?: AccountProfile
  account?: AccountInner
}

interface DailySongsData {
  dailySongs?: RawTrack[]
}

interface DailySongsResponse {
  data?: DailySongsData
  recommend?: RawTrack[]
}

interface UserPlaylistsResponse {
  playlist?: RawSearchPlaylist[]
}

interface LikedIdsResponse {
  ids?: number[]
}

interface HeartbeatItem {
  songInfo?: RawTrack
}

interface HeartbeatResponse {
  data?: HeartbeatItem[]
}

interface PersonalFmResponse {
  code?: number
  data?: RawTrack[]
}

interface ArtistProfileResponse {
  artist?: RawArtist
  hotSongs?: RawTrack[]
}

interface ArtistTopSongsResponse {
  songs?: RawTrack[]
}

interface RawAlbumItem {
  id?: number
  name?: string
  picUrl?: string
  blurPicUrl?: string
  publishTime?: number
  size?: number
  subType?: string
  type?: string
  description?: string
  artist?: RawArtist
  artists?: RawArtist[]
}

interface ArtistSongsResponse {
  songs?: RawTrack[]
  more?: boolean
}

interface ArtistAlbumsResponse {
  hotAlbums?: RawAlbumItem[]
  more?: boolean
}

interface AlbumDetailResponse {
  album?: RawAlbumItem
  songs?: RawTrack[]
}

interface AmllApiData {
  lyrics?: string
}

interface AmllApiResponse {
  data?: AmllApiData
}

interface AmllSearchItem {
  filename?: string
  musicNames?: string[]
  artistNames?: string[]
  ncmMusicIds?: string[]
}

interface AmllSearchData {
  items?: AmllSearchItem[]
}

interface AmllSearchResponse {
  data?: AmllSearchData
}

interface TimedEntry {
  timeMs: number
  text: string
}

interface HttpResponseBox {
  body: string
  setCookie: string
}

let sessionCookie: string = ''

export function setSessionCookie(cookie: string): void {
  sessionCookie = cookie.trim()
}

export function getSessionCookie(): string {
  return sessionCookie
}

const AUTH_COOKIE_KEYS: string[] = ['MUSIC_U', '__csrf', 'MUSIC_R_T']

export function normalizeAuthCookie(raw: string): string {
  const trimmed = raw.trim()
  if (!trimmed) return ''
  const pairs = new Map<string, string>()

  const collectPair = (fragment: string): void => {
    const clean = fragment.trim()
    if (!clean) return
    const eq = clean.indexOf('=')
    if (eq > 0) {
      const k = clean.slice(0, eq).trim()
      const v = clean.slice(eq + 1).trim()
      if (AUTH_COOKIE_KEYS.indexOf(k) >= 0 && v.length > 0 && !pairs.has(k)) {
        pairs.set(k, `${k}=${v}`)
      }
    }
  }

  // Handle Netscape tab-delimited cookie lines returned by HarmonyOS response.cookies
  const lines = trimmed.split(/\r?\n/)
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim()
    if (!line || line.startsWith('#')) continue
    if (line.indexOf('\t') >= 0) {
      const cols = line.split('\t')
      if (cols.length >= 7) {
        const k = cols[5].trim()
        const v = cols[6].trim()
        if (AUTH_COOKIE_KEYS.indexOf(k) >= 0 && v.length > 0 && !pairs.has(k)) {
          pairs.set(k, `${k}=${v}`)
        }
      }
      continue
    }
    const parts = line.split(';')
    for (let j = 0; j < parts.length; j++) {
      collectPair(parts[j])
    }
  }

  // Allow users to paste raw MUSIC_U token directly without the "MUSIC_U=" prefix.
  if (!pairs.has('MUSIC_U') && trimmed.indexOf('=') < 0 && trimmed.length >= 24 && !/\s/.test(trimmed)) {
    pairs.set('MUSIC_U', `MUSIC_U=${trimmed}`)
  }

  if (!pairs.has('MUSIC_U')) return ''
  const out: string[] = []
  pairs.forEach((val: string) => {
    out.push(val)
  })
  return out.join('; ')
}

function extractSetCookie(headerObj: Object | undefined, rawCookies: string = '', bodyCookie: string = ''): string {
  const chunks: string[] = []
  if (rawCookies) chunks.push(rawCookies)
  if (bodyCookie) chunks.push(bodyCookie)
  if (headerObj) {
    try {
      const rawJson = JSON.stringify(headerObj)
      const parsed = JSON.parse(rawJson) as Record<string, Object>
      const keys = Object.keys(parsed)
      for (let i = 0; i < keys.length; i++) {
        const key = keys[i]
        if (key.toLowerCase() !== 'set-cookie') continue
        const val = parsed[key]
        if (typeof val === 'string') {
          chunks.push(val)
        } else if (Array.isArray(val)) {
          const arr = val as string[]
          for (let j = 0; j < arr.length; j++) {
            chunks.push(String(arr[j]))
          }
        }
      }
    } catch {
      // Ignore header parse error.
    }
  }
  return normalizeAuthCookie(chunks.join('\n'))
}

async function requestFull(
  fullUrl: string,
  includeCookie: boolean = true,
  timeoutMs: number = 12000,
  method: http.RequestMethod = http.RequestMethod.GET,
  extraBody: string = '',
  cookieOverride?: string
): Promise<HttpResponseBox> {
  const task = http.createHttp()
  try {
    const isNetease = fullUrl.includes('music.163.com') || fullUrl.includes('music.126.net')
    const headers: Record<string, string> = {
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
    }
    if (isNetease) {
      headers['Referer'] = 'https://music.163.com/'
    }
    if (method === http.RequestMethod.POST) {
      headers['Content-Type'] = 'application/x-www-form-urlencoded'
    }
    const effectiveCookie = cookieOverride !== undefined ? cookieOverride : sessionCookie
    if (isNetease && includeCookie && effectiveCookie) {
      headers['Cookie'] = effectiveCookie + '; os=pc; appver=3.1.3.203419'
    } else if (isNetease && !includeCookie && method === http.RequestMethod.POST) {
      headers['Cookie'] = 'os=pc; appver=3.1.3.203419'
    }
    const response = await task.request(fullUrl, {
      method: method,
      extraData: extraBody ? extraBody : undefined,
      header: headers,
      connectTimeout: Math.min(timeoutMs, 8000),
      readTimeout: timeoutMs,
      expectDataType: http.HttpDataType.STRING
    })
    if (response.responseCode !== 200) {
      throw new Error('网络请求失败')
    }
    const bodyText = response.result as string
    const rawCookies = response.cookies ?? ''
    return {
      body: bodyText,
      setCookie: extractSetCookie(response.header, rawCookies)
    }
  } finally {
    task.destroy()
  }
}

async function requestApi(path: string, cookieOverride?: string): Promise<string> {
  const box = await requestFull('https://music.163.com/api/' + path, true, 12000, http.RequestMethod.GET, '', cookieOverride)
  return box.body
}

export function mediaUrl(raw: string, size: number = 0): string {
  if (!raw) return ''
  if (!/^https?:\/\/([a-z0-9-]+\.)+126\.net\//i.test(raw) &&
    !/^https?:\/\/([a-z0-9-]+\.)+127\.net\//i.test(raw) &&
    !/^https?:\/\/([a-z0-9-]+\.)+163\.com\//i.test(raw)) {
    return ''
  }
  const secure = raw.replace(/^http:/i, 'https:')
  if (size > 0 && /^https:\/\/([a-z0-9-]+\.)*music\.126\.net\//i.test(secure)) {
    const base = secure.split('?')[0]
    return `${base}?param=${size}y${size}`
  }
  return secure
}

export async function fetchDynamicCover(id: number): Promise<string> {
  if (id <= 0 || !getSessionCookie()) return ''
  try {
    const box = await requestFull(
      `https://music.163.com/api/songplay/dynamic-cover?timestamp=${Date.now()}`,
      true,
      12000,
      http.RequestMethod.POST,
      `songId=${id}`
    )
    const body = JSON.parse(box.body) as DynamicCoverNode
    const nodeUrl = (node: DynamicCoverNode | undefined): string => {
      if (!node) return ''
      const candidates = [node.videoPlayUrl, node.url, node.videoUrl, node.dynamicCover, node.dynamicCoverUrl, node.mp4, node.video]
      for (let i = 0; i < candidates.length; i++) {
        const safe = mediaUrl(candidates[i] ?? '')
        if (safe) return safe
      }
      return nodeUrl(node.data) || nodeUrl(node.result) || nodeUrl(node.resource) || nodeUrl(node.cover)
    }
    return nodeUrl(body)
  } catch {
    return ''
  }
}

export function artistText(song: Song): string {
  if (!song.ar || song.ar.length === 0) return '未知艺人'
  const names: string[] = []
  for (let i = 0; i < song.ar.length; i++) {
    const name = song.ar[i].name
    if (name) names.push(name)
  }
  return names.length > 0 ? names.join(' / ') : '未知艺人'
}

export function formatTime(ms: number): string {
  const safeMs = Number.isFinite(ms) && ms > 0 ? ms : 0
  const totalSeconds = Math.floor(safeMs / 1000)
  const minutes = Math.floor(totalSeconds / 60)
  const seconds = totalSeconds % 60
  const minText = minutes < 10 ? '0' + minutes : String(minutes)
  const secText = seconds < 10 ? '0' + seconds : String(seconds)
  return `${minText}:${secText}`
}

export function formatPlayCount(count: number): string {
  if (!Number.isFinite(count) || count <= 0) return ''
  if (count >= 100000000) return (count / 100000000).toFixed(1) + '亿'
  if (count >= 10000) return Math.round(count / 10000) + '万'
  return String(Math.floor(count))
}

export function formatSize(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes <= 0) return ''
  return (bytes / (1024 * 1024)).toFixed(1) + ' MB'
}

function normalizeTrack(raw: RawTrack, fallbackCover: string = ''): Song | null {
  const id = raw.id ?? 0
  if (id <= 0) return null
  const artists = raw.ar ?? raw.artists ?? []
  const albumRaw = raw.al ?? raw.album
  const album: Album = {
    id: albumRaw?.id,
    name: albumRaw?.name ?? '',
    picUrl: albumRaw?.picUrl ?? fallbackCover
  }
  return {
    id: id,
    name: raw.name ?? '未知歌曲',
    ar: artists,
    al: album,
    dt: raw.dt ?? raw.duration ?? 0,
    explicit: isExplicitMark(raw.mark)
  }
}

// --- QR, SMS & Cookie Login APIs ---

export async function createQrKey(): Promise<string> {
  const box = await requestFull(
    'https://music.163.com/api/login/qrcode/unikey?type=3&timestamp=' + Date.now(),
    false,
    10000,
    http.RequestMethod.POST,
    'type=3'
  )
  const res = JSON.parse(box.body) as QrKeyResponse
  return res.unikey ?? ''
}

export function qrLoginUrl(key: string): string {
  return 'https://music.163.com/login?codekey=' + encodeURIComponent(key)
}

export async function checkQrLogin(key: string): Promise<QrCheckResult> {
  const box = await requestFull(
    'https://music.163.com/api/login/qrcode/client/login?type=3&key=' + encodeURIComponent(key) + '&timestamp=' + Date.now(),
    false,
    10000,
    http.RequestMethod.POST,
    'type=3&key=' + encodeURIComponent(key)
  )
  const res = JSON.parse(box.body) as QrCheckResponse
  if (res.code === 803) {
    const cookie = normalizeAuthCookie(box.setCookie + '\n' + (res.cookie ?? ''))
    return { status: 'authorized', cookie: cookie, nickname: res.nickname ?? '', message: '' }
  }
  if (res.code === 802) {
    return { status: 'scanned', cookie: '', nickname: res.nickname ?? '', message: '' }
  }
  if (res.code === 800) {
    return { status: 'expired', cookie: '', nickname: '', message: '' }
  }
  return { status: 'waiting', cookie: '', nickname: '', message: res.message ?? '' }
}

export async function sendSmsCaptcha(phone: string): Promise<string> {
  const clean = phone.replace(/\D/g, '')
  if (clean.length < 7) return '请输入正确的手机号'
  const body = `cellphone=${encodeURIComponent(clean)}&ctcode=86`
  const box = await requestFull(
    `https://music.163.com/api/sms/captcha/sent?${body}&timestamp=${Date.now()}`,
    false,
    10000,
    http.RequestMethod.POST,
    body
  )
  const res = JSON.parse(box.body) as GenericCodeResponse
  if (res.code === 200) return ''
  return res.message ?? res.msg ?? '验证码发送失败，请稍后重试或改用网页登录'
}

export async function loginWithSms(phone: string, captcha: string): Promise<SmsLoginResult> {
  const cleanPhone = phone.replace(/\D/g, '')
  const cleanCode = captcha.trim()
  if (cleanPhone.length < 7 || cleanCode.length < 4) {
    return { ok: false, cookie: '', message: '请填写手机号和验证码' }
  }
  const body = `phone=${encodeURIComponent(cleanPhone)}&countrycode=86&captcha=${encodeURIComponent(cleanCode)}&remember=true&type=1&https=true`
  const box = await requestFull(
    `https://music.163.com/api/login/cellphone?timestamp=${Date.now()}`,
    false,
    12000,
    http.RequestMethod.POST,
    body
  )
  const res = JSON.parse(box.body) as GenericCodeResponse
  if (res.code === 200) {
    const cookie = normalizeAuthCookie(box.setCookie + '\n' + (res.cookie ?? ''))
    if (cookie) {
      return { ok: true, cookie: cookie, message: '' }
    }
    return { ok: false, cookie: '', message: '已校验成功但未获取到登录凭证，请改用网页登录' }
  }
  return { ok: false, cookie: '', message: res.message ?? res.msg ?? '验证码登录失败，可切换「网页登录」完成安全验证' }
}

export async function loginWithCookie(rawInput: string): Promise<CookieLoginResult> {
  const normalized = normalizeAuthCookie(rawInput)
  if (!normalized) {
    return { ok: false, cookie: '', account: null, message: '未识别到有效的 MUSIC_U 凭证' }
  }
  try {
    const account = await fetchAccount(normalized)
    if (!account) {
      return { ok: false, cookie: '', account: null, message: 'Cookie 已失效或无法验证账号' }
    }
    setSessionCookie(normalized)
    return { ok: true, cookie: normalized, account: account, message: '' }
  } catch {
    return { ok: false, cookie: '', account: null, message: '验证超时，请检查网络后重试' }
  }
}

export async function fetchAccount(cookieOverride?: string): Promise<AccountInfo | null> {
  const effectiveCookie = cookieOverride !== undefined ? cookieOverride : sessionCookie
  if (!effectiveCookie) return null
  const res = JSON.parse(await requestApi('nuser/account/get?timestamp=' + Date.now(), effectiveCookie)) as AccountResponse
  const profile = res.profile
  if (!profile || !profile.userId) return null
  const vip = (profile.vipType ?? res.account?.vipType ?? 0) > 0
  return {
    id: profile.userId,
    nickname: profile.nickname ?? '网易云用户',
    avatar: mediaUrl(profile.avatarUrl ?? '', 180),
    isVip: vip
  }
}

export async function fetchDailyRecommendations(): Promise<Song[]> {
  if (!sessionCookie) return []
  const res = JSON.parse(await requestApi('v3/discovery/recommend/songs?timestamp=' + Date.now())) as DailySongsResponse
  const rawList = res.data?.dailySongs ?? res.recommend ?? []
  const songs: Song[] = []
  for (let i = 0; i < rawList.length; i++) {
    const normalized = normalizeTrack(rawList[i])
    if (normalized) songs.push(normalized)
  }
  return songs
}

export async function fetchUserPlaylists(uid: number): Promise<PlaylistSummary[]> {
  if (!sessionCookie || uid <= 0) return []
  const res = JSON.parse(await requestApi(`user/playlist?uid=${uid}&limit=60&timestamp=${Date.now()}`)) as UserPlaylistsResponse
  const rawList = res.playlist ?? []
  const list: PlaylistSummary[] = []
  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i]
    if (!item.id || !item.name) continue
    const ownerId = item.creator?.userId ?? item.userId ?? 0
    const group: 'liked' | 'created' | 'saved' = ownerId === uid
      ? (item.specialType === 5 ? 'liked' : 'created')
      : 'saved'
    list.push({
      id: item.id,
      name: item.name,
      cover: mediaUrl(item.coverImgUrl ?? '', 360),
      subtitle: `${item.trackCount ?? 0} 首歌曲`,
      playCount: item.playCount ?? 0,
      group: group
    })
  }
  return list
}

export async function fetchLikedIds(uid: number): Promise<number[]> {
  if (!sessionCookie || uid <= 0) return []
  const res = JSON.parse(await requestApi(`song/like/get?uid=${uid}&timestamp=${Date.now()}`)) as LikedIdsResponse
  return res.ids ?? []
}

export async function setCloudLiked(songId: number, liked: boolean): Promise<boolean> {
  if (!sessionCookie) return false
  try {
    await requestApi(`song/like?trackId=${songId}&like=${liked ? 'true' : 'false'}&timestamp=${Date.now()}`)
    return true
  } catch {
    return false
  }
}

interface CommentUser {
  nickname?: string
  avatarUrl?: string
}

interface CommentEntry {
  commentId?: number
  user?: CommentUser
  content?: string
  time?: number
  beReplied?: CommentEntry[]
  liked?: boolean
  likedCount?: number
}

interface CommentResponse {
  code: number
  total?: number
  more?: boolean
  hotComments?: CommentEntry[]
  comments?: CommentEntry[]
}

export interface SongComment {
  id: number
  author: string
  avatar: string
  text: string
  date: string
  quote: string
  liked: boolean
  likes: number
}

export interface CommentPage {
  hot: SongComment[]
  latest: SongComment[]
  total: number
  next: number
}

function commentRows(entries: CommentEntry[]): SongComment[] {
  const rows: SongComment[] = []
  const ids = new Set<number>()
  for (const entry of entries) {
    const id = entry.commentId || 0
    if (id <= 0 || !entry.content?.trim() || ids.has(id)) continue
    ids.add(id)
    const parent = entry.beReplied?.[0]
    rows.push({
      id: id,
      author: entry.user?.nickname || '网易云用户',
      avatar: mediaUrl(entry.user?.avatarUrl || '', 96),
      text: entry.content || '',
      date: entry.time ? new Date(entry.time).toLocaleDateString() : '',
      quote: parent?.content ? '@' + (parent.user?.nickname || '网易云用户') + '　' + parent.content : '',
      liked: entry.liked === true,
      likes: entry.likedCount || 0
    })
  }
  return rows
}

export async function fetchComments(id: number, offset: number): Promise<CommentPage> {
  const raw = await requestApi('v1/resource/comments/R_SO_4_' + id + '?limit=20&offset=' + offset + '&timestamp=' + Date.now())
  const page = JSON.parse(raw) as CommentResponse
  if (page.code !== 200) throw new Error('评论加载失败')
  const count = page.comments?.length || 0
  return {
    hot: commentRows(page.hotComments || []),
    latest: commentRows(page.comments || []),
    total: page.total || 0,
    next: page.more && count > 0 ? offset + count : -1
  }
}

async function writeComment(id: number, path: string, params: string): Promise<void> {
  if (!sessionCookie || !(id > 0)) throw new Error('请先登录')
  const csrf = sessionCookie.split(';').find((part: string) => part.trim().startsWith('__csrf='))?.trim().slice(7) || ''
  const body = 'threadId=R_SO_4_' + id + '&csrf_token=' + encodeURIComponent(csrf) + '&' + params
  const box = await requestFull('https://music.163.com/api/' + path, true, 12000, http.RequestMethod.POST, body)
  if ((JSON.parse(box.body) as GenericCodeResponse).code !== 200) throw new Error('评论操作失败')
}

export async function postComment(id: number, text: string, reply: number): Promise<void> {
  const clean = text.trim()
  if (!clean || clean.length > 140) throw new Error('评论长度无效')
  await writeComment(id, reply ? 'resource/comments/reply' : 'resource/comments/add',
    'content=' + encodeURIComponent(clean) + (reply ? '&commentId=' + reply : ''))
}

export async function likeComment(id: number, cid: number, liked: boolean): Promise<void> {
  await writeComment(id, liked ? 'v1/comment/like' : 'v1/comment/unlike', 'commentId=' + cid)
}

export async function createUserPlaylist(name: string, isPrivate: boolean): Promise<PlaylistSummary | null> {
  if (!sessionCookie) return null
  const clean = name.trim()
  if (!clean) return null
  const body = `name=${encodeURIComponent(clean)}&privacy=${isPrivate ? '10' : '0'}&type=NORMAL`
  const box = await requestFull(
    `https://music.163.com/api/playlist/create?timestamp=${Date.now()}`,
    true,
    12000,
    http.RequestMethod.POST,
    body
  )
  const parsed = JSON.parse(box.body) as PlaylistCreateResponse
  if (parsed.code !== 200) {
    throw new Error(parsed.message ?? '创建歌单失败')
  }
  const pl = parsed.playlist
  const pid = pl?.id ?? parsed.id ?? 0
  if (pid <= 0) return null
  return {
    id: pid,
    name: pl?.name ?? clean,
    cover: mediaUrl(pl?.coverImgUrl ?? '', 360),
    subtitle: '0 首歌曲',
    playCount: 0,
    group: 'created'
  }
}

export async function deleteUserPlaylist(id: number): Promise<boolean> {
  if (!sessionCookie || id <= 0) return false
  const body = `ids=${encodeURIComponent('[' + id + ']')}`
  const box = await requestFull(
    `https://music.163.com/api/playlist/remove?timestamp=${Date.now()}`,
    true,
    12000,
    http.RequestMethod.POST,
    body
  )
  const parsed = JSON.parse(box.body) as GenericCodeResponse
  return parsed.code === 200
}

export async function editPlaylistTracks(playlistId: number, songId: number, op: 'add' | 'del'): Promise<boolean> {
  if (!sessionCookie || playlistId <= 0 || songId <= 0) return false
  const runOnce = async (idsJson: string): Promise<number> => {
    const body = `op=${op}&pid=${playlistId}&trackIds=${encodeURIComponent(idsJson)}&imme=true`
    const box = await requestFull(
      `https://music.163.com/api/playlist/manipulate/tracks?timestamp=${Date.now()}`,
      true,
      12000,
      http.RequestMethod.POST,
      body
    )
    const parsed = JSON.parse(box.body) as PlaylistTracksResponse
    return parsed.body?.code ?? parsed.code ?? 0
  }
  let code = await runOnce(`[${songId}]`)
  if (code === 512) {
    code = await runOnce(`[${songId},${songId}]`)
  }
  return code === 200 || code === 502
}

export async function editPlaylistTracksBatch(
  playlistId: number,
  songIds: number[],
  op: 'add' | 'del'
): Promise<boolean> {
  if (!sessionCookie || playlistId <= 0 || songIds.length === 0) return false
  const unique: number[] = []
  const seen = new Set<number>()
  for (let i = 0; i < songIds.length; i++) {
    const id = songIds[i]
    if (id > 0 && !seen.has(id)) {
      seen.add(id)
      unique.push(id)
    }
  }
  if (unique.length === 0) return false
  let anyOk = false
  for (let start = 0; start < unique.length; start += 100) {
    const chunk = unique.slice(start, Math.min(start + 100, unique.length))
    if (chunk.length === 1) {
      if (await editPlaylistTracks(playlistId, chunk[0], op)) anyOk = true
      continue
    }
    const idsJson = '[' + chunk.join(',') + ']'
    const body = `op=${op}&pid=${playlistId}&trackIds=${encodeURIComponent(idsJson)}&imme=true`
    try {
      const box = await requestFull(
        `https://music.163.com/api/playlist/manipulate/tracks?timestamp=${Date.now()}`,
        true,
        15000,
        http.RequestMethod.POST,
        body
      )
      const parsed = JSON.parse(box.body) as PlaylistTracksResponse
      const code = parsed.body?.code ?? parsed.code ?? 0
      if (code === 200 || code === 502) anyOk = true
    } catch {
      // Continue remaining chunks if a chunk fails.
    }
  }
  return anyOk
}

export async function fetchHeartbeatTracks(seedSongId: number, likedPlaylistId: number): Promise<Song[]> {
  if (!sessionCookie || seedSongId <= 0 || likedPlaylistId <= 0) return []
  const body = `songId=${seedSongId}&type=fromPlayOne&playlistId=${likedPlaylistId}&startMusicId=${seedSongId}&count=1`
  const box = await requestFull(
    `https://music.163.com/api/playmode/intelligence/list?timestamp=${Date.now()}`,
    true,
    12000,
    http.RequestMethod.POST,
    body
  )
  const res = JSON.parse(box.body) as HeartbeatResponse
  const items = res.data ?? []
  const seen = new Set<number>()
  const songs: Song[] = []
  for (let i = 0; i < items.length; i++) {
    const info = items[i].songInfo
    if (!info) continue
    const normalized = normalizeTrack(info)
    if (normalized && !seen.has(normalized.id)) {
      seen.add(normalized.id)
      songs.push(normalized)
    }
  }
  return songs
}

export async function fetchPersonalFm(mode: PersonalFmMode = 'DEFAULT', subMode?: PersonalFmSubMode): Promise<Song[]> {
  const seen = new Set<number>()
  const songs: Song[] = []
  const body = mode === 'SCENE_RCMD' && subMode
    ? `mode=${encodeURIComponent(mode)}&submode=${encodeURIComponent(subMode)}&limit=6`
    : `mode=${encodeURIComponent(mode)}&limit=6`
  for (let attempt = 0; attempt < 2 && songs.length < 3; attempt++) {
    try {
      const box = await requestFull(
        `https://music.163.com/api/v1/radio/get?timestamp=${Date.now()}`,
        true,
        12000,
        http.RequestMethod.POST,
        body
      )
      const parsed = JSON.parse(box.body) as PersonalFmResponse
      const items = parsed.data ?? []
      for (let i = 0; i < items.length; i++) {
        const normalized = normalizeTrack(items[i])
        if (normalized && !seen.has(normalized.id)) {
          seen.add(normalized.id)
          songs.push(normalized)
        }
      }
    } catch {
      if (songs.length > 0) break
    }
  }
  return songs
}

export async function trashPersonalFmSong(songId: number): Promise<boolean> {
  if (!sessionCookie || songId <= 0) return false
  try {
    const body = `songId=${songId}&alg=RT&time=25`
    const box = await requestFull(
      `https://music.163.com/api/radio/trash/add?timestamp=${Date.now()}`,
      true,
      10000,
      http.RequestMethod.POST,
      body
    )
    const parsed = JSON.parse(box.body) as GenericCodeResponse
    return parsed.code === 200
  } catch {
    return false
  }
}

// --- Discovery, Search & Artist APIs ---

export async function searchSongs(query: string): Promise<Song[]> {
  const response = JSON.parse(await requestApi('cloudsearch/pc?type=1&limit=30&s=' + encodeURIComponent(query))) as SearchResult
  const rawList = response.result?.songs ?? []
  const songs: Song[] = []
  for (let i = 0; i < rawList.length; i++) {
    const normalized = normalizeTrack(rawList[i])
    if (normalized) songs.push(normalized)
  }
  return songs
}

export async function searchArtists(query: string): Promise<Artist[]> {
  const response = JSON.parse(await requestApi('cloudsearch/pc?type=100&limit=24&s=' + encodeURIComponent(query))) as SearchResult
  const rawList = response.result?.artists ?? []
  const artists: Artist[] = []
  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i]
    if (!item.id || !item.name) continue
    artists.push({
      id: item.id,
      name: item.name,
      cover: mediaUrl(item.picUrl ?? item.img1v1Url ?? '', 240),
      description: item.briefDesc ?? ''
    })
  }
  return artists
}

export async function searchPlaylists(query: string): Promise<PlaylistSummary[]> {
  const response = JSON.parse(await requestApi('cloudsearch/pc?type=1000&limit=24&s=' + encodeURIComponent(query))) as SearchResult
  const rawList = response.result?.playlists ?? []
  const list: PlaylistSummary[] = []
  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i]
    if (!item.id || !item.name) continue
    list.push({
      id: item.id,
      name: item.name,
      cover: mediaUrl(item.coverImgUrl ?? '', 360),
      subtitle: `${item.trackCount ?? 0} 首 · ${formatPlayCount(item.playCount ?? 0)} 次播放`,
      playCount: item.playCount ?? 0
    })
  }
  return list
}

export async function fetchArtistDetail(id: number): Promise<ArtistDetail> {
  const profilePromise = requestApi('v1/artist/' + id)
    .then((raw: string) => JSON.parse(raw) as ArtistProfileResponse)
    .catch((): ArtistProfileResponse => ({}))
  const topPromise = requestApi('artist/top/song?id=' + id)
    .then((raw: string) => JSON.parse(raw) as ArtistTopSongsResponse)
    .catch((): ArtistTopSongsResponse => ({}))

  const profile = await profilePromise
  const top = await topPromise
  const rawTracks = (top.songs && top.songs.length > 0) ? top.songs : (profile.hotSongs ?? [])
  const songs: Song[] = []
  for (let i = 0; i < rawTracks.length; i++) {
    const normalized = normalizeTrack(rawTracks[i])
    if (normalized) songs.push(normalized)
  }
  const artist = profile.artist
  return {
    id: artist?.id ?? id,
    name: artist?.name ?? '艺人主页',
    cover: mediaUrl(artist?.picUrl ?? artist?.img1v1Url ?? '', 400),
    description: (artist?.briefDesc ?? '').replace(/\s+/g, ' ').trim(),
    songs: songs
  }
}

export function formatAlbumYear(timestamp: number): string {
  if (!timestamp || !Number.isFinite(timestamp) || timestamp <= 0) return ''
  const year = new Date(timestamp + 8 * 3600000).getUTCFullYear()
  return year >= 1900 && year <= 2100 ? String(year) : ''
}

export function formatAlbumDate(timestamp: number): string {
  if (!timestamp || !Number.isFinite(timestamp) || timestamp <= 0) return ''
  const d = new Date(timestamp + 8 * 3600000)
  const y = d.getUTCFullYear()
  if (y < 1900 || y > 2100) return ''
  const m = String(d.getUTCMonth() + 1).padStart(2, '0')
  const day = String(d.getUTCDate()).padStart(2, '0')
  return `${y}-${m}-${day}`
}

function normalizeAlbumSummary(raw: RawAlbumItem): AlbumSummary | null {
  const id = raw.id ?? 0
  if (id <= 0) return null
  const primary = raw.artist ?? (raw.artists && raw.artists.length > 0 ? raw.artists[0] : undefined)
  return {
    id: id,
    name: raw.name ?? '未知专辑',
    cover: mediaUrl(raw.picUrl ?? raw.blurPicUrl ?? '', 360),
    artistId: primary?.id ?? 0,
    artistName: primary?.name ?? '',
    publishTime: raw.publishTime ?? 0,
    size: raw.size ?? 0,
    subType: raw.subType ?? raw.type ?? ''
  }
}

export async function fetchArtistSongs(
  id: number,
  offset: number = 0,
  order: 'hot' | 'time' = 'time'
): Promise<ArtistSongsPage> {
  const raw = await requestApi(`v1/artist/songs?id=${id}&order=${order}&limit=30&offset=${offset}`)
  const parsed = JSON.parse(raw) as ArtistSongsResponse
  const rawTracks = parsed.songs ?? []
  const songs: Song[] = []
  for (let i = 0; i < rawTracks.length; i++) {
    const normalized = normalizeTrack(rawTracks[i])
    if (normalized) songs.push(normalized)
  }
  return {
    songs: songs,
    hasMore: parsed.more === true && songs.length > 0
  }
}

export async function fetchArtistAlbums(id: number, offset: number = 0): Promise<ArtistAlbumsPage> {
  const raw = await requestApi(`artist/albums/${id}?limit=30&offset=${offset}`)
  const parsed = JSON.parse(raw) as ArtistAlbumsResponse
  const rawAlbums = parsed.hotAlbums ?? []
  const albums: AlbumSummary[] = []
  for (let i = 0; i < rawAlbums.length; i++) {
    const item = normalizeAlbumSummary(rawAlbums[i])
    if (item) albums.push(item)
  }
  return {
    albums: albums,
    hasMore: parsed.more === true && albums.length > 0
  }
}

export async function fetchAlbumDetail(id: number): Promise<AlbumDetail> {
  const raw = await requestApi(`v1/album/${id}`)
  const parsed = JSON.parse(raw) as AlbumDetailResponse
  const rawAlbum = parsed.album
  const summary = rawAlbum ? normalizeAlbumSummary(rawAlbum) : null
  const coverLarge = mediaUrl(rawAlbum?.picUrl ?? rawAlbum?.blurPicUrl ?? '', 500)
  const rawTracks = parsed.songs ?? []
  const tracks: Song[] = []
  for (let i = 0; i < rawTracks.length; i++) {
    const normalized = normalizeTrack(rawTracks[i], coverLarge)
    if (normalized) {
      if (!normalized.al.id) normalized.al.id = id
      if (!normalized.al.name && summary) normalized.al.name = summary.name
      tracks.push(normalized)
    }
  }
  return {
    id: summary?.id ?? id,
    name: summary?.name ?? '专辑',
    cover: coverLarge || (summary?.cover ?? ''),
    artistId: summary?.artistId ?? 0,
    artistName: summary?.artistName ?? '',
    publishTime: summary?.publishTime ?? 0,
    size: tracks.length > 0 ? tracks.length : (summary?.size ?? 0),
    subType: summary?.subType ?? '',
    description: (rawAlbum?.description ?? '').replace(/\s+/g, ' ').trim(),
    tracks: tracks
  }
}

export async function fetchRecommendedPlaylists(limit: number = 12): Promise<PlaylistSummary[]> {
  const response = JSON.parse(await requestApi('personalized/playlist?limit=' + limit)) as PersonalizedPlaylistResult
  const rawList = response.result ?? []
  const playlists: PlaylistSummary[] = []
  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i]
    if (!item.id || !item.name) continue
    playlists.push({
      id: item.id,
      name: item.name,
      cover: mediaUrl(item.picUrl ?? '', 360),
      subtitle: item.copywriter ? item.copywriter : formatPlayCount(item.playCount ?? 0) + ' 次播放',
      playCount: item.playCount ?? 0
    })
  }
  return playlists
}

export async function fetchTopCharts(limit: number = 8): Promise<PlaylistSummary[]> {
  const response = JSON.parse(await requestApi('toplist')) as TopListResult
  const rawList = response.list ?? []
  const charts: PlaylistSummary[] = []
  for (let i = 0; i < rawList.length && charts.length < limit; i++) {
    const item = rawList[i]
    if (!item.id || !item.name) continue
    charts.push({
      id: item.id,
      name: item.name,
      cover: mediaUrl(item.coverImgUrl ?? '', 360),
      subtitle: item.updateFrequency ?? '官方榜单',
      playCount: item.playCount ?? 0
    })
  }
  return charts
}

export async function fetchNewSongs(limit: number = 12): Promise<Song[]> {
  const response = JSON.parse(await requestApi('personalized/newsong?limit=' + limit)) as NewSongResult
  const rawList = response.result ?? []
  const songs: Song[] = []
  for (let i = 0; i < rawList.length; i++) {
    const item = rawList[i]
    if (!item.song) continue
    const normalized = normalizeTrack(item.song, item.picUrl ?? '')
    if (normalized) songs.push(normalized)
  }
  return songs
}

async function fetchSongsByIds(ids: number[]): Promise<Song[]> {
  const result: Song[] = []
  for (let start = 0; start < ids.length; start += 400) {
    const end = Math.min(start + 400, ids.length)
    const parts: string[] = []
    for (let i = start; i < end; i++) {
      parts.push(`{"id":${ids[i]}}`)
    }
    const payload = 'c=' + encodeURIComponent('[' + parts.join(',') + ']')
    try {
      const box = await requestFull(
        'https://music.163.com/api/v3/song/detail',
        true,
        15000,
        http.RequestMethod.POST,
        payload
      )
      const parsed = JSON.parse(box.body) as SongDetailResult
      const rawSongs = parsed.songs ?? []
      for (let i = 0; i < rawSongs.length; i++) {
        const normalized = normalizeTrack(rawSongs[i])
        if (normalized) result.push(normalized)
      }
    } catch {
      // Skip failed batch and keep already-loaded tracks.
    }
  }
  return result
}

export async function fetchPlaylistDetail(id: number): Promise<PlaylistDetail> {
  let body: RawPlaylistBody | undefined = undefined
  try {
    const v6 = JSON.parse(await requestApi('v6/playlist/detail?id=' + id + '&n=100000&s=8&timestamp=' + Date.now())) as PlaylistDetailV6Result
    body = v6.playlist
  } catch {
    body = undefined
  }
  if (!body || ((body.tracks?.length ?? 0) === 0 && (body.trackIds?.length ?? 0) === 0)) {
    const fallback = JSON.parse(await requestApi('playlist/detail?id=' + id + '&timestamp=' + Date.now())) as PlaylistDetailV6Result
    body = fallback.result ?? fallback.playlist ?? body
  }
  const rawTracks = body?.tracks ?? []
  const byId = new Map<number, Song>()
  const tracks: Song[] = []
  for (let i = 0; i < rawTracks.length; i++) {
    const normalized = normalizeTrack(rawTracks[i])
    if (normalized) {
      tracks.push(normalized)
      byId.set(normalized.id, normalized)
    }
  }
  const rawIds = body?.trackIds ?? []
  if (rawIds.length > tracks.length) {
    const orderedIds: number[] = []
    const missingIds: number[] = []
    for (let i = 0; i < rawIds.length; i++) {
      const tid = rawIds[i].id ?? 0
      if (tid <= 0) continue
      orderedIds.push(tid)
      if (!byId.has(tid)) missingIds.push(tid)
    }
    if (missingIds.length > 0) {
      const fetched = await fetchSongsByIds(missingIds)
      for (let i = 0; i < fetched.length; i++) {
        byId.set(fetched[i].id, fetched[i])
      }
    }
    const merged: Song[] = []
    for (let i = 0; i < orderedIds.length; i++) {
      const item = byId.get(orderedIds[i])
      if (item) merged.push(item)
    }
    if (merged.length > tracks.length) {
      return {
        id: body?.id ?? id,
        name: body?.name ?? '精选歌单',
        cover: mediaUrl(body?.coverImgUrl ?? '', 500),
        description: (body?.description ?? '').replace(/\s+/g, ' ').trim(),
        tracks: merged
      }
    }
  }
  return {
    id: body?.id ?? id,
    name: body?.name ?? '精选歌单',
    cover: mediaUrl(body?.coverImgUrl ?? '', 500),
    description: (body?.description ?? '').replace(/\s+/g, ' ').trim(),
    tracks: tracks
  }
}

// --- Stream & Audio Quality Resolution ---

function parseReturnedQuality(level: string | undefined, br: number | undefined, requested: AudioQuality): AudioQuality {
  if (level === 'hires' || level === 'jyeffect' || level === 'sky' || level === 'jymaster') return 'hires'
  if (level === 'lossless') return 'lossless'
  if (level === 'exhigh') return 'exhigh'
  if (level === 'standard') return 'standard'
  if ((br ?? 0) >= 700000) return 'lossless'
  if ((br ?? 0) >= 256000) return 'exhigh'
  if ((br ?? 0) > 0) return 'standard'
  return requested
}

function qualityBitrate(quality: AudioQuality): number {
  for (let i = 0; i < QUALITY_OPTIONS.length; i++) {
    if (QUALITY_OPTIONS[i].key === quality) return QUALITY_OPTIONS[i].bitrate
  }
  return 320000
}

export async function resolveStream(id: number, quality: AudioQuality): Promise<StreamResolution | null> {
  // Try v1 quality-level endpoint first (supports lossless/hires for authorized accounts).
  try {
    const v1Raw = await requestApi(`song/enhance/player/url/v1?encodeType=flac&level=${quality}&ids=%5B${id}%5D`)
    const v1 = JSON.parse(v1Raw) as StreamResult
    const entry = v1.data?.[0]
    const url = mediaUrl(entry?.url ?? '')
    if (url) {
      const start = entry?.freeTrialInfo?.start ?? 0
      const end = entry?.freeTrialInfo?.end ?? 0
      return {
        url: url,
        quality: parseReturnedQuality(entry?.level, entry?.br, quality),
        isTrial: end > start,
        trialStartSec: start,
        trialEndSec: end,
        gainDb: typeof entry?.gain === 'number' && Number.isFinite(entry.gain) ? entry.gain : undefined,
        peak: typeof entry?.peak === 'number' && Number.isFinite(entry.peak) && entry.peak > 0 ? entry.peak : undefined
      }
    }
  } catch {
    // Fall through to bitrate endpoint.
  }

  const bitrates: number[] = quality === 'standard' ? [128000] : [qualityBitrate(quality), 320000, 128000]
  for (let i = 0; i < bitrates.length; i++) {
    try {
      const raw = await requestApi(`song/enhance/player/url?br=${bitrates[i]}&ids=%5B${id}%5D`)
      const res = JSON.parse(raw) as StreamResult
      const entry = res.data?.[0]
      const url = mediaUrl(entry?.url ?? '')
      if (url) {
        const start = entry?.freeTrialInfo?.start ?? 0
        const end = entry?.freeTrialInfo?.end ?? 0
        return {
          url: url,
          quality: parseReturnedQuality(entry?.level, entry?.br, quality),
          isTrial: end > start,
          trialStartSec: start,
          trialEndSec: end
        }
      }
    } catch {
      // Try lower bitrate.
    }
  }
  return null
}

export async function reportListeningScrobble(
  songId: number,
  playedSec: number,
  action: 'startPlay' | 'play'
): Promise<boolean> {
  if (!sessionCookie || songId <= 0) return false
  if (action === 'play' && playedSec <= 0) return false
  try {
    const jsonPart = action === 'play'
      ? `{"mainSite":"2","mainSiteWeb":"2","id":"${songId}","type":"song","content":"","time":${Math.round(playedSec)},"wifi":0,"download":0}`
      : `{"mainSite":"2","mainSiteWeb":"2","id":"${songId}","type":"song","content":""}`
    const logs = `[{"action":"${action}","json":${jsonPart}}]`
    const body = `logs=${encodeURIComponent(logs)}`
    const box = await requestFull(
      `https://music.163.com/api/feedback/weblog?timestamp=${Date.now()}`,
      true,
      10000,
      http.RequestMethod.POST,
      body
    )
    const parsed = JSON.parse(box.body) as GenericCodeResponse
    return parsed.code === 200
  } catch {
    return false
  }
}

// --- AMLL TTML + NetEase Synced Lyrics Engine ---

function decodeXmlEntities(text: string): string {
  return text
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, '\'')
    .replace(/&#39;/g, '\'')
}

function parseTtmlTimestamp(raw: string): number {
  const clean = raw.trim()
  if (!clean) return 0
  if (clean.endsWith('ms')) {
    const val = parseFloat(clean.slice(0, -2))
    return Number.isFinite(val) ? Math.round(val) : 0
  }
  if (clean.endsWith('s')) {
    const val = parseFloat(clean.slice(0, -1))
    return Number.isFinite(val) ? Math.round(val * 1000) : 0
  }
  const parts = clean.split(':')
  if (parts.length === 3) {
    const h = parseFloat(parts[0])
    const m = parseFloat(parts[1])
    const s = parseFloat(parts[2])
    return Math.round(((h * 3600) + (m * 60) + s) * 1000)
  }
  if (parts.length === 2) {
    const m = parseFloat(parts[0])
    const s = parseFloat(parts[1])
    return Math.round(((m * 60) + s) * 1000)
  }
  const sec = parseFloat(clean)
  return Number.isFinite(sec) ? Math.round(sec * 1000) : 0
}

function attrValue(attrs: string, name: string): string {
  const pattern = new RegExp(`(?:^|\\s)(?:[\\w-]+:)?${name}\\s*=\\s*["']([^"']*)["']`, 'i')
  const match = pattern.exec(attrs)
  return match ? match[1] : ''
}

function stripTags(raw: string): string {
  return decodeXmlEntities(raw.replace(/<[^>]+>/g, ''))
}

interface TtmlSpanNode {
  attrs: string
  body: string
  trailingSpace: string
}

function extractTopLevelSpans(xml: string): TtmlSpanNode[] {
  const result: TtmlSpanNode[] = []
  const tagPattern = /<(\/?)(?:\w+:)?span\b([^>]*)>/gi
  let depth = 0
  let openAttrs = ''
  let bodyStart = -1
  let match: RegExpExecArray | null = tagPattern.exec(xml)
  while (match !== null) {
    const isClose = match[1] === '/'
    const attrs = match[2] ?? ''
    const isSelfClosing = !isClose && /\/\s*$/.test(attrs)
    if (!isClose) {
      if (depth === 0 && !isSelfClosing) {
        openAttrs = attrs
        bodyStart = tagPattern.lastIndex
      }
      if (!isSelfClosing) depth++
    } else if (depth > 0) {
      depth--
      if (depth === 0 && bodyStart >= 0) {
        const body = xml.slice(bodyStart, match.index)
        const after = xml.slice(tagPattern.lastIndex)
        const trailingSpace = /^\s+/.test(after) ? ' ' : ''
        result.push({ attrs: openAttrs, body: body, trailingSpace: trailingSpace })
        bodyStart = -1
      }
    }
    match = tagPattern.exec(xml)
  }
  return result
}

interface TtmlSpanContent {
  words: LyricWord[]
  translation: string
  romanization: string
  bgSpans: TtmlSpanNode[]
}

function parseTtmlSpanContent(inner: string): TtmlSpanContent {
  let translation = ''
  let romanization = ''
  const words: LyricWord[] = []
  const bgSpans: TtmlSpanNode[] = []
  const spans = extractTopLevelSpans(inner)
  for (let i = 0; i < spans.length; i++) {
    const sp = spans[i]
    const role = attrValue(sp.attrs, 'role').toLowerCase()
    if (role === 'x-translation') {
      translation = stripTags(sp.body).trim()
    } else if (role === 'x-roman') {
      romanization = stripTags(sp.body).trim()
    } else if (role === 'x-bg') {
      bgSpans.push(sp)
    } else {
      const wBegin = attrValue(sp.attrs, 'begin')
      const wEnd = attrValue(sp.attrs, 'end')
      const rawText = stripTags(sp.body)
      const wText = (sp.trailingSpace.length > 0 && !rawText.endsWith(' ')) ? rawText + ' ' : rawText
      if (wBegin && rawText.trim().length > 0) {
        const ws = parseTtmlTimestamp(wBegin)
        const we = wEnd ? parseTtmlTimestamp(wEnd) : ws + 300
        words.push({ startMs: ws, endMs: Math.max(we, ws + 60), text: wText })
      }
    }
  }
  return { words: words, translation: translation, romanization: romanization, bgSpans: bgSpans }
}

export function parseTtmlLyrics(xml: string): LyricLine[] {
  const lines: LyricLine[] = []
  const pPattern = /<(?:\w+:)?p\b([^>]*)>([\s\S]*?)<\/(?:\w+:)?p>/gi
  let pMatch: RegExpExecArray | null = pPattern.exec(xml)
  while (pMatch !== null) {
    const attrs = pMatch[1]
    const inner = pMatch[2]
    const beginRaw = attrValue(attrs, 'begin')
    if (beginRaw) {
      const startMs = parseTtmlTimestamp(beginRaw)
      const endRaw = attrValue(attrs, 'end')
      const endMs = endRaw ? parseTtmlTimestamp(endRaw) : startMs + 4000
      const agentRaw = attrValue(attrs, 'agent').toLowerCase()
      const agent: 'v1' | 'v2' = (agentRaw === 'v2' || agentRaw.endsWith('2')) ? 'v2' : 'v1'

      const parsed = parseTtmlSpanContent(inner)
      let lineText = ''
      if (parsed.words.length > 0) {
        for (let i = 0; i < parsed.words.length; i++) {
          lineText += parsed.words[i].text
        }
        lineText = lineText.trim()
      } else if (parsed.bgSpans.length === 0) {
        const withoutExtras = inner.replace(/<(?:\w+:)?span\b[^>]*role\s*=\s*["']x-(?:translation|roman|bg)["'][^>]*>[\s\S]*?<\/(?:\w+:)?span>/gi, '')
        lineText = stripTags(withoutExtras).trim()
      }

      if (lineText) {
        const lastMainWordEnd = parsed.words.length > 0 ? parsed.words[parsed.words.length - 1].endMs : endMs
        const mainEnd = parsed.bgSpans.length > 0 && parsed.words.length > 0 ? lastMainWordEnd : endMs
        lines.push({
          timeMs: startMs,
          endMs: Math.max(mainEnd, startMs + 500),
          text: lineText,
          translation: parsed.translation,
          romanization: parsed.romanization,
          agent: agent,
          words: parsed.words
        })
      }

      for (let b = 0; b < parsed.bgSpans.length; b++) {
        const bg = parsed.bgSpans[b]
        const bgBeginRaw = attrValue(bg.attrs, 'begin')
        const bgEndRaw = attrValue(bg.attrs, 'end')
        const bgInner = parseTtmlSpanContent(bg.body)
        let bgText = ''
        if (bgInner.words.length > 0) {
          for (let j = 0; j < bgInner.words.length; j++) {
            bgText += bgInner.words[j].text
          }
          bgText = bgText.trim()
        } else {
          const cleaned = bg.body.replace(/<(?:\w+:)?span\b[^>]*role\s*=\s*["']x-(?:translation|roman)["'][^>]*>[\s\S]*?<\/(?:\w+:)?span>/gi, '')
          bgText = stripTags(cleaned).trim()
        }
        if (bgText) {
          const bgStart = bgBeginRaw
            ? parseTtmlTimestamp(bgBeginRaw)
            : (bgInner.words.length > 0 ? bgInner.words[0].startMs : startMs)
          const bgEnd = bgEndRaw
            ? parseTtmlTimestamp(bgEndRaw)
            : (bgInner.words.length > 0 ? bgInner.words[bgInner.words.length - 1].endMs : endMs)
          lines.push({
            timeMs: bgStart,
            endMs: Math.max(bgEnd, bgStart + 400),
            text: bgText,
            translation: bgInner.translation,
            romanization: bgInner.romanization,
            agent: agent,
            words: bgInner.words,
            isBackground: true
          })
        }
      }
    }
    pMatch = pPattern.exec(xml)
  }
  lines.sort((a: LyricLine, b: LyricLine) => {
    if (a.timeMs !== b.timeMs) return a.timeMs - b.timeMs
    return (a.isBackground ? 1 : 0) - (b.isBackground ? 1 : 0)
  })
  return lines
}

function normalizeMatchKey(raw: string): string {
  return raw.toLowerCase().replace(/[\s\(\)（）\[\]【】·\-_'’"“”,.!?:;\/\\]+/g, '')
}

function cleanSongTitle(raw: string): string {
  return raw.replace(/\s*[\(（][^\)）]*(?:feat\.|ft\.|live|ver\.|version|remaster|纯享|伴奏)[^\)）]*[\)）]\s*/gi, '').trim()
}

async function fetchAmllByFilename(filename: string): Promise<LyricLine[]> {
  if (!filename) return []
  try {
    const apiBox = await requestFull(
      `https://api.amll.dev/v1/lyrics/get?filename=${encodeURIComponent(filename)}`,
      false,
      8000
    )
    const json = JSON.parse(apiBox.body) as AmllApiResponse
    const xml = json.data?.lyrics ?? ''
    if (xml.includes('<tt')) {
      const parsed = parseTtmlLyrics(xml)
      if (parsed.length > 0) return parsed
    }
  } catch {
    // Fallback to raw GitHub file.
  }
  try {
    const raw = await requestFull(
      `https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/raw-lyrics/${encodeURIComponent(filename)}`,
      false,
      7000
    )
    if (raw.body.includes('<tt')) {
      const parsed = parseTtmlLyrics(raw.body)
      if (parsed.length > 0) return parsed
    }
  } catch {
    // Ignore fallback miss.
  }
  return []
}

async function fetchAmllTtml(id: number, title: string = '', artists: string = ''): Promise<LyricLine[]> {
  // 1. Try AMLL API direct ncmMusicId lookup first (fast JSON API).
  try {
    const apiBox = await requestFull(`https://api.amll.dev/v1/lyrics/get?ncmMusicId=${id}`, false, 7000)
    const json = JSON.parse(apiBox.body) as AmllApiResponse
    const xml = json.data?.lyrics ?? ''
    if (xml.includes('<tt')) {
      const parsed = parseTtmlLyrics(xml)
      if (parsed.length > 0) return parsed
    }
  } catch {
    // Continue to raw GitHub and title search.
  }
  // 2. Try raw GitHub ncm-lyrics/<id>.ttml.
  try {
    const raw = await requestFull(
      `https://raw.githubusercontent.com/amll-dev/amll-ttml-db/refs/heads/main/ncm-lyrics/${id}.ttml`,
      false,
      6000
    )
    if (raw.body.includes('<tt')) {
      const parsed = parseTtmlLyrics(raw.body)
      if (parsed.length > 0) return parsed
    }
  } catch {
    // Continue to title + artist search.
  }
  // 3. Fallback: search AMLL by song title + artist (matches tracks without exact NCM ID mapping!).
  const cleanTitle = cleanSongTitle(title)
  if (!cleanTitle) return []
  try {
    const searchBox = await requestFull(
      `https://api.amll.dev/v1/lyrics/search?musicName=${encodeURIComponent(cleanTitle)}&pageSize=30&page=1`,
      false,
      8000
    )
    const parsed = JSON.parse(searchBox.body) as AmllSearchResponse
    const items = parsed.data?.items ?? []
    const targetTitle = normalizeMatchKey(cleanTitle)
    const artistTokens = artists.split(/[\/,&、]+/).map((s: string) => normalizeMatchKey(s)).filter((s: string) => s.length > 0)
    let bestFile = ''
    for (let i = 0; i < items.length; i++) {
      const it = items[i]
      if (!it.filename) continue
      const ids = it.ncmMusicIds ?? []
      for (let j = 0; j < ids.length; j++) {
        if (ids[j] === String(id)) return await fetchAmllByFilename(it.filename)
      }
      const names = it.musicNames ?? []
      let titleHit = false
      for (let j = 0; j < names.length; j++) {
        if (normalizeMatchKey(cleanSongTitle(names[j])) === targetTitle) {
          titleHit = true
          break
        }
      }
      if (!titleHit) continue
      const itArtists = it.artistNames ?? []
      let artistHit = artistTokens.length === 0
      for (let j = 0; j < itArtists.length && !artistHit; j++) {
        const ak = normalizeMatchKey(itArtists[j])
        for (let k = 0; k < artistTokens.length; k++) {
          if (ak && (ak.includes(artistTokens[k]) || artistTokens[k].includes(ak))) {
            artistHit = true
            break
          }
        }
      }
      if (artistHit) {
        bestFile = it.filename
        break
      }
    }
    if (bestFile) {
      return await fetchAmllByFilename(bestFile)
    }
  } catch {
    // Ignore AMLL search miss.
  }
  return []
}

function parseTimedLrc(raw: string): TimedEntry[] {
  const entries: TimedEntry[] = []
  const rows = raw.split(/\r?\n/)
  const tagPattern = /\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]/g
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i].trim()
    if (!row) continue
    const times: number[] = []
    let match: RegExpExecArray | null = tagPattern.exec(row)
    while (match !== null) {
      const minutes = parseInt(match[1], 10)
      const seconds = parseInt(match[2], 10)
      const fracRaw = match[3] ?? '0'
      const millis = fracRaw.length === 1
        ? parseInt(fracRaw, 10) * 100
        : fracRaw.length === 2
          ? parseInt(fracRaw, 10) * 10
          : parseInt(fracRaw.slice(0, 3), 10)
      times.push(minutes * 60000 + seconds * 1000 + millis)
      match = tagPattern.exec(row)
    }
    tagPattern.lastIndex = 0
    if (times.length === 0) continue
    const text = row.replace(/\[[^\]]*\]/g, '').trim()
    if (!text) continue
    for (let t = 0; t < times.length; t++) {
      entries.push({ timeMs: times[t], text: text })
    }
  }
  entries.sort((a: TimedEntry, b: TimedEntry) => a.timeMs - b.timeMs)
  return entries
}

function alignExtras(target: LyricLine[], extras: TimedEntry[], field: 'translation' | 'romanization'): void {
  if (extras.length === 0) return
  let cursor = 0
  for (let i = 0; i < target.length; i++) {
    const line = target[i]
    while (cursor < extras.length && extras[cursor].timeMs < line.timeMs - 180) {
      cursor++
    }
    if (cursor < extras.length && Math.abs(extras[cursor].timeMs - line.timeMs) <= 180) {
      if (field === 'translation' && !line.translation) {
        line.translation = extras[cursor].text
      } else if (field === 'romanization' && !line.romanization) {
        line.romanization = extras[cursor].text
      }
      cursor++
    }
  }
}

export async function fetchLyrics(
  id: number,
  sourcePref: LyricSourcePref = 'auto',
  title: string = '',
  artists: string = ''
): Promise<ParsedLyrics> {
  const neteasePromise = requestApi(`song/lyric?lv=-1&tv=-1&rv=-1&id=${id}`)
    .then((raw: string) => JSON.parse(raw) as LyricResult)
    .catch((): LyricResult => ({}))

  if (sourcePref === 'auto') {
    const amllLines = await fetchAmllTtml(id, title, artists)
    if (amllLines.length > 0) {
      const netease = await neteasePromise
      alignExtras(amllLines, parseTimedLrc(netease.tlyric?.lyric ?? ''), 'translation')
      alignExtras(amllLines, parseTimedLrc(netease.romalrc?.lyric ?? ''), 'romanization')
      return {
        lines: amllLines,
        plain: '',
        synced: true,
        source: 'amll'
      }
    }
  }

  const result = await neteasePromise
  const rawMain = result.lrc?.lyric ?? ''
  const mainEntries = parseTimedLrc(rawMain)

  if (mainEntries.length > 0) {
    const lines: LyricLine[] = []
    for (let i = 0; i < mainEntries.length; i++) {
      const nextTime = i + 1 < mainEntries.length ? mainEntries[i + 1].timeMs : mainEntries[i].timeMs + 5000
      lines.push({
        timeMs: mainEntries[i].timeMs,
        endMs: Math.max(nextTime, mainEntries[i].timeMs + 500),
        text: mainEntries[i].text,
        translation: '',
        romanization: '',
        agent: 'v1',
        words: []
      })
    }
    alignExtras(lines, parseTimedLrc(result.tlyric?.lyric ?? ''), 'translation')
    alignExtras(lines, parseTimedLrc(result.romalrc?.lyric ?? ''), 'romanization')
    return {
      lines: lines,
      plain: '',
      synced: true,
      source: 'netease'
    }
  }

  const plain = rawMain.replace(/\[[^\]]*\]/g, '').trim()
  return {
    lines: [],
    plain: plain || '暂无歌词',
    synced: false,
    source: 'netease'
  }
}

export function activeLyricIndex(lines: LyricLine[], elapsedMs: number): number {
  if (lines.length === 0) return -1
  let low = 0
  let high = lines.length - 1
  let result = -1
  while (low <= high) {
    const mid = Math.floor((low + high) / 2)
    if (lines[mid].timeMs <= elapsedMs + 180) {
      result = mid
      low = mid + 1
    } else {
      high = mid - 1
    }
  }
  return result
}

interface MatchRow extends RawTrack {
  song?: RawTrack
}
interface MatchData {
  result?: MatchRow[]
}
interface MatchBody {
  data: MatchData
}

export async function matchAudio(key: string): Promise<Song[]> {
  const parts = key.split(':')
  const url = 'https://interface.music.163.com/api/music/audio/match?sessionId=0123456789abcdef' +
    '&algorithmCode=shazam_v2&duration=' + parts[0] + '&rawdata=' + encodeURIComponent(parts[1]) + '&times=1&decrypt=1'
  const body = JSON.parse((await requestFull(url, false)).body) as MatchBody
  const matches: Song[] = []
  for (const row of body.data.result ?? []) {
    const song = normalizeTrack(row.song ?? row)
    if (song && !matches.some((s: Song) => s.id === song.id)) matches.push(song)
  }
  return matches
}
