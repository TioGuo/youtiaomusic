import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { connection, http, socket } from '@kit.NetworkKit'
import { util } from '@kit.ArkTS'
import { AudioQuality } from './Catalog'
import { diagnostics } from './Diagnostics'
import { PlayMode } from './UiModels'
import {
  isAllowedSyncRedirectUrl,
  normalizeSyncAccountTag,
  normalizeSyncCode,
  isPrivateLanHost,
  SYNC_DEFAULT_PORT,
  SYNC_DISCOVERY_PORT,
  SYNC_MAGIC,
  SyncDiscoveredHostDto,
  SyncPeerDto,
  SyncRoomStateDto,
  SyncTrackDto
} from './SyncClient'

const WS_GUID: string = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'
const MAX_FRAME_BYTES: number = 2 * 1024 * 1024

export interface SyncIncomingCommand {
  action: string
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
  listenTogether?: boolean
  track?: SyncTrackDto
  tracks?: SyncTrackDto[]
}

export interface SyncInviteResult {
  ok: boolean
  error: string
}

export interface SyncHostStartResult {
  hostName: string
  hostUrl: string
  roomCode: string
  shareLink: string
  port: number
  broadcasts: string[]
}

export interface SyncHostCallbacks {
  onPeersChange: (peers: SyncPeerDto[]) => void
  onCommand: (cmd: SyncIncomingCommand, peer: SyncPeerDto) => void
  onError: (message: string) => void
}

interface LanNetInfo {
  ip: string
  broadcasts: string[]
}

interface WsClientConn {
  id: string
  conn: socket.TCPSocketConnection
  remoteIp: string
  upgraded: boolean
  httpInvitePending: boolean
  httpBodyExpected: number
  closed: boolean
  buf: Uint8Array
  fragmentChunks: Uint8Array[]
  fragmentBytes: number
  fragmentOpcode: number
  peer: SyncPeerDto
}

export function generateSyncRoomCode(): string {
  try {
    const rand = cryptoFramework.createRandom()
    const blob = rand.generateRandomSync(4)
    if (blob.data && blob.data.length >= 4) {
      const val = (((blob.data[0] << 24) | (blob.data[1] << 16) | (blob.data[2] << 8) | blob.data[3]) >>> 0)
      return String(100000 + (val % 900000))
    }
  } catch (err) {
    diagnostics.record('sync', 'CSPRNG room code fallback', err)
  }
  return String(100000 + Math.floor(Math.random() * 900000))
}

export function formatSyncShareLink(wsUrl: string, token: string, hostName: string): string {
  const clean = normalizeSyncCode(token)
  let out = `youtiaosync://join?url=${encodeURIComponent(wsUrl)}`
  if (clean.length > 0) out += `&token=${encodeURIComponent(clean)}`
  if (hostName.length > 0) out += `&name=${encodeURIComponent(hostName)}`
  return out
}

function rotl32(val: number, shift: number): number {
  return ((val << shift) | (val >>> (32 - shift))) >>> 0
}

function sha1Bytes(input: Uint8Array): Uint8Array {
  const len = input.length
  const bitLenHi = Math.floor((len * 8) / 4294967296)
  const bitLenLo = (len * 8) >>> 0
  const paddedLen = (((len + 9) + 63) & ~63)
  const buf = new Uint8Array(paddedLen)
  buf.set(input, 0)
  buf[len] = 0x80
  const dv = new DataView(buf.buffer)
  dv.setUint32(paddedLen - 8, bitLenHi, false)
  dv.setUint32(paddedLen - 4, bitLenLo, false)

  let h0 = 0x67452301
  let h1 = 0xEFCDAB89
  let h2 = 0x98BADCFE
  let h3 = 0x10325476
  let h4 = 0xC3D2E1F0
  const w = new Uint32Array(80)

  for (let offset = 0; offset < paddedLen; offset += 64) {
    for (let i = 0; i < 16; i++) {
      w[i] = dv.getUint32(offset + i * 4, false)
    }
    for (let i = 16; i < 80; i++) {
      w[i] = rotl32(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)
    }
    let a = h0
    let b = h1
    let c = h2
    let d = h3
    let e = h4
    for (let i = 0; i < 80; i++) {
      let f = 0
      let k = 0
      if (i < 20) {
        f = ((b & c) | ((~b) & d)) >>> 0
        k = 0x5A827999
      } else if (i < 40) {
        f = (b ^ c ^ d) >>> 0
        k = 0x6ED9EBA1
      } else if (i < 60) {
        f = ((b & c) | (b & d) | (c & d)) >>> 0
        k = 0x8F1BBCDC
      } else {
        f = (b ^ c ^ d) >>> 0
        k = 0xCA62C1D6
      }
      const temp = (rotl32(a, 5) + f + e + k + w[i]) >>> 0
      e = d
      d = c
      c = rotl32(b, 30)
      b = a
      a = temp
    }
    h0 = (h0 + a) >>> 0
    h1 = (h1 + b) >>> 0
    h2 = (h2 + c) >>> 0
    h3 = (h3 + d) >>> 0
    h4 = (h4 + e) >>> 0
  }

  const out = new Uint8Array(20)
  const outView = new DataView(out.buffer)
  outView.setUint32(0, h0, false)
  outView.setUint32(4, h1, false)
  outView.setUint32(8, h2, false)
  outView.setUint32(12, h3, false)
  outView.setUint32(16, h4, false)
  return out
}

