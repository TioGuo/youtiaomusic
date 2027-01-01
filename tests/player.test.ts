import { strict as assert } from 'node:assert'
import { test } from 'node:test'
import { findPersonalFmChannel, personalFmChannels, type Track } from '../src/shared/music.ts'
import {
  closeNarrowSidebar, createSidebarLayout, syncSidebarViewport, toggleSidebarLayout,
} from '../src/renderer/src/responsive-layout.ts'
import {
  activeLyric, activeLyricRows, adjacentTrack, alignLyricLines, appendQueue, clampFadeSeconds, createLatestRequest,
  easeFade, effectivePlaybackMode, emptyQueue, endFadeFactor, extendQueue, lyricWordProgress, moveQueue, parseLyrics,
  pauseFadeDurationMs, queueOrder, queueSections, reconcileShuffle, recordPlay, removeUpcoming, reorderUpcomingQueue,
  replaceQueue, replayQueue, shuffleItems, smartReorderUpcoming, startTrackIndex,
} from '../src/renderer/src/player-logic.ts'

function song(id: string): Track {
  return { id, title: 'Song ' + id, artists: [], album: '', cover: null, durationMs: 1000 }
}

test('the queue starts at the chosen row, preserves order and removes only pending entries', () => {
  const queue = replaceQueue(emptyQueue, [song('1'), song('2'), song('3')], 1)
  const selected = queue.entries[queue.index]
  const added = appendQueue(queue, song('2'))
  assert.deepEqual(added.entries.map(entry => entry.track.id), ['1', '2', '3', '2'])
  assert.notEqual(added.entries[3].key, selected.key)
  assert.equal(removeUpcoming(added, selected.key).entries.length, 4)
  const removed = removeUpcoming(added, added.entries[2].key)
  assert.equal(moveQueue(removed, removed.index + 1).entries[2].track.id, '2')
  assert.equal(moveQueue(removed, 99), removed)
})

test('smart queue reorder preserves history and current track while reordering only upcoming entries', () => {
  const queue = replaceQueue(emptyQueue, [song('1'), song('2'), song('3'), song('4'), song('5')], 1)
  const reordered = reorderUpcomingQueue(queue, [4, 2, 3])
  assert.equal(reordered.index, 1)
  assert.deepEqual(reordered.entries.map(entry => entry.track.id), ['1', '2', '5', '3', '4'])
  assert.equal(reordered.entries[1].key, queue.entries[1].key)
  const partial = reorderUpcomingQueue(queue, [4, 2])
  assert.deepEqual(partial.entries.map(entry => entry.track.id), ['1', '2', '5', '3', '4'])
  assert.equal(reorderUpcomingQueue(queue, [0, 1]), queue)
})

test('automatic smart reorder locks immediate next track when preserving active AutoMix', () => {
  const queue = replaceQueue(emptyQueue, [song('a'), song('b'), song('c'), song('d'), song('e')], 0)
  const order = queueOrder(queue, null)
  const features = new Map([
    ['a', { bpm: 120, camelotNumber: 8, camelotMode: 'B' as const }],
    ['b', { bpm: 145, camelotNumber: 2, camelotMode: 'A' as const }],
    ['c', { bpm: 122, camelotNumber: 8, camelotMode: 'B' as const }],
    ['d', { bpm: 144, camelotNumber: 2, camelotMode: 'A' as const }],
    ['e', { bpm: 121, camelotNumber: 9, camelotMode: 'B' as const }],
  ])
  const full = smartReorderUpcoming(queue, order, id => features.get(id), false)
  assert.equal(full.changed, true)
  assert.equal(full.knownCount, 4)
  assert.equal(queue.entries[full.upcoming[0]].track.id, 'c')
  assert.equal(queue.entries[full.upcoming[1]].track.id, 'e')

  const preserved = smartReorderUpcoming(queue, order, id => features.get(id), true)
  assert.equal(preserved.changed, true)
  assert.equal(queue.entries[preserved.upcoming[0]].track.id, 'b')
  assert.equal(queue.entries[preserved.upcoming[1]].track.id, 'd')

  const alreadySorted = reorderUpcomingQueue(queue, full.upcoming)
  const repeat = smartReorderUpcoming(alreadySorted, queueOrder(alreadySorted, null), id => features.get(id), false)
  assert.equal(repeat.changed, false)
})

