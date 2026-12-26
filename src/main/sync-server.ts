import { createHash, randomBytes } from 'node:crypto'
import dgram from 'node:dgram'
import http, { type IncomingMessage } from 'node:http'
import { createRequire } from 'node:module'
import type { Duplex } from 'node:stream'
import os from 'node:os'
import { diagnostics } from '../shared/diagnostics.ts'
import {
  buildSyncConnectUrl,
  emptySyncStatus,
  formatSyncShareLink,
  generateSyncRoomCode,
  isAllowedSyncRedirectUrl,
  normalizeSyncRoomCode,
  parseSyncTarget,
  SYNC_DEFAULT_PORT,
  SYNC_DISCOVERY_PORT,
  SYNC_MAGIC,
  type SyncCommand,
  type SyncDiscoveredHost,
  type SyncHostStartOptions,
  type SyncJoinOptions,
  type SyncPeer,
  type SyncPlatform,
  type SyncRoomState,
  type SyncStatus,
} from '../shared/sync.ts'

const WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'
const MAX_FRAME_BYTES = 2 * 1024 * 1024
const require = createRequire(import.meta.url)

async function buildQrDataUrl(text: string): Promise<string> {
  try {
    const qr = require('qrcode') as { toDataURL: (value: string, opts: Record<string, unknown>) => Promise<string> }
    return await qr.toDataURL(text, { width: 220, margin: 2, errorCorrectionLevel: 'M' })
  } catch {
    return ''
  }
}

interface WsClient {
  id: string
  socket: Duplex
  buffer: Buffer
  fragmentChunks: Buffer[]
  fragmentBytes: number
  fragmentOpcode: number
  peer: SyncPeer
  closed: boolean
}

function encodeWsFrame(opcode: number, payload: Buffer): Buffer {
  const len = payload.length
  let header: Buffer
  if (len < 126) {
    header = Buffer.allocUnsafe(2)
    header[0] = 0x80 | (opcode & 0x0f)
    header[1] = len
  } else if (len < 65536) {
    header = Buffer.allocUnsafe(4)
    header[0] = 0x80 | (opcode & 0x0f)
    header[1] = 126
    header.writeUInt16BE(len, 2)
  } else {
    header = Buffer.allocUnsafe(10)
    header[0] = 0x80 | (opcode & 0x0f)
    header[1] = 127
    header.writeBigUInt64BE(BigInt(len), 2)
  }
  return Buffer.concat([header, payload])
}

function sendWsText(client: WsClient, text: string) {
  if (client.closed || client.socket.destroyed) return
  try {
    client.socket.write(encodeWsFrame(0x1, Buffer.from(text, 'utf8')))
  } catch {
    client.closed = true
  }
}

function closeWsClient(client: WsClient, code = 1000) {
  if (client.closed) return
  client.closed = true
  try {
    const payload = Buffer.allocUnsafe(2)
    payload.writeUInt16BE(code, 0)
    client.socket.end(encodeWsFrame(0x8, payload))
  } catch {
    try { client.socket.destroy() } catch { /* ignore */ }
  }
}

function parseWsFrames(
  client: WsClient,
  onText: (text: string) => void,
  onClose: () => void,
) {
  while (client.buffer.length >= 2) {
    const b0 = client.buffer[0]
    const b1 = client.buffer[1]
    const fin = (b0 & 0x80) !== 0
    const opcode = b0 & 0x0f
    const masked = (b1 & 0x80) !== 0
    let payloadLen = b1 & 0x7f
    let offset = 2
    if (payloadLen === 126) {
      if (client.buffer.length < 4) return
      payloadLen = client.buffer.readUInt16BE(2)
      offset = 4
    } else if (payloadLen === 127) {
      if (client.buffer.length < 10) return
      const big = client.buffer.readBigUInt64BE(2)
      if (big > BigInt(MAX_FRAME_BYTES)) {
        closeWsClient(client, 1009)
        onClose()
        return
      }
      payloadLen = Number(big)
      offset = 10
    }
    if (payloadLen > MAX_FRAME_BYTES) {
      closeWsClient(client, 1009)
      onClose()
      return
    }
    const maskLen = masked ? 4 : 0
    if (client.buffer.length < offset + maskLen + payloadLen) return

    let payload: Buffer
    if (masked) {
      const mask = client.buffer.subarray(offset, offset + 4)
      const raw = client.buffer.subarray(offset + 4, offset + 4 + payloadLen)
      payload = Buffer.allocUnsafe(payloadLen)
      for (let i = 0; i < payloadLen; i++) {
        payload[i] = raw[i] ^ mask[i & 3]
      }
    } else {
      payload = Buffer.from(client.buffer.subarray(offset, offset + payloadLen))
    }
    client.buffer = client.buffer.subarray(offset + maskLen + payloadLen)

    if (opcode === 0x8) {
      closeWsClient(client, 1000)
      onClose()
      return
    }
    if (opcode === 0x9) {
      if (!client.closed && !client.socket.destroyed) {
        try { client.socket.write(encodeWsFrame(0xA, payload)) } catch { /* ignore */ }
      }
      continue
    }
    if (opcode === 0xA) continue
    if (opcode === 0x1 || opcode === 0x2) {
      if (client.fragmentOpcode !== 0) {
        closeWsClient(client, 1002)
        onClose()
        return
      }
      if (fin) {
        if (opcode === 0x1) onText(payload.toString('utf8'))
      } else {
        client.fragmentOpcode = opcode
        client.fragmentChunks = [payload]
        client.fragmentBytes = payload.length
      }
      continue
    }
    if (opcode === 0x0) {
      if (client.fragmentOpcode === 0) {
        closeWsClient(client, 1002)
        onClose()
        return
      }
      client.fragmentBytes += payload.length
      if (client.fragmentBytes > MAX_FRAME_BYTES) {
        client.fragmentChunks = []
        client.fragmentBytes = 0
        client.fragmentOpcode = 0
        closeWsClient(client, 1009)
        onClose()
        return
      }
      client.fragmentChunks.push(payload)
      if (fin) {
        const full = Buffer.concat(client.fragmentChunks, client.fragmentBytes)
        const originalOpcode = client.fragmentOpcode
        client.fragmentChunks = []
        client.fragmentBytes = 0
        client.fragmentOpcode = 0
        if (originalOpcode === 0x1) onText(full.toString('utf8'))
      }
    }
  }
}

