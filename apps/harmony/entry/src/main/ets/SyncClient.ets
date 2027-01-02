import { socket, webSocket } from '@kit.NetworkKit'
import { util } from '@kit.ArkTS'
import { Artist, AudioQuality, Song } from './Catalog'
import { diagnostics } from './Diagnostics'
import { PlayMode } from './UiModels'

export const SYNC_DEFAULT_PORT: number = 41826
export const SYNC_DISCOVERY_PORT: number = 41825
export const SYNC_MAGIC: string = 'youtiao-sync-v1'

export interface SyncTrackDto {
  id: string
  title: string
  artists: string
  album: string
  cover: string
  durationMs: number
  explicit?: boolean
}

export interface SyncLikeEventDto {
  trackId: string
  liked: boolean
  seq: number
}

export interface SyncRoomStateDto {
  revision: number
  hostId: string
  hostName: string
  playing: boolean
  track: SyncTrackDto | null
  queue: SyncTrackDto[]
  currentIndex: number
  positionMs: number
  positionAtMs: number
  playMode: PlayMode
  heartbeat?: boolean
  fmActive?: boolean
  fmChannelId?: string
  quality?: AudioQuality
  liked?: boolean
  likeSync?: SyncLikeEventDto
  volume: number
}

export interface SyncDiscoveredHostDto {
  hostId: string
  hostName: string
  platform: string
  address: string
  port: number
  wsUrl: string
  quickToken: string
  accountTag?: string
  trackTitle: string
  playing: boolean
  lastSeenMs: number
}

export interface SyncPeerDto {
  id: string
  name: string
  platform: string
  listenTogether: boolean
  rttMs: number
  hostUrl?: string
  quickToken?: string
}

export interface SyncParsedTarget {
  wsUrl: string
  token: string
}

export interface SyncCmdExtra {
  positionMs?: number
  index?: number
  mode?: PlayMode
  heartbeat?: boolean
  fmActive?: boolean
  fmChannelId?: string
  quality?: AudioQuality
  volume?: number
  trackId?: string
  liked?: boolean
  syncedToCloud?: boolean
  hostUrl?: string
  quickToken?: string
  hostName?: string
  track?: SyncTrackDto
  tracks?: SyncTrackDto[]
}

export interface SyncInitialCmd {
  action: string
  extra?: SyncCmdExtra
}

export interface SyncClientCallbacks {
  onConnected: (hostName: string) => void
  onDisconnected: (reason: string, reconnecting: boolean) => void
  onState: (state: SyncRoomStateDto, clockOffsetMs: number) => void
  onPeers: (peers: SyncPeerDto[]) => void
  onMetrics: (clockOffsetMs: number, rttMs: number) => void
  onRedirect?: (hostUrl: string, quickToken: string, hostName: string) => void
}

export function normalizeSyncCode(raw: string): string {
  return raw.replace(/[^a-zA-Z0-9]/g, '').slice(0, 16)
}

export function normalizeSyncAccountTag(raw: string): string {
  const clean = raw.trim().toLowerCase()
  return /^[0-9a-f]{24}$/.test(clean) ? clean : ''
}

function lanOrigin(rawUrl: string): string | null {
  const trimmed = rawUrl.trim()
  const lower = trimmed.toLowerCase()
  if (!lower.startsWith('ws://')) return null
  const rest = lower.slice(5)
  const slash = rest.indexOf('/')
  const path = slash < 0 ? '' : rest.slice(slash)
  if (path !== '' && path !== '/' && path !== '/sync') return null
  const authority = slash < 0 ? rest : rest.slice(0, slash)
  const colon = authority.lastIndexOf(':')
  const hasPort = colon > authority.indexOf(']')
  const host = hasPort ? authority.slice(0, colon) : authority
  const port = hasPort ? authority.slice(colon + 1) : '80'
  if (!/^\d{1,5}$/.test(port) || Number(port) < 1 || Number(port) > 65535) return null
  if (host.trim() !== host || !isPrivateLanHost(host)) return null
  return 'ws://' + host + ':' + Number(port)
}