export function computeSyncAccountTag(accountId: string): string {
  const clean = accountId.trim()
  if (clean.length === 0) return ''
  const enc = new util.TextEncoder()
  const digest = sha1Bytes(enc.encodeInto(`youtiao-sync-account:${clean}`))
  const hex = '0123456789abcdef'
  let out = ''
  for (let i = 0; i < 12; i++) {
    out += hex.charAt((digest[i] >>> 4) & 0xf) + hex.charAt(digest[i] & 0xf)
  }
  return out
}

function normalizeRemoteIpv4(raw: string): string {
  const clean = raw.trim().toLowerCase()
  const stripped = clean.startsWith('::ffff:') ? clean.slice(7) : clean
  return stripped === '::1' ? '127.0.0.1' : stripped
}

function extractWsHost(rawUrl: string): string {
  const lower = rawUrl.trim().toLowerCase()
  if (!lower.startsWith('ws://')) return ''
  const rest = lower.slice(5)
  const slash = rest.indexOf('/')
  const authority = slash < 0 ? rest : rest.slice(0, slash)
  const colon = authority.lastIndexOf(':')
  return colon > 0 ? authority.slice(0, colon) : authority
}

export async function inviteLanDevice(
  target: SyncDiscoveredHostDto,
  accountTag: string,
  hostUrl: string,
  roomCode: string,
  hostName: string,
  listenTogether: boolean
): Promise<SyncInviteResult> {
  const cleanTag = normalizeSyncAccountTag(accountTag)
  if (cleanTag.length === 0) {
    return { ok: false, error: '请先登录网易云账号再使用同账号拉入协同' }
  }
  if (!isPrivateLanHost(target.address) || target.port <= 0 || target.port > 65535) {
    return { ok: false, error: '目标设备局域网地址无效' }
  }
  const req = http.createHttp()
  try {
    const endpoint = `http://${target.address}:${target.port}/invite`
    const payload = JSON.stringify({
      accountTag: cleanTag,
      hostUrl: hostUrl,
      roomCode: normalizeSyncCode(roomCode),
      hostName: hostName.slice(0, 32),
      listenTogether: listenTogether
    })
    const res = await req.request(endpoint, {
      method: http.RequestMethod.POST,
      header: { 'Content-Type': 'application/json' },
      extraData: payload,
      connectTimeout: 4000,
      readTimeout: 4000,
      expectDataType: http.HttpDataType.STRING
    })
    const rawBody = typeof res.result === 'string' ? res.result : ''
    let parsedOk = res.responseCode >= 200 && res.responseCode < 300
    let parsedErr = ''
    if (rawBody.length > 0) {
      try {
        const obj = JSON.parse(rawBody) as Record<string, Object>
        if (typeof obj['ok'] === 'boolean') parsedOk = parsedOk && (obj['ok'] as boolean)
        parsedErr = strField(obj, 'error')
      } catch {}
    }
    if (parsedOk) return { ok: true, error: '' }
    return { ok: false, error: parsedErr || `对方拒绝了协同邀请（HTTP ${res.responseCode}）` }
  } catch (err) {
    diagnostics.record('sync', 'LAN invite request failed', err)
    return { ok: false, error: '无法连接目标设备，请确认电脑端已更新到最新版且在同一 Wi-Fi' }
  } finally {
    try { req.destroy() } catch {}
  }
}

function concatBytes(a: Uint8Array, b: Uint8Array): Uint8Array {
  if (a.length === 0) return b
  if (b.length === 0) return a
  const out = new Uint8Array(a.length + b.length)
  out.set(a, 0)
  out.set(b, a.length)
  return out
}

function encodeWsFrame(opcode: number, payload: Uint8Array): Uint8Array {
  const len = payload.length
  let headerLen = 2
  if (len >= 126 && len < 65536) headerLen = 4
  else if (len >= 65536) headerLen = 10
  const out = new Uint8Array(headerLen + len)
  out[0] = 0x80 | (opcode & 0x0f)
  if (len < 126) {
    out[1] = len
  } else if (len < 65536) {
    out[1] = 126
    out[2] = (len >>> 8) & 0xff
    out[3] = len & 0xff
  } else {
    out[1] = 127
    const dv = new DataView(out.buffer)
    dv.setUint32(2, Math.floor(len / 4294967296), false)
    dv.setUint32(6, len >>> 0, false)
  }
  out.set(payload, headerLen)
  return out
}

