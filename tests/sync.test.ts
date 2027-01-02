import assert from 'node:assert/strict'
import { randomBytes } from 'node:crypto'
import http from 'node:http'
import net from 'node:net'
import { setTimeout as sleep } from 'node:timers/promises'
import test from 'node:test'
import { computeSyncAccountTag, SyncManager } from '../src/main/sync-server.ts'
import {
  buildSyncConnectUrl,
  computeDriftAction,
  estimateRoomPositionMs,
  formatSyncShareLink,
  isAllowedSyncRedirectUrl,
  normalizeSyncAccountTag,
  parseSyncTarget,
  syncQueueIndex,
  syncSelection,
  updateClockEstimate,
  type SyncCommand,
  type SyncRoomState,
} from '../src/shared/sync.ts'

test('desktop remote playlists and handoffs keep the selected track past the first 60', () => {
  const queue = Array.from({ length: 150 }, (_, i) => ({ id: String(i) }))
  for (const index of [0, 59, 60, 95, 149]) {
    const selected = syncSelection(queue, index)
    assert.equal(selected.tracks.length, 60)
    assert.equal(selected.tracks[selected.index], queue[index])
  }
  const stale = syncSelection(queue, 5, queue[95])
  assert.equal(stale.tracks[stale.index], queue[95])
  assert.deepEqual(syncSelection([], 5, queue[95]), { tracks: [queue[95]], index: 0 })
  assert.equal(syncQueueIndex(95, 17, 150), 97)
  assert.equal(syncQueueIndex(95, 80, 200), -1)
  assert.equal(syncQueueIndex(149, 16, 150), -1)
  assert.equal(syncQueueIndex(95, -1, 150), -1)
})

test('sync helpers estimate live position, drift action, clock offset, and share links', () => {
  const state: SyncRoomState = {
    revision: 1,
    hostId: 'h1',
    hostName: 'PC',
    playing: true,
    track: { id: '1', title: 'Song', artists: 'Artist', album: 'Album', cover: null, durationMs: 200_000 },
    queue: [],
    currentIndex: 0,
    positionMs: 10_000,
    positionAtMs: 1_000_000,
    playMode: 'loop',
    volume: 0.8,
  }
  assert.equal(estimateRoomPositionMs(state, 1_002_500, 100), 12_600)
  assert.equal(estimateRoomPositionMs({ ...state, playing: false }, 1_005_000, 0), 10_000)

  assert.deepEqual(computeDriftAction(10_000, 10_120), { kind: 'none' })
  assert.deepEqual(computeDriftAction(10_000, 10_350), { kind: 'rate', rate: 1.04 })
  assert.deepEqual(computeDriftAction(10_350, 10_000), { kind: 'rate', rate: 0.96 })
  assert.deepEqual(computeDriftAction(10_000, 11_200), { kind: 'seek', targetMs: 11_200 })

  const est1 = updateClockEstimate(0, 0, 1000, 1060, 1020, false)
  assert.equal(est1.rttMs, 20)
  assert.equal(est1.offsetMs, 50)

  const link = formatSyncShareLink('ws://192.168.1.9:41826/sync', '482913', 'Studio-PC')
  assert.deepEqual(parseSyncTarget(link), {
    wsUrl: 'ws://192.168.1.9:41826/sync',
    token: '482913',
  })
  assert.deepEqual(parseSyncTarget('192.168.1.9', '123 456'), {
    wsUrl: 'ws://192.168.1.9:41826/sync',
    token: '123456',
  })
  const target = parseSyncTarget('ws://10.0.0.9:41826/sync?token=123456&role=host&other=value')
  assert.deepEqual(target, { wsUrl: 'ws://10.0.0.9:41826/sync', token: '123456' })
  assert.equal(buildSyncConnectUrl(target.wsUrl, target.token), 'ws://10.0.0.9:41826/sync?token=123456')
})

