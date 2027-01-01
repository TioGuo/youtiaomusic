import assert from 'node:assert/strict'
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import test from 'node:test'
import { File, ReadStyle } from 'node-taglib-sharp'
import { extractAlbumGenres, extractWikiGenres, parseTagPositiveInt, writeSongTags, yearFromPublishTime } from '../src/main/song-tags-core.ts'

function minimalMp3Bytes(): Buffer {
  // Valid MPEG-1 Layer III 128 kbps 44.1 kHz frame header (417 bytes)
  const frame = Buffer.alloc(417, 0)
  frame[0] = 0xff
  frame[1] = 0xfb
  frame[2] = 0x90
  frame[3] = 0x00
  return Buffer.concat([frame, frame])
}

function minimalFlacBytes(): Buffer {
  const streamInfo = Buffer.alloc(34, 0)
  streamInfo.writeUInt16BE(4096, 0)
  streamInfo.writeUInt16BE(4096, 2)
  // 44100 Hz (20 bits), 2 channels (3 bits: 1), 16 bps (5 bits: 15), 0 samples
  streamInfo[10] = 0x0a
  streamInfo[11] = 0xc4
  streamInfo[12] = 0x42
  streamInfo[13] = 0xf0
  return Buffer.concat([
    Buffer.from('fLaC', 'ascii'),
    Buffer.from([0x80, 0x00, 0x00, 34]),
    streamInfo,
  ])
}

test('extractWikiGenres, extractAlbumGenres, and yearFromPublishTime parse NetEase metadata accurately', () => {
  const wiki = {
    data: {
      blocks: [
        {
          code: 'SONG_PLAY_ABOUT_SONG_BASIC',
          creatives: [
            {
              creativeType: 'songTag',
              resources: [
                { uiElement: { mainTitle: { title: '流行-华语流行' } } },
                { uiElement: { mainTitle: { title: '流行-华语流行' } } },
              ],
              uiElement: { textLinks: [{ text: '民谣' }] },
            },
            {
              creativeType: 'songBizTag',
              resources: [{ uiElement: { mainTitle: { title: '忽略推荐标签' } } }],
            },
          ],
        },
      ],
    },
  }
  assert.deepEqual(extractWikiGenres(wiki), ['流行-华语流行', '民谣'])
  assert.deepEqual(extractAlbumGenres({ tags: '摇滚，独立/摇滚' }), ['摇滚', '独立'])
  // 2024-01-01 00:00:00+08:00 is 2023-12-31T16:00:00Z -> must resolve to 2024
  assert.equal(yearFromPublishTime(Date.parse('2023-12-31T16:00:00.000Z')), 2024)
  assert.equal(yearFromPublishTime(0), 0)
  assert.equal(parseTagPositiveInt('01'), 1)
  assert.equal(parseTagPositiveInt('3/12'), 3)
  assert.equal(parseTagPositiveInt('CD2'), 0)
})

test('writeSongTags writes track number, disc number, year, and genres to MP3 and FLAC without overwriting existing tags', () => {
  const dir = mkdtempSync(join(tmpdir(), 'youtiaomusic-tags-'))
  try {
    const metadata = {
      track: {
        id: '186016',
        title: '晴天',
        artists: [{ id: '6452', name: '周杰伦' }],
        album: '叶惠美',
        durationMs: 269000,
        cover: null,
        explicit: true,
      },
      title: '晴天',
      artists: ['周杰伦'],
      albumArtists: ['周杰伦'],
      trackNumber: 3,
      disc: 1,
      year: 2003,
      genres: ['流行-华语流行'],
      cover: null,
    }

    for (const [ext, bytes] of [['mp3', minimalMp3Bytes()], ['flac', minimalFlacBytes()]] as const) {
      const target = join(dir, `sample.${ext}.part`)
      writeFileSync(target, bytes)
      const changed = writeSongTags(target, ext, metadata)
      assert.equal(changed, true)

      const parsed = File.createFromPath(target, `taglib/${ext}`, ReadStyle.None)
      try {
        assert.equal(parsed.tag.title, '晴天')
        assert.equal(parsed.tag.track, 3)
        assert.equal(parsed.tag.disc, 1)
        assert.equal(parsed.tag.year, 2003)
        assert.deepEqual(parsed.tag.genres, ['流行-华语流行'])
      } finally {
        parsed.dispose()
      }

      // Second run must not overwrite already populated fields
      const changedAgain = writeSongTags(target, ext, { ...metadata, trackNumber: 9, disc: 2, year: 2026, genres: ['电子'] })
      assert.equal(changedAgain, false)
    }
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})
