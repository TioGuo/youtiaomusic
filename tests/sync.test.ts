import assert from 'node:assert/strict'
import { setTimeout as sleep } from 'node:timers/promises'
import test from 'node:test'
import { SyncManager } from '../src/main/sync-server.ts'
import {
  computeDriftAction,
  estimateRoomPositionMs,
  formatSyncShareLink,
  parseSyncTarget,
  updateClockEstimate,
  type SyncCommand,
  type SyncRoomState,
} from '../src/shared/sync.ts'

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
    relay: false,
  })
  assert.deepEqual(parseSyncTarget('192.168.1.9', '123 456'), {
    wsUrl: 'ws://192.168.1.9:41826/sync',
    token: '123456',
    relay: false,
  })
  assert.deepEqual(parseSyncTarget('wss://relay.example.com/relay', '999888'), {
    wsUrl: 'wss://relay.example.com/relay',
    token: '999888',
    relay: true,
  })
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
    assert.equal(started.allowLanQuickJoin, true)
    assert.ok(started.shareQr.startsWith('data:image/png;base64,'))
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
    assert.equal(cs.remoteState?.liked, true)
    assert.deepEqual(cs.remoteState?.likeSync, { trackId: '42', liked: true, seq: 1 })
    assert.equal(hs.peers.length, 1)
    assert.equal(hs.peers[0].name, 'Mate-80')
    assert.equal(hs.peers[0].listenTogether, true)

    assert.equal(client.sendCommand({ action: 'seek', positionMs: 64_000 }), true)
    assert.equal(client.sendCommand({ action: 'next' }), true)
    assert.equal(client.sendCommand({ action: 'setLike', trackId: '42', liked: false, syncedToCloud: true }), true)
    for (let i = 0; i < 40; i++) {
      if (receivedCommands.length >= 3) break
      await sleep(20)
    }
    assert.deepEqual(receivedCommands.map(c => c.action), ['seek', 'next', 'setLike'])
    assert.equal(receivedCommands[0].positionMs, 64_000)
    assert.equal(receivedCommands[2].trackId, '42')
    assert.equal(receivedCommands[2].liked, false)
    assert.equal(receivedCommands[2].syncedToCloud, true)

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