function pickLanIpv4(): { ip: string; broadcasts: string[] } {
  const nets = os.networkInterfaces()
  const candidates: Array<{ ip: string; broadcast: string; score: number }> = []
  for (const [name, entries] of Object.entries(nets)) {
    if (!entries) continue
    const lower = name.toLowerCase()
    const virtualPenalty = /vethernet|vmware|virtualbox|docker|wsl|tailscale|zerotier|loopback|hyper-v/.test(lower) ? -50 : 0
    for (const entry of entries) {
      if (entry.family !== 'IPv4' || entry.internal) continue
      const ip = entry.address
      if (ip.startsWith('169.254.') || ip.startsWith('198.18.')) continue
      let score = virtualPenalty
      if (ip.startsWith('192.168.')) score += 30
      else if (ip.startsWith('10.')) score += 20
      else if (/^172\.(1[6-9]|2\d|3[01])\./.test(ip)) score += 15
      if (/wi-fi|wlan|ethernet|以太网/.test(lower)) score += 10
      const ipParts = ip.split('.').map(Number)
      const maskParts = (entry.netmask || '255.255.255.0').split('.').map(Number)
      const bcast = ipParts.map((p, i) => (p | (~maskParts[i] & 0xff))).join('.')
      candidates.push({ ip, broadcast: bcast, score })
    }
  }
  candidates.sort((a, b) => b.score - a.score)
  const ip = candidates[0]?.ip ?? '127.0.0.1'
  const broadcasts = Array.from(new Set(['255.255.255.255', ...candidates.map(c => c.broadcast)]))
  return { ip, broadcasts }
}

export class SyncManager {
  private readonly hostId = randomBytes(6).toString('hex')
  private readonly relayHostSecret = randomBytes(16).toString('hex')
  private readonly onStatus: (status: SyncStatus) => void
  private readonly onCommand: (cmd: SyncCommand, fromPeer: SyncPeer) => void
  private status: SyncStatus = emptySyncStatus()
  private server: http.Server | null = null
  private clients = new Map<string, WsClient>()
  private hostState: SyncRoomState | null = null
  private beaconTimer: NodeJS.Timeout | null = null
  private beaconSocket: dgram.Socket | null = null
  private sendBeaconFn: (() => void) | null = null
  private discoverySocket: dgram.Socket | null = null
  private discoveryPruneTimer: NodeJS.Timeout | null = null
  private discovered = new Map<string, SyncDiscoveredHost>()
  private relayWs: WebSocket | null = null
  private relayReconnectTimer: NodeJS.Timeout | null = null
  private clientWs: WebSocket | null = null
  private clientPingTimer: NodeJS.Timeout | null = null
  private clientReconnectTimer: NodeJS.Timeout | null = null
  private clientReconnectAttempt = 0
  private clientJoinOpts: { wsUrl: string; token: string; clientName: string; initialCommand?: SyncCommand } | null = null
  private localHostInfo: {
    hostName: string
    hostUrl: string
    relayUrl: string
    roomCode: string
    shareLink: string
    shareQr: string
    allowLanQuickJoin: boolean
  } | null = null
  private hasClockSample = false
  private relayPeers = new Map<string, SyncPeer>()

  constructor(
    onStatus: (status: SyncStatus) => void,
    onCommand: (cmd: SyncCommand, fromPeer: SyncPeer) => void,
  ) {
    this.onStatus = onStatus
    this.onCommand = onCommand
  }

