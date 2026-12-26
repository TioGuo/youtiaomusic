export const SYNC_DEFAULT_PORT = 41826
export const SYNC_DISCOVERY_PORT = 41825
export const SYNC_MAGIC = 'youtiao-sync-v1'

export type SyncPlatform = 'desktop' | 'harmony' | 'android' | 'ios'
export type SyncPlayMode = 'sequential' | 'loop' | 'repeat' | 'shuffle'
export type SyncQuality = 'standard' | 'exhigh' | 'lossless' | 'hires'

export interface SyncTrack {
  id: string
  title: string
  artists: string
  album: string
  cover: string | null
  durationMs: number
}

export interface SyncLikeEvent {
  trackId: string
  liked: boolean
  seq: number
}

export interface SyncRoomState {
  revision: number
  hostId: string
  hostName: string
  playing: boolean
  track: SyncTrack | null
  queue: SyncTrack[]
  currentIndex: number
  positionMs: number
  positionAtMs: number
  playMode: SyncPlayMode
  heartbeat?: boolean
  quality?: SyncQuality
  liked?: boolean
  likeSync?: SyncLikeEvent
  volume: number
}

export interface SyncPeer {
  id: string
  name: string
  platform: SyncPlatform
  listenTogether: boolean
  rttMs: number
  hostUrl?: string
  quickToken?: string
}

export interface SyncDiscoveredHost {
  hostId: string
  hostName: string
  platform?: SyncPlatform
  address: string
  port: number
  wsUrl: string
  quickToken?: string
  trackTitle: string
  playing: boolean
  lastSeenMs: number
}

export interface SyncCommand {
  action:
    | 'play'
    | 'pause'
    | 'toggle'
    | 'next'
    | 'prev'
    | 'seek'
    | 'playIndex'
    | 'playTracks'
    | 'enqueue'
    | 'setMode'
    | 'setHeartbeat'
    | 'setQuality'
    | 'setLike'
    | 'setVolume'
    | 'becomeHost'
    | 'followHost'
  positionMs?: number
  index?: number
  tracks?: SyncTrack[]
  track?: SyncTrack
  trackId?: string
  liked?: boolean
  syncedToCloud?: boolean
  mode?: SyncPlayMode
  heartbeat?: boolean
  quality?: SyncQuality
  volume?: number
  hostUrl?: string
  quickToken?: string
  hostName?: string
}

export interface SyncStatus {
  role: 'off' | 'host' | 'client'
  connecting: boolean
  connected: boolean
  error: string
  hostName: string
  hostUrl: string
  localHostUrl: string
  localHostId: string
  relayUrl: string
  roomCode: string
  shareLink: string
  shareQr: string
  localHostReady: boolean
  allowLanQuickJoin: boolean
  listenTogether: boolean
  clockOffsetMs: number
  rttMs: number
  peers: SyncPeer[]
  discovered: SyncDiscoveredHost[]
  remoteState: SyncRoomState | null
}

export interface SyncHostStartOptions {
  hostName?: string
  port?: number
  roomCode?: string
  relayUrl?: string
  allowLanQuickJoin?: boolean
}

export interface SyncJoinOptions {
  target: string
  roomCode?: string
  clientName?: string
  listenTogether?: boolean
  initialCommand?: SyncCommand
}

export type SyncDriftAction =
  | { kind: 'none' }
  | { kind: 'rate'; rate: number }
  | { kind: 'seek'; targetMs: number }

// Both desktop and HarmonyOS publish up to 15 tracks before the current one.
export function syncQueueStart(currentIndex: number): number {
  return Math.max(0, currentIndex - 15)
}

export function syncSelection<T extends { id: string }>(tracks: T[], index = 0, current?: T) {
  if (current && tracks[index]?.id !== current.id) {
    index = tracks.findIndex(track => track.id === current.id)
    if (index < 0) return { tracks: [current], index: 0 }
  }
  if (!Number.isInteger(index) || index < 0 || index >= tracks.length) index = 0
  const start = index < 60 ? 0 : Math.min(syncQueueStart(index), tracks.length - 60)
  return { tracks: tracks.slice(start, start + 60), index: index - start }
}

