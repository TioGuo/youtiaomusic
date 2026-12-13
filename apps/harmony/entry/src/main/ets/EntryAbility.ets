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

  onWindowStageCreate(stage: window.WindowStage): void {
    AppStorage.setOrCreate('abilityContext', this.context)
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
            const topVp = Math.max(0, uiContext.px2vp(systemArea.topRect.height))
            const bottomVp = Math.max(0, uiContext.px2vp(indicatorArea.bottomRect.height))
            AppStorage.setOrCreate<number>('safeTop', topVp)
            AppStorage.setOrCreate<number>('safeBottom', bottomVp)
          } catch {
            AppStorage.setOrCreate<number>('safeTop', 38)
            AppStorage.setOrCreate<number>('safeBottom', 20)
          }
        }

        syncInsets()
        mainWindow.on('avoidAreaChange', () => {
          syncInsets()
        })
      }).catch(() => {})
    })
  }
}