function findHeaderEnd(buf: Uint8Array): number {
  for (let i = 0; i + 3 < buf.length; i++) {
    if (buf[i] === 13 && buf[i + 1] === 10 && buf[i + 2] === 13 && buf[i + 3] === 10) {
      return i
    }
  }
  return -1
}

function calcBroadcast(ip: string, prefixLen: number): string {
  const parts = ip.split('.').map((p: string) => Number(p))
  if (parts.length !== 4) return '255.255.255.255'
  const ipNum = (((parts[0] << 24) | (parts[1] << 16) | (parts[2] << 8) | parts[3]) >>> 0)
  const bits = Math.max(0, Math.min(32, prefixLen || 24))
  const mask = bits === 0 ? 0 : ((0xffffffff << (32 - bits)) >>> 0)
  const bcast = (ipNum | (~mask >>> 0)) >>> 0
  return `${(bcast >>> 24) & 255}.${(bcast >>> 16) & 255}.${(bcast >>> 8) & 255}.${bcast & 255}`
}

function detectLanNetwork(): LanNetInfo {
  let bestIp = ''
  let bestScore = -100
  const bcasts: string[] = ['255.255.255.255']
  try {
    const nets = connection.getAllNetsSync()
    for (let i = 0; i < nets.length; i++) {
      try {
        const props = connection.getConnectionPropertiesSync(nets[i])
        const addrs = props.linkAddresses || []
        for (let j = 0; j < addrs.length; j++) {
          const item = addrs[j]
          const ip = item.address ? item.address.address : ''
          if (!isPrivateLanHost(ip) || ip.startsWith('127.')) continue
          let score = 0
          if (ip.startsWith('192.168.')) score = 30
          else if (ip.startsWith('10.')) score = 20
          else if (ip.startsWith('172.')) score = 15
          else score = 5
          if (score > bestScore) {
            bestScore = score
            bestIp = ip
          }
          const b = calcBroadcast(ip, item.prefixLength)
          if (bcasts.indexOf(b) < 0) bcasts.push(b)
        }
      } catch (err) {
        diagnostics.record('sync', 'read network properties failed', err)
      }
    }
  } catch (err) {
    diagnostics.record('sync', 'list networks failed', err)
  }
  return { ip: bestIp || '127.0.0.1', broadcasts: bcasts }
}

function strField(obj: Record<string, Object>, key: string): string {
  const v = obj[key]
  return typeof v === 'string' ? v : ''
}

function numField(obj: Record<string, Object>, key: string): number {
  const v = obj[key]
  return typeof v === 'number' && Number.isFinite(v) ? v : 0
}

function parseTrackItem(raw: Object | undefined): SyncTrackDto | null {
  if (!raw || typeof raw !== 'object') return null
  const o = raw as Record<string, Object>
  const id = strField(o, 'id')
  const title = strField(o, 'title')
  if (!id && !title) return null
  return {
    id: id,
    title: title,
    artists: strField(o, 'artists'),
    album: strField(o, 'album'),
    cover: strField(o, 'cover'),
    durationMs: numField(o, 'durationMs')
  }
}

export class HarmonySyncHost {
  private readonly hostId: string = 'hmhost-' + String(Date.now()).slice(-6)
  private readonly encoder: util.TextEncoder = new util.TextEncoder()
  private readonly decoder: util.TextDecoder = util.TextDecoder.create('utf-8')
  private readonly b64: util.Base64Helper = new util.Base64Helper()
  private server: socket.TCPSocketServer | null = null
  private beacon: socket.UDPSocket | null = null
  private beaconTimer: number = -1
  private sendBeaconFn: (() => void) | null = null
  private clients: Map<string, WsClientConn> = new Map()
  private callbacks: SyncHostCallbacks | null = null
  private running: boolean = false
  private hostName: string = '鸿蒙手机'
  private roomCode: string = ''
  private allowLanQuickJoin: boolean = false
  private accountTag: string = ''
  private hostUrl: string = ''
  private latestState: SyncRoomStateDto | null = null

  getHostId(): string {
    return this.hostId
  }

  setAccountTag(tag: string): void {
    this.accountTag = normalizeSyncAccountTag(tag)
  }

  sendBeaconNow(): void {
    if (this.sendBeaconFn) this.sendBeaconFn()
  }

  redirectOtherPeers(nextUrl: string, nextToken: string, nextName: string): void {
    if (!this.running || !nextUrl) return
    const redir = JSON.stringify({
      type: 'redirect',
      hostUrl: nextUrl,
      quickToken: nextToken,
      hostName: nextName
    })
    this.clients.forEach((c: WsClientConn) => {
      if ((c.peer.hostUrl ?? '') !== nextUrl) {
        this.sendWsText(c, redir)
      }
    })
  }

