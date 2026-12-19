package com.youtiaomusic.app

import java.nio.charset.StandardCharsets
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AudioTaggerTest {
  @Test
  fun embedMp3WritesId3HeaderAndPreservesAudioFrames() {
    val frames = byteArrayOf(0xFF.toByte(), 0xFB.toByte(), 0x90.toByte(), 0x64, 0x01, 0x02, 0x03)
    val tagged = AudioTagger.embed(frames, "mp3", AudioTagger.TagMeta("夜曲", "周杰伦", "十一月的萧邦", null))
    assertEquals("ID3", String(tagged, 0, 3, StandardCharsets.US_ASCII))
    val payloadText = String(tagged, StandardCharsets.ISO_8859_1)
    assertTrue(payloadText.contains("TIT2"))
    assertTrue(payloadText.contains("TPE1"))
    assertTrue(payloadText.contains("TALB"))
    assertArrayEquals(frames, tagged.copyOfRange(tagged.size - frames.size, tagged.size))
  }

  @Test
  fun embedFlacWritesVorbisCommentAndPreservesStreamInfo() {
    val streamInfo = ByteArray(34) { (it + 1).toByte() }
    val audioTail = byteArrayOf(0xFF.toByte(), 0xF8.toByte(), 0x55, 0xAA.toByte())
    val raw = ByteArray(4 + 4 + 34 + audioTail.size)
    "fLaC".toByteArray(StandardCharsets.US_ASCII).copyInto(raw, 0)
    raw[4] = 0x80.toByte() // last metadata block, type 0 (STREAMINFO)
    raw[5] = 0
    raw[6] = 0
    raw[7] = 34
    streamInfo.copyInto(raw, 8)
    audioTail.copyInto(raw, 42)

    val tagged = AudioTagger.embed(raw, "flac", AudioTagger.TagMeta("晴天", "周杰伦", "叶惠美", null))
    assertEquals("fLaC", String(tagged, 0, 4, StandardCharsets.US_ASCII))
    assertEquals(0, tagged[4].toInt() and 0x7F)
    assertArrayEquals(streamInfo, tagged.copyOfRange(8, 42))
    val utf8 = String(tagged, StandardCharsets.UTF_8)
    assertTrue(utf8.contains("TITLE=晴天"))
    assertTrue(utf8.contains("ARTIST=周杰伦"))
    assertTrue(utf8.contains("ALBUM=叶惠美"))
    assertArrayEquals(audioTail, tagged.copyOfRange(tagged.size - audioTail.size, tagged.size))
  }

  @Test
  fun embedLeavesUnknownExtensionsUntouched() {
    val raw = byteArrayOf(1, 2, 3, 4, 5)
    assertArrayEquals(raw, AudioTagger.embed(raw, "m4a", AudioTagger.TagMeta("A", "B", "C", null)))
  }
}
