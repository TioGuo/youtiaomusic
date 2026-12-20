// 轻量零依赖多端协同中继服务（可选部署到公网服务器，用于 5G/异地远程协同）
// 运行方式：PORT=41827 node scripts/sync-relay.mjs
// 客户端在「多端协同 → 自定义中继地址」填入 ws://<服务器IP>:41827/relay 或反代后的 wss://.../relay
import { createHash, randomBytes } from 'node:crypto'
import http from 'node:http'

const WS_GUID = '258EAFA5-E914-47DA-95CA-C5AB0DC85B11'
const PORT = Number(process.env.PORT || 41827)
const MAX_FRAME = 2 * 1024 * 1024

/** @type {Map<string, { host: any, clients: Map<string, any> }>} */
const rooms = new Map()

function encodeFrame(opcode, payload) {
  const len = payload.length
  let header
  if (len < 126) {
    header = Buffer.from([0x80 | (opcode & 0x0f), len])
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

function sendText(peer, text) {
  if (!peer || peer.closed || peer.socket.destroyed) return
  try { peer.socket.write(encodeFrame(0x1, Buffer.from(text, 'utf8'))) } catch { peer.closed = true }
}

function parseFrames(peer, onText, onClose) {
  while (peer.buffer.length >= 2) {
    const opcode = peer.buffer[0] & 0x0f
    const masked = (peer.buffer[1] & 0x80) !== 0
    let len = peer.buffer[1] & 0x7f
    let off = 2
    if (len === 126) { if (peer.buffer.length < 4) return; len = peer.buffer.readUInt16BE(2); off = 4 }
    else if (len === 127) { if (peer.buffer.length < 10) return; len = Number(peer.buffer.readBigUInt64BE(2)); off = 10 }
    if (len > MAX_FRAME) { peer.socket.destroy(); onClose(); return }
    const maskLen = masked ? 4 : 0
    if (peer.buffer.length < off + maskLen + len) return
    let payload
    if (masked) {
      const mask = peer.buffer.subarray(off, off + 4)
      const raw = peer.buffer.subarray(off + 4, off + 4 + len)
      payload = Buffer.allocUnsafe(len)
      for (let i = 0; i < len; i++) payload[i] = raw[i] ^ mask[i & 3]
    } else {
      payload = peer.buffer.subarray(off, off + len)
    }
    peer.buffer = peer.buffer.subarray(off + maskLen + len)
    if (opcode === 0x8) { peer.closed = true; peer.socket.end(); onClose(); return }
    if (opcode === 0x9) { try { peer.socket.write(encodeFrame(0xA, payload)) } catch {} continue }
    if (opcode === 0x1) onText(payload.toString('utf8'))
  }
}

const server = http.createServer((_req, res) => {
  res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' })
  res.end(JSON.stringify({ service: 'youtiaomusic-sync-relay', rooms: rooms.size }))
})

server.on('upgrade', (req, socket, head) => {
  const key = req.headers['sec-websocket-key']
  const u = new URL(req.url || '/', 'http://localhost')
  const roomId = (u.searchParams.get('room') || u.searchParams.get('token') || '').replace(/[^a-zA-Z0-9]/g, '').slice(0, 16)
  const role = u.searchParams.get('role') === 'host' ? 'host' : 'client'
  if (typeof key !== 'string' || !roomId) {
    socket.end('HTTP/1.1 400 Bad Request\r\n\r\n')
    return
  }
  const accept = createHash('sha1').update(key + WS_GUID).digest('base64')
  socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\n\r\n`)

  let room = rooms.get(roomId)
  if (!room) { room = { host: null, clients: new Map() }; rooms.set(roomId, room) }
  const id = randomBytes(6).toString('hex')
  const peer = { id, role, socket, buffer: head.length ? Buffer.from(head) : Buffer.alloc(0), closed: false }
  if (role === 'host') {
    if (room.host) { try { room.host.socket.end() } catch {} }
    room.host = peer
  } else {
    room.clients.set(id, peer)
  }

  const cleanup = () => {
    if (role === 'host' && room.host === peer) room.host = null
    else if (room.clients.delete(id) && room.host) sendText(room.host, JSON.stringify({ type: 'peerLeft', clientId: id }))
    if (!room.host && room.clients.size === 0) rooms.delete(roomId)
  }

  const onText = text => {
    if (role === 'host') {
      for (const client of room.clients.values()) sendText(client, text)
    } else if (room.host) {
      sendText(room.host, text)
    }
  }

  socket.on('data', chunk => {
    peer.buffer = peer.buffer.length ? Buffer.concat([peer.buffer, chunk]) : chunk
    parseFrames(peer, onText, cleanup)
  })
  socket.on('close', cleanup)
  socket.on('error', cleanup)
})

server.listen(PORT, '0.0.0.0', () => {
  console.log(`[youtiao-sync-relay] listening on 0.0.0.0:${PORT}`)
})