export function isPrivateLanHost(hostname: string): boolean {
  const clean = hostname.trim().toLowerCase()
  if (!clean) return false
  if (clean === 'localhost' || clean === '::1' || clean === '[::1]') return true
  const parts = clean.split('.')
  if (parts.length !== 4) return false
  const nums: number[] = []
  for (let i = 0; i < 4; i++) {
    if (!/^(0|[1-9]\d{0,2})$/.test(parts[i])) return false
    const n = Number(parts[i])
    if (n < 0 || n > 255) return false
    nums.push(n)
  }
  if (nums[0] === 10 || nums[0] === 127) return true
  if (nums[0] === 192 && nums[1] === 168) return true
  if (nums[0] === 172 && nums[1] >= 16 && nums[1] <= 31) return true
  return false
}

export function isAllowedSyncRedirectUrl(
  rawUrl: string,
  expectedPeerHostUrl: string = ''
): boolean {
  const origin = lanOrigin(rawUrl)
  if (!origin) return false
  return !expectedPeerHostUrl.trim() || lanOrigin(expectedPeerHostUrl) === origin
}

export function parseSyncTargetUrl(rawInput: string, fallbackToken: string): SyncParsedTarget | null {
  const trimmed = rawInput.trim()
  if (!trimmed) return null
  let token = normalizeSyncCode(fallbackToken)
  let target = trimmed

  if (trimmed.toLowerCase().startsWith('youtiaosync://')) {
    const qIdx = trimmed.indexOf('?')
    if (qIdx < 0) return null
    const query = trimmed.slice(qIdx + 1)
    const parts = query.split('&')
    let foundUrl = ''
    for (let i = 0; i < parts.length; i++) {
      const kv = parts[i].split('=')
      if (kv.length < 2) continue
      const k = decodeURIComponent(kv[0])
      const v = decodeURIComponent(kv.slice(1).join('='))
      if (k === 'url') foundUrl = v.trim()
      else if (k === 'token' && v.trim()) token = normalizeSyncCode(v)
    }
    if (!foundUrl) return null
    target = foundUrl
  }

  if (target.startsWith('http://')) {
    target = 'ws://' + target.slice(7)
  } else if (!target.startsWith('ws://')) {
    if (target.includes('://')) return null
    const slashIdx = target.indexOf('/')
    const hostPart = slashIdx >= 0 ? target.slice(0, slashIdx) : target
    const pathPart = slashIdx >= 0 ? target.slice(slashIdx) : '/sync'
    const hasPort = hostPart.indexOf(':') >= 0
    target = `ws://${hostPart}${hasPort ? '' : ':' + SYNC_DEFAULT_PORT}${pathPart}`
  }

  const qPos = target.indexOf('?')
  if (qPos >= 0) {
    const base = target.slice(0, qPos)
    const pairs = target.slice(qPos + 1).split('&')
    for (let i = 0; i < pairs.length; i++) {
      const kv = pairs[i].split('=')
      const k = kv[0]
      const v = kv.length > 1 ? decodeURIComponent(kv.slice(1).join('=')) : ''
      if ((k === 'token' || k === 'room') && v && !token) {
        token = normalizeSyncCode(v)
      }
    }
    target = base
  }
  const origin = lanOrigin(target)
  if (!origin) return null
  return { wsUrl: origin + '/sync', token: token }
}

export function buildSyncWsUrl(baseUrl: string, token: string): string {
  const clean = normalizeSyncCode(token)
  return clean ? baseUrl + '?token=' + encodeURIComponent(clean) : baseUrl
}

export function estimateSyncPositionMs(state: SyncRoomStateDto, nowMs: number, clockOffsetMs: number): number {
  let pos = state.positionMs
  if (state.playing && state.positionAtMs > 0) {
    const hostNow = nowMs + clockOffsetMs
    const elapsed = Math.max(0, hostNow - state.positionAtMs)
    pos += elapsed
  }
  const dur = state.track ? state.track.durationMs : 0
  if (dur > 0) return Math.max(0, Math.min(dur, Math.round(pos)))
  return Math.max(0, Math.round(pos))
}

export function syncTrackToSong(track: SyncTrackDto): Song {
  const names = track.artists ? track.artists.split('/').map((s: string) => s.trim()).filter((s: string) => s.length > 0) : []
  const ar: Artist[] = []
  for (let i = 0; i < names.length; i++) {
    ar.push({ id: 0, name: names[i] })
  }
  const numId = Number(track.id)
  return {
    id: Number.isFinite(numId) ? numId : 0,
    name: track.title,
    ar: ar,
    al: { name: track.album, picUrl: track.cover },
    dt: track.durationMs,
    explicit: track.explicit === true
  }
}

