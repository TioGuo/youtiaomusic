package com.youtiaomusic.app

import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SyncEngineTest {
  @Test
  fun longQueueSelectionAndRemoteIndexMappingKeepSelectedTrack() {
    val songs = (0 until 150).map { i ->
      Song(id = i.toString(), title = "Track $i", artists = "Artist", primaryArtistId = 0L, album = "Album", cover = null, durationMs = 180_000L)
    }
    val syncTracks = songs.map { SyncProtocol.songToSync(it) }
    for (index in listOf(0, 39, 40, 59, 60, 95, 149)) {
      val (tracks40, mapped40) = SyncProtocol.syncSelection(syncTracks, index, maxCount = 40)
      assertEquals(40, tracks40.size)
      assertEquals(index.toString(), tracks40[mapped40].id)
      val (tracks60, mapped60) = SyncProtocol.syncSelection(syncTracks, index, maxCount = 60)
      assertEquals(60, tracks60.size)
      assertEquals(index.toString(), tracks60[mapped60].id)
    }
    val (staleTracks, staleIdx) = SyncProtocol.syncSelection(syncTracks, 5, syncTracks[95], maxCount = 60)
    assertEquals("95", staleTracks[staleIdx].id)
    assertEquals(97, SyncProtocol.syncQueueIndex(songs, 95, 17, "97"))
    assertEquals(-1, SyncProtocol.syncQueueIndex(songs, 96, 17, "97"))
    assertEquals(97, SyncProtocol.syncQueueIndex(songs, 95, 17))
    assertEquals(-1, SyncProtocol.syncQueueIndex(songs, 149, 16))
  }

  @Test
  fun onlyLanTargetsCanJoinOrTakeOverPlayback() {
    for (url in listOf("ws://203.0.113.1/sync", "ws://example.org/sync", "ws://10.0.0.1/relay",
      "wss://192.168.1.2/sync", "ws://user@192.168.1.2/sync", "ws://10.0.0.1:65536/sync")) {
      assertEquals(null, SyncProtocol.parseTarget(url))
      assertEquals(null, SyncProtocol.parseTarget(SyncProtocol.formatShareLink(url, "123456", "PC")))
      assertTrue(!SyncProtocol.isAllowedRedirectUrl(url))
    }
    val target = SyncProtocol.parseTarget("10.1.2.3:41826", "123456")!!
    assertEquals("ws://10.1.2.3:41826/sync?token=123456", SyncProtocol.buildConnectUrl(target.wsUrl, target.token))
  }

  @Test
  fun parseAndFormatShareLinksAndEstimatePosition() {
    val link = SyncProtocol.formatShareLink("ws://192.168.1.9:41826/sync", "482913", "Studio-PC")
    val parsed = SyncProtocol.parseTarget(link)
    assertNotNull(parsed)
    assertEquals("ws://192.168.1.9:41826/sync", parsed?.wsUrl)
    assertEquals("482913", parsed?.token)

    val state = SyncRoomStateDto(
      revision = 1,
      hostId = "h1",
      hostName = "PC",
      playing = true,
      track = SyncTrackDto("1", "Song", "Artist", "Album", null, 200_000L),
      queue = emptyList(),
      currentIndex = 0,
      positionMs = 10_000L,
      positionAtMs = 1_000_000L,
      playMode = PlayMode.LOOP,
      heartbeat = true,
      quality = AudioQuality.LOSSLESS,
      volume = 0.8f
    )
    assertEquals(12_600L, SyncProtocol.estimatePositionMs(state, 1_002_500L, 100L))
    assertEquals(10_000L, SyncProtocol.estimatePositionMs(state.copy(playing = false), 1_005_000L, 0L))
  }

  @Test
  fun hostAndClientExchangeStateTransferQualityAndHeartbeat() {
    val receivedCmds = mutableListOf<SyncCommandDto>()
    val initLatch = CountDownLatch(1)
    val cmdLatch = CountDownLatch(4)
    val host = AndroidSyncHost(
      onPeersChanged = {},
      onCommand = { cmd, _ ->
        synchronized(receivedCmds) { receivedCmds.add(cmd) }
        if (cmd.action == "playTracks") initLatch.countDown()
        cmdLatch.countDown()
      }
    )
    val client = AndroidSyncClient()
    try {
      val info = host.start("Android-Host", "654321", true, preferredPort = 0)
      assertTrue(info.port > 0)
      val stateLatch = CountDownLatch(1)
      val lastState = AtomicReference<SyncRoomStateDto?>()

      host.publishState(
        SyncRoomStateDto(
          revision = 1,
          hostId = host.hostId,
          hostName = "Android-Host",
          playing = true,
          track = SyncTrackDto("42", "Midnight", "Band", "LP", null, 180_000L),
          queue = listOf(SyncTrackDto("42", "Midnight", "Band", "LP", null, 180_000L)),
          currentIndex = 0,
          positionMs = 15_000L,
          positionAtMs = System.currentTimeMillis(),
          playMode = PlayMode.LOOP,
          heartbeat = true,
          quality = AudioQuality.HIRES,
          liked = true,
          likeSync = SyncLikeEventDto("42", true, 1),
          volume = 1f
        )
      )

      val initCmd = SyncCommandDto(
        action = "playTracks",
        positionMs = 33_000L,
        index = 0,
        mode = PlayMode.LOOP,
        tracks = listOf(SyncTrackDto("77", "Handoff", "A", "B", null, 200_000L))
      )
      val ok = client.connect(
        "ws://127.0.0.1:${info.port}/sync",
        "654321",
        "Test-Client",
        false,
        object : AndroidSyncClientListener {
          override fun onConnected(hostName: String) {}
          override fun onDisconnected(reason: String, reconnecting: Boolean) {}
          override fun onState(state: SyncRoomStateDto, clockOffsetMs: Long) {
            lastState.set(state)
            stateLatch.countDown()
          }
          override fun onMetrics(clockOffsetMs: Long, rttMs: Long) {}
        },
        initialCmd = initCmd
      )
      assertTrue(ok)
      assertTrue(stateLatch.await(4, TimeUnit.SECONDS))
      assertEquals("Midnight", lastState.get()?.track?.title)
      assertEquals(true, lastState.get()?.heartbeat)
      assertEquals(AudioQuality.HIRES, lastState.get()?.quality)
      assertEquals(true, lastState.get()?.liked)
      assertEquals(SyncLikeEventDto("42", true, 1), lastState.get()?.likeSync)
      assertTrue(initLatch.await(4, TimeUnit.SECONDS))

      client.sendCommand(SyncCommandDto("setQuality", quality = AudioQuality.LOSSLESS))
      client.sendCommand(SyncCommandDto("setHeartbeat", heartbeat = false))
      client.sendCommand(SyncCommandDto("setLike", trackId = "42", liked = false, syncedToCloud = true))
      assertTrue(cmdLatch.await(4, TimeUnit.SECONDS))
      synchronized(receivedCmds) {
        assertEquals("playTracks", receivedCmds[0].action)
        assertEquals(33_000L, receivedCmds[0].positionMs)
        assertTrue(receivedCmds.any { it.action == "setQuality" && it.quality == AudioQuality.LOSSLESS })
        assertTrue(receivedCmds.any { it.action == "setHeartbeat" && it.heartbeat == false })
        assertTrue(receivedCmds.any { it.action == "setLike" && it.trackId == "42" && it.liked == false && it.syncedToCloud == true })
      }
    } finally {
      client.dispose()
      host.dispose()
    }
  }
}
