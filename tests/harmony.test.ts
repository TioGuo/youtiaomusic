import assert from 'node:assert/strict'
import { EventEmitter } from 'node:events'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import test from 'node:test'

// Load the ArkTS logic with platform services supplied by each test.
function arkSource(name: string) {
  return readFileSync(`apps/harmony/entry/src/main/ets/${name}.ets`, 'utf8')
    .replace(/^import \{[^}]*\} from '[^']+'\r?$/gm, '')
    .replace(/^export /gm, '')
}

test('Harmony diagnostics bound the history and keep error details private in HiLog', () => {
  const formats: string[] = []
  const hilog = { warn: (_domain: number, _tag: string, format: string) => formats.push(format) }
  const log = Function('hilog', stripTypeScriptTypes(arkSource('Diagnostics')) + '\nreturn diagnostics')(hilog)
  for (let i = 0; i < 201; i++) log.record('sync', String(i), new Error('detail'))
  const entries = log.list()
  assert.equal(entries.length, 200)
  assert.equal(entries[0].message, '1')
  assert.equal(entries[199].detail, 'detail')
  assert.match(formats[0], /%\{private\}s$/)
  log.clear()
  assert.deepEqual(log.list(), [])
})

const syncSource = arkSource('SyncClient')
const HarmonySyncHost = Function('util', 'diagnostics',
  stripTypeScriptTypes(arkSource('SyncHost')) + '\nreturn HarmonySyncHost')({
    TextEncoder: class { encodeInto(text: string) { return Buffer.from(text) } },
    TextDecoder: { create: () => ({ decodeToString: (data: Uint8Array) => Buffer.from(data).toString() }) },
    Base64Helper: class { encodeToStringSync(data: Uint8Array) { return Buffer.from(data).toString('base64') } },
  }, { record() {} })

test('Harmony host removes disconnected peers once, even when close follows a send failure', async () => {
  for (const reason of ['closeFrame', 'sendFailure', 'error']) {
    const host = new HarmonySyncHost()
    host.running = true
    const counts: number[] = []
    host.callbacks = { onPeersChange: (peers: unknown[]) => counts.push(peers.length) }
    const conn = Object.assign(new EventEmitter(), { clientId: 1, send: async () => {}, close: async () => {} })
    host.handleIncomingTcp(conn)
    conn.emit('message', { message: Buffer.from('GET /sync HTTP/1.1\r\nSec-WebSocket-Key: test\r\n\r\n') })
    await new Promise(resolve => setImmediate(resolve))
    assert.deepEqual(counts, [1])
    if (reason === 'closeFrame') conn.emit('message', { message: Uint8Array.of(0x88, 0) })
    if (reason === 'error') conn.emit('error', new Error('disconnected'))
    if (reason === 'sendFailure') {
      conn.send = async () => { throw new Error('disconnected') }
      host.broadcastPeers()
      await new Promise(resolve => setImmediate(resolve))
    }
    assert.deepEqual(counts, [1, 0], reason)
    conn.emit('close')
    assert.deepEqual(counts, [1, 0], reason)
    assert.equal(host.clients.size, 0)
  }
})

test('Harmony host preserves explicit unlikes and like events in the published snapshot', () => {
  const host = new HarmonySyncHost()
  const likeSync = { trackId: '42', seq: 2, liked: false }
  host.publishState({ liked: false, likeSync })
  assert.equal(host.latestState.liked, false)
  assert.deepEqual(host.latestState.likeSync, likeSync)
})

const catalog = arkSource('Catalog')
const helpers = [
  catalog.slice(catalog.indexOf('function artistText('), catalog.indexOf('function formatTime(')),
  syncSource.slice(syncSource.indexOf('function estimateSyncPositionMs('), syncSource.indexOf('function strVal(')),
  arkSource('PlaylistLogic'),
  arkSource('SyncHelpers')
].join('\n')
const logic = Function(stripTypeScriptTypes(helpers) + `
  return { mergeNumberIds, filterSongsByQuery, toggleNumberInList, allSongsSelected, collectSelectedSongs,
    insertSongsAfterIndex, removeSongIdsFromTracks, capQueueForStorage, buildHostSnapshotDto,
    buildHandoffFromLocalPlayback, buildHandoffFromRemoteState, computeListenTogetherDrift,
    syncPlaylistSelection, syncQueueIndex }
`)()
const queue = Array.from({ length: 150 }, (_, id) => ({
  id, dt: 0, name: 'Track ' + id, ar: [{ name: 'Artist ' + id }], al: { name: 'Album ' + id, picUrl: '' }
}))

test('Harmony playlist filtering and selection preserve playlist order', () => {
  const tracks = queue.slice(0, 3)
  assert.deepEqual(logic.mergeNumberIds([2, 2, 1], [1, 0]), [2, 1, 0])
  for (const q of [' TRACK 1 ', 'Artist 1', 'album 1']) {
    assert.deepEqual(logic.filterSongsByQuery(tracks, q), [tracks[1]])
  }
  const selected = new Set(logic.toggleNumberInList([2, 1, 0], 1))
  const picked = logic.collectSelectedSongs(tracks, selected)
  assert.deepEqual(picked, [tracks[0], tracks[2]])
  assert.equal(logic.allSongsSelected(picked, selected), true)
  assert.equal(logic.allSongsSelected(tracks, selected), false)
  const rest = logic.removeSongIdsFromTracks(tracks, selected)
  assert.deepEqual(logic.insertSongsAfterIndex(rest, 0, picked), [tracks[1], ...picked])
})

