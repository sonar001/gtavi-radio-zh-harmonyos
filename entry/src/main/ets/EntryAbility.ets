import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void {
    this.loadWindow(stage).catch((err: Error) => console.error(err.message))
  }

  private async loadWindow(stage: window.WindowStage): Promise<void> {
    const main = stage.getMainWindowSync()
    try {
      await main.setWindowLayoutFullScreen(false)
      await main.setWindowSystemBarProperties({
        statusBarColor: '#00000000', navigationBarColor: '#00000000',
        statusBarContentColor: '#FFFFFF', navigationBarContentColor: '#FFFFFF'
      })
    } catch (err) {
      console.warn('System bar styling unavailable', (err as Error).message)
    }
    await stage.loadContent('pages/Index')
    main.setWindowBackgroundColor('#110A20')
  }
}