  async start(
    hostName: string,
    roomCodeInput: string,
    allowLanQuickJoin: boolean,
    callbacks: SyncHostCallbacks
  ): Promise<SyncHostStartResult> {
    this.stop()
    this.callbacks = callbacks
    this.hostName = (hostName || '鸿蒙手机').slice(0, 32)
    this.roomCode = normalizeSyncCode(roomCodeInput) || generateSyncRoomCode()
    this.allowLanQuickJoin = allowLanQuickJoin

    const srv = socket.constructTCPSocketServerInstance()
    this.server = srv
    let boundPort = SYNC_DEFAULT_PORT
    try {
      await srv.listen({ address: '0.0.0.0', port: SYNC_DEFAULT_PORT, family: 1 })
    } catch {
      await srv.listen({ address: '0.0.0.0', port: 0, family: 1 })
      try {
        const localAddr = await srv.getLocalAddress()
        const p = localAddr?.port
        if (p !== undefined && p > 0) boundPort = p
      } catch (err) {
        diagnostics.record('sync', 'read bound server port failed', err)
      }
    }

    this.running = true
    srv.on('connect', (conn: socket.TCPSocketConnection) => {
      this.handleIncomingTcp(conn)
    })

    const lan = detectLanNetwork()
    const hostUrl = `ws://${lan.ip}:${boundPort}/sync`
    this.hostUrl = hostUrl
    const shareLink = formatSyncShareLink(hostUrl, this.roomCode, this.hostName)

    this.startBeacon(lan.ip, boundPort, lan.broadcasts)

    return {
      hostName: this.hostName,
      hostUrl: hostUrl,
      roomCode: this.roomCode,
      shareLink: shareLink,
      port: boundPort,
      broadcasts: lan.broadcasts
    }
  }

  private handleIncomingTcp(conn: socket.TCPSocketConnection): void {
    const id = 'c-' + String(conn.clientId) + '-' + String(Date.now()).slice(-4)
    const client: WsClientConn = {
      id: id,
      conn: conn,
      remoteIp: '',
      upgraded: false,
      httpInvitePending: false,
      httpBodyExpected: 0,
      closed: false,
      buf: new Uint8Array(0),
      fragmentChunks: [],
      fragmentBytes: 0,
      fragmentOpcode: 0,
      peer: {
        id: id,
        name: '新设备',
        platform: 'desktop',
        listenTogether: false,
        rttMs: 0
      }
    }

    conn.on('message', (info: socket.SocketMessageInfo) => {
      if (client.closed) return
      const remoteIp = info.remoteInfo ? normalizeRemoteIpv4(info.remoteInfo.address) : ''
      if (!client.remoteIp && remoteIp.length > 0) client.remoteIp = remoteIp
      if (!client.upgraded && !isPrivateLanHost(remoteIp)) {
        this.closeRaw(client)
        return
      }
      const chunk = new Uint8Array(info.message)
      client.buf = concatBytes(client.buf, chunk)
      if (!client.upgraded) {
        if (client.httpInvitePending) {
          this.tryFinishInviteHttp(client)
        } else {
          this.tryHttpUpgrade(client)
        }
      }
      if (client.upgraded && !client.closed) {
        this.drainFrames(client)
      }
    })
    conn.on('close', () => { this.removeClient(client) })
    conn.on('error', () => { this.closeRaw(client) })
  }

  private removeClient(client: WsClientConn): void {
    client.closed = true
    if (this.clients.get(client.id) !== client) return
    this.clients.delete(client.id)
    if (this.running) {
      this.notifyPeers()
      this.broadcastPeers()
    }
  }

