package com.youtiaomusic.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CatalogLyricsTest {
  @Test
  fun parseTtmlExtractsWordsDuetsTranslationAndRomanization() {
    val xml = """
      <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
        <body>
          <div>
            <p begin="00:01.000" end="00:04.500" ttm:agent="v1">
              <span begin="00:01.000" end="00:02.000">Hello </span>
              <span begin="00:02.000" end="00:03.500">World</span>
              <span ttm:role="x-translation">你好世界</span>
              <span ttm:role="x-roman">ni hao</span>
            </p>
            <p begin="00:05.000" end="00:08.000" ttm:agent="v2">
              <span begin="00:05.000" end="00:07.500">Reply</span>
            </p>
          </div>
        </body>
      </tt>
    """.trimIndent()

    val lines = Catalog.parseTtmlLyrics(xml)
    assertEquals(2, lines.size)
    assertEquals("Hello World", lines[0].text)
    assertEquals("你好世界", lines[0].translation)
    assertEquals("ni hao", lines[0].romanization)
    assertEquals("v1", lines[0].agent)
    assertEquals(2, lines[0].words.size)
    assertEquals(1000L, lines[0].words[0].startMs)
    assertEquals("v2", lines[1].agent)
    assertEquals(0, Catalog.activeLyricIndex(lines, 1500L))
    assertEquals(1, Catalog.activeLyricIndex(lines, 5200L))
  }

  @Test
  fun parseTtmlSeparatesNestedBackgroundVocalsWithoutDroppingFirstWord() {
    val xml = """
      <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
        <body><div>
          <p begin="00:17.127" end="00:24.608" ttm:agent="v1">
            <span begin="00:17.127" end="00:17.309">鞋</span><span begin="00:20.734" end="00:21.063">泞</span>
            <span ttm:role="x-bg"><span begin="00:21.738" end="00:21.963">伤</span><span begin="00:21.963" end="00:22.211">口</span><span begin="00:22.211" end="00:22.457">还</span><span begin="00:22.457" end="00:22.799">在</span></span>
          </p>
        </div></body>
      </tt>
    """.trimIndent()
    val lines = Catalog.parseTtmlLyrics(xml)
    assertEquals(2, lines.size)
    assertEquals("鞋泞", lines[0].text)
    assertEquals(false, lines[0].isBackground)
    assertEquals(21063L, lines[0].endMs)
    assertEquals("伤口还在", lines[1].text)
    assertEquals(true, lines[1].isBackground)
    assertEquals(21738L, lines[1].timeMs)
    assertEquals(4, lines[1].words.size)
    assertEquals("伤", lines[1].words[0].text)
  }

  @Test
  fun parseTimedLrcAlignsTranslations() {
    val lrc = "[00:10.00]First line\n[00:15.50]Second line"
    val trans = "[00:10.05]第一句\n[00:15.45]第二句"
    val base = Catalog.parseTimedLrc(lrc).map { (t, s) -> LyricLine(t, t + 4000L, s) }
    val aligned = Catalog.alignExtra(base, Catalog.parseTimedLrc(trans), true)
    assertTrue(aligned.size == 2)
    assertEquals("第一句", aligned[0].translation)
    assertEquals("第二句", aligned[1].translation)
  }
}
