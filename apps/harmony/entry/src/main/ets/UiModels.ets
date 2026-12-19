import { Song } from './Catalog'
import { ThemeMode } from './Storage'

export type PlayMode = 'sequential' | 'loop' | 'repeat' | 'shuffle'

export interface TabItem {
  index: number
  label: string
  icon: Resource
  activeIcon: Resource
}

export class SongListDataSource implements IDataSource {
  private items: Song[] = []
  private listeners: DataChangeListener[] = []

  setData(next: Song[]): void {
    this.items = next
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded()
    }
  }

  getDataList(): Song[] {
    return this.items
  }

  totalCount(): number {
    return this.items.length
  }

  getData(index: number): Song {
    return this.items[index]
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener)
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx = this.listeners.indexOf(listener)
    if (idx >= 0) {
      this.listeners.splice(idx, 1)
    }
  }
}

export interface SleepOption {
  key: string
  label: string
}

export const SLEEP_OPTIONS: SleepOption[] = [
  { key: 'off', label: '关闭' },
  { key: '15', label: '15分' },
  { key: '30', label: '30分' },
  { key: '60', label: '60分' },
  { key: 'track', label: '本首后' }
]

export interface FadeOption {
  sec: number
  label: string
}

export const FADE_OPTIONS: FadeOption[] = [
  { sec: 0, label: '关闭' },
  { sec: 2, label: '2秒' },
  { sec: 4, label: '4秒' },
  { sec: 6, label: '6秒' }
]

export interface SpeedOption {
  rate: number
  label: string
}

export const SPEED_OPTIONS: SpeedOption[] = [
  { rate: 0.75, label: '0.75x' },
  { rate: 1.0, label: '1.0x' },
  { rate: 1.25, label: '1.25x' },
  { rate: 1.5, label: '1.5x' }
]

export interface ThemeOption {
  key: ThemeMode
  label: string
}

export const THEME_OPTIONS: ThemeOption[] = [
  { key: 'system', label: '跟随系统' },
  { key: 'light', label: '浅色' },
  { key: 'dark', label: '深色' }
]

export const HOME_FILTERS: string[] = ['全部', '推荐歌单', '热门榜单', '新歌速递']