  getStatus(): SyncStatus {
    return {
      ...this.status,
      peers: [...this.status.peers],
      discovered: [...this.status.discovered],
    }
  }

  private emitStatus() {
    const lanPeers = Array.from(this.clients.values()).map(c => c.peer)
    const relayPeerList = Array.from(this.relayPeers.values())
    this.status = {
      ...this.status,
      peers: this.status.role === 'host' ? [...lanPeers, ...relayPeerList] : this.status.peers,
      discovered: Array.from(this.discovered.values())
        .filter(h => h.hostId !== this.hostId)
        .sort((a, b) => b.lastSeenMs - a.lastSeenMs),
    }
    this.onStatus(this.getStatus())
  }

  private sendDiscoveryProbe(port = SYNC_DISCOVERY_PORT) {
    const sock = this.discoverySocket
    if (!sock) return
    const payload = Buffer.from(JSON.stringify({ magic: SYNC_MAGIC, kind: 'probe', senderId: this.hostId }), 'utf8')
    const { broadcasts } = pickLanIpv4()
    for (const target of broadcasts) {
      try { sock.send(payload, 0, payload.length, port, target) } catch { /* ignore */ }
    }
  }

  startDiscovery(port = SYNC_DISCOVERY_PORT) {
    if (this.discoverySocket) {
      this.sendDiscoveryProbe(port)
      return
    }
    try {
      const sock = dgram.createSocket({ type: 'udp4', reuseAddr: true })
      sock.on('error', err => {
        diagnostics.record('sync', 'UDP discovery socket error', err)
        try { sock.close() } catch { /* ignore */ }
        if (this.discoverySocket === sock) this.discoverySocket = null
      })
      sock.on('message', (msg, rinfo) => {
        try {
          const data = JSON.parse(msg.toString('utf8')) as Record<string, unknown>
          if (data.magic !== SYNC_MAGIC) return
          if (data.kind === 'probe') {
            if (data.senderId !== this.hostId && this.sendBeaconFn) this.sendBeaconFn()
            return
          }
          const hostId = typeof data.hostId === 'string' ? data.hostId : ''
          if (!hostId || hostId === this.hostId) return
          const hostPort = typeof data.port === 'number' && data.port > 0 ? data.port : SYNC_DEFAULT_PORT
          const hostIp = typeof data.ip === 'string' && data.ip && data.ip !== '127.0.0.1' ? data.ip : rinfo.address
          const hostName = typeof data.hostName === 'string' && data.hostName ? data.hostName : hostIp
          const platform: SyncPlatform =
            data.platform === 'harmony' || data.platform === 'android' || data.platform === 'ios' || data.platform === 'desktop'
              ? data.platform
              : 'desktop'
          const quickToken = typeof data.quickToken === 'string' ? normalizeSyncRoomCode(data.quickToken) : ''
          const trackTitle = typeof data.trackTitle === 'string' ? data.trackTitle : ''
          const playing = data.playing === true
          this.discovered.set(hostId, {
            hostId,
            hostName,
            platform,
            address: hostIp,
            port: hostPort,
            wsUrl: `ws://${hostIp}:${hostPort}/sync`,
            quickToken,
            trackTitle,
            playing,
            lastSeenMs: Date.now(),
          })
          this.emitStatus()
        } catch { /* ignore malformed packets */ }
      })
      sock.bind(port, () => {
        try { sock.setBroadcast(true) } catch { /* ignore */ }
        this.sendDiscoveryProbe(port)
      })
      this.discoverySocket = sock
      this.discoveryPruneTimer = setInterval(() => {
        const now = Date.now()
        let changed = false
        for (const [id, host] of this.discovered.entries()) {
          if (now - host.lastSeenMs > 8500) {
            this.discovered.delete(id)
            changed = true
          }
        }
        if (changed) this.emitStatus()
      }, 3000)
    } catch { /* UDP discovery optional */ }
  }

  stopDiscovery() {
    if (this.discoveryPruneTimer) {
      clearInterval(this.discoveryPruneTimer)
      this.discoveryPruneTimer = null
    }
    if (this.discoverySocket) {
      try { this.discoverySocket.close() } catch { /* ignore */ }
      this.discoverySocket = null
    }
  }