export function songToSyncTrack(song: Song): SyncTrackDto {
  const names: string[] = []
  for (let i = 0; i < song.ar.length; i++) {
    if (song.ar[i].name) names.push(song.ar[i].name)
  }
  return {
    id: String(song.id),
    title: song.name,
    artists: names.join(' / '),
    album: song.al.name,
    cover: song.al.picUrl,
    durationMs: song.dt,
    explicit: song.explicit === true
  }
}

function strVal(obj: Record<string, Object>, key: string): string {
  const v = obj[key]
  return typeof v === 'string' ? v : ''
}

function numVal(obj: Record<string, Object>, key: string): number {
  const v = obj[key]
  return typeof v === 'number' && Number.isFinite(v) ? v : 0
}

function boolVal(obj: Record<string, Object>, key: string): boolean {
  return obj[key] === true
}

function parseTrackObj(raw: Object | undefined): SyncTrackDto | null {
  if (!raw || typeof raw !== 'object') return null
  const o = raw as Record<string, Object>
  const id = strVal(o, 'id')
  const title = strVal(o, 'title')
  if (!id && !title) return null
  return {
    id: id,
    title: title,
    artists: strVal(o, 'artists'),
    album: strVal(o, 'album'),
    cover: strVal(o, 'cover'),
    durationMs: numVal(o, 'durationMs'),
    explicit: boolVal(o, 'explicit')
  }
}

function parseStateObj(raw: Object | undefined): SyncRoomStateDto | null {
  if (!raw || typeof raw !== 'object') return null
  const o = raw as Record<string, Object>
  const queueRaw = o['queue']
  const queue: SyncTrackDto[] = []
  if (Array.isArray(queueRaw)) {
    for (let i = 0; i < queueRaw.length; i++) {
      const t = parseTrackObj(queueRaw[i] as Object)
      if (t !== null) queue.push(t)
    }
  }
  const modeStr = strVal(o, 'playMode')
  const playMode: PlayMode =
    modeStr === 'sequential' || modeStr === 'repeat' || modeStr === 'shuffle' ? modeStr : 'loop'
  const qStr = strVal(o, 'quality')
  const quality: AudioQuality | undefined =
    qStr === 'standard' || qStr === 'exhigh' || qStr === 'lossless' || qStr === 'hires' ? qStr : undefined
  const likedVal: boolean | undefined = typeof o['liked'] === 'boolean' ? (o['liked'] as boolean) : undefined
  let likeSync: SyncLikeEventDto | undefined = undefined
  const rawLs = o['likeSync']
  if (rawLs && typeof rawLs === 'object') {
    const lsObj = rawLs as Record<string, Object>
    const lsTrackId = strVal(lsObj, 'trackId')
    const lsSeq = numVal(lsObj, 'seq')
    if (lsTrackId.length > 0 && lsSeq > 0 && typeof lsObj['liked'] === 'boolean') {
      likeSync = {
        trackId: lsTrackId,
        liked: lsObj['liked'] as boolean,
        seq: lsSeq
      }
    }
  }
  return {
    revision: numVal(o, 'revision'),
    hostId: strVal(o, 'hostId'),
    hostName: strVal(o, 'hostName'),
    playing: boolVal(o, 'playing'),
    track: parseTrackObj(o['track']),
    queue: queue,
    currentIndex: numVal(o, 'currentIndex'),
    positionMs: numVal(o, 'positionMs'),
    positionAtMs: numVal(o, 'positionAtMs'),
    playMode: playMode,
    heartbeat: boolVal(o, 'heartbeat'),
    fmActive: boolVal(o, 'fmActive'),
    fmChannelId: strVal(o, 'fmChannelId') || undefined,
    quality: quality,
    liked: likedVal,
    likeSync: likeSync,
    volume: numVal(o, 'volume')
  }
}