test('manual joins, pairing links and host transfers only accept LAN sync endpoints', () => {
  for (const url of [
    'ws://203.0.113.3:41826/sync', 'ws://172.32.0.1/sync', 'ws://192.168.1.1.example/sync',
    'wss://example.com/relay', 'ws://10.0.0.1/relay', 'wss://192.168.1.2/sync',
    'ws://user@192.168.1.2/sync', 'ws://10.0.0.2:0/sync', 'ws://10.0.0.1@outside.example/sync',
  ]) {
    assert.equal(parseSyncTarget(url), null, url)
    assert.equal(parseSyncTarget(formatSyncShareLink(url, '123456', 'PC')), null, url)
    assert.equal(isAllowedSyncRedirectUrl(url), false, url)
  }
  assert.equal(parseSyncTarget('203.0.113.1:41826'), null)
})

test('SyncManager host and client exchange room state, listenTogether mode, and commands over WebSocket', async () => {
  const receivedCommands: SyncCommand[] = []

  const host = new SyncManager(
    () => {},
    cmd => { receivedCommands.push(cmd) },
  )
  const client = new SyncManager(
    () => {},
    () => {},
  )

  try {
    const started = await host.startHost({ hostName: 'Test-PC', port: 0, roomCode: '654321' })
    assert.equal(started.role, 'host')
    assert.equal(started.localHostReady, true)
    assert.equal(started.roomCode, '654321')
    assert.equal(started.allowLanQuickJoin, false)
    assert.ok(started.shareQr.startsWith('data:image/png;base64,'))
    assert.equal(started.error, '')
    assert.deepEqual(parseSyncTarget(started.shareLink), { wsUrl: started.localHostUrl, token: started.roomCode })
    const port = Number(new URL(started.hostUrl).port)
    assert.ok(port > 0)

    const initialState: SyncRoomState = {
      revision: 1,
      hostId: 'ignored',
      hostName: 'Test-PC',
      playing: true,
      track: { id: '42', title: 'Midnight', artists: 'Band', album: 'LP', cover: null, durationMs: 180_000 },
      queue: [{ id: '42', title: 'Midnight', artists: 'Band', album: 'LP', cover: null, durationMs: 180_000 }],
      currentIndex: 0,
      positionMs: 15_000,
      positionAtMs: Date.now(),
      playMode: 'loop',
      fmActive: true,
      fmChannelId: 'scene_work',
      liked: true,
      likeSync: { trackId: '42', liked: true, seq: 1 },
      volume: 0.75,
    }
    host.publishHostState(initialState)

    client.joinRoom({
      target: `ws://127.0.0.1:${port}/sync`,
      roomCode: '654321',
      clientName: 'Mate-80',
      listenTogether: true,
    })

    for (let i = 0; i < 60; i++) {
      const s = client.getStatus()
      const h = host.getStatus()
      if (s.connected && s.remoteState?.track?.id === '42' && h.peers[0]?.name === 'Mate-80') break
      await sleep(25)
    }
    const cs = client.getStatus()
    const hs = host.getStatus()
    assert.equal(cs.connected, true)
    assert.equal(cs.remoteState?.track?.title, 'Midnight')
    assert.equal(cs.remoteState?.fmActive, true)
    assert.equal(cs.remoteState?.fmChannelId, 'scene_work')
    assert.equal(cs.remoteState?.liked, true)
    assert.deepEqual(cs.remoteState?.likeSync, { trackId: '42', liked: true, seq: 1 })
    assert.equal(hs.peers.length, 1)
    assert.equal(hs.peers[0].name, 'Mate-80')
    assert.equal(hs.peers[0].listenTogether, true)

    const rejected = client.joinRoom({ target: 'ws://203.0.113.1:41826/sync' })
    assert.match(rejected.error, /局域网/)
    assert.equal(rejected.hostUrl, cs.hostUrl)
    assert.equal(client.sendCommand({ action: 'seek', positionMs: 64_000 }), true)
    assert.equal(client.sendCommand({ action: 'next' }), true)
    assert.equal(client.sendCommand({ action: 'setLike', trackId: '42', liked: false, syncedToCloud: true }), true)
    assert.equal(client.sendCommand({ action: 'setFm', fmActive: true, fmChannelId: 'explore' }), true)
    assert.equal(client.sendCommand({ action: 'trashFm' }), true)
    for (let i = 0; i < 40; i++) {
      if (receivedCommands.length >= 5) break
      await sleep(20)
    }
    assert.deepEqual(receivedCommands.map(c => c.action), ['seek', 'next', 'setLike', 'setFm', 'trashFm'])
    assert.equal(receivedCommands[0].positionMs, 64_000)
    assert.equal(receivedCommands[2].trackId, '42')
    assert.equal(receivedCommands[2].liked, false)
    assert.equal(receivedCommands[2].syncedToCloud, true)
    assert.equal(receivedCommands[3].fmActive, true)
    assert.equal(receivedCommands[3].fmChannelId, 'explore')

    // Reject wrong room token
    const badClient = new SyncManager(() => {}, () => {})
    try {
      badClient.joinRoom({ target: `ws://127.0.0.1:${port}/sync`, roomCode: '000000' })
      await sleep(120)
      assert.equal(badClient.getStatus().connected, false)
    } finally {
      badClient.dispose()
    }
    // Verify initialCommand transfer on connect and keepHost disconnect
    const transferCmds: SyncCommand[] = []
    const hostB = new SyncManager(() => {}, cmd => { transferCmds.push(cmd) })
    const peerA = new SyncManager(() => {}, () => {})
    try {
      const bStatus = await hostB.startHost({ hostName: 'Phone-B', port: 0, roomCode: '222333' })
      const aStatus = await peerA.startHost({ hostName: 'PC-A', port: 0, roomCode: '111222' })
      assert.equal(aStatus.localHostReady, true)
      const bPort = Number(new URL(bStatus.hostUrl).port)
      peerA.joinRoom({
        target: `ws://127.0.0.1:${bPort}/sync`,
        roomCode: '222333',
        initialCommand: {
          action: 'playTracks',
          tracks: [{ id: '99', title: 'Handoff', artists: 'A', album: 'B', cover: null, durationMs: 210_000 }],
          index: 0,
          positionMs: 42_000,
          mode: 'loop',
        },
      })
      for (let i = 0; i < 40; i++) {
        if (transferCmds.length >= 1) break
        await sleep(25)
      }
      assert.equal(transferCmds.length, 1)
      assert.equal(transferCmds[0].action, 'playTracks')
      assert.equal(transferCmds[0].positionMs, 42_000)
      assert.equal(peerA.getStatus().localHostReady, true)
      const restored = peerA.stopSession(true)
      assert.equal(restored.role, 'host')
      assert.equal(restored.localHostReady, true)
    } finally {
      peerA.dispose()
      hostB.dispose()
    }
  } finally {
    client.dispose()
    host.dispose()
  }
})

