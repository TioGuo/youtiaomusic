import { common, wantAgent } from '@kit.AbilityKit'
import { avSession } from '@kit.AVSessionKit'
import { backgroundTaskManager } from '@kit.BackgroundTasksKit'
import { artistText, mediaUrl, Song } from './Catalog'
import { PlayMode } from './UiModels'

export interface MediaRemoteCallbacks {
  onPlay: () => void
  onPause: () => void
  onNext: () => void
  onPrevious: () => void
  onSeek: (timeMs: number) => void
  onToggleFavorite: () => void
  onSetLoopMode: (mode: PlayMode) => void
}

function toAvLoopMode(mode: PlayMode): avSession.LoopMode {
  if (mode === 'sequential') return avSession.LoopMode.LOOP_MODE_SEQUENCE
  if (mode === 'repeat') return avSession.LoopMode.LOOP_MODE_SINGLE
  if (mode === 'shuffle') return avSession.LoopMode.LOOP_MODE_SHUFFLE
  return avSession.LoopMode.LOOP_MODE_LIST
}

function fromAvLoopMode(mode: avSession.LoopMode): PlayMode {
  if (mode === avSession.LoopMode.LOOP_MODE_SEQUENCE) return 'sequential'
  if (mode === avSession.LoopMode.LOOP_MODE_SINGLE) return 'repeat'
  if (mode === avSession.LoopMode.LOOP_MODE_SHUFFLE) return 'shuffle'
  return 'loop'
}

export class BackgroundMediaController {
  private session?: avSession.AVSession
  private context?: common.UIAbilityContext
  private bgRunning: boolean = false
  private playbackBg: boolean = false
  private recordingBg: boolean = false
  private lastFavorite: boolean = false
  private lastLoopMode: avSession.LoopMode = avSession.LoopMode.LOOP_MODE_LIST
  private lastPlaying: boolean = false
  private lastElapsedMs: number = 0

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
      session.on('toggleFavorite', () => { callbacks.onToggleFavorite() })
      session.on('setLoopMode', (mode: avSession.LoopMode) => { callbacks.onSetLoopMode(fromAvLoopMode(mode)) })
      try {
        const wantAgentInfo: wantAgent.WantAgentInfo = {
          wants: [{
            bundleName: context.abilityInfo.bundleName,
            abilityName: context.abilityInfo.name
          }],
          actionType: wantAgent.OperationType.START_ABILITY,
          requestCode: 0,
          actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
        }
        const agent = await wantAgent.getWantAgent(wantAgentInfo)
        await session.setLaunchAbility(agent)
      } catch {
        // Launch ability binding is optional.
      }
      await session.activate()
    } catch {
      this.session = undefined
    }
  }

  private async buildLaunchAgent(): Promise<wantAgent.WantAgent | undefined> {
    if (!this.context) return undefined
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
    return await wantAgent.getWantAgent(wantAgentInfo)
  }

  private async syncBackgroundModes(): Promise<void> {
    if (!this.context) return
    const modes: string[] = []
    if (this.playbackBg) modes.push('audioPlayback')
    if (this.recordingBg) modes.push('audioRecording')
    if (modes.length === 0) {
      if (!this.bgRunning) return
      try {
        await backgroundTaskManager.stopBackgroundRunning(this.context)
      } catch {
        // Ignore stop error.
      } finally {
        this.bgRunning = false
      }
      return
    }
    try {
      if (this.bgRunning) {
        try {
          await backgroundTaskManager.updateBackgroundRunning(this.context, modes)
          return
        } catch {
          try { await backgroundTaskManager.stopBackgroundRunning(this.context) } catch {}
          this.bgRunning = false
        }
      }
      const agent = await this.buildLaunchAgent()
      if (!agent) return
      try {
        await backgroundTaskManager.startBackgroundRunning(this.context, modes, agent)
      } catch {
        const primary = this.recordingBg
          ? backgroundTaskManager.BackgroundMode.AUDIO_RECORDING
          : backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK
        await backgroundTaskManager.startBackgroundRunning(this.context, primary, agent)
      }
      this.bgRunning = true
    } catch {
      // Background task may not be available in all preview environments.
    }
  }

  async startBackgroundTask(): Promise<void> {
    this.playbackBg = true
    await this.syncBackgroundModes()
  }

  async stopBackgroundTask(): Promise<void> {
    this.playbackBg = false
    await this.syncBackgroundModes()
  }

  async startRecordingTask(): Promise<void> {
    this.recordingBg = true
    await this.syncBackgroundModes()
  }

  async stopRecordingTask(): Promise<void> {
    this.recordingBg = false
    await this.syncBackgroundModes()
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

  async updatePlaybackState(
    playing: boolean,
    elapsedMs: number,
    isFavorite?: boolean,
    playMode?: PlayMode
  ): Promise<void> {
    this.lastPlaying = playing
    this.lastElapsedMs = Math.max(0, Math.floor(elapsedMs))
    if (isFavorite !== undefined) this.lastFavorite = isFavorite
    if (playMode !== undefined) this.lastLoopMode = toAvLoopMode(playMode)
    if (!this.session) return
    try {
      const state: avSession.AVPlaybackState = {
        state: playing
          ? avSession.PlaybackState.PLAYBACK_STATE_PLAY
          : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        position: {
          elapsedTime: this.lastElapsedMs,
          updateTime: Date.now()
        },
        speed: playing ? 1.0 : 0.0,
        isFavorite: this.lastFavorite,
        loopMode: this.lastLoopMode
      }
      await this.session.setAVPlaybackState(state)
    } catch {
      // Ignore state error.
    }
  }

  async syncFavoriteAndMode(isFavorite: boolean, playMode: PlayMode): Promise<void> {
    await this.updatePlaybackState(this.lastPlaying, this.lastElapsedMs, isFavorite, playMode)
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