function parsePeersArr(raw: Object | undefined): SyncPeerDto[] {
  const out: SyncPeerDto[] = []
  if (!Array.isArray(raw)) return out
  for (let i = 0; i < raw.length; i++) {
    const item = raw[i] as Record<string, Object>
    if (!item || typeof item !== 'object') continue
    out.push({
      id: strVal(item, 'id'),
      name: strVal(item, 'name') || '设备',
      platform: strVal(item, 'platform') || 'harmony',
      listenTogether: boolVal(item, 'listenTogether'),
      rttMs: numVal(item, 'rttMs'),
      hostUrl: strVal(item, 'hostUrl'),
      quickToken: normalizeSyncCode(strVal(item, 'quickToken'))
    })
  }
  return out
}

export class HarmonySyncClient {
  private readonly clientId: string = 'hm-' + String(Date.now()).slice(-6)
  private ws: webSocket.WebSocket | null = null
  private udp: socket.UDPSocket | null = null
  private pruneTimer: number = -1
  private pingTimer: number = -1
  private reconnectTimer: number = -1
  private reconnectAttempt: number = 0
  private discovered: Map<string, SyncDiscoveredHostDto> = new Map()
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8')
  private callbacks: SyncClientCallbacks | null = null
  private activeUrl: string = ''
  private activeToken: string = ''
  private activeClientName: string = '鸿蒙手机'
  private listenTogether: boolean = false
  private intentionalClose: boolean = false
  private hasClockSample: boolean = false
  private clockOffsetMs: number = 0
  private rttMs: number = 0
  private connected: boolean = false
  private lastPongAtMs: number = 0
  private pendingInitCmd: SyncInitialCmd | null = null

  private selfHostId: string = ''
  private selfHostUrl: string = ''
  private selfQuickToken: string = ''
  private probeBroadcasts: string[] = ['255.255.255.255']
  private onProbeReceived: (() => void) | null = null

  setSelfHostId(hostId: string, onProbe: (() => void) | null): void {
    this.selfHostId = hostId
    this.onProbeReceived = onProbe
  }

  setSelfAdvertise(hostUrl: string, quickToken: string, broadcasts: string[]): void {
    this.selfHostUrl = hostUrl
    this.selfQuickToken = quickToken
    this.probeBroadcasts = broadcasts.length > 0 ? broadcasts : ['255.255.255.255']
  }

  sendDiscoveryProbe(): void {
    if (!this.udp) return
    const payload = JSON.stringify({
      magic: SYNC_MAGIC,
      kind: 'probe',
      senderId: this.clientId
    })
    for (let i = 0; i < this.probeBroadcasts.length; i++) {
      this.udp.send({
        data: payload,
        address: { address: this.probeBroadcasts[i], port: SYNC_DISCOVERY_PORT, family: 1 }
      }).catch(() => {})
    }
  }

  startDiscovery(onChange: (hosts: SyncDiscoveredHostDto[]) => void): void {
    if (this.udp) {
      this.sendDiscoveryProbe()
      onChange(this.sortedDiscovered())
      return
    }
    try {
      const sock = socket.constructUDPSocketInstance()
      this.udp = sock
      sock.on('message', (info: socket.SocketMessageInfo) => {
        try {
          if (!isPrivateLanHost(info.remoteInfo.address)) return
          const text = this.decoder.decodeToString(new Uint8Array(info.message))
          const parsed = JSON.parse(text) as Record<string, Object>
          if (strVal(parsed, 'magic') !== SYNC_MAGIC) return
          if (strVal(parsed, 'kind') === 'probe') {
            if (strVal(parsed, 'senderId') !== this.clientId && this.onProbeReceived) {
              this.onProbeReceived()
            }
            return
          }
          const hostId = strVal(parsed, 'hostId')
          if (!hostId || (this.selfHostId.length > 0 && hostId === this.selfHostId)) return
          const ip = strVal(parsed, 'ip') || info.remoteInfo.address
          const port = numVal(parsed, 'port') || SYNC_DEFAULT_PORT
          if (!isPrivateLanHost(ip) || !Number.isInteger(port) || port < 1 || port > 65535) return
          const hostName = strVal(parsed, 'hostName') || ip
          const platform = strVal(parsed, 'platform') || 'desktop'
          const quickToken = normalizeSyncCode(strVal(parsed, 'quickToken'))
          const accountTag = normalizeSyncAccountTag(strVal(parsed, 'accountTag'))
          const host: SyncDiscoveredHostDto = {
            hostId: hostId,
            hostName: hostName,
            platform: platform,
            address: ip,
            port: port,
            wsUrl: `ws://${ip}:${port}/sync`,
            quickToken: quickToken,
            accountTag: accountTag,
            trackTitle: strVal(parsed, 'trackTitle'),
            playing: boolVal(parsed, 'playing'),
            lastSeenMs: Date.now()
          }
          this.discovered.set(hostId, host)
          onChange(this.sortedDiscovered())
        } catch {}
      })
      sock.bind({ address: '0.0.0.0', port: SYNC_DISCOVERY_PORT, family: 1 }).then(() => {
        sock.setExtraOptions({ broadcast: true, receiveBufferSize: 16384 }).then(() => {
          this.sendDiscoveryProbe()
        }).catch(() => {
          this.sendDiscoveryProbe()
        })
      }).catch(() => {})
      this.pruneTimer = setInterval(() => {
        const now = Date.now()
        let changed = false
        this.discovered.forEach((h: SyncDiscoveredHostDto, k: string) => {
          if (now - h.lastSeenMs > 9000) {
            this.discovered.delete(k)
            changed = true
          }
        })
        if (changed) onChange(this.sortedDiscovered())
      }, 3000)
    } catch {}
  }