test('isAllowedSyncRedirectUrl requires a LAN address and matches the expected peer', () => {
  assert.equal(isAllowedSyncRedirectUrl('ws://192.168.1.25:41826/sync'), true)
  assert.equal(isAllowedSyncRedirectUrl('ws://10.0.0.8:41826/sync'), true)
  assert.equal(isAllowedSyncRedirectUrl('ws://172.20.1.5:41826/sync'), true)
  assert.equal(isAllowedSyncRedirectUrl('ws://127.0.0.1:41826/sync'), true)
  assert.equal(isAllowedSyncRedirectUrl('ws://attacker.example:41826/sync'), false)
  assert.equal(isAllowedSyncRedirectUrl('wss://attacker.example/sync'), false)
  assert.equal(isAllowedSyncRedirectUrl('http://192.168.1.25:41826/sync'), false)
  assert.equal(isAllowedSyncRedirectUrl('ws://user:pass@192.168.1.25:41826/sync'), false)
  assert.equal(
    isAllowedSyncRedirectUrl('ws://192.168.1.25:41826/sync', { expectedPeerHostUrl: 'ws://192.168.1.99:41826/sync' }),
    false,
  )
  assert.equal(
    isAllowedSyncRedirectUrl('ws://192.168.1.25:41826/sync', { expectedPeerHostUrl: 'ws://192.168.1.25:41826/sync' }),
    true,
  )
})