test('recent plays are unique, newest first and bounded', () => {
  let recent: Track[] = []
  for (let i = 1; i <= 101; i++) recent = recordPlay(recent, song(String(i)))
  recent = recordPlay(recent, song('4'))
  assert.equal(recent.length, 100)
  assert.deepEqual(recent.slice(0, 3).map(track => track.id), ['4', '101', '100'])
  assert.equal(recent.at(-1)?.id, '2')
  assert.equal(recent.filter(track => track.id === '4').length, 1)
})

test('history reuses a queued track or inserts it before upcoming tracks without losing pagination', () => {
  const queue = replaceQueue(emptyQueue, [song('1'), song('2'), song('3')], 1)
  const previous = replayQueue(queue, song('1'))
  assert.equal(previous.index, 0)
  assert.equal(previous.entries, queue.entries)
  const replay = replayQueue(appendQueue(queue, song('manual')), song('other'))
  const extended = extendQueue(replay, [song('4')])
  assert.equal(extended.entries[extended.index].track.id, 'other')
  assert.deepEqual(extended.entries.map(entry => entry.track.id), ['1', '2', 'other', '3', '4', 'manual'])
  assert.equal(replayQueue(emptyQueue, song('1')).index, 0)
})

test('late playlist pages keep manual additions at the end and preserve the selected entry', () => {
  let queue = replaceQueue(emptyQueue, [song('1'), song('2')], 0)
  queue = appendQueue(queue, song('manual'))
  queue = removeUpcoming(queue, queue.entries[1].key)
  const selected = moveQueue(queue, 1)
  const extended = extendQueue(selected, [song('3'), song('4')])
  assert.deepEqual(extended.entries.map(entry => entry.track.id), ['1', '3', '4', 'manual'])
  assert.equal(extended.entries[extended.index].key, selected.entries[selected.index].key)
})

test('playback modes handle the end of a list and keep manual next available on single repeat', () => {
  const last = replaceQueue(emptyQueue, [song('1'), song('2'), song('3')], 2)
  const order = queueOrder(last, null)
  assert.equal(adjacentTrack(last, 'sequential', order, 1, true), -1)
  assert.equal(adjacentTrack(last, 'loop', order, 1, true), 0)
  assert.equal(adjacentTrack(last, 'repeat', order, 1, true), 2)
  assert.equal(adjacentTrack(moveQueue(last, 1), 'repeat', order, 1), 2)
  assert.equal(adjacentTrack(moveQueue(last, 0), 'loop', order, -1), 2)
  assert.equal(effectivePlaybackMode('repeat', true), 'loop')
  assert.equal(effectivePlaybackMode('shuffle', true), 'loop')
  assert.equal(effectivePlaybackMode('sequential', false), 'sequential')
  assert.equal(effectivePlaybackMode('repeat', false, true), 'sequential')
  assert.equal(effectivePlaybackMode('shuffle', false, true), 'sequential')
  assert.equal(effectivePlaybackMode('loop', false, true), 'sequential')
})

test('personal FM channels resolve modes and scene subModes with default fallback', () => {
  assert.equal(personalFmChannels.length, 6)
  assert.equal(findPersonalFmChannel('default').mode, 'DEFAULT')
  assert.equal(findPersonalFmChannel('familiar').mode, 'FAMILIAR')
  assert.equal(findPersonalFmChannel('explore').mode, 'EXPLORE')
  assert.deepEqual(
    { mode: findPersonalFmChannel('focus').mode, subMode: findPersonalFmChannel('focus').subMode },
    { mode: 'SCENE_RCMD', subMode: 'FOCUS' },
  )
  assert.deepEqual(
    { mode: findPersonalFmChannel('exercise').mode, subMode: findPersonalFmChannel('exercise').subMode },
    { mode: 'SCENE_RCMD', subMode: 'EXERCISE' },
  )
  assert.deepEqual(
    { mode: findPersonalFmChannel('night').mode, subMode: findPersonalFmChannel('night').subMode },
    { mode: 'SCENE_RCMD', subMode: 'NIGHT_EMO' },
  )
  assert.equal(findPersonalFmChannel('unknown-scene').id, 'default')
  assert.equal(findPersonalFmChannel().id, 'default')
})