  private sortedDiscovered(): SyncDiscoveredHostDto[] {
    const arr: SyncDiscoveredHostDto[] = []
    this.discovered.forEach((h: SyncDiscoveredHostDto) => { arr.push(h) })
    arr.sort((a: SyncDiscoveredHostDto, b: SyncDiscoveredHostDto) => b.lastSeenMs - a.lastSeenMs)
    return arr
  }

  stopDiscovery(): void {
    if (this.pruneTimer >= 0) {
      clearInterval(this.pruneTimer)
      this.pruneTimer = -1
    }
    if (this.udp) {
      try { this.udp.close().catch(() => {}) } catch {}
      this.udp = null
    }
  }

  connect(
    rawTarget: string,
    token: string,
    clientName: string,
    listenTogether: boolean,
    callbacks: SyncClientCallbacks,
    initialCmd?: SyncInitialCmd
  ): boolean {
    const parsed = parseSyncTargetUrl(rawTarget, token)
    if (!parsed) return false
    this.disconnect()
    this.activeUrl = parsed.wsUrl
    this.activeToken = parsed.token
    this.activeClientName = clientName || '鸿蒙手机'
    this.listenTogether = listenTogether
    this.callbacks = callbacks
    this.pendingInitCmd = initialCmd ?? null
    this.intentionalClose = false
    this.reconnectAttempt = 0
    this.hasClockSample = false
    this.clockOffsetMs = 0
    this.rttMs = 0
    this.openSocket()
    return true
  }