function buildMaskedClientFrame(fin: boolean, opcode: number, payload: Buffer): Buffer {
  const mask = randomBytes(4)
  const masked = Buffer.allocUnsafe(payload.length)
  for (let i = 0; i < payload.length; i++) masked[i] = payload[i] ^ mask[i & 3]
  const header = Buffer.from([(fin ? 0x80 : 0x00) | (opcode & 0x0f), 0x80 | payload.length])
  return Buffer.concat([header, mask, masked])
}

test('SyncManager reassembles fragmented WebSocket frames and drops untrusted followHost commands', async () => {
  const receivedCommands: SyncCommand[] = []
  const host = new SyncManager(() => {}, cmd => { receivedCommands.push(cmd) })
  try {
    const started = await host.startHost({ hostName: 'Frag-Host', port: 0, roomCode: '777888' })
    const port = Number(new URL(started.hostUrl).port)

    const sock = net.createConnection({ host: '127.0.0.1', port })
    await new Promise<void>((resolve, reject) => {
      sock.once('connect', () => {
        sock.write(
          `GET /sync?token=777888 HTTP/1.1\r\nHost: 127.0.0.1:${port}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n`,
        )
      })
      sock.once('data', chunk => {
        assert.ok(chunk.toString('utf8').includes('101 Switching Protocols'))
        resolve()
      })
      sock.once('error', reject)
    })

    // Send an untrusted followHost command -> must be ignored
    const evilPayload = Buffer.from(JSON.stringify({ type: 'cmd', action: 'followHost', hostUrl: 'ws://evil.example/sync' }), 'utf8')
    sock.write(buildMaskedClientFrame(true, 0x1, evilPayload))

    // Send a legitimate command split across 2 fragmented frames (FIN=0 text + FIN=1 continuation)
    const msg = JSON.stringify({ type: 'cmd', action: 'seek', positionMs: 12_345 })
    const part1 = Buffer.from(msg.slice(0, 18), 'utf8')
    const part2 = Buffer.from(msg.slice(18), 'utf8')
    sock.write(buildMaskedClientFrame(false, 0x1, part1))
    sock.write(buildMaskedClientFrame(true, 0x0, part2))

    for (let i = 0; i < 40; i++) {
      if (receivedCommands.length >= 1) break
      await sleep(25)
    }
    sock.destroy()
    assert.deepEqual(receivedCommands.map(c => c.action), ['seek'])
    assert.equal(receivedCommands[0].positionMs, 12_345)
  } finally {
    host.dispose()
  }
})

function postJson(url: string, payload: Record<string, unknown>): Promise<{ status: number; body: Record<string, unknown> }> {
  const data = JSON.stringify(payload)
  return new Promise((resolve, reject) => {
    const req = http.request(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(data) },
    }, res => {
      const chunks: Buffer[] = []
      res.on('data', (c: Buffer) => chunks.push(c))
      res.on('end', () => {
        let parsed: Record<string, unknown> = {}
        try { parsed = JSON.parse(Buffer.concat(chunks).toString('utf8')) as Record<string, unknown> } catch { /* ignore */ }
        resolve({ status: res.statusCode ?? 0, body: parsed })
      })
    })
    req.on('error', reject)
    req.end(data)
  })
}