  async startHost(options: SyncHostStartOptions = {}): Promise<SyncStatus> {
    this.stopHostOnly()
    const hostName = (options.hostName || os.hostname() || '桌面端').slice(0, 32)
    const roomCode = normalizeSyncRoomCode(options.roomCode || '') || generateSyncRoomCode()
    const relayUrl = (options.relayUrl || '').trim()
    const allowLanQuickJoin = options.allowLanQuickJoin === true
    const requestedPort = options.port ?? SYNC_DEFAULT_PORT

    const server = http.createServer((_req, res) => {
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' })
      res.end(JSON.stringify({ service: 'youtiaomusic-sync', hostName }))
    })

    server.on('upgrade', (req: IncomingMessage, socket: Duplex, head: Buffer) => {
      this.handleUpgrade(req, socket, head, roomCode)
    })

    const boundPort = await new Promise<number>((resolve, reject) => {
      const onErr = (err: NodeJS.ErrnoException) => {
        if (err.code === 'EADDRINUSE' && requestedPort !== 0) {
          server.removeListener('error', onErr)
          server.listen(0, '0.0.0.0', () => {
            const addr = server.address()
            resolve(typeof addr === 'object' && addr ? addr.port : requestedPort)
          })
          return
        }
        reject(err)
      }
      server.once('error', onErr)
      server.listen(requestedPort, '0.0.0.0', () => {
        server.removeListener('error', onErr)
        const addr = server.address()
        resolve(typeof addr === 'object' && addr ? addr.port : requestedPort)
      })
    })

    this.server = server
    const lan = pickLanIpv4()
    const hostUrl = `ws://${lan.ip}:${boundPort}/sync`
    const shareBase = relayUrl ? (parseSyncTarget(relayUrl, roomCode)?.wsUrl ?? hostUrl) : hostUrl
    const shareLink = formatSyncShareLink(shareBase, roomCode, hostName)
    const shareQr = await buildQrDataUrl(shareLink)
    this.localHostInfo = {
      hostName,
      hostUrl,
      relayUrl,
      roomCode,
      shareLink,
      shareQr,
      allowLanQuickJoin,
    }
    if (this.status.role !== 'client') {
      this.status = {
        ...emptySyncStatus(),
        role: 'host',
        connected: true,
        localHostReady: true,
        hostName,
        hostUrl,
        localHostUrl: hostUrl,
        localHostId: this.hostId,
        relayUrl,
        roomCode,
        shareLink,
        shareQr,
        allowLanQuickJoin,
        discovered: this.status.discovered,
      }
    } else {
      this.status = {
        ...this.status,
        localHostReady: true,
        localHostUrl: hostUrl,
        localHostId: this.hostId,
        shareLink,
        shareQr,
        allowLanQuickJoin,
      }
    }
    this.startBeacon(lan.ip, boundPort, hostName, lan.broadcasts, allowLanQuickJoin ? roomCode : '')
    if (relayUrl) {
      this.connectHostRelay(relayUrl, roomCode, hostName)
    }
    this.emitStatus()
    return this.getStatus()
  }

  private handleUpgrade(req: IncomingMessage, socket: Duplex, head: Buffer, expectedToken: string) {
    const key = req.headers['sec-websocket-key']
    if (typeof key !== 'string') {
      socket.end('HTTP/1.1 400 Bad Request\r\n\r\n')
      return
    }
    let reqToken = ''
    try {
      const u = new URL(req.url || '/', 'http://localhost')
      reqToken = normalizeSyncRoomCode(u.searchParams.get('token') ?? u.searchParams.get('room') ?? '')
    } catch (err) {
      diagnostics.record('sync', 'invalid upgrade url', err)
    }
    if (expectedToken && reqToken !== expectedToken) {
      socket.end('HTTP/1.1 401 Unauthorized\r\n\r\n')
      return
    }

    const accept = createHash('sha1').update(key + WS_GUID).digest('base64')
    socket.write(
      'HTTP/1.1 101 Switching Protocols\r\n'
      + 'Upgrade: websocket\r\n'
      + 'Connection: Upgrade\r\n'
      + `Sec-WebSocket-Accept: ${accept}\r\n\r\n`,
    )

    const id = randomBytes(6).toString('hex')
    const client: WsClient = {
      id,
      socket,
      buffer: head.length ? Buffer.from(head) : Buffer.alloc(0),
      fragmentChunks: [],
      fragmentBytes: 0,
      fragmentOpcode: 0,
      peer: { id, name: '新设备', platform: 'harmony', listenTogether: false, rttMs: 0 },
      closed: false,
    }
    this.clients.set(id, client)

    const cleanup = () => {
      if (this.clients.delete(id)) {
        this.emitStatus()
        this.broadcastPeers()
      }
    }

    socket.on('data', (chunk: Buffer) => {
      client.buffer = client.buffer.length ? Buffer.concat([client.buffer, chunk]) : chunk
      parseWsFrames(
        client,
        text => this.handleHostMessage(client, text),
        cleanup,
      )
    })
    socket.on('close', cleanup)
    socket.on('error', () => {
      closeWsClient(client, 1006)
      cleanup()
    })

    if (client.buffer.length > 0) {
      parseWsFrames(client, text => this.handleHostMessage(client, text), cleanup)
    }

    this.sendWelcome(client)
    this.emitStatus()
  }

  private sendWelcome(client: WsClient) {
    sendWsText(client, JSON.stringify({
      type: 'welcome',
      hostId: this.hostId,
      hostName: this.status.hostName,
      serverNowMs: Date.now(),
      state: this.hostState,
      peers: Array.from(this.clients.values()).map(c => c.peer),
    }))
  }

