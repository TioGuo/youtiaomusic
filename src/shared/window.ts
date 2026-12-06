export type WindowAction = 'minimize' | 'toggle-maximized' | 'close'

export interface WindowControls {
  perform(action: WindowAction): Promise<void>
  isMaximized(): Promise<boolean>
  onMaximizedChange(callback: (maximized: boolean) => void): () => void
}

export const windowChannels = {
  action: 'window:action',
  status: 'window:maximized-status',
  changed: 'window:maximized-changed',
} as const
