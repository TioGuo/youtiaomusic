import { common, wantAgent } from '@kit.AbilityKit'
import { avSession } from '@kit.AVSessionKit'
import { backgroundTaskManager } from '@kit.BackgroundTasksKit'
import { artistText, mediaUrl, Song } from './Catalog'

export interface MediaRemoteCallbacks {
  onPlay: () => void
  onPause: () => void
  onNext: () => void
  onPrevious: () => void
  onSeek: (timeMs: number) => void
}

export class BackgroundMediaController {
  private session?: avSession.AVSession
  private context?: common.UIAbilityContext
  private bgRunning: boolean = false

  async init(context: common.UIAbilityContext, callbacks: MediaRemoteCallbacks): Promise<void> {
    this.context = context
    try {
      const session = await avSession.createAVSession(context, 'YoutiaoMusicSession', 'audio')
      this.session = session
      session.on('play', () => { callbacks.onPlay() })
      session.on('pause', () => { callbacks.onPause() })
      session.on('playNext', () => { callbacks.onNext() })
      session.on('playPrevious', () => { callbacks.onPrevious() })
      session.on('seek', (time: number) => { callbacks.onSeek(time) })
      await session.activate()
    } catch {
      this.session = undefined
    }
  }

  async startBackgroundTask(): Promise<void> {
    if (this.bgRunning || !this.context) return
    try {
      const wantAgentInfo: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: this.context.abilityInfo.bundleName,
            abilityName: this.context.abilityInfo.name
          }
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      }
      const agent = await wantAgent.getWantAgent(wantAgentInfo)
      await backgroundTaskManager.startBackgroundRunning(
        this.context,
        backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK,
        agent
      )
      this.bgRunning = true
    } catch {
      // Background task may not be available in all preview environments.
    }
  }

  async stopBackgroundTask(): Promise<void> {
    if (!this.bgRunning || !this.context) return
    try {
      await backgroundTaskManager.stopBackgroundRunning(this.context)
    } catch {
      // Ignore stop error.
    } finally {
      this.bgRunning = false
    }
  }

  async updateMetadata(song: Song, durationMs: number): Promise<void> {
    if (!this.session) return
    try {
      const metadata: avSession.AVMetadata = {
        assetId: String(song.id),
        title: song.name,
        artist: artistText(song),
        album: song.al.name,
        mediaImage: mediaUrl(song.al.picUrl, 400),
        duration: Math.max(durationMs, song.dt, 1)
      }
      await this.session.setAVMetadata(metadata)
    } catch {
      // Ignore metadata error.
    }
  }

  async updatePlaybackState(playing: boolean, elapsedMs: number): Promise<void> {
    if (!this.session) return
    try {
      const state: avSession.AVPlaybackState = {
        state: playing
          ? avSession.PlaybackState.PLAYBACK_STATE_PLAY
          : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        position: {
          elapsedTime: Math.max(0, Math.floor(elapsedMs)),
          updateTime: Date.now()
        },
        speed: playing ? 1.0 : 0.0
      }
      await this.session.setAVPlaybackState(state)
    } catch {
      // Ignore state error.
    }
  }

  async destroy(): Promise<void> {
    await this.stopBackgroundTask()
    if (this.session) {
      try {
        await this.session.destroy()
      } catch {
        // Ignore destroy error.
      }
      this.session = undefined
    }
  }
}