  private openSocket(): void {
    if (this.intentionalClose || !this.activeUrl) return
    const url = buildSyncWsUrl(this.activeUrl, this.activeToken)
    const ws = webSocket.createWebSocket()
    this.ws = ws

    ws.on('open', (_err, _val) => {
      if (this.ws !== ws) return
      this.connected = true
      this.lastPongAtMs = Date.now()
      this.reconnectAttempt = 0
      this.sendRaw(JSON.stringify({
        type: 'hello',
        clientId: this.clientId,
        name: this.activeClientName,
        platform: 'harmony',
        listenTogether: this.listenTogether,
        hostUrl: this.selfHostUrl,
        quickToken: this.selfQuickToken
      }))
      this.sendRaw(JSON.stringify({ type: 'ping', clientSentMs: Date.now() }))
      if (this.pendingInitCmd) {
        const initCmd = this.pendingInitCmd
        this.pendingInitCmd = null
        this.sendCommand(initCmd.action, initCmd.extra)
      }
      if (this.pingTimer >= 0) clearInterval(this.pingTimer)
      this.pingTimer = setInterval(() => {
        if (this.ws === ws && this.connected) {
          if (this.lastPongAtMs > 0 && Date.now() - this.lastPongAtMs > 12000) {
            this.ws = null
            this.connected = false
            if (this.pingTimer >= 0) { clearInterval(this.pingTimer); this.pingTimer = -1 }
            try { ws.close().catch(() => {}) } catch {}
            this.scheduleReconnect('后台唤醒，正在恢复连接…')
            return
          }
          this.sendRaw(JSON.stringify({ type: 'ping', clientSentMs: Date.now() }))
        }
      }, 4000)
      if (this.callbacks) this.callbacks.onConnected('')
    })

    ws.on('message', (_err, data: string | ArrayBuffer) => {
      if (this.ws !== ws) return
      let text = ''
      if (typeof data === 'string') {
        text = data
      } else {
        text = this.decoder.decodeToString(new Uint8Array(data))
      }
      if (!text) return
      this.handleMessage(text)
    })

    ws.on('close', (_err, result) => {
      if (this.ws !== ws) return
      this.ws = null
      this.connected = false
      if (this.pingTimer >= 0) { clearInterval(this.pingTimer); this.pingTimer = -1 }
      if (this.intentionalClose) return
      const code = result ? result.code : 1006
      if (code === 1008 || code === 4001) {
        this.intentionalClose = true
        this.activeUrl = ''
        if (this.callbacks) this.callbacks.onDisconnected('配对码错误，请核对后重试', false)
        return
      }
      if (code === 1000) {
        this.intentionalClose = true
        this.activeUrl = ''
        if (this.callbacks) this.callbacks.onDisconnected('协同连接已断开，已自动切回本机并暂停播放', false)
        return
      }
      this.scheduleReconnect('连接中断，正在自动重连…')
    })

    ws.on('error', () => {
      if (this.ws !== ws) return
      this.ws = null
      this.connected = false
      if (this.pingTimer >= 0) { clearInterval(this.pingTimer); this.pingTimer = -1 }
      if (this.intentionalClose) return
      this.scheduleReconnect('无法连接到主机（检查 Wi-Fi 或配对码）')
    })

    ws.connect(url).catch(() => {
      if (this.ws === ws && !this.intentionalClose) {
        this.ws = null
        this.connected = false
        this.scheduleReconnect('无法连接到主机，正在重试…')
      }
    })
  }