  private tryHttpUpgrade(client: WsClientConn): void {
    const endIdx = findHeaderEnd(client.buf)
    if (endIdx < 0) {
      if (client.buf.length > 16384) {
        this.closeRaw(client)
      }
      return
    }
    const headerBytes = client.buf.slice(0, endIdx)
    const rest = client.buf.slice(endIdx + 4)
    client.buf = rest

    const headerText = this.decoder.decodeToString(headerBytes)
    const lines = headerText.split('\r\n')
    const reqLine = lines.length > 0 ? lines[0] : ''
    const reqParts = reqLine.split(' ')
    const reqUrl = reqParts.length >= 2 ? reqParts[1] : '/'

    let wsKey = ''
    let contentLength = 0
    for (let i = 1; i < lines.length; i++) {
      const colon = lines[i].indexOf(':')
      if (colon <= 0) continue
      const k = lines[i].slice(0, colon).trim().toLowerCase()
      const v = lines[i].slice(colon + 1).trim()
      if (k === 'sec-websocket-key') {
        wsKey = v
      } else if (k === 'content-length') {
        const parsedLen = Number(v)
        if (Number.isFinite(parsedLen) && parsedLen > 0) contentLength = Math.floor(parsedLen)
      }
    }

    const reqMethod = reqParts.length >= 1 ? reqParts[0].toUpperCase() : 'GET'
    const reqPath = reqUrl.split('?')[0]
    if (!wsKey) {
      if (reqMethod === 'POST' && reqPath === '/invite') {
        if (contentLength > 8192) {
          this.sendHttpJson(client, 413, 'Payload Too Large', '{"ok":false,"error":"请求体过大"}')
          return
        }
        client.httpInvitePending = true
        client.httpBodyExpected = contentLength
        this.tryFinishInviteHttp(client)
        return
      }
      const body = JSON.stringify({ service: 'youtiaomusic-sync', hostName: this.hostName })
      this.sendHttpJson(client, 200, 'OK', body)
      return
    }

    let reqToken = ''
    const qPos = reqUrl.indexOf('?')
    if (qPos >= 0) {
      const pairs = reqUrl.slice(qPos + 1).split('&')
      for (let i = 0; i < pairs.length; i++) {
        const kv = pairs[i].split('=')
        if (kv.length < 2) continue
        const key = kv[0]
        if (key === 'token' || key === 'room') {
          try { reqToken = normalizeSyncCode(decodeURIComponent(kv.slice(1).join('='))) } catch {}
          break
        }
      }
    }

    if (this.roomCode.length > 0 && reqToken !== this.roomCode) {
      client.conn.send({ data: 'HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n' }).catch(() => {})
      this.closeRaw(client)
      return
    }

    const digest = sha1Bytes(this.encoder.encodeInto(wsKey + WS_GUID))
    const accept = this.b64.encodeToStringSync(digest)
    const handshake =
      'HTTP/1.1 101 Switching Protocols\r\n' +
      'Upgrade: websocket\r\n' +
      'Connection: Upgrade\r\n' +
      `Sec-WebSocket-Accept: ${accept}\r\n\r\n`

    client.upgraded = true
    this.clients.set(client.id, client)
    client.conn.send({ data: handshake }).then(() => {
      if (!client.closed) {
        this.sendWelcome(client)
        this.notifyPeers()
      }
    }).catch(() => {
      this.closeRaw(client)
    })
  }

  private sendHttpJson(client: WsClientConn, code: number, statusText: string, body: string): void {
    const bodyBytes = this.encoder.encodeInto(body)
    const header = `HTTP/1.1 ${code} ${statusText}\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: ${bodyBytes.length}\r\nConnection: close\r\n\r\n`
    const full = concatBytes(this.encoder.encodeInto(header), bodyBytes)
    const ab = full.buffer.slice(full.byteOffset, full.byteOffset + full.byteLength)
    client.conn.send({ data: ab }).finally(() => {
      this.closeRaw(client)
    })
  }

  private tryFinishInviteHttp(client: WsClientConn): void {
    if (client.buf.length > 8192) {
      this.sendHttpJson(client, 413, 'Payload Too Large', '{"ok":false,"error":"请求体过大"}')
      return
    }
    if (client.httpBodyExpected > 0 && client.buf.length < client.httpBodyExpected) {
      return
    }
    const bodyBytes = client.httpBodyExpected > 0 ? client.buf.slice(0, client.httpBodyExpected) : client.buf
    const bodyText = this.decoder.decodeToString(bodyBytes)
    let body: Record<string, Object>
    try {
      body = JSON.parse(bodyText) as Record<string, Object>
    } catch {
      this.sendHttpJson(client, 400, 'Bad Request', '{"ok":false,"error":"邀请数据格式无效"}')
      return
    }
    if (this.accountTag.length === 0) {
      this.sendHttpJson(client, 403, 'Forbidden', '{"ok":false,"error":"手机端尚未登录网易云账号，无法同账号免确认拉入"}')
      return
    }
    const incomingTag = normalizeSyncAccountTag(strField(body, 'accountTag'))
    if (incomingTag.length === 0 || incomingTag !== this.accountTag) {
      this.sendHttpJson(client, 403, 'Forbidden', '{"ok":false,"error":"对方登录的网易云账号与手机端不一致"}')
      return
    }
    const targetHostUrl = strField(body, 'hostUrl').trim()
    if (!isAllowedSyncRedirectUrl(targetHostUrl)) {
      this.sendHttpJson(client, 400, 'Bad Request', '{"ok":false,"error":"无效的局域网主机地址"}')
      return
    }
    const targetIp = normalizeRemoteIpv4(extractWsHost(targetHostUrl))
    if (targetIp.length === 0 || targetIp !== client.remoteIp) {
      this.sendHttpJson(client, 403, 'Forbidden', '{"ok":false,"error":"邀请地址与来源设备 IP 不一致"}')
      return
    }
    if (this.hostUrl.length > 0 && targetHostUrl === this.hostUrl) {
      this.sendHttpJson(client, 400, 'Bad Request', '{"ok":false,"error":"不能邀请本机连接自己"}')
      return
    }
    const roomCode = normalizeSyncCode(strField(body, 'roomCode'))
    const hostName = strField(body, 'hostName').trim().slice(0, 32)
    const listenTogether = body['listenTogether'] === true
    if (this.callbacks) {
      const cmd: SyncIncomingCommand = {
        action: 'followHost',
        hostUrl: targetHostUrl,
        quickToken: roomCode,
        hostName: hostName,
        listenTogether: listenTogether
      }
      const peer: SyncPeerDto = {
        id: 'invite-' + client.remoteIp,
        name: hostName || '同账号设备',
        platform: 'desktop',
        listenTogether: listenTogether,
        rttMs: 0,
        hostUrl: targetHostUrl,
        quickToken: roomCode
      }
      this.callbacks.onCommand(cmd, peer)
    }
    this.sendHttpJson(client, 200, 'OK', JSON.stringify({ ok: true, hostName: this.hostName }))
  }

