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