  private scheduleReconnect(reason: string): void {
    if (this.intentionalClose || !this.activeUrl) return
    this.reconnectAttempt++
    if (this.reconnectAttempt > 2) {
      this.intentionalClose = true
      this.activeUrl = ''
      if (this.callbacks) {
        this.callbacks.onDisconnected('协同连接已断开，已自动切回本机并暂停播放', false)
      }
      return
    }
    if (this.callbacks) this.callbacks.onDisconnected(reason, true)
    const delay = 800 * this.reconnectAttempt
    if (this.reconnectTimer >= 0) clearTimeout(this.reconnectTimer)
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = -1
      if (!this.intentionalClose) this.openSocket()
    }, delay)
  }

  ensureConnected(): void {
    if (this.intentionalClose || !this.activeUrl) return
    if (this.reconnectTimer >= 0) {
      clearTimeout(this.reconnectTimer)
      this.reconnectTimer = -1
    }
    this.reconnectAttempt = 0
    if (this.ws && this.connected) {
      const sentAt = Date.now()
      const stale = this.lastPongAtMs > 0 && sentAt - this.lastPongAtMs > 9000
      if (!stale) {
        this.sendRaw(JSON.stringify({ type: 'ping', clientSentMs: sentAt }))
        return
      }
      const old = this.ws
      this.ws = null
      this.connected = false
      if (this.pingTimer >= 0) { clearInterval(this.pingTimer); this.pingTimer = -1 }
      try { old.close().catch(() => {}) } catch {}
    }
    this.openSocket()
  }

  private handleMessage(raw: string): void {
    let msg: Record<string, Object>
    try {
      msg = JSON.parse(raw) as Record<string, Object>
    } catch (err) {
      diagnostics.record('sync', 'client message JSON parse failed', err)
      return
    }
    const type = strVal(msg, 'type')
    this.lastPongAtMs = Date.now()
    if (type === 'welcome') {
      const hostName = strVal(msg, 'hostName')
      const serverNow = numVal(msg, 'serverNowMs')
      if (!this.hasClockSample && serverNow > 0) {
        this.clockOffsetMs = Math.round(serverNow - Date.now())
      }
      if (this.callbacks && hostName) this.callbacks.onConnected(hostName)
      const peers = parsePeersArr(msg['peers'])
      if (this.callbacks) this.callbacks.onPeers(peers)
      const state = parseStateObj(msg['state'])
      if (state && this.callbacks) this.callbacks.onState(state, this.clockOffsetMs)
    } else if (type === 'state') {
      const state = parseStateObj(msg['state'])
      if (state && this.callbacks) this.callbacks.onState(state, this.clockOffsetMs)
    } else if (type === 'peers') {
      const peers = parsePeersArr(msg['peers'])
      if (this.callbacks) this.callbacks.onPeers(peers)
    } else if (type === 'redirect') {
      const nextUrl = strVal(msg, 'hostUrl')
      const nextToken = normalizeSyncCode(strVal(msg, 'quickToken'))
      const nextName = strVal(msg, 'hostName')
      if (nextUrl.length > 0 && !isAllowedSyncRedirectUrl(nextUrl)) {
        diagnostics.record('sync', 'ignored untrusted redirect URL')
      } else if (nextUrl.length > 0 && this.callbacks && this.callbacks.onRedirect) {
        this.callbacks.onRedirect(nextUrl, nextToken, nextName)
      }
    } else if (type === 'pong') {
      const sent = numVal(msg, 'clientSentMs')
      const serverNow = numVal(msg, 'serverNowMs')
      if (sent > 0 && serverNow > 0) {
        const recv = Date.now()
        const rtt = Math.max(0, recv - sent)
        const sampleOffset = serverNow + rtt / 2 - recv
        if (!this.hasClockSample) {
          this.clockOffsetMs = Math.round(sampleOffset)
          this.rttMs = Math.round(rtt)
          this.hasClockSample = true
        } else {
          this.clockOffsetMs = Math.round(this.clockOffsetMs * 0.7 + sampleOffset * 0.3)
          this.rttMs = Math.round(this.rttMs * 0.7 + rtt * 0.3)
        }
        if (this.callbacks) this.callbacks.onMetrics(this.clockOffsetMs, this.rttMs)
      }
    }
  }

  private sendRaw(text: string): boolean {
    if (!this.ws || !this.connected) return false
    try {
      this.ws.send(text).catch(() => {})
      return true
    } catch {
      return false
    }
  }

  sendCommand(action: string, extra?: SyncCmdExtra): boolean {
    const payload: Record<string, Object> = { 'type': 'cmd', 'action': action }
    if (extra) {
      if (extra.positionMs !== undefined) payload['positionMs'] = extra.positionMs
      if (extra.index !== undefined) payload['index'] = extra.index
      if (extra.mode !== undefined) payload['mode'] = extra.mode
      if (extra.heartbeat !== undefined) payload['heartbeat'] = extra.heartbeat
      if (extra.fmActive !== undefined) payload['fmActive'] = extra.fmActive
      if (extra.fmChannelId !== undefined) payload['fmChannelId'] = extra.fmChannelId
      if (extra.quality !== undefined) payload['quality'] = extra.quality
      if (extra.volume !== undefined) payload['volume'] = extra.volume
      if (extra.trackId !== undefined) payload['trackId'] = extra.trackId
      if (extra.liked !== undefined) payload['liked'] = extra.liked
      if (extra.syncedToCloud !== undefined) payload['syncedToCloud'] = extra.syncedToCloud
      if (extra.hostUrl !== undefined) payload['hostUrl'] = extra.hostUrl
      if (extra.quickToken !== undefined) payload['quickToken'] = extra.quickToken
      if (extra.hostName !== undefined) payload['hostName'] = extra.hostName
      if (extra.track !== undefined) payload['track'] = extra.track
      if (extra.tracks !== undefined) payload['tracks'] = extra.tracks
    }
    return this.sendRaw(JSON.stringify(payload))
  }

  setListenTogether(enabled: boolean): void {
    this.listenTogether = enabled
    this.sendRaw(JSON.stringify({ type: 'listenMode', listenTogether: enabled }))
  }

  getClockOffsetMs(): number {
    return this.clockOffsetMs
  }

  disconnect(): void {
    this.intentionalClose = true
    this.connected = false
    this.pendingInitCmd = null
    if (this.pingTimer >= 0) { clearInterval(this.pingTimer); this.pingTimer = -1 }
    if (this.reconnectTimer >= 0) { clearTimeout(this.reconnectTimer); this.reconnectTimer = -1 }
    if (this.ws) {
      const old = this.ws
      this.ws = null
      try { old.close().catch(() => {}) } catch {}
    }
  }
}
