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
const lan = Function(stripTypeScriptTypes(syncSource) +
  '\nreturn { isPrivateLanHost, normalizeSyncCode, parseSyncTargetUrl, isAllowedSyncRedirectUrl, buildSyncWsUrl }')()
const HarmonySyncHost = Function('util', 'diagnostics', 'isPrivateLanHost', 'normalizeSyncCode',
  stripTypeScriptTypes(arkSource('SyncHost')) + '\nreturn HarmonySyncHost')({
    TextEncoder: class { encodeInto(text: string) { return Buffer.from(text) } },
    TextDecoder: { create: () => ({ decodeToString: (data: Uint8Array) => Buffer.from(data).toString() }) },
    Base64Helper: class { encodeToStringSync(data: Uint8Array) { return Buffer.from(data).toString('base64') } },
  }, { record() {} }, lan.isPrivateLanHost, lan.normalizeSyncCode)

test('Harmony accepts LAN pairing and rejects external hosts and obsolete links', () => {
  const target = lan.parseSyncTargetUrl('192.168.1.5', '123456')
  assert.equal(lan.buildSyncWsUrl(target.wsUrl, target.token), 'ws://192.168.1.5:41826/sync?token=123456')
  for (const url of ['ws://203.0.113.8/sync', 'wss://example.org/sync', 'ws://10.0.0.1/relay']) {
    assert.equal(lan.parseSyncTargetUrl(url, ''), null)
    assert.equal(lan.parseSyncTargetUrl('youtiaosync://join?url=' + encodeURIComponent(url), ''), null)
    assert.equal(lan.isAllowedSyncRedirectUrl(url), false)
  }
})