  private handleHostMessage(client: WsClient, raw: string) {
    let msg: Record<string, unknown>
    try {
      msg = JSON.parse(raw) as Record<string, unknown>
    } catch {
      return
    }
    const type = msg.type
    if (type === 'hello') {
      const platform = msg.platform === 'desktop' || msg.platform === 'harmony' || msg.platform === 'android' || msg.platform === 'ios'
        ? (msg.platform as SyncPlatform)
        : 'harmony'
      const peerId = typeof msg.clientId === 'string' && msg.clientId ? msg.clientId.slice(0, 24) : client.id
      for (const [otherId, other] of this.clients.entries()) {
        if (otherId !== client.id && other.peer.id === peerId) {
          closeWsClient(other, 1000)
          this.clients.delete(otherId)
        }
      }
      client.peer = {
        id: peerId,
        name: typeof msg.name === 'string' && msg.name ? msg.name.slice(0, 32) : '移动设备',
        platform,
        listenTogether: msg.listenTogether === true,
        rttMs: client.peer.rttMs,
        hostUrl: typeof msg.hostUrl === 'string' ? msg.hostUrl : '',
        quickToken: typeof msg.quickToken === 'string' ? normalizeSyncRoomCode(msg.quickToken) : '',
      }
      this.sendWelcome(client)
      this.emitStatus()
      this.broadcastPeers()
    } else if (type === 'listenMode') {
      client.peer = { ...client.peer, listenTogether: msg.listenTogether === true }
      this.emitStatus()
      this.broadcastPeers()
    } else if (type === 'ping') {
      const clientSentMs = typeof msg.clientSentMs === 'number' ? msg.clientSentMs : Date.now()
      sendWsText(client, JSON.stringify({ type: 'pong', clientSentMs, serverNowMs: Date.now() }))
    } else if (type === 'cmd' && typeof msg.action === 'string') {
      const cmd = msg as unknown as SyncCommand
      if (cmd.action === 'followHost') {
        const trustedUrls = this.localHostInfo?.relayUrl ? [this.localHostInfo.relayUrl] : []
        if (
          typeof cmd.hostUrl !== 'string'
          || !isAllowedSyncRedirectUrl(cmd.hostUrl, {
            expectedPeerHostUrl: client.peer.hostUrl,
            trustedUrls,
          })
        ) {
          return
        }
        const redirectMsg = JSON.stringify({
          type: 'redirect',
          hostUrl: cmd.hostUrl,
          quickToken: typeof cmd.quickToken === 'string' ? normalizeSyncRoomCode(cmd.quickToken) : '',
          hostName: typeof cmd.hostName === 'string' ? cmd.hostName.slice(0, 32) : '',
        })
        for (const other of this.clients.values()) {
          if (other.id !== client.id) sendWsText(other, redirectMsg)
        }
        this.onCommand(cmd, client.peer)
        return
      }
      if (
        this.status.role === 'client' &&
        (cmd.action === 'becomeHost' || cmd.action === 'playTracks' || cmd.action === 'play' || cmd.action === 'playIndex')
      ) {
        this.stopClientOnly()
        this.emitStatus()
      }
      this.onCommand(cmd, client.peer)
    }
  }

  private broadcastPeers() {
    const payload = JSON.stringify({
      type: 'peers',
      peers: [...Array.from(this.clients.values()).map(c => c.peer), ...Array.from(this.relayPeers.values())],
    })
    for (const client of this.clients.values()) sendWsText(client, payload)
    this.sendViaRelay(payload)
  }

  private startBeacon(ip: string, port: number, hostName: string, broadcasts: string[], quickToken: string) {
    if (port === 0) return
    try {
      const sock = dgram.createSocket('udp4')
      sock.on('error', () => { /* ignore */ })
      sock.bind(() => {
        try { sock.setBroadcast(true) } catch { /* ignore */ }
        const sendOnce = () => {
          const payload = Buffer.from(JSON.stringify({
            magic: SYNC_MAGIC,
            hostId: this.hostId,
            hostName,
            platform: 'desktop',
            ip,
            port,
            quickToken,
            trackTitle: this.hostState?.track?.title ?? '',
            playing: this.hostState?.playing ?? false,
          }), 'utf8')
          for (const target of broadcasts) {
            try { sock.send(payload, 0, payload.length, SYNC_DISCOVERY_PORT, target) } catch { /* ignore */ }
          }
        }
        this.sendBeaconFn = sendOnce
        sendOnce()
        this.beaconTimer = setInterval(sendOnce, 1800)
      })
      this.beaconSocket = sock
    } catch (err) {
      diagnostics.record('sync', 'UDP beacon start failed', err)
    }
  }