test('same-account LAN invite accepts matching account and rejects guest, mismatched account, or spoofed host IP', async () => {
  const tag = computeSyncAccountTag('12345678')
  assert.equal(tag.length, 24)
  assert.equal(normalizeSyncAccountTag(tag.toUpperCase()), tag)
  assert.equal(computeSyncAccountTag('   '), '')
  assert.equal(normalizeSyncAccountTag('not-a-tag'), '')

  let desktopAccountId = ''
  const receivedCommands: SyncCommand[] = []
  const pc = new SyncManager(() => {}, cmd => { receivedCommands.push(cmd) }, () => desktopAccountId)
  const phone = new SyncManager(() => {}, () => {}, () => '12345678')
  try {
    const pcStatus = await pc.startHost({ hostName: 'My-PC', port: 0, roomCode: '654321' })
    const phoneStatus = await phone.startHost({ hostName: 'My-Phone', port: 0, roomCode: '112233' })
    const pcPort = Number(new URL(pcStatus.hostUrl).port)
    const phonePort = Number(new URL(phoneStatus.hostUrl).port)
    const inviteUrl = `http://127.0.0.1:${pcPort}/invite`

    // 1. Target not logged in -> rejected (403)
    const guestRes = await postJson(inviteUrl, {
      accountTag: tag,
      hostUrl: `ws://127.0.0.1:${phonePort}/sync`,
      roomCode: '112233',
      hostName: 'My-Phone',
    })
    assert.equal(guestRes.status, 403)
    assert.equal(guestRes.body.ok, false)

    // 2. Different account -> rejected (403)
    desktopAccountId = '99999999'
    const diffRes = await postJson(inviteUrl, {
      accountTag: tag,
      hostUrl: `ws://127.0.0.1:${phonePort}/sync`,
      roomCode: '112233',
      hostName: 'My-Phone',
    })
    assert.equal(diffRes.status, 403)
    assert.equal(diffRes.body.ok, false)

    // 3. Same account, spoofed third-party LAN IP -> rejected (403)
    desktopAccountId = '12345678'
    const spoofRes = await postJson(inviteUrl, {
      accountTag: tag,
      hostUrl: 'ws://192.168.1.250:41826/sync',
      roomCode: '112233',
      hostName: 'My-Phone',
    })
    assert.equal(spoofRes.status, 403)
    assert.equal(spoofRes.body.ok, false)
    assert.equal(receivedCommands.length, 0)

    // 4. Same account, valid caller IP -> accepted (200) and triggers followHost
    const okRes = await postJson(inviteUrl, {
      accountTag: tag,
      hostUrl: `ws://127.0.0.1:${phonePort}/sync`,
      roomCode: '112233',
      hostName: 'My-Phone',
      listenTogether: false,
    })
    assert.equal(okRes.status, 200)
    assert.equal(okRes.body.ok, true)
    assert.equal(receivedCommands.length, 1)
    assert.equal(receivedCommands[0].action, 'followHost')
    assert.equal(receivedCommands[0].hostUrl, `ws://127.0.0.1:${phonePort}/sync`)
    assert.equal(receivedCommands[0].quickToken, '112233')
    assert.equal(receivedCommands[0].hostName, 'My-Phone')
  } finally {
    phone.dispose()
    pc.dispose()
  }
})

test('SyncManager client automatically falls back to local host when remote host closes', async () => {
  const host = new SyncManager(() => {}, () => {})
  const client = new SyncManager(() => {}, () => {})
  try {
    const hStatus = await host.startHost({ hostName: 'Drop-Host', port: 0, roomCode: '998877' })
    await client.startHost({ hostName: 'Local-PC', port: 0, roomCode: '445566' })
    const hPort = Number(new URL(hStatus.hostUrl).port)
    client.joinRoom({ target: `ws://127.0.0.1:${hPort}/sync`, roomCode: '998877', listenTogether: true })
    for (let i = 0; i < 40; i++) {
      if (client.getStatus().connected && client.getStatus().role === 'client') break
      await sleep(25)
    }
    assert.equal(client.getStatus().role, 'client')
    assert.equal(client.getStatus().connected, true)

    // Host disconnects -> client should automatically fall back to local host instead of hanging in client mode
    host.stopSession()
    for (let i = 0; i < 40; i++) {
      if (client.getStatus().role !== 'client') break
      await sleep(25)
    }
    const after = client.getStatus()
    assert.equal(after.role, 'host')
    assert.equal(after.connecting, false)
    assert.equal(after.listenTogether, false)
    assert.ok(after.error.includes('已自动切回本机'))
  } finally {
    client.dispose()
    host.dispose()
  }
})