test('Harmony host removes disconnected peers once, even when close follows a send failure', async () => {
  for (const reason of ['closeFrame', 'sendFailure', 'error']) {
    const host = new HarmonySyncHost()
    host.running = true
    const counts: number[] = []
    host.callbacks = { onPeersChange: (peers: unknown[]) => counts.push(peers.length) }
    const conn = Object.assign(new EventEmitter(), { clientId: 1, send: async () => {}, close: async () => {} })
    host.handleIncomingTcp(conn)
    conn.emit('message', { remoteInfo: { address: '192.168.1.5' }, message: Buffer.from('GET /sync HTTP/1.1\r\nSec-WebSocket-Key: test\r\n\r\n') })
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
    syncPlaylistSelection, syncQueueIndex, parseCamelotLabel, smartReorderHarmonyQueue }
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

test('Harmony TTML parser keeps nested x-bg background vocals intact as a separate sub-line', () => {
  const catalogSrc = readFileSync('apps/harmony/entry/src/main/ets/Catalog.ets', 'utf8')
  const start = catalogSrc.indexOf('function decodeXmlEntities(')
  const slice = catalogSrc.slice(start, catalogSrc.indexOf('function normalizeMatchKey(')).replace(/^export\s+/gm, '')
  const parseTtmlLyrics = Function(stripTypeScriptTypes(slice) + '\nreturn parseTtmlLyrics')()
  const xml = `<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>
    <p begin="00:17.127" end="00:24.608" ttm:agent="v1">
      <span begin="00:17.127" end="00:17.309">鞋</span><span begin="00:17.309" end="00:17.859">底</span><span begin="00:20.734" end="00:21.063">泞</span>
      <span ttm:role="x-bg"><span begin="00:21.738" end="00:21.963">伤</span><span begin="00:21.963" end="00:22.211">口</span><span begin="00:22.211" end="00:22.457">还</span><span begin="00:22.457" end="00:22.799">在</span><span begin="00:23.548" end="00:23.799">没</span><span begin="00:23.799" end="00:24.040">关</span><span begin="00:24.040" end="00:24.608">系</span></span>
    </p>
  </div></body></tt>`
  const lines = parseTtmlLyrics(xml)
  assert.equal(lines.length, 2)
  assert.equal(lines[0].text, '鞋底泞')
  assert.equal(lines[0].isBackground, undefined)
  assert.equal(lines[0].endMs, 21063)
  assert.equal(lines[1].text, '伤口还在没关系')
  assert.equal(lines[1].isBackground, true)
  assert.equal(lines[1].timeMs, 21738)
  assert.equal(lines[1].endMs, 24608)
  assert.equal(lines[1].words.length, 7)
  assert.equal(lines[1].words[0].text, '伤')
  const spaced = parseTtmlLyrics(`<tt><body><div><p begin="00:01.000" end="00:04.500">
    <span begin="00:01.000" end="00:02.000">Hello </span>
    <span begin="00:02.000" end="00:03.500">World</span>
  </p></div></body></tt>`)
  assert.equal(spaced[0].text, 'Hello World')
})

test('Harmony BackgroundMediaController always reports positive speed to AVSession when paused', async () => {
  const states: Array<{ state: number; speed: number }> = []
  const avSession = {
    LoopMode: { LOOP_MODE_SEQUENCE: 0, LOOP_MODE_SINGLE: 1, LOOP_MODE_LIST: 2, LOOP_MODE_SHUFFLE: 3 },
    PlaybackState: { PLAYBACK_STATE_PLAY: 2, PLAYBACK_STATE_PAUSE: 3 },
    createAVSession: async () => ({
      on() {},
      setLaunchAbility: async () => {},
      activate: async () => {},
      setAVPlaybackState: async (s: { state: number; speed: number }) => { states.push(s) },
      destroy: async () => {},
    }),
  }
  const wantAgent = {
    OperationType: { START_ABILITY: 2 },
    WantAgentFlags: { UPDATE_PRESENT_FLAG: 1 },
    getWantAgent: async () => ({}),
  }
  const backgroundTaskManager = {
    BackgroundMode: { AUDIO_PLAYBACK: 2, AUDIO_RECORDING: 3, DATA_TRANSFER: 1 },
    startBackgroundRunning: async () => {},
    stopBackgroundRunning: async () => {},
    updateBackgroundRunning: async () => {},
    requestSuspendDelay: () => ({ requestId: -1 }),
    cancelSuspendDelay: () => {},
  }
  const BackgroundMediaController = Function(
    'wantAgent', 'avSession', 'backgroundTaskManager', 'artistText', 'mediaUrl', 'diagnostics',
    stripTypeScriptTypes(arkSource('BackgroundMedia')) + '\nreturn BackgroundMediaController'
  )(wantAgent, avSession, backgroundTaskManager, () => '', () => '', { record() {} })
  const ctrl = new BackgroundMediaController()
  await ctrl.init({ abilityInfo: { bundleName: 'com.youtiaomusic.app', name: 'EntryAbility' } }, {
    onPlay() {}, onPause() {}, onNext() {}, onPrevious() {}, onSeek() {}, onToggleFavorite() {}, onSetLoopMode() {},
  })
  await ctrl.updatePlaybackState(true, 1000)
  await ctrl.updatePlaybackState(false, 2000)
  assert.equal(states.length, 2)
  assert.equal(states[0].state, 2)
  assert.ok(states[0].speed > 0)
  assert.equal(states[1].state, 3)
  assert.ok(states[1].speed > 0, `expected paused AVSession speed > 0, got ${states[1].speed}`)
})

test('Harmony smart queue reorder harmonizes BPM and Camelot keys while optionally pinning next track', () => {
  assert.deepEqual(logic.parseCamelotLabel(' 11b '), { bpm: 0, camelotNumber: 11, camelotMode: 'B' })
  assert.equal(logic.parseCamelotLabel('13A'), null)
  const sample = queue.slice(0, 5)
  const features = {
    '0': { bpm: 120, camelotNumber: 8, camelotMode: 'B' },
    '1': { bpm: 145, camelotNumber: 2, camelotMode: 'A' },
    '2': { bpm: 122, camelotNumber: 8, camelotMode: 'B' },
    '3': { bpm: 144, camelotNumber: 2, camelotMode: 'A' },
    '4': { bpm: 121, camelotNumber: 9, camelotMode: 'B' },
  }
  const full = logic.smartReorderHarmonyQueue(sample, 0, features, false)
  assert.equal(full.changed, true)
  assert.equal(full.knownCount, 4)
  assert.deepEqual(full.tracks.map((s: { id: number }) => s.id), [0, 2, 4, 3, 1])

  const pinned = logic.smartReorderHarmonyQueue(sample, 0, features, true)
  assert.equal(pinned.changed, true)
  assert.equal(pinned.tracks[0].id, 0)
  assert.equal(pinned.tracks[1].id, 1)
  assert.equal(pinned.tracks[2].id, 3)

  const idempotent = logic.smartReorderHarmonyQueue(full.tracks, 0, features, false)
  assert.equal(idempotent.changed, false)
})

test('Harmony loudness volume helpers and MixController.cancel never spike above normalized volume', () => {
  const autoMixSrc = arkSource('AutoMix')
  const volHelpers = Function(
    stripTypeScriptTypes(
      autoMixSrc.slice(autoMixSrc.indexOf('function computeNormalizedVolume('), autoMixSrc.indexOf('class MixDeck'))
    ) + '\nreturn { computeNormalizedVolume, computeInitialPlayVolume, computeFadeOutVolume }'
  )()

  assert.equal(volHelpers.computeNormalizedVolume(false, -10), 1)
  assert.equal(volHelpers.computeNormalizedVolume(true, 0), 1)
  const norm = volHelpers.computeNormalizedVolume(true, -8)
  assert.ok(norm > 0.39 && norm < 0.41, `expected ~0.398 for -8 dB, got ${norm}`)
  assert.equal(volHelpers.computeNormalizedVolume(true, -30), 0.25)

  assert.equal(volHelpers.computeInitialPlayVolume(norm, 0), norm)
  assert.ok(volHelpers.computeInitialPlayVolume(norm, 2) <= norm * 0.1 + 1e-9)
  assert.ok(volHelpers.computeFadeOutVolume(norm, 1990, 2000) <= norm + 1e-9)
  assert.ok(volHelpers.computeFadeOutVolume(norm, 50, 2000) <= norm * 0.1 + 1e-9)

  const MixController = Function(
    'audio', 'fileIo', 'media', 'webview',
    'beatGrid', 'computeBridgeRate', 'computeMixGains', 'MixDeck', 'planMobileMix', 'renderHarmonyFourStemBridgeWav',
    'resolveStream', 'diagnostics',
    stripTypeScriptTypes(arkSource('MixController')) + '\nreturn MixController'
  )(
    {}, {}, {}, {},
    () => null, () => 1, () => ({ outGain: 1, inGain: 1 }), class {}, async () => null, () => false,
    async () => null, { record() {} }
  )

  const volumeCalls: number[] = []
  const fakePlayer = { setVolume: (v: number) => volumeCalls.push(v) }
  const ctrl = new MixController({
    getPlayer: () => fakePlayer,
    getQueue: () => [],
    getCurrentIndex: () => 0,
    getDuration: () => 180000,
    getPlayQuality: () => 'lossless',
    getPlaybackSpeed: () => 1,
    speedToEnum: () => 1,
    getAutoMix: () => false,
    getFadeSeconds: () => 0,
    getTargetVolume: () => norm,
    getTargetVolumeForGainDb: (db?: number) => volHelpers.computeNormalizedVolume(true, db),
    getSleepMode: () => 'off',
    getPlayMode: () => 'loop',
    getMixWeb: () => ({}),
    getMixSource: () => '',
    getStore: () => ({ closeFd() {} }),
    findDownload: () => null,
    nextIndex: () => -1,
    onStateUpdate() {},
    onPromote() {},
  })

  // No active mix: cancel must NOT touch current player volume (avoids spike on play/pause/skip).
  ctrl.cancel()
  assert.deepEqual(volumeCalls, [])

  // Active mix cancelled with restoreVolume=false (skip/pause): must NOT bump outgoing track volume.
  ctrl.deck = { fd: -1, player: { release: async () => {} } }
  ctrl.cancel(false)
  assert.deepEqual(volumeCalls, [])

  // Active mix cancelled with restoreVolume=true (seek/speed): restores to normalized target, never 1.0.
  ctrl.deck = { fd: -1, player: { release: async () => {} } }
  ctrl.cancel(true)
  assert.deepEqual(volumeCalls, [norm])
})

test('Harmony sync preserves Personal FM state, channel, and remote FM commands', () => {
  const snapshot = logic.buildHostSnapshotDto({
    revision: 3,
    hostId: 'h1',
    hostName: 'Phone',
    playing: true,
    song: queue[0],
    queue: queue.slice(0, 3),
    currentIndex: 0,
    durationMs: 180000,
    positionMs: 4000,
    playMode: 'sequential',
    heartbeat: false,
    fmActive: true,
    fmChannelId: 'scene_work',
    quality: 'lossless',
    liked: true,
    likeSync: undefined,
  })
  assert.equal(snapshot.fmActive, true)
  assert.equal(snapshot.fmChannelId, 'scene_work')

  const host = new HarmonySyncHost()
  host.publishState(snapshot)
  assert.equal(host.latestState.fmActive, true)
  assert.equal(host.latestState.fmChannelId, 'scene_work')

  const parsed = Function(stripTypeScriptTypes(syncSource) + '\nreturn parseStateObj')()(host.latestState)
  assert.equal(parsed.fmActive, true)
  assert.equal(parsed.fmChannelId, 'scene_work')

  const received: unknown[] = []
  host.callbacks = { onCommand: (cmd: unknown) => received.push(cmd) }
  host.dispatchCommand({ action: 'setFm', fmActive: true, fmChannelId: 'explore' }, { id: 'p1', name: 'PC' })
  host.dispatchCommand({ action: 'trashFm' }, { id: 'p1', name: 'PC' })
  assert.deepEqual(received, [
    { action: 'setFm', fmActive: true, fmChannelId: 'explore' },
    { action: 'trashFm' },
  ])
})