  private connectHostRelay(relayUrl: string, roomCode: string, hostName: string) {
    const parsed = parseSyncTarget(relayUrl, roomCode)
    if (!parsed) return
    const url = buildSyncConnectUrl(parsed.wsUrl, roomCode, 'host', this.relayHostSecret)
    try {
      const ws = new WebSocket(url)
      this.relayWs = ws
      ws.addEventListener('open', () => {
        ws.send(JSON.stringify({ type: 'hostHello', hostId: this.hostId, hostName, serverNowMs: Date.now() }))
        if (this.hostState) {
          ws.send(JSON.stringify({ type: 'state', serverNowMs: Date.now(), state: this.hostState }))
        }
      })
      ws.addEventListener('message', event => {
        const raw = typeof event.data === 'string' ? event.data : ''
        if (!raw) return
        try {
          const msg = JSON.parse(raw) as Record<string, unknown>
          if (msg.type === 'hello') {
            const pid = typeof msg.clientId === 'string' ? msg.clientId : 'relay-peer'
            const platform: SyncPlatform = msg.platform === 'desktop' || msg.platform === 'android' || msg.platform === 'ios' ? msg.platform : 'harmony'
            this.relayPeers.set(pid, {
              id: pid,
              name: typeof msg.name === 'string' ? msg.name : '远程设备',
              platform,
              listenTogether: msg.listenTogether === true,
              rttMs: 0,
            })
            this.sendViaRelay(JSON.stringify({
              type: 'welcome',
              hostId: this.hostId,
              hostName: this.status.hostName,
              serverNowMs: Date.now(),
              state: this.hostState,
              peers: [...Array.from(this.clients.values()).map(c => c.peer), ...Array.from(this.relayPeers.values())],
            }))
            this.emitStatus()
          } else if (msg.type === 'peerLeft' && typeof msg.clientId === 'string') {
            if (this.relayPeers.delete(msg.clientId)) this.emitStatus()
          } else if (msg.type === 'ping') {
            this.sendViaRelay(JSON.stringify({ type: 'pong', clientSentMs: msg.clientSentMs, serverNowMs: Date.now() }))
          } else if (msg.type === 'cmd' && typeof msg.action === 'string') {
            const peer: SyncPeer = { id: 'relay', name: '远程设备', platform: 'harmony', listenTogether: false, rttMs: 0 }
            const cmd = msg as unknown as SyncCommand
            if (cmd.action === 'followHost') {
              const trustedUrls = this.localHostInfo?.relayUrl ? [this.localHostInfo.relayUrl] : []
              if (typeof cmd.hostUrl !== 'string' || !isAllowedSyncRedirectUrl(cmd.hostUrl, { trustedUrls })) {
                return
              }
            }
            if (
              this.status.role === 'client' &&
              (cmd.action === 'becomeHost' || cmd.action === 'playTracks' || cmd.action === 'play' || cmd.action === 'playIndex')
            ) {
              this.stopClientOnly()
              this.emitStatus()
            }
            this.onCommand(cmd, peer)
          }
        } catch (err) {
          diagnostics.record('sync', 'relay message parse failed', err)
        }
      })
      ws.addEventListener('close', () => {
        if (this.relayWs !== ws) return
        this.relayWs = null
        this.relayPeers.clear()
        if (this.status.role === 'host' && this.status.relayUrl) {
          this.relayReconnectTimer = setTimeout(() => {
            if (this.status.role === 'host') this.connectHostRelay(relayUrl, roomCode, hostName)
          }, 4000)
        }
      })
      ws.addEventListener('error', () => { /* handled by close */ })
    } catch (err) {
      diagnostics.record('sync', 'host relay connect failed', err)
    }
  }

  private sendViaRelay(text: string) {
    if (this.relayWs && this.relayWs.readyState === WebSocket.OPEN) {
      try { this.relayWs.send(text) } catch { /* ignore */ }
    }
  }

  publishHostState(state: SyncRoomState) {
    this.hostState = {
      ...state,
      hostId: this.hostId,
      hostName: this.status.hostName || state.hostName,
    }
    if (this.status.role !== 'host') return
    const payload = JSON.stringify({
      type: 'state',
      serverNowMs: Date.now(),
      state: this.hostState,
    })
    for (const client of this.clients.values()) sendWsText(client, payload)
    this.sendViaRelay(payload)
  }

