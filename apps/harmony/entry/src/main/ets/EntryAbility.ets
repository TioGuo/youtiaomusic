import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void {
    AppStorage.setOrCreate('abilityContext', this.context)

    stage.loadContent('pages/Index', () => {
      stage.getMainWindow().then((mainWindow: window.Window) => {
        mainWindow.setWindowLayoutFullScreen(true).catch(() => {})
        mainWindow.setWindowSystemBarProperties({
          statusBarColor: '#00000000',
          statusBarContentColor: '#FFFFFF',
          navigationBarColor: '#00000000',
          navigationBarContentColor: '#FFFFFF',
          isStatusBarLightIcon: true,
          isNavigationBarLightIcon: true
        }).catch(() => {})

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