export function syncQueueIndex(currentIndex: number, relativeIndex: number, length: number): number {
  const index = syncQueueStart(currentIndex) + relativeIndex
  return Number.isInteger(relativeIndex) && relativeIndex >= 0 && relativeIndex < 80 && index < length ? index : -1
}

export function normalizeSyncRoomCode(raw: string): string {
  return raw.replace(/[^a-zA-Z0-9]/g, '').slice(0, 16)
}

export function generateSyncRoomCode(): string {
  const cryptoObj = globalThis.crypto
  if (cryptoObj && typeof cryptoObj.getRandomValues === 'function') {
    const buf = new Uint32Array(1)
    const limit = Math.floor(0x1_0000_0000 / 900_000) * 900_000
    let value = 0
    do {
      cryptoObj.getRandomValues(buf)
      value = buf[0]
    } while (value >= limit)
    return String(100_000 + (value % 900_000))
  }
  return String(100_000 + Math.floor(Math.random() * 900_000))
}

export function isPrivateLanHost(hostname: string): boolean {
  const clean = hostname.trim().toLowerCase().replace(/^\[|\]$/g, '')
  if (!clean) return false
  if (clean === 'localhost' || clean === '::1') return true
  const parts = clean.split('.')
  if (parts.length !== 4) return false
  const nums = parts.map(part => (/^\d{1,3}$/.test(part) ? Number(part) : -1))
  if (nums.some(n => n < 0 || n > 255)) return false
  const [a, b] = nums
  if (a === 10 || a === 127) return true
  if (a === 192 && b === 168) return true
  if (a === 172 && b >= 16 && b <= 31) return true
  return false
}

export function isAllowedSyncRedirectUrl(
  rawUrl: string,
  options?: { expectedPeerHostUrl?: string; trustedUrls?: string[] },
): boolean {
  let parsed: URL
  try {
    parsed = new URL(rawUrl.trim())
  } catch {
    return false
  }
  if (parsed.protocol !== 'ws:' && parsed.protocol !== 'wss:') return false
  if (parsed.username || parsed.password) return false
  if (!parsed.hostname) return false

  const expectedPeer = options?.expectedPeerHostUrl?.trim()
  if (expectedPeer) {
    try {
      const peerParsed = new URL(expectedPeer)
      if (peerParsed.origin !== parsed.origin) return false
    } catch {
      return false
    }
  }

  if (isPrivateLanHost(parsed.hostname)) return true
  for (const trusted of options?.trustedUrls ?? []) {
    if (!trusted) continue
    try {
      const trustedParsed = new URL(trusted)
      if (trustedParsed.origin === parsed.origin) return true
    } catch { /* ignore invalid trusted url */ }
  }
  return false
}

export function estimateRoomPositionMs(
  state: SyncRoomState,
  nowMs: number,
  clockOffsetMs = 0,
): number {
  const duration = state.track?.durationMs ?? 0
  let pos = state.positionMs
  if (state.playing && state.positionAtMs > 0) {
    const estimatedHostNow = nowMs + clockOffsetMs
    const elapsed = Math.max(0, estimatedHostNow - state.positionAtMs)
    pos += elapsed
  }
  if (duration > 0) return Math.max(0, Math.min(duration, Math.round(pos)))
  return Math.max(0, Math.round(pos))
}

export function computeDriftAction(localPosMs: number, expectedPosMs: number): SyncDriftAction {
  const diff = expectedPosMs - localPosMs
  const abs = Math.abs(diff)
  if (abs < 180) return { kind: 'none' }
  if (abs > 600) return { kind: 'seek', targetMs: Math.max(0, Math.round(expectedPosMs)) }
  return { kind: 'rate', rate: diff > 0 ? 1.04 : 0.96 }
}

