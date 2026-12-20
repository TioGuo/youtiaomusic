import { Configuration, ConfigurationConstant, UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'

export function applyWindowBarTheme(mainWindow: window.Window | undefined, isDark: boolean): void {
  if (!mainWindow) return
  mainWindow.setWindowSystemBarProperties({
    statusBarColor: '#00000000',
    statusBarContentColor: isDark ? '#FFFFFF' : '#16161A',
    navigationBarColor: '#00000000',
    navigationBarContentColor: isDark ? '#FFFFFF' : '#16161A',
    isStatusBarLightIcon: isDark,
    isNavigationBarLightIcon: isDark
  }).catch(() => {})
}

export default class EntryAbility extends UIAbility {
  private mainWindow?: window.Window

  onConfigurationUpdate(newConfig: Configuration): void {
    const isSystemDark = newConfig.colorMode !== ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
    AppStorage.setOrCreate<boolean>('systemDark', isSystemDark)
  }

  onForeground(): void {
    AppStorage.setOrCreate<boolean>('appInForeground', true)
    AppStorage.setOrCreate<number>('appForegroundTick', Date.now())
  }

  onBackground(): void {
    AppStorage.setOrCreate<boolean>('appInForeground', false)
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    AppStorage.setOrCreate('abilityContext', this.context)
    AppStorage.setOrCreate<boolean>('appInForeground', true)
    AppStorage.setOrCreate<number>('appForegroundTick', Date.now())
    const isSystemDark = this.context.config.colorMode !== ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
    AppStorage.setOrCreate<boolean>('systemDark', isSystemDark)

    stage.loadContent('pages/Index', () => {
      stage.getMainWindow().then((mainWindow: window.Window) => {
        this.mainWindow = mainWindow
        AppStorage.setOrCreate<window.Window>('mainWindow', mainWindow)
        mainWindow.setWindowLayoutFullScreen(true).catch(() => {})
        applyWindowBarTheme(mainWindow, isSystemDark)

        const syncInsets = (): void => {
          try {
            const uiContext = mainWindow.getUIContext()
            const systemArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM)
            const indicatorArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR)
            const cutoutArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT)
            const winWidthPx = mainWindow.getWindowProperties().windowRect.width
            const topPx = Math.max(systemArea.topRect.height, cutoutArea.topRect.height)
            const bottomPx = Math.max(indicatorArea.bottomRect.height, cutoutArea.bottomRect.height)
            const leftPx = cutoutArea.leftRect.width > 0
              ? (cutoutArea.leftRect.left + cutoutArea.leftRect.width)
              : systemArea.leftRect.width
            const rightPx = cutoutArea.rightRect.width > 0
              ? Math.max(cutoutArea.rightRect.width, winWidthPx > 0 ? (winWidthPx - cutoutArea.rightRect.left) : 0)
              : systemArea.rightRect.width
            AppStorage.setOrCreate<number>('safeTop', Math.max(0, uiContext.px2vp(topPx)))
            AppStorage.setOrCreate<number>('safeBottom', Math.max(0, uiContext.px2vp(bottomPx)))
            AppStorage.setOrCreate<number>('safeLeft', Math.max(0, uiContext.px2vp(leftPx)))
            AppStorage.setOrCreate<number>('safeRight', Math.max(0, uiContext.px2vp(rightPx)))
          } catch {
            AppStorage.setOrCreate<number>('safeTop', 38)
            AppStorage.setOrCreate<number>('safeBottom', 20)
            AppStorage.setOrCreate<number>('safeLeft', 0)
            AppStorage.setOrCreate<number>('safeRight', 0)
          }
        }

        syncInsets()
        mainWindow.on('avoidAreaChange', () => {
          syncInsets()
        })
        mainWindow.on('windowSizeChange', () => {
          syncInsets()
        })
      }).catch(() => {})
    })
  }
}