  joinRoom(options: SyncJoinOptions): SyncStatus {
    this.stopClientOnly()
    const parsed = parseSyncTarget(options.target, options.roomCode || '')
    if (!parsed) {
      this.status = { ...this.status, error: '协同地址格式无效，请输入局域网 IP 或配对口令' }
      this.emitStatus()
      return this.getStatus()
    }
    const clientName = (options.clientName || os.hostname() || '桌面端').slice(0, 32)
    this.clientJoinOpts = {
      wsUrl: parsed.wsUrl,
      token: parsed.token,
      clientName,
      initialCommand: options.initialCommand,
    }
    this.clientReconnectAttempt = 0
    this.hasClockSample = false
    const hostMeta = this.localHostInfo
    if (this.clients.size > 0) {
      const redir = JSON.stringify({
        type: 'redirect',
        hostUrl: parsed.wsUrl,
        quickToken: parsed.token,
        hostName: '',
      })
      for (const other of this.clients.values()) {
        if (other.peer.hostUrl !== parsed.wsUrl) {
          sendWsText(other, redir)
        }
      }
    }
    this.status = {
      ...emptySyncStatus(),
      role: 'client',
      connecting: true,
      connected: false,
      localHostReady: hostMeta !== null && this.server !== null,
      hostUrl: parsed.wsUrl,
      localHostUrl: hostMeta?.hostUrl ?? '',
      localHostId: this.hostId,
      roomCode: parsed.token,
      shareLink: hostMeta?.shareLink ?? '',
      shareQr: hostMeta?.shareQr ?? '',
      allowLanQuickJoin: hostMeta?.allowLanQuickJoin ?? false,
      listenTogether: options.listenTogether === true,
      discovered: this.status.discovered,
    }
    this.emitStatus()
    this.openClientSocket()
    return this.getStatus()
  }

  private openClientSocket() {
    const opts = this.clientJoinOpts
    if (!opts || this.status.role !== 'client') return
    const connectUrl = buildSyncConnectUrl(opts.wsUrl, opts.token, 'client')
    let ws: WebSocket
    try {
      ws = new WebSocket(connectUrl)
    } catch {
      this.status = { ...this.status, connecting: false, connected: false, error: '无法连接到协同主机' }
      this.emitStatus()
      return
    }
    this.clientWs = ws
    ws.addEventListener('open', () => {
      if (this.clientWs !== ws) return
      this.clientReconnectAttempt = 0
      this.status = { ...this.status, connecting: false, connected: true, error: '' }
      ws.send(JSON.stringify({
        type: 'hello',
        clientId: this.hostId,
        name: opts.clientName,
        platform: 'desktop',
        listenTogether: this.status.listenTogether,
        hostUrl: this.localHostInfo?.hostUrl ?? '',
        quickToken: this.localHostInfo?.allowLanQuickJoin ? (this.localHostInfo.roomCode ?? '') : '',
      }))
      ws.send(JSON.stringify({ type: 'ping', clientSentMs: Date.now() }))
      if (opts.initialCommand) {
        const initCmd = opts.initialCommand
        opts.initialCommand = undefined
        ws.send(JSON.stringify({ type: 'cmd', ...initCmd }))
      }
      if (this.clientPingTimer) clearInterval(this.clientPingTimer)
      this.clientPingTimer = setInterval(() => {
        if (this.clientWs === ws && ws.readyState === WebSocket.OPEN) {
          ws.send(JSON.stringify({ type: 'ping', clientSentMs: Date.now() }))
        }
      }, 4000)
      this.emitStatus()
    })
    ws.addEventListener('message', event => {
      if (this.clientWs !== ws) return
      const raw = typeof event.data === 'string' ? event.data : ''
      if (!raw) return
      try {
        const msg = JSON.parse(raw) as Record<string, unknown>
        if (msg.type === 'welcome') {
          const serverNow = typeof msg.serverNowMs === 'number' ? msg.serverNowMs : Date.now()
          const hostName = typeof msg.hostName === 'string' ? msg.hostName : this.status.hostName
          const state = (msg.state && typeof msg.state === 'object') ? (msg.state as SyncRoomState) : null
          const peers = Array.isArray(msg.peers) ? (msg.peers as SyncPeer[]) : this.status.peers
          this.status = {
            ...this.status,
            hostName,
            remoteState: state,
            peers,
            clockOffsetMs: this.hasClockSample ? this.status.clockOffsetMs : Math.round(serverNow - Date.now()),
          }
          this.emitStatus()
        } else if (msg.type === 'state' && msg.state && typeof msg.state === 'object') {
          this.status = { ...this.status, remoteState: msg.state as SyncRoomState }
          this.emitStatus()
        } else if (msg.type === 'peers' && Array.isArray(msg.peers)) {
          this.status = { ...this.status, peers: msg.peers as SyncPeer[] }
          this.emitStatus()
        } else if (msg.type === 'redirect' && typeof msg.hostUrl === 'string' && msg.hostUrl) {
          const nextUrl = msg.hostUrl
          const nextToken = typeof msg.quickToken === 'string' ? normalizeSyncRoomCode(msg.quickToken) : ''
          if (
            nextUrl !== this.localHostInfo?.hostUrl
            && isAllowedSyncRedirectUrl(nextUrl, { trustedUrls: [opts.wsUrl] })
          ) {
            this.joinRoom({
              target: nextUrl,
              roomCode: nextToken,
              listenTogether: this.status.listenTogether,
            })
          }
        } else if (msg.type === 'pong') {
          const sent = typeof msg.clientSentMs === 'number' ? msg.clientSentMs : 0
          const serverNow = typeof msg.serverNowMs === 'number' ? msg.serverNowMs : 0
          if (sent > 0 && serverNow > 0) {
            const recv = Date.now()
            const rtt = Math.max(0, recv - sent)
            const sampleOffset = serverNow + rtt / 2 - recv
            const nextOffset = this.hasClockSample
              ? Math.round(this.status.clockOffsetMs * 0.7 + sampleOffset * 0.3)
              : Math.round(sampleOffset)
            const nextRtt = this.hasClockSample ? Math.round(this.status.rttMs * 0.7 + rtt * 0.3) : Math.round(rtt)
            this.hasClockSample = true
            this.status = { ...this.status, clockOffsetMs: nextOffset, rttMs: nextRtt }
            this.emitStatus()
          }
        }
      } catch (err) {
        diagnostics.record('sync', 'client message parse failed', err)
      }
    })
    ws.addEventListener('close', event => {
      if (this.clientWs !== ws) return
      this.clientWs = null
      if (this.clientPingTimer) {
        clearInterval(this.clientPingTimer)
        this.clientPingTimer = null
      }
      if (this.status.role !== 'client') return
      const authFailed = event.code === 1008 || event.code === 4001
      if (authFailed) {
        this.status = { ...this.status, connecting: false, connected: false, error: '配对码不正确，请检查后重试' }
        this.emitStatus()
        return
      }
      this.clientReconnectAttempt++
      const delay = Math.min(8000, 1000 * 2 ** Math.min(3, this.clientReconnectAttempt - 1))
      this.status = {
        ...this.status,
        connecting: true,
        connected: false,
        error: this.clientReconnectAttempt >= 2 ? '连接中断，正在自动重连…' : '',
      }
      this.emitStatus()
      this.clientReconnectTimer = setTimeout(() => {
        if (this.status.role === 'client') this.openClientSocket()
      }, delay)
    })
    ws.addEventListener('error', () => { /* close fires next */ })
  }