test('Harmony selects beyond 40 songs and maps a remote index back to the full host queue', () => {
  for (const index of [0, 39, 40, 95, 149]) {
    const selected = logic.syncPlaylistSelection(queue, index)
    assert.equal(selected.tracks.length, 40)
    assert.equal(selected.tracks[selected.index].id, String(index))
  }
  assert.equal(logic.syncQueueIndex(queue, 95, 17, '97'), 97)
  assert.equal(logic.syncQueueIndex(queue, 96, 17, '97'), -1)
  assert.equal(logic.syncQueueIndex(queue, 95, 17), 97)
  assert.equal(logic.syncQueueIndex(queue, 149, 16), -1)
})

test('Harmony storage, snapshot and handoff windows retain the playing song and duration', () => {
  for (const currentIndex of [0, 59, 60, 119, 149]) {
    const song = queue[currentIndex]
    const saved = logic.capQueueForStorage(queue, currentIndex)
    assert.equal(saved.tracks.length, 100)
    assert.equal(saved.tracks[saved.index], song)
    const snapshot = logic.buildHostSnapshotDto({ queue, currentIndex, song, durationMs: 12345, positionMs: 100 })
    assert.ok(snapshot.queue.length <= 80)
    assert.deepEqual(snapshot.queue[snapshot.currentIndex], snapshot.track)
    const cmd = logic.buildHandoffFromLocalPlayback(queue, currentIndex, song, 12345, 100, 'loop')
    assert.ok(cmd.extra.tracks.length <= 60)
    assert.deepEqual(cmd.extra.tracks[cmd.extra.index], snapshot.track)
    assert.equal(snapshot.track.durationMs, 12345)
  }
})

test('Harmony remote handoff keeps tracks beyond the first 60 and respects pause', () => {
  const tracks = queue.map(song => ({ id: String(song.id), durationMs: 12000 }))
  const remote = { playing: true, queue: tracks, currentIndex: 95, track: tracks[95], positionMs: 501, positionAtMs: 0 }
  const { extra } = logic.buildHandoffFromRemoteState(remote, 0)
  assert.ok(extra.tracks.length <= 60)
  assert.equal(extra.tracks[extra.index], remote.track)
  assert.equal(extra.positionMs, 501)
  const staleIndex = logic.buildHandoffFromRemoteState({ ...remote, currentIndex: 0 }, 0).extra
  assert.equal(staleIndex.tracks[staleIndex.index], remote.track)
  assert.equal(logic.buildHandoffFromRemoteState({ ...remote, playing: false }, 0), undefined)
  const solo = logic.buildHandoffFromRemoteState({ ...remote, queue: [] }, 0)
  assert.deepEqual(solo.extra.tracks, [remote.track])
  assert.equal(solo.extra.index, 0)
})

test('Harmony listening sync only seeks beyond 650 ms of drift', () => {
  assert.equal(logic.computeListenTogetherDrift(1200, 1000).action, 'none')
  assert.equal(logic.computeListenTogetherDrift(1201, 1000).rateMultiplier, 1.04)
  assert.equal(logic.computeListenTogetherDrift(350, 1000).rateMultiplier, 0.96)
  assert.equal(logic.computeListenTogetherDrift(349, 1000).action, 'seek')
})

test('Harmony AutoMix discards a player created after the user cancels prefetch', async () => {
  let releases = 0
  const media = { createAVPlayer: async () => ({ release: async () => { releases++ } }) }
  let deactivations = 0
  const manager = {
    activateAudioSession: async () => {},
    isAudioSessionActivated: () => true,
    deactivateAudioSession: async () => { deactivations++ }
  }
  const audio = {
    AudioConcurrencyMode: { CONCURRENCY_MIX_WITH_OTHERS: 1 },
    getAudioManager: () => ({ getSessionManager: () => manager })
  }
  const MixController = Function('audio', 'media',
    stripTypeScriptTypes(arkSource('MixController')) + '\nreturn MixController')(audio, media)
  const states: string[] = []
  const ctrl = new MixController({
    getQueue: () => [queue[0], { ...queue[1], dt: 90000 }],
    nextIndex: () => 1,
    getCurrentIndex: () => 0,
    getPlayer: () => undefined,
    getAutoMix: () => true,
    getFadeSeconds: () => 0,
    getPlayQuality: () => 'standard',
    findDownload: () => ({ filePath: 'local.mp3' }),
    onStateUpdate: (state: string) => states.push(state)
  })
  assert.equal(ctrl.fadeWindow(), 4)
  const preparing = ctrl.prepare()
  assert.equal(ctrl.hasAttempted(), true)
  ctrl.cancel()
  await preparing
  assert.equal(releases, 1)
  assert.equal(ctrl.hasAttempted(), false)
  assert.equal(ctrl.promoteActiveIfPlaying(), false)
  assert.equal(states.at(-1), 'idle')
  assert.equal(deactivations, 0)

  // Cancel twice while activation is pending. Only the first cancel owns the session.
  ctrl.sessionActivation = ctrl.activateSession()
  ctrl.cancel()
  ctrl.cancel()
  await new Promise(resolve => setImmediate(resolve))
  assert.equal(deactivations, 1)
})
