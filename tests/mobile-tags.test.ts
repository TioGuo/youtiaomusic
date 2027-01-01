import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import test from 'node:test'

// Exercise the byte encoder without a device or live cover server.
const source = readFileSync('apps/harmony/entry/src/main/ets/AudioTagger.ets', 'utf8')
  .split('export async function fetchCoverBytes')[0].replace(/^import .*$/gm, '').replace('export interface', 'interface')
const { embedMp3Tags, embedFlacTags } = Function(stripTypeScriptTypes(source) +
  '\nreturn { embedMp3Tags, embedFlacTags }')()
const tags = {
  title: '海 🌊',
  artist: '甲 / 乙',
  album: '夏',
  explicit: true,
  trackNumber: 3,
  discNumber: 2,
  year: 2024,
  genres: ['流行-华语流行', '摇滚'],
}
const cleanTags = { title: tags.title, artist: tags.artist, album: tags.album, explicit: false }
const cover = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])
const audio = Buffer.from([255, 251, 1, 2, 3, 4])

test('MP3 replaces ID3 once and keeps art offline', () => {
  const out = Buffer.from(embedMp3Tags(audio, tags, cover))
  assert.equal(out.toString('ascii', 0, 4), 'ID3\x03')
  assert.ok(out.includes(Buffer.from(tags.title, 'utf16le')))
  assert.ok(out.includes('image/png'))
  assert.ok(out.includes(Buffer.from('ITUNESADVISORY', 'utf16le')))
  assert.ok(out.includes(Buffer.from('TRCK', 'ascii')))
  assert.ok(out.includes(Buffer.from('TPOS', 'ascii')))
  assert.ok(out.includes(Buffer.from('TYER', 'ascii')))
  assert.ok(out.includes(Buffer.from('TCON', 'ascii')))
  assert.ok(out.includes(Buffer.from('2024', 'utf16le')))
  assert.ok(out.includes(Buffer.from('流行-华语流行 / 摇滚', 'utf16le')))
  assert.ok(out.includes(cover))
  assert.deepEqual(out.subarray(-audio.length), audio)
  assert.deepEqual(Buffer.from(embedMp3Tags(out, tags, cover)), out)
  assert.deepEqual(Buffer.from(embedMp3Tags(out, tags, null)), out)
  assert.equal(embedMp3Tags(cover, tags, cover), cover)
})

test('FLAC writes UTF-8 comments and picture, preserves STREAMINFO and frames', () => {
  const raw = Buffer.concat([Buffer.from('fLaC'), Buffer.from([128, 0, 0, 34]), Buffer.alloc(34), audio])
  const out = Buffer.from(embedFlacTags(raw, tags, cover))
  assert.equal(out[4], 0)
  assert.equal(out[42], 4)
  assert.ok(out.includes('ARTIST=' + tags.artist))
  assert.ok(out.includes('ALBUM=' + tags.album))
  assert.ok(out.includes('ITUNESADVISORY=1'))
  assert.ok(out.includes('TRACKNUMBER=3'))
  assert.ok(out.includes('DISCNUMBER=2'))
  assert.ok(out.includes('DATE=2024'))
  assert.ok(out.includes('GENRE=流行-华语流行'))
  assert.ok(out.includes('GENRE=摇滚'))
  assert.equal(out[46 + out.readUIntBE(43, 3)], 134)
  assert.deepEqual(out.subarray(-14), Buffer.concat([cover, audio]))
  assert.ok(Buffer.from(embedFlacTags(out, tags, null)).includes(cover))
  const truncated = raw.subarray(0, 18)
  assert.equal(embedFlacTags(truncated, tags, cover), truncated)
})

test('clean tracks do not receive an advisory tag', () => {
  const mp3 = Buffer.from(embedMp3Tags(audio, cleanTags, null))
  const flac = Buffer.from(embedFlacTags(Buffer.concat([Buffer.from('fLaC'), Buffer.from([128, 0, 0, 34]), Buffer.alloc(34), audio]), cleanTags, null))
  assert.equal(mp3.includes(Buffer.from('ITUNESADVISORY', 'utf16le')), false)
  assert.equal(flac.includes('ITUNESADVISORY=1'), false)
  assert.equal(mp3.includes(Buffer.from('TRCK', 'ascii')), false)
  assert.equal(mp3.includes(Buffer.from('TPOS', 'ascii')), false)
  assert.equal(mp3.includes(Buffer.from('TYER', 'ascii')), false)
  assert.equal(mp3.includes(Buffer.from('TCON', 'ascii')), false)
  assert.equal(flac.includes('TRACKNUMBER='), false)
  assert.equal(flac.includes('DISCNUMBER='), false)
  assert.equal(flac.includes('DATE='), false)
  assert.equal(flac.includes('GENRE='), false)
})