  sendCommand(cmd: SyncCommand): boolean {
    if (this.status.role !== 'client' || !this.clientWs || this.clientWs.readyState !== WebSocket.OPEN) {
      return false
    }
    try {
      this.clientWs.send(JSON.stringify({ type: 'cmd', ...cmd }))
      return true
    } catch {
      return false
    }
  }

  setListenTogether(enabled: boolean): SyncStatus {
    this.status = { ...this.status, listenTogether: enabled }
    if (this.clientWs && this.clientWs.readyState === WebSocket.OPEN) {
      try { this.clientWs.send(JSON.stringify({ type: 'listenMode', listenTogether: enabled })) } catch { /* ignore */ }
    }
    this.emitStatus()
    return this.getStatus()
  }

  private stopClientOnly() {
    if (this.clientReconnectTimer) { clearTimeout(this.clientReconnectTimer); this.clientReconnectTimer = null }
    if (this.clientPingTimer) { clearInterval(this.clientPingTimer); this.clientPingTimer = null }
    if (this.clientWs) {
      const ws = this.clientWs
      this.clientWs = null
      try { ws.close() } catch { /* ignore */ }
    }
    this.clientJoinOpts = null
    this.hasClockSample = false
    const hostMeta = this.localHostInfo
    if (hostMeta && this.server) {
      this.status = {
        ...emptySyncStatus(),
        role: 'host',
        connected: true,
        localHostReady: true,
        hostName: hostMeta.hostName,
        hostUrl: hostMeta.hostUrl,
        localHostUrl: hostMeta.hostUrl,
        localHostId: this.hostId,
        relayUrl: hostMeta.relayUrl,
        roomCode: hostMeta.roomCode,
        shareLink: hostMeta.shareLink,
        shareQr: hostMeta.shareQr,
        allowLanQuickJoin: hostMeta.allowLanQuickJoin,
        discovered: this.status.discovered,
      }
    } else {
      this.status = { ...emptySyncStatus(), localHostId: this.hostId, discovered: this.status.discovered }
    }
  }

  private stopHostOnly() {
    if (this.beaconTimer) { clearInterval(this.beaconTimer); this.beaconTimer = null }
    this.sendBeaconFn = null
    if (this.beaconSocket) { try { this.beaconSocket.close() } catch { /* ignore */ } this.beaconSocket = null }
    if (this.relayReconnectTimer) { clearTimeout(this.relayReconnectTimer); this.relayReconnectTimer = null }
    if (this.relayWs) { try { this.relayWs.close() } catch { /* ignore */ } this.relayWs = null }
    this.relayPeers.clear()
    for (const client of this.clients.values()) closeWsClient(client, 1000)
    this.clients.clear()
    if (this.server) {
      const s = this.server
      this.server = null
      try { s.close() } catch { /* ignore */ }
    }
    this.localHostInfo = null
  }

  stopSession(keepHost = false): SyncStatus {
    if (keepHost) {
      this.stopClientOnly()
      this.emitStatus()
      return this.getStatus()
    }
    this.stopHostOnly()
    this.stopClientOnly()
    this.emitStatus()
    return this.getStatus()
  }

  dispose() {
    this.stopSession()
    this.stopDiscovery()
  }
}