  private drainFrames(client: WsClientConn): void {
    while (client.buf.length >= 2) {
      const b0 = client.buf[0]
      const b1 = client.buf[1]
      const fin = (b0 & 0x80) !== 0
      const opcode = b0 & 0x0f
      const masked = (b1 & 0x80) !== 0
      let payloadLen = b1 & 0x7f
      let offset = 2
      if (payloadLen === 126) {
        if (client.buf.length < 4) return
        payloadLen = ((client.buf[2] << 8) | client.buf[3]) >>> 0
        offset = 4
      } else if (payloadLen === 127) {
        if (client.buf.length < 10) return
        const hi = (((client.buf[2] << 24) | (client.buf[3] << 16) | (client.buf[4] << 8) | client.buf[5]) >>> 0)
        const lo = (((client.buf[6] << 24) | (client.buf[7] << 16) | (client.buf[8] << 8) | client.buf[9]) >>> 0)
        if (hi > 0 || lo > MAX_FRAME_BYTES) {
          this.closeClient(client, 1009)
          return
        }
        payloadLen = lo
        offset = 10
      }
      if (payloadLen > MAX_FRAME_BYTES) {
        this.closeClient(client, 1009)
        return
      }
      const maskLen = masked ? 4 : 0
      if (client.buf.length < offset + maskLen + payloadLen) return

      const payload = new Uint8Array(payloadLen)
      if (masked) {
        const m0 = client.buf[offset]
        const m1 = client.buf[offset + 1]
        const m2 = client.buf[offset + 2]
        const m3 = client.buf[offset + 3]
        const start = offset + 4
        for (let i = 0; i < payloadLen; i++) {
          const m = (i & 3) === 0 ? m0 : (i & 3) === 1 ? m1 : (i & 3) === 2 ? m2 : m3
          payload[i] = client.buf[start + i] ^ m
        }
      } else {
        payload.set(client.buf.slice(offset, offset + payloadLen), 0)
      }
      client.buf = client.buf.slice(offset + maskLen + payloadLen)

      if (opcode === 0x8) {
        this.closeClient(client, 1000)
        return
      }
      if (opcode === 0x9) {
        this.sendBytes(client, encodeWsFrame(0xA, payload))
        continue
      }
      if (opcode === 0xA) continue
      if (opcode === 0x1 || opcode === 0x2) {
        if (client.fragmentOpcode !== 0) {
          this.closeClient(client, 1002)
          return
        }
        if (fin) {
          if (opcode === 0x1) {
            const text = this.decoder.decodeToString(payload)
            this.handleClientMessage(client, text)
          }
        } else {
          client.fragmentOpcode = opcode
          client.fragmentChunks = [payload]
          client.fragmentBytes = payload.length
        }
        continue
      }
      if (opcode === 0x0) {
        if (client.fragmentOpcode === 0) {
          this.closeClient(client, 1002)
          return
        }
        client.fragmentBytes += payload.length
        if (client.fragmentBytes > MAX_FRAME_BYTES) {
          client.fragmentChunks = []
          client.fragmentBytes = 0
          client.fragmentOpcode = 0
          this.closeClient(client, 1009)
          return
        }
        client.fragmentChunks.push(payload)
        if (fin) {
          const full = new Uint8Array(client.fragmentBytes)
          let pos = 0
          for (let i = 0; i < client.fragmentChunks.length; i++) {
            full.set(client.fragmentChunks[i], pos)
            pos += client.fragmentChunks[i].length
          }
          const origOp = client.fragmentOpcode
          client.fragmentChunks = []
          client.fragmentBytes = 0
          client.fragmentOpcode = 0
          if (origOp === 0x1) {
            const text = this.decoder.decodeToString(full)
            this.handleClientMessage(client, text)
          }
        }
      }
    }
  }

