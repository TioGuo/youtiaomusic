import type { MusicApi } from '../../shared/music'

declare global {
  interface Window {
    music: MusicApi
  }
}

export {}