export function updateClockEstimate(
  prevOffsetMs: number,
  prevRttMs: number,
  clientSentMs: number,
  serverNowMs: number,
  clientRecvMs: number,
  hasSample: boolean,
): { offsetMs: number; rttMs: number } {
  const rtt = Math.max(0, clientRecvMs - clientSentMs)
  const sampleOffset = serverNowMs + rtt / 2 - clientRecvMs
  if (!hasSample) {
    return { offsetMs: Math.round(sampleOffset), rttMs: Math.round(rtt) }
  }
  const weight = rtt > prevRttMs * 1.8 && prevRttMs > 0 ? 0.12 : 0.3
  return {
    offsetMs: Math.round(prevOffsetMs * (1 - weight) + sampleOffset * weight),
    rttMs: Math.round(prevRttMs * 0.7 + rtt * 0.3),
  }
}

export function formatSyncShareLink(wsUrl: string, token: string, hostName: string): string {
  const cleanToken = normalizeSyncRoomCode(token)
  const params = new URLSearchParams()
  params.set('url', wsUrl)
  if (cleanToken) params.set('token', cleanToken)
  if (hostName) params.set('name', hostName)
  return `youtiaosync://join?${params.toString()}`
}

export function parseSyncTarget(
  rawInput: string,
  fallbackToken = '',
): { wsUrl: string; token: string; relay: boolean } | null {
  const trimmed = rawInput.trim()
  if (!trimmed) return null
  let token = normalizeSyncRoomCode(fallbackToken)
  let urlStr = trimmed

  if (trimmed.toLowerCase().startsWith('youtiaosync://')) {
    try {
      const parsed = new URL(trimmed)
      const embeddedUrl = parsed.searchParams.get('url')?.trim() ?? ''
      const embeddedToken = normalizeSyncRoomCode(parsed.searchParams.get('token') ?? '')
      if (!embeddedUrl) return null
      urlStr = embeddedUrl
      if (embeddedToken) token = embeddedToken
    } catch {
      return null
    }
  }

  if (!/^wss?:\/\//i.test(urlStr)) {
    if (/^https?:\/\//i.test(urlStr)) {
      urlStr = urlStr.replace(/^http/i, 'ws')
    } else {
      const hasPort = /:\d+(?:\/|$)/.test(urlStr)
      const hasPath = urlStr.includes('/')
      if (!hasPort && !hasPath) {
        urlStr = `ws://${urlStr}:${SYNC_DEFAULT_PORT}/sync`
      } else if (!hasPath) {
        urlStr = `ws://${urlStr}/sync`
      } else {
        urlStr = `ws://${urlStr}`
      }
    }
  }

  try {
    const parsed = new URL(urlStr)
    if (parsed.protocol !== 'ws:' && parsed.protocol !== 'wss:') return null
    const existingToken = normalizeSyncRoomCode(parsed.searchParams.get('token') ?? parsed.searchParams.get('room') ?? '')
    if (existingToken && !token) token = existingToken
    parsed.searchParams.delete('token')
    parsed.searchParams.delete('room')
    parsed.searchParams.delete('role')
    const relay = parsed.protocol === 'wss:' || parsed.pathname.includes('relay')
    return { wsUrl: parsed.toString(), token, relay }
  } catch {
    return null
  }
}

export function buildSyncConnectUrl(
  baseWsUrl: string,
  token: string,
  role: 'host' | 'client' = 'client',
  hostSecret?: string,
): string {
  const parsed = new URL(baseWsUrl)
  const cleanToken = normalizeSyncRoomCode(token)
  if (cleanToken) {
    parsed.searchParams.set('token', cleanToken)
    parsed.searchParams.set('room', cleanToken)
  }
  parsed.searchParams.set('role', role)
  if (role === 'host' && hostSecret) {
    parsed.searchParams.set('hostSecret', hostSecret)
  }
  return parsed.toString()
}

export function emptySyncStatus(): SyncStatus {
  return {
    role: 'off',
    connecting: false,
    connected: false,
    error: '',
    hostName: '',
    hostUrl: '',
    localHostUrl: '',
    localHostId: '',
    relayUrl: '',
    roomCode: '',
    shareLink: '',
    shareQr: '',
    localHostReady: false,
    allowLanQuickJoin: false,
    listenTogether: false,
    clockOffsetMs: 0,
    rttMs: 0,
    peers: [],
    discovered: [],
    remoteState: null,
  }
}
