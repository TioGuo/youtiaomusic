import type { MusicBridge } from '../../shared/music'
import type { WindowControls } from '../../shared/window'

declare global {
  interface Window {
    music: MusicBridge
    desktopWindow: WindowControls
  }
}

export {}
