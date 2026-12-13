package com.youtiaomusic.app

import androidx.media3.common.AudioAttributes
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

class PlaybackService : MediaSessionService() {
  companion object {
    // Both players and the session are owned by the application's main looper.
    var current: PlaybackService? = null
      private set
  }

  fun promote(next: ExoPlayer): Boolean {
    val active = session ?: return false
    val old = active.player
    active.setPlayer(next)
    old.release()
    next.setAudioAttributes(AudioAttributes.DEFAULT, true)
    return true
  }

  private var session: MediaSession? = null

  override fun onCreate() {
    super.onCreate()
    val player = ExoPlayer.Builder(this)
      .setAudioAttributes(AudioAttributes.DEFAULT, true)
      .setHandleAudioBecomingNoisy(true)
      .build()
    session = MediaSession.Builder(this, player).build()
    current = this
  }

  override fun onGetSession(controllerInfo: MediaSession.ControllerInfo) = session

  override fun onDestroy() {
    current = null
    session?.run {
      player.release()
      release()
    }
    session = null
    super.onDestroy()
  }
}
