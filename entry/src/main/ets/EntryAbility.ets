import { UIAbility } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void {
    PersistentStorage.persistProp('bilingual', true)
    PersistentStorage.persistProp('fontSizePref', 24)
    PersistentStorage.persistProp('radio', true)
    PersistentStorage.persistProp('music', true)
    PersistentStorage.persistProp('npc', true)
    PersistentStorage.persistProp('police', true)
    PersistentStorage.persistProp('sensitivity', 1)
    PersistentStorage.persistProp('gain', 1)
    PersistentStorage.persistProp('silence', -65)
    PersistentStorage.persistProp('delay', 0)
    PersistentStorage.persistProp('hold', 4)
    PersistentStorage.persistProp('colors', true)
    stage.loadContent('pages/Index').catch((err: Error) => console.error(err.message))
  }
}

