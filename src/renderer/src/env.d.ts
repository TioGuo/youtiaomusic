import type { MusicApi } from '../../shared/music'
import type { WindowControls } from '../../shared/window'

declare global {
  interface Window {
    music: MusicApi
    desktopWindow: WindowControls
  }
}

export {}