test('shuffle start index picks randomly and avoids immediate repeat while non-shuffle starts at zero', () => {
  assert.equal(startTrackIndex(0, 'shuffle'), -1)
  assert.equal(startTrackIndex(1, 'shuffle'), 0)
  assert.equal(startTrackIndex(10, 'sequential', () => 0.9), 0)
  assert.equal(startTrackIndex(10, 'loop', () => 0.9), 0)
  assert.equal(startTrackIndex(10, 'repeat', () => 0.9), 0)
  assert.equal(startTrackIndex(10, 'shuffle', () => 0.5), 5)
  assert.equal(startTrackIndex(3, 'shuffle', () => 0, 0), 1)
  assert.equal(startTrackIndex(3, 'shuffle', () => 0.99, 2), 1)
  assert.deepEqual(shuffleItems(['a', 'b', 'c'], () => 0), ['b', 'c', 'a'])
})

test('audio fade helpers clamp duration and compute smooth ramp factors', () => {
  assert.equal(clampFadeSeconds(Number.NaN), 1.5)
  assert.equal(clampFadeSeconds(0.1), 0.5)
  assert.equal(clampFadeSeconds(9), 6)
  assert.equal(clampFadeSeconds(2.3), 2.5)
  assert.equal(easeFade(0), 0)
  assert.equal(easeFade(0.5), 0.5)
  assert.equal(easeFade(1), 1)
  assert.equal(endFadeFactor(5, 2), 1)
  assert.equal(endFadeFactor(1, 2), 0.5)
  assert.equal(endFadeFactor(0, 2), 0)
  assert.equal(endFadeFactor(0.5, 0), 1)
  assert.ok(pauseFadeDurationMs(0.5) >= 180 && pauseFadeDurationMs(6) <= 350)
})

test('queue sections follow playback order even when shuffled or not started', () => {
  assert.deepEqual(queueSections([0, 1, 2], -1), { earlier: [], upcoming: [0, 1, 2] })
  assert.deepEqual(queueSections([2, 0, 1], 0), { earlier: [2], upcoming: [1] })
  assert.deepEqual(queueSections([0, 1, 2], 2), { earlier: [0, 1], upcoming: [] })
})

test('shuffle keeps a stable order for navigation, late tracks and removals', () => {
  const queue = replaceQueue(emptyQueue, [song('1'), song('2'), song('3')], 2)
  const shuffled = reconcileShuffle(queue, [], () => 0)
  const order = queueOrder(queue, shuffled)
  assert.deepEqual(order, [2, 1, 0])
  assert.equal(adjacentTrack(queue, 'shuffle', order, 1, true), 1)
  assert.equal(adjacentTrack(moveQueue(queue, 1), 'shuffle', order, -1), 2)
  const removed = removeUpcoming(queue, queue.entries[1].key, order)
  const extended = extendQueue(removed, [song('4')])
  const updated = queueOrder(extended, reconcileShuffle(extended, shuffled))
  assert.deepEqual(updated.map(index => extended.entries[index].track.id), ['3', '1', '4'])
  assert.equal(extended.entries[extended.index].track.id, '3')
})

test('lyric offsets, repeated timestamps and reverse seeking select the right line', () => {
  const lines = parseLyrics('[ar:Artist]\n[00:01.10][00:04.000]Verse\n[00:02.2]Chorus\n[offset:-100]')
  assert.deepEqual(lines, [
    { timeMs: 1000, text: 'Verse' }, { timeMs: 2100, text: 'Chorus' }, { timeMs: 3900, text: 'Verse' },
  ])
  assert.equal(activeLyric(lines, 999), -1)
  assert.equal(activeLyric(lines, 3900), 2)
  assert.equal(activeLyric(lines, 2100), 1)
  assert.equal(activeLyric(lines, 1800), 0)
})