  private sendBytes(client: WsClientConn, bytes: Uint8Array): void {
    if (client.closed) return
    const ab = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength)
    client.conn.send({ data: ab }).catch((err: Object) => {
      diagnostics.record('sync', 'host sendBytes failed', err)
      this.closeRaw(client)
    })
  }

  private sendWsText(client: WsClientConn, text: string): void {
    if (client.closed) return
    const payload = this.encoder.encodeInto(text)
    this.sendBytes(client, encodeWsFrame(0x1, payload))
  }

  private closeRaw(client: WsClientConn): void {
    if (client.closed) return
    this.removeClient(client)
    try { client.conn.close().catch(() => {}) } catch {}
  }

  private closeClient(client: WsClientConn, code: number): void {
    if (client.closed) return
    const payload = new Uint8Array(2)
    payload[0] = (code >>> 8) & 0xff
    payload[1] = code & 0xff
    this.sendBytes(client, encodeWsFrame(0x8, payload))
    this.closeRaw(client)
  }

  private allPeers(): SyncPeerDto[] {
    const out: SyncPeerDto[] = []
    this.clients.forEach((c: WsClientConn) => { out.push(c.peer) })
    return out
  }

  private notifyPeers(): void {
    if (this.callbacks) this.callbacks.onPeersChange(this.allPeers())
  }

  private sendWelcome(client: WsClientConn): void {
    const payload: Record<string, Object> = {
      'type': 'welcome',
      'hostId': this.hostId,
      'hostName': this.hostName,
      'serverNowMs': Date.now(),
      'peers': this.allPeers()
    }
    if (this.latestState) payload['state'] = this.latestState
    this.sendWsText(client, JSON.stringify(payload))
  }

  private broadcastPeers(): void {
    const text = JSON.stringify({ type: 'peers', peers: this.allPeers() })
    this.clients.forEach((c: WsClientConn) => { this.sendWsText(c, text) })
  }

  private handleClientMessage(client: WsClientConn, raw: string): void {
    let msg: Record<string, Object>
    try {
      msg = JSON.parse(raw) as Record<string, Object>
    } catch (err) {
      diagnostics.record('sync', 'peer message JSON parse failed', err)
      return
    }
    const type = strField(msg, 'type')
    if (type === 'hello') {
      const platform = strField(msg, 'platform') || 'desktop'
      const cid = (strField(msg, 'clientId') || client.id).slice(0, 24)
      const name = strField(msg, 'name') || '远端设备'
      const staleIds: string[] = []
      this.clients.forEach((other: WsClientConn, otherKey: string) => {
        if (otherKey !== client.id && other.peer.id === cid) staleIds.push(otherKey)
      })
      for (let i = 0; i < staleIds.length; i++) {
        const old = this.clients.get(staleIds[i])
        if (old) this.closeClient(old, 1000)
      }
      client.peer = {
        id: cid,
        name: name.slice(0, 32),
        platform: platform,
        listenTogether: msg['listenTogether'] === true,
        rttMs: client.peer.rttMs,
        hostUrl: strField(msg, 'hostUrl'),
        quickToken: normalizeSyncCode(strField(msg, 'quickToken'))
      }
      this.sendWelcome(client)
      this.notifyPeers()
      this.broadcastPeers()
    } else if (type === 'listenMode') {
      client.peer = {
        id: client.peer.id,
        name: client.peer.name,
        platform: client.peer.platform,
        listenTogether: msg['listenTogether'] === true,
        rttMs: client.peer.rttMs,
        hostUrl: client.peer.hostUrl,
        quickToken: client.peer.quickToken
      }
      this.notifyPeers()
      this.broadcastPeers()
    } else if (type === 'ping') {
      const sent = numField(msg, 'clientSentMs') || Date.now()
      this.sendWsText(client, JSON.stringify({
        type: 'pong',
        clientSentMs: sent,
        serverNowMs: Date.now()
      }))
    } else if (type === 'cmd') {
      const action = strField(msg, 'action')
      if (action === 'followHost') {
        const nextUrl = strField(msg, 'hostUrl')
        if (!isAllowedSyncRedirectUrl(nextUrl, client.peer.hostUrl || '')) {
          diagnostics.record('sync', 'rejected untrusted followHost URL')
          return
        }
        const redir = JSON.stringify({
          type: 'redirect',
          hostUrl: nextUrl,
          quickToken: normalizeSyncCode(strField(msg, 'quickToken')),
          hostName: strField(msg, 'hostName').slice(0, 32)
        })
        this.clients.forEach((other: WsClientConn) => {
          if (other.id !== client.id) this.sendWsText(other, redir)
        })
      }
      this.dispatchCommand(msg, client.peer)
    }
  }

  private dispatchCommand(msg: Record<string, Object>, peer: SyncPeerDto): void {
    const action = strField(msg, 'action')
    if (!action || !this.callbacks) return
    const cmd: SyncIncomingCommand = { action: action }
    if (typeof msg['positionMs'] === 'number' && Number.isFinite(msg['positionMs'] as number)) {
      cmd.positionMs = msg['positionMs'] as number
    }
    if (typeof msg['index'] === 'number' && Number.isFinite(msg['index'] as number)) {
      cmd.index = msg['index'] as number
    }
    const modeStr = strField(msg, 'mode')
    if (modeStr === 'sequential' || modeStr === 'loop' || modeStr === 'repeat' || modeStr === 'shuffle') {
      cmd.mode = modeStr
    }
    if (typeof msg['heartbeat'] === 'boolean') {
      cmd.heartbeat = msg['heartbeat'] as boolean
    }
    if (typeof msg['fmActive'] === 'boolean') {
      cmd.fmActive = msg['fmActive'] as boolean
    }
    const fmChStr = strField(msg, 'fmChannelId')
    if (fmChStr.length > 0) cmd.fmChannelId = fmChStr
    const qStr = strField(msg, 'quality')
    if (qStr === 'standard' || qStr === 'exhigh' || qStr === 'lossless' || qStr === 'hires') {
      cmd.quality = qStr
    }
    if (typeof msg['volume'] === 'number' && Number.isFinite(msg['volume'] as number)) {
      cmd.volume = msg['volume'] as number
    }
    const tid = strField(msg, 'trackId')
    if (tid.length > 0) cmd.trackId = tid
    if (typeof msg['liked'] === 'boolean') {
      cmd.liked = msg['liked'] as boolean
    }
    if (typeof msg['syncedToCloud'] === 'boolean') {
      cmd.syncedToCloud = msg['syncedToCloud'] as boolean
    }
    const hUrl = strField(msg, 'hostUrl')
    if (hUrl.length > 0) cmd.hostUrl = hUrl
    const qTok = normalizeSyncCode(strField(msg, 'quickToken'))
    if (qTok.length > 0) cmd.quickToken = qTok
    const hName = strField(msg, 'hostName')
    if (hName.length > 0) cmd.hostName = hName
    const singleTrack = parseTrackItem(msg['track'])
    if (singleTrack) cmd.track = singleTrack
    const rawTracks = msg['tracks']
    if (Array.isArray(rawTracks)) {
      const list: SyncTrackDto[] = []
      for (let i = 0; i < rawTracks.length; i++) {
        const item = parseTrackItem(rawTracks[i] as Object)
        if (item) list.push(item)
      }
      if (list.length > 0) cmd.tracks = list
    }
    this.callbacks.onCommand(cmd, peer)
  }

  private startBeacon(ip: string, port: number, broadcasts: string[]): void {
    try {
      const udp = socket.constructUDPSocketInstance()
      this.beacon = udp
      udp.bind({ address: '0.0.0.0', port: 0, family: 1 }).then(() => {
        udp.setExtraOptions({ broadcast: true }).catch(() => {})
        const sendOnce = (): void => {
          if (!this.running || !this.beacon) return
          const payload = JSON.stringify({
            magic: SYNC_MAGIC,
            hostId: this.hostId,
            hostName: this.hostName,
            platform: 'harmony',
            ip: ip,
            port: port,
            quickToken: this.allowLanQuickJoin ? this.roomCode : '',
            accountTag: this.accountTag,
            trackTitle: this.latestState && this.latestState.track ? this.latestState.track.title : '',
            playing: this.latestState ? this.latestState.playing : false
          })
          for (let i = 0; i < broadcasts.length; i++) {
            udp.send({
              data: payload,
              address: { address: broadcasts[i], port: SYNC_DISCOVERY_PORT, family: 1 }
            }).catch(() => {})
          }
        }
        this.sendBeaconFn = sendOnce
        sendOnce()
        this.beaconTimer = setInterval(sendOnce, 1800)
      }).catch((err: Object) => {
        diagnostics.record('sync', 'bind discovery socket failed', err)
      })
    } catch (err) {
      diagnostics.record('sync', 'start discovery beacon failed', err)
    }
  }

  publishState(state: SyncRoomStateDto): void {
    const stamped: SyncRoomStateDto = {
      revision: state.revision,
      hostId: this.hostId,
      hostName: this.hostName,
      playing: state.playing,
      track: state.track,
      queue: state.queue,
      currentIndex: state.currentIndex,
      positionMs: state.positionMs,
      positionAtMs: state.positionAtMs || Date.now(),
      playMode: state.playMode,
      heartbeat: state.heartbeat,
      fmActive: state.fmActive,
      fmChannelId: state.fmChannelId,
      quality: state.quality,
      liked: state.liked,
      likeSync: state.likeSync,
      volume: state.volume
    }
    this.latestState = stamped
    if (!this.running) return
    const text = JSON.stringify({ type: 'state', state: stamped })
    this.clients.forEach((c: WsClientConn) => { this.sendWsText(c, text) })
  }

  isRunning(): boolean {
    return this.running
  }

  stop(): void {
    this.running = false
    this.sendBeaconFn = null
    if (this.beaconTimer >= 0) {
      clearInterval(this.beaconTimer)
      this.beaconTimer = -1
    }
    if (this.beacon) {
      try { this.beacon.close().catch(() => {}) } catch {}
      this.beacon = null
    }
    this.clients.forEach((c: WsClientConn) => { this.closeClient(c, 1000) })
    this.clients.clear()
    if (this.server) {
      try { this.server.close().catch(() => {}) } catch {}
      this.server = null
    }
  }
}