test('lyric parsing drops metadata, copyright notices and malformed timestamp suffixes', () => {
  const lines = parseLyrics([
    '[00:00.00-1] 作曲：Glichery',
    '[00:01.000]真正的歌词',
    '[00:02.000]风格：地下说唱 Underground Hip Hop',
    '[00:03.000]-音名：D',
    '[00:04.000]停止售卖 禁止使用',
    '[00:05.000]把故事写进歌词',
  ].join('\n'))
  assert.deepEqual(lines, [
    { timeMs: 1000, text: '真正的歌词' },
    { timeMs: 5000, text: '把故事写进歌词' },
  ])
})

test('translated lyrics are aligned to the nearest original timestamp without reuse', () => {
  const original = parseLyrics('[00:01.000]one\n[00:01.500]two\n[00:04.000]three')
  const translations = parseLyrics('[00:01.090]一\n[00:01.430]二\n[00:02.700]歌词外的注释')
  const aligned = alignLyricLines(original, translations)
  assert.deepEqual([...aligned].map(([index, line]) => [index, line.text]), [[0, '一'], [1, '二']])
})

test('word fills follow playback time and both duet voices remain active during overlap', () => {
  const words = [{ text: 'test', timing: { startMs: 1000, endMs: 1500 } }]
  const lines = [
    { timeMs: 1000, endMs: 1500, text: 'first', isDuet: false, words },
    { timeMs: 1250, endMs: 1900, text: 'second', isDuet: true, words },
  ]
  assert.deepEqual(activeLyricRows(lines, 900), [-1, -1])
  assert.deepEqual(activeLyricRows(lines, 1400), [1, 0])
  assert.deepEqual(activeLyricRows(lines, 1500), [1, -1])
  const bgLines = [
    { timeMs: 1000, endMs: 1800, text: 'main', words },
    { timeMs: 1400, endMs: 2200, text: 'bg', isBackground: true, words },
  ]
  assert.deepEqual(activeLyricRows(bgLines, 1600), [1, 0])
  assert.deepEqual(activeLyricRows(bgLines, 1900), [1, -1])
  assert.deepEqual([900, 1250, 1500, 2000].map(time => lyricWordProgress(time, 1000, 1500)), [0, .5, 1, 1])
})

test('a late result from a previously selected track is ignored', async () => {
  const requests = createLatestRequest()
  const accepted: string[] = []
  let resolveOld!: (value: string) => void
  const old = new Promise<string>(resolve => { resolveOld = resolve })
  const first = requests.start()
  const previous = old.then(track => { if (first()) accepted.push(track) })
  const second = requests.start()
  if (second()) accepted.push(await Promise.resolve('next'))
  resolveOld('old')
  await previous
  assert.deepEqual(accepted, ['next'])
  requests.invalidate()
  assert.equal(second(), false)
})

test('narrow windows auto-collapse sidebar and restore wide preference when enlarged', () => {
  let state = createSidebarLayout(false)
  assert.equal(state.collapsed, false)

  // Shrink to narrow -> auto-collapse
  state = syncSidebarViewport(state, true)
  assert.equal(state.narrow, true)
  assert.equal(state.collapsed, true)

  // Open overlay drawer in narrow mode, then close on navigation
  state = toggleSidebarLayout(state)
  assert.equal(state.collapsed, false)
  assert.equal(state.wideCollapsed, false)
  state = closeNarrowSidebar(state)
  assert.equal(state.collapsed, true)

  // Expand back to wide -> restores expanded state
  state = syncSidebarViewport(state, false)
  assert.equal(state.narrow, false)
  assert.equal(state.collapsed, false)

  // Manually collapse in wide mode -> stays collapsed even after narrow roundtrip
  state = toggleSidebarLayout(state)
  assert.equal(state.collapsed, true)
  assert.equal(state.wideCollapsed, true)
  state = syncSidebarViewport(state, true)
  state = syncSidebarViewport(state, false)
  assert.equal(state.collapsed, true)
})
