import { privacyManager } from '@kit.AppGalleryKit'
import { Lan } from '../Lan'
import { fileIo as fs, picker } from '@kit.CoreFileKit'
import { taskpool } from '@kit.ArkTS'
import { abilityAccessCtrl, bundleManager, common } from '@kit.AbilityKit'
import { BusinessError } from '@kit.BasicServicesKit'
import { window } from '@kit.ArkUI'
import { readText, loadTrack, Library, Track, Options } from '../Library'
import { Microphone, Match } from '../Microphone'
import { scan } from 'libradio.so'

const AUTHOR = 'https://github.com/sonar001'
const REPOSITORY = AUTHOR + '/gtavi-radio-zh-harmonyos'

interface Hit { lib: number; id: number; pos: number; time: number }
interface Line { time: number; zh: string; en: string }

// GTA VI 标志中的霓虹洋红，用于识别设置里的按钮与滑块
const GTA6_PINK = '#FF4CB9'
const GTA6_INK = '#280A25'
// A hidden gesture bar can report zero inset on unfolded devices.
// Huawei requires at least 28 vp below fixed buttons even in that state.
const MIN_BUTTON_CLEARANCE_VP = 32

@Concurrent
function analyze(path: string, uri: string): string {
  const file = fs.openSync(uri, fs.OpenMode.READ_ONLY)
  try {
    const size = fs.statSync(file.fd).size
    if (size < 44 || size > 12 * 1024 * 1024) {
      throw new Error('请选择 3 至 60 秒的 WAV 文件')
    }
    const wav = new ArrayBuffer(size)
    if (fs.readSync(file.fd, wav) !== size) {
      throw new Error('录音读取不完整，请先保存到本机')
    }
    return scan(path, wav)
  } finally {
    fs.closeSync(file)
  }
}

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

// Keep interactive content in ArkUI's safe area. Only the backdrop bleeds into the bars.
@Styles
function fullPage() {
  .width('100%').height('100%')
    .transition(TransitionEffect.OPACITY.animation({ duration: 420, curve: Curve.Linear }))
}

@Entry
@Component
struct Index {
  @State guide: boolean = false
  private version: string = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT).versionName
  @State busy: boolean = false
  @State status: string = '电台 · 音乐 · NPC · 警用电台'
  @State title: string = ''
  @State lines: Line[] = []

  async run(): Promise<void> {
    if (this.busy || !this.canProcessAudio()) return
    this.busy = true
    try {
      const context = this.getUIContext().getHostContext()!
      const options = new picker.DocumentSelectOptions()
      options.maxSelectNumber = 1
      const files = await new picker.DocumentViewPicker(context).select(options)
      if (!files.length) return
      this.status = '正在匹配录音…'
      this.title = ''
      this.lines = []
      const path = await this.library.prepare(this.options(), (s: string) => { this.status = s })
      this.status = '正在匹配录音…'
      const json = await taskpool.execute(analyze, path, files[0]) as string
      const hits = JSON.parse(json) as Hit[]
      if (hits.length === 0) {
        this.status = '没有匹配到节目，请换一段清晰录音'
        return
      }
      const lines: Line[] = []
      let segments = 0
      let station = ''
      for (let i = 0; i < hits.length;) {
        const first = hits[i++]
        const start = first.pos - first.time
        let end = first.pos
        while (i < hits.length) {
          const next = hits[i]
          if (next.lib !== first.lib || next.id !== first.id) break
          // A coasting tracker repeats its last position without new audio evidence.
          if (next.pos === hits[i - 1].pos) {
            i++
            continue
          }
          if (Math.abs(next.pos - next.time - start) > 1) break
          end = Math.max(end, next.pos)
          i++
        }
        const track = await loadTrack(context, first.lib, first.id)
        if (segments === 0) {
          this.kind = first.lib
          this.title = track.title
          station = track.station || '电台'
        }
        segments++
        for (const cue of track.cues) {
          if (cue.end <= start || cue.start > end) continue
          const time = Math.max(0, cue.start - start)
          if (lines.some((line: Line) => Math.abs(line.time - time) < 0.05 &&
            line.zh === cue.zh && line.en === cue.en)) continue
          lines.push({ time: time, zh: cue.zh, en: cue.en })
        }
      }
      if (segments > 1) this.title = '录音识别结果'
      this.lines = lines.sort((a: Line, b: Line) => a.time - b.time)
      this.status = (segments > 1 ? segments + ' 个片段' : station) +
        (lines.length ? '  ·  ' + lines.length + ' 条字幕' : '  ·  此段暂无字幕')
    } catch (err) {
      this.status = (err as Error).message || '读取失败，请重新选择录音'
    } finally {
      await this.library.close()
      this.busy = false
    }
  }

  @State live: boolean = false
  @State volume: number = 0
  @StorageLink('bilingual') bilingual: boolean = true
  @StorageLink('fontSizePref') captionSize: number = 24
  @State history: Line[] = []
  @State reviewing: boolean = false
  private timer: number = -1
  private anchor: number = 0
  private received: number = 0
  private lastCue: string = ''
  private mic?: Microphone
  private cached?: Track
  private trackKey: string = ''
  private epoch: number = 0
  private silent: number = 0
  private display?: window.Window

  private lan: Lan = new Lan()
  @State web: boolean = false
  @State target: string = ''
  @State address: string = ''
  @State debugInfo: boolean = false
  @State diagnostic: string = ''
  private library: Library = new Library(this.getUIContext().getHostContext()!)
  @State wide: boolean = false
  @State rotationMode: window.Orientation = window.Orientation.PORTRAIT
  @State rotationReady: boolean = false
  @State rotationPending: boolean = false
  @State rotationHint: string = ''
  private rotationHintTimer: number = -1

  @State controls: boolean = true
  @State about: boolean = false
  @State documentTitle: string = ''
  @State documentText: string = ''
  @State settings: boolean = false
  @State kind: number = 0
  private hideTimer: number = -1
  private holdUntil: number = 0
  @StorageLink('radio') radio: boolean = true
  @StorageLink('music') music: boolean = true
  @StorageLink('npc') npc: boolean = true
  @StorageLink('police') police: boolean = true
  @StorageLink('sensitivity') sensitivity: number = 1
  @StorageLink('gain') gain: number = 1
  @StorageLink('silence') silence: number = -65
  @StorageLink('delay') delay: number = 0
  @StorageLink('hold') hold: number = 4
  @StorageLink('colors') colors: boolean = true

  private options(): Options {
    return { enabled: [this.radio, this.music, this.npc, this.police],
      sensitivity: this.sensitivity, gain: this.gain, silence: this.silence }
  }

  private canProcessAudio(): boolean {
    try {
      const results = privacyManager.getAppPrivacyResult()
      if (results.some(item => item.type === privacyManager.AppPrivacyType.PRIVACY_AGREEMENT) &&
        results.every(item => item.result === privacyManager.AppPrivacyResultType.FULL_MODE_AGREED)) {
        return true
      }
      this.status = '请先在系统隐私声明中完成同意，再使用音频识别'
    } catch (error) {
      // Developer and sideloaded builds can run without a hosted declaration.
      if ((error as BusinessError).code === 1006700003) return true
      this.status = '暂时无法确认系统隐私声明的签署状态，请稍后重试'
    }
    return false
  }

  @State safeTop: number = 36
  @State safeBottom: number = 24
  @State safeLeft: number = 0
  @State safeRight: number = 0

  private refreshInsets = (): void => {
    const win = this.display
    if (!win) return
    try {
      const system = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM)
      const cutout = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT)
      const nav = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR)
      const ui = this.getUIContext()
      this.safeTop = ui.px2vp(Math.max(system.topRect.height, cutout.topRect.height))
      this.safeBottom = ui.px2vp(Math.max(system.bottomRect.height, cutout.bottomRect.height, nav.bottomRect.height))
      this.safeLeft = ui.px2vp(Math.max(system.leftRect.width, cutout.leftRect.width, nav.leftRect.width))
      this.safeRight = ui.px2vp(Math.max(system.rightRect.width, cutout.rightRect.width, nav.rightRect.width))
    } catch {
      console.warn('Window insets unavailable')
    }
  }

  aboutToAppear(): void {
    window.getLastWindow(this.getUIContext().getHostContext()!).then((win: window.Window) => {
      this.display = win
      this.refreshInsets()
      win.on('avoidAreaChange', this.refreshInsets)
      if (this.wide) this.updateBars()
      this.rotationReady = true
      this.orientation(window.Orientation.PORTRAIT)
    }).catch(() => { this.status = '窗口初始化失败' })
  }

  private async orientation(mode: window.Orientation, feedback: string = ''): Promise<void> {
    if (!this.display || this.rotationPending) return
    this.rotationPending = true
    try {
      await this.display.setPreferredOrientation(mode)
      this.rotationMode = mode
      if (feedback) this.showRotationHint(feedback)
    } catch {
      this.showRotationHint('无法切换屏幕方向，请退出分屏后重试')
    } finally {
      this.rotationPending = false
    }
  }

  private toggleAutoRotation(): void {
    if (this.rotationMode !== window.Orientation.AUTO_ROTATION) {
      this.orientation(window.Orientation.AUTO_ROTATION, '自动旋转已开启，转动手机即可切换横竖屏')
      return
    }
    const mode = this.wide ? window.Orientation.LANDSCAPE : window.Orientation.PORTRAIT
    this.orientation(mode, this.wide ? '自动旋转已关闭，保持横屏' : '自动旋转已关闭，保持竖屏')
  }

  private showRotationHint(message: string): void {
    clearTimeout(this.rotationHintTimer)
    this.rotationHint = message
    this.wake()
    this.rotationHintTimer = setTimeout(() => { this.rotationHint = '' }, 3000)
  }

  private async layout(wide: boolean): Promise<void> {
    if (this.wide === wide) return
    this.wide = wide
    this.wake()
    await this.updateBars()
    this.refreshInsets()
  }

  private async updateBars(): Promise<void> {
    try {
      await this.display?.setWindowSystemBarEnable(this.wide ? [] : ['status', 'navigation'])
    } catch {
      this.status = '当前设备不支持隐藏系统栏'
    }
  }

  private wake(): void {
    clearTimeout(this.hideTimer)
    this.controls = true
    if (this.wide && this.live && !this.reviewing) {
      this.hideTimer = setTimeout(() => { this.controls = false }, 3500)
    }
  }

  onBackPress(): boolean {
    if (this.documentTitle) {
      this.documentTitle = ''
      this.documentText = ''
      return true
    }
    if (this.guide) { this.guide = false; return true }
    if (this.about) { this.about = false; return true }
    if (this.settings) {
      if (!this.radio && !this.music && !this.npc && !this.police) this.radio = true
      this.settings = false
      return true
    }
    if (this.reviewing) { this.reviewing = false; this.wake(); return true }
    if (this.wide) { this.orientation(window.Orientation.PORTRAIT); return true }
    return false
  }

  onPageHide(): void {
    this.epoch++
    if (this.mic) this.stop('已暂停，点击继续监听')
  }

  aboutToDisappear(): void {
    this.display?.off('avoidAreaChange', this.refreshInsets)
    clearTimeout(this.rotationHintTimer)
    clearTimeout(this.hideTimer)
    this.onPageHide()
  }

  private async start(): Promise<void> {
    if (this.busy || this.mic || !this.canProcessAudio()) return
    this.busy = true
    const epoch = ++this.epoch
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    try {
      const permission = await abilityAccessCtrl.createAtManager()
        .requestPermissionsFromUser(context, ['ohos.permission.MICROPHONE'])
      if (permission.authResults[0] !== 0) {
        this.status = '请在系统设置中允许都市漫游字幕使用麦克风'
        return
      }
      if (epoch !== this.epoch) return
      const paths = await this.library.prepare(this.options(), (s: string) => { this.status = s })
      if (epoch !== this.epoch) return
      this.display = await window.getLastWindow(context)
      if (epoch !== this.epoch) return
      this.lines = []
      this.title = ''
      this.history = []
      this.reviewing = false
      this.lastCue = ''
      this.silent = 0
      this.status = '正在启动麦克风…'
      const mic = new Microphone((hit: Match) => this.update(hit, epoch),
        (message: string) => { if (epoch === this.epoch) this.stop(message) })
      this.address = await this.lan.start(this.web, this.target.trim())
      if (epoch !== this.epoch) {
        this.lan.stop()
        return
      }
      this.mic = mic
      await mic.start(paths)
      if (epoch !== this.epoch) return
      this.live = true
      this.diagnostic = '正在采集 48 kHz 单声道音频'
      this.wake()
      this.timer = setInterval(() => {
        this.renderCues()
        if (this.address) {
          const line = this.lines[0]
          this.lan.publish(line ? (line.zh || line.en) : '', line && this.bilingual ? line.en : '',
            this.colors ? ['#FFFFFF', '#FFDA89', '#99E9BC', '#87C9FF'][this.kind] : '#FFFFFF')
        }
      }, 100)
      this.status = '正在收听游戏外放…'
      this.display.setWindowKeepScreenOn(true).catch(() => {})
    } catch (err) {
      if (epoch === this.epoch) await this.stop((err as Error).message || '麦克风启动失败')
    } finally {
      if (!this.mic) await this.library.close()
      if (epoch === this.epoch || !this.mic) this.busy = false
    }
  }

  private async stop(message: string): Promise<void> {
    this.epoch++
    this.busy = true
    this.lan.stop()
    this.address = ''
    clearInterval(this.timer)
    this.timer = -1
    this.received = 0
    this.holdUntil = 0
    this.reviewing = false
    this.live = false
    this.wake()
    this.status = message
    this.history = []
    this.cached = undefined
    this.trackKey = ''
    this.diagnostic = ''
    this.volume = 0
    this.lines = []
    this.title = ''
    this.display?.setWindowKeepScreenOn(false).catch(() => {})
    const mic = this.mic
    this.mic = undefined
    try {
      await mic?.stop()
    } catch {
      this.status = '麦克风释放失败，请重启应用'
    } finally {
      await this.library.close()
      this.busy = false
    }
  }

  private async update(hit: Match, epoch: number): Promise<void> {
    if (epoch !== this.epoch) return
    if (this.debugInfo) {
      this.diagnostic = hit.level.toFixed(1) + ' dB · ' + hit.cost.toFixed(0) + ' ms · ID ' + hit.id +
        ' · ' + hit.votes + ' 票 · ' + hit.pos.toFixed(2) + ' s · ' + (this.mic?.diagnostics() || '')
    }
    this.volume = Math.max(0, Math.min(100, (hit.level + 65) * 2))
    this.silent = hit.level < -65 ? this.silent + 1 : 0
    if (!hit.id || this.silent >= 3) {
      if (Date.now() < this.holdUntil) return
      this.received = 0
      this.lastCue = ''
      this.title = ''
      this.lines = []
      this.status = this.silent >= 3 ? '环境安静，等待声音' : '正在匹配游戏声音…'
      return
    }
    const now = Date.now()
    const key = hit.lib + '/' + hit.id
    const entering = key !== this.trackKey || !this.received
    if (key !== this.trackKey || !this.cached) {
      const track = await loadTrack(this.getUIContext().getHostContext()!, hit.lib, hit.id)
      if (epoch !== this.epoch) return
      this.cached = track
      this.trackKey = key
    }
    const info = this.cached!
    this.title = info.title
    this.status = ['电台', '音乐', 'NPC', '警用'][hit.lib] + '  ·  ' + info.station
    this.received = now
    this.kind = hit.lib
    this.anchor = hit.pos + this.delay / 1000
    this.renderCues(entering)
  }

  private renderCues(entering: boolean = false): void {
    if (!this.received || !this.cached || !this.live) return
    const elapsed = (Date.now() - this.received) / 1000
    const pos = this.anchor + elapsed
    const current: Line[] = []
    let id = ''
    if (elapsed < 1.5) {
      for (const cue of this.cached.cues) {
        if (cue.start > pos) break
        // Only rescue the first locked result for a single, just-ended dispatch.
        const late = entering && this.kind === 3 && this.cached.cues.length === 1 &&
          pos > cue.end && pos - cue.end <= 0.5
        if (cue.end >= pos || late) {
          current.push({ time: cue.start, zh: cue.zh, en: cue.en })
          id += this.trackKey + '/' + cue.start + ';'
        }
      }
    }
    if (!current.length && Date.now() < this.holdUntil) return
    if (id === this.lastCue) return
    if (current.length) {
      this.holdUntil = this.kind === 3 ? Date.now() + this.hold * 1000 : 0
    }
    this.lastCue = id
    this.lines = current
    if (current.length) {
      this.history = current.concat(this.history).slice(0, 80)
    }
  }

  private async showDocument(title: string, file: string): Promise<void> {
    this.documentTitle = title
    this.documentText = '正在读取…'
    try {
      const content = await readText(this.getUIContext().getHostContext()!, file)
      if (this.documentTitle === title) this.documentText = content.split('\r').join('')
    } catch {
      if (this.documentTitle === title) this.documentText = '无法读取文档，请返回后重试。'
    }
  }

  private async openPrivacyPolicy(): Promise<void> {
    try {
      const links = privacyManager.getAppPrivacyMgmtInfo().privacyInfo
      const policy = links.find(item => item.type === privacyManager.AppPrivacyLinkType.PRIVACY_STATEMENT_LINK)
      if (policy?.url.startsWith('https://')) {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext
        await context.openLink(policy.url, { appLinkingOnly: false })
        return
      }
    } catch (error) {
      console.warn('Hosted privacy policy unavailable', (error as BusinessError).code)
    }
    this.documentTitle = '隐私政策'
    this.documentText = '暂时无法打开华为托管的隐私政策，请稍后重试，或在应用市场详情页查看。'
  }

  @Builder
  pageHeader(title: string) {
    Row({ space: 12 }) {
      Button('返回').backgroundColor('#291E3B').fontColor('#FF9ED2').onClick(() => { this.onBackPress() })
      Text(title).fontSize(19).fontColor(Color.White).layoutWeight(1)
    }.width('100%')
  }

  @Builder
  documentPage() {
    this.pageHeader(this.documentTitle)
    Scroll() {
      Column() {
        ForEach(this.documentText.split('\n\n'), (part: string) => {
          Text(part.trim()).fontSize(15).lineHeight(22).fontColor('#DBE4EE')
            .width('100%').margin({ bottom: 14 }).copyOption(CopyOptions.LocalDevice)
        }, (part: string, index: number) => index.toString() + part.slice(0, 32))
      }.width('100%').padding(10)
    }.layoutWeight(1).width('100%').edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  @Builder
  notice(title: string, detail: string, url: string) {
    Column({ space: 6 }) {
      Hyperlink(url, title + ' ↗').color('#FF9ED2')
      Text(detail).fontSize(15).lineHeight(22).fontColor('#DBE4EE')
    }.alignItems(HorizontalAlign.Start).width('100%').padding(14)
      .backgroundColor('#151C24').borderRadius(14)
  }

  @Builder
  emailFeedback() {
    Column({ space: 6 }) {
      Hyperlink('问题反馈 · 邮箱 18624603721@163.com', 'mailto:18624603721@163.com').color('#FF9ED2')
      Text('反馈时请注明应用版本、设备型号和复现步骤，请勿发送录音、证件或其他个人信息。')
        .fontSize(15).lineHeight(22).fontColor('#DBE4EE')
    }.alignItems(HorizontalAlign.Start).width('100%').padding(14)
      .backgroundColor('#151C24').borderRadius(14)
  }

  @Builder
  documentButton(title: string, file: string) {
    Button(title).width('100%').backgroundColor('#291E3B').fontColor('#DBE4EE')
      .onClick(() => { this.showDocument(title, file) })
  }

  @Builder
  policyLinks() {
    Row({ space: 6 }) {
      Button('隐私政策').layoutWeight(1).fontSize(14).backgroundColor('#302042').fontColor('#FFD7F0')
        .onClick(() => { this.openPrivacyPolicy() })
      Button('权限说明').layoutWeight(1).fontSize(14).backgroundColor('#302042').fontColor('#FFD7F0')
        .onClick(() => { this.showDocument('权限说明', 'policies/permissions.txt') })
      Button('用户协议').layoutWeight(1).fontSize(14).backgroundColor('#302042').fontColor('#FFD7F0')
        .onClick(() => { this.showDocument('用户协议', 'policies/terms.txt') })
    }.width('100%')
  }

  @Builder
  tip(heading: string, detail: string) {
    Column({ space: 5 }) {
      Text(heading).fontColor('#FFC289').fontSize(17).fontWeight(FontWeight.Medium)
      Text(detail).fontColor('#E4DBF0').fontSize(15).lineHeight(22)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  guidePage() {
    this.pageHeader('使用指南')
    Scroll() {
      Column({ space: 12 }) {
        Image($r('app.media.app_icon')).width(82).height(82).borderRadius(24)
        Text($r('app.string.app_name')).fontColor(Color.White).fontSize(28).fontWeight(FontWeight.Bold)
        Text('听游戏外放，看双语字幕').fontColor('#FFB4DB').fontSize(17)
        Column({ space: 16 }) {
          this.tip('01   选择声音来源', '将手机靠近音箱，点击「开始监听」后授权麦克风。也可免授权导入 3 至 60 秒的 WAV。')
          this.tip('02   准备离线字幕库', '指纹库直接从安装包读取。首次准备全部辅助数据建议预留 70 MB。可在设置中关闭不需要的库。只匹配已收录的片段。')
          this.tip('03   横放手机看字幕', '横屏监听时控件会自动隐藏，轻触屏幕即可调出。暂停或切到后台会停止采集。')
        }.width('100%').padding(16).backgroundColor('#211630').borderRadius(20)
        Text('声音在本机处理。局域网共享默认关闭。')
          .fontSize(14).fontColor('#C8BDD9').lineHeight(21).width('100%')
      }.constraintSize({ maxWidth: 540 }).width('100%').padding(10)
    }.layoutWeight(1).width('100%').edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  @Builder
  aboutPage() {
    this.pageHeader('关于都市漫游字幕')
    Scroll() {
      Column({ space: 12 }) {
        Row({ space: 14 }) {
          Image($r('app.media.app_icon')).width(64).height(64).borderRadius(16)
          Column({ space: 6 }) {
            Text('都市漫游字幕  ' + this.version).fontSize(20).fontColor(Color.White)
            Text('HarmonyOS · 孟昊楠移植与维护').fontSize(14).fontColor('#FFB4DB')
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        }.width('100%')
        Text('在本机识别游戏外放或 WAV 片段，显示已收录的电台、音乐和对话字幕。')
          .fontSize(15).lineHeight(22).fontColor('#DBE4EE')
        this.policyLinks()
        Button('使用指南').width('100%').backgroundColor('#302042').fontColor('#FFD7F0')
          .onClick(() => { this.guide = true })
        this.notice('代码仓库 · GitHub',
          '查看鸿蒙版源代码、构建方法及各组件的许可说明。', REPOSITORY)
        this.notice('问题反馈 · GitHub Issues',
          '反馈时请勿附带个人信息或私人录音。', REPOSITORY + '/issues')
        this.emailFeedback()
        Text('非官方社区项目，与 Rockstar Games、Take-Two Interactive 无官方关联。')
          .fontSize(14).fontColor('#ACB9CB')
        Text('上游项目与鸣谢').fontSize(19).fontColor(Color.White)
        this.notice('Android 原版 · cuicui-V5',
          '鸿蒙版沿用并修改了原版的 C++ 识别引擎。基于提交 daf9fef，已获 Android 原作者 cuicui-V5 授权。',
          'https://github.com/cuicui-V5/gtavi-radio-zh-android/tree/daf9fef2344a8ef387abcc2bb41b014eb4e6d1a6')
        this.notice('Veyra · liusihang 与贡献者',
          '感谢 Richard Lew（liusihang）、Likely7、zeke-chin 及社区贡献者提供 GameSub 识别逻辑、指纹数据库和歌词排版。Veyra 程序采用 GPL-3.0-only。',
          'https://github.com/liusihang/Veyra-LocalizationPlus')
        this.notice('GTAVI-Radio-ZH · 字幕社区',
          '感谢参与电台、音乐、NPC 对话与警用调度字幕听译、校对和润色的贡献者。字幕、歌词、音频及数据库的再分发权限需另行确认。',
          'https://github.com/liusihang/GTAVI-Radio-ZH')
        this.notice('audfprint · MIT',
          '声学指纹提取基于 Dan Ellis 的工作。版权归 Dan Ellis、Columbia University 和 Google 所有。',
          'https://github.com/dpwe/audfprint')
        this.notice('zlib · Zlib',
          'Jean-loup Gailly 与 Mark Adler 开发的数据压缩库，用于解压警用电台数据。',
          'https://zlib.net/')
        this.notice('OpenHarmony N-API · Apache-2.0',
          '通过系统接口连接 ArkTS 与 C++。此处列出 OpenHarmony 上游实现的许可。',
          'https://github.com/openharmony/arkui_napi')
        this.notice('LLVM · libc++',
          '安装包随附鸿蒙 SDK 提供的 C++ 运行库。下方保留 LLVM 许可、例外和第三方声明。',
          'https://llvm.org/')
        Text('开源许可与声明').fontSize(19).fontColor(Color.White)
        Text('分发受 GPLv3 覆盖的修改版时，须按 GPLv3 许可整个受覆盖的作品。分发可执行文件时，还须按第 6 条提供对应源码。此处列出上游许可，不代表所有第三方资源都按 GPL 授权。')
          .fontSize(15).lineHeight(22).fontColor('#DBE4EE')
        this.documentButton('第三方组件与修改说明', 'licenses/THIRD_PARTY_NOTICES.md')
        this.documentButton('LLVM · C++ 运行库', 'licenses/LLVM-NOTICE.txt')
        this.documentButton('GNU GPL v3.0', 'licenses/LICENSE')
        this.documentButton('Veyra 版权与附加许可', 'licenses/NOTICE.md')
        this.documentButton('MIT · audfprint', 'licenses/LICENSE-audfprint')
        this.documentButton('Zlib · zlib', 'licenses/zlib.txt')
        this.documentButton('Apache License 2.0', 'licenses/Apache-2.0.txt')
      }.alignItems(HorizontalAlign.Start).width('100%').padding(8)
    }.layoutWeight(1).width('100%').edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  @Builder
  preferences() {
    Scroll() {
      Column({ space: 14 }) {
        Row() {
          Text('识别设置').fontColor(Color.White).fontSize(22).layoutWeight(1)
          Button('关于').backgroundColor('#291E3B').fontColor('#FF9ED2')
            .onClick(() => { this.about = true })
        }.width('100%')
        Row({ space: 5 }) {
          Button('电台').layoutWeight(1).fontSize(14).padding(2).backgroundColor(this.radio ? '#853671' : '#30343B').onClick(() => { this.radio = !this.radio })
          Button('音乐').layoutWeight(1).fontSize(14).padding(2).backgroundColor(this.music ? '#853671' : '#30343B').onClick(() => { this.music = !this.music })
          Button('NPC').layoutWeight(1).fontSize(14).padding(2).backgroundColor(this.npc ? '#853671' : '#30343B').onClick(() => { this.npc = !this.npc })
          Button('警用').layoutWeight(1).fontSize(14).padding(2).backgroundColor(this.police ? '#853671' : '#30343B').onClick(() => { this.police = !this.police })
        }
        Text('亮色表示已开启，至少选择一项').fontSize(13).fontColor('#ACB9CB')
        Button('灵敏度 · ' + ['标准', '均衡', '高敏'][this.sensitivity])
          .backgroundColor(GTA6_PINK).fontColor(GTA6_INK)
          .onClick(() => { this.sensitivity = (this.sensitivity + 1) % 3 })
        Text('输入增益 ' + this.gain.toFixed(1) + ' 倍').fontColor(Color.White)
        Slider({ min: 0.5, max: 4, step: 0.5, value: this.gain })
          .selectedColor(GTA6_PINK).trackColor('#3A2B4D').blockColor('#FFD7F0')
          .onChange((v: number) => { this.gain = v })
        Text('静音阈值 ' + this.silence + ' dB').fontColor(Color.White)
        Slider({ min: -80, max: -35, step: 5, value: this.silence })
          .selectedColor(GTA6_PINK).trackColor('#3A2B4D').blockColor('#FFD7F0')
          .onChange((v: number) => { this.silence = v })
        Text('字幕提前量 ' + this.delay + ' ms').fontColor(Color.White)
        Slider({ min: -2000, max: 2000, step: 100, value: this.delay })
          .selectedColor(GTA6_PINK).trackColor('#3A2B4D').blockColor('#FFD7F0')
          .onChange((v: number) => { this.delay = v })
        Text('警用字幕最短停留 ' + this.hold + ' 秒').fontColor(Color.White)
        Slider({ min: 0, max: 8, step: 0.5, value: this.hold })
          .selectedColor(GTA6_PINK).trackColor('#3A2B4D').blockColor('#FFD7F0')
          .onChange((v: number) => { this.hold = v })
        Button(this.colors ? '分类配色 · 开' : '分类配色 · 关')
          .backgroundColor(this.colors ? GTA6_PINK : '#302042').fontColor(this.colors ? GTA6_INK : '#FFD7F0')
          .onClick(() => { this.colors = !this.colors })
        Button(this.debugInfo ? '识别诊断 · 开' : '识别诊断 · 关')
          .backgroundColor(this.debugInfo ? GTA6_PINK : '#302042').fontColor(this.debugInfo ? GTA6_INK : '#FFD7F0')
          .onClick(() => { this.debugInfo = !this.debugInfo })
        Text('局域网字幕').fontColor(Color.White).fontSize(20)
        Text('默认关闭。字幕明文传输，网页无需密码。请只在可信网络中共享，暂停监听即停止发送。').fontSize(13).fontColor('#ACB9CB')
        Button(this.web ? '网页字幕 · 开' : '网页字幕 · 关')
          .backgroundColor(this.web ? GTA6_PINK : '#302042').fontColor(this.web ? GTA6_INK : '#FFD7F0')
          .onClick(() => { this.web = !this.web })
        TextInput({ text: this.target, placeholder: 'UDP 接收端 IPv4，留空关闭' })
          .onChange((value: string) => { this.target = value })
        Button('完成').width('100%').backgroundColor('#FF9ED2').fontColor('#280A25')
          .enabled(this.radio || this.music || this.npc || this.police).onClick(() => { this.settings = false })
      }.width('100%').padding({ top: 16, left: 16, right: 16,
        bottom: Math.max(MIN_BUTTON_CLEARANCE_VP, this.safeBottom + 16) })
    }.width('100%').height('100%').edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  build() {
    Stack() {
      // Only the backdrop extends behind the system bars and camera cutout.
      Column().width('100%').height('100%')
        .backgroundColor(this.live || this.lines.length > 0 ? '#000000' : '#110A20')
        .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
      Stack() {
        if (this.documentTitle) {
          Column({ space: this.wide ? 5 : 10 }) {
            this.documentPage()
          }.fullPage()
        } else if (this.guide) {
          Column({ space: this.wide ? 5 : 10 }) {
            this.guidePage()
          }.fullPage()
        } else if (this.about) {
          Column({ space: this.wide ? 5 : 10 }) {
            this.aboutPage()
          }.fullPage()
        } else if (this.settings) {
          Column({ space: this.wide ? 5 : 10 }) {
            this.preferences()
          }.fullPage()
        } else {
          Column({ space: this.wide ? 5 : 10 }) {
            this.player()
          }.fullPage()
        }
      }.width('100%').height('100%').padding({ top: this.safeTop + (this.wide ? 10 : 12),
        // Settings scrolls behind the bar and applies clearance inside its scroll content.
        bottom: this.settings && !this.about && !this.documentTitle && !this.guide ? 0 :
          Math.max(MIN_BUTTON_CLEARANCE_VP, this.safeBottom + (this.wide ? 10 : 12)),
        left: Math.max(this.safeLeft + 14, this.wide ? 44 : 14),
        right: Math.max(this.safeRight + 14, this.wide ? 44 : 14) })
    }.width('100%').height('100%')
    .onAreaChange((oldArea: Area, area: Area) => { this.layout(Number(area.width) > Number(area.height)) })
    .onTouch((event: TouchEvent) => { if (event.type === TouchType.Down && this.wide) this.wake() })
  }

  @Builder
  player() {
    if (this.controls) {
    Row({ space: 5 }) {
      Button(this.wide ? '退出全屏' : '横屏全屏')
        .fontSize(13).height(36).padding({ left: 6, right: 6 }).layoutWeight(1)
        .backgroundColor('#291E3B').enabled(this.rotationReady && !this.rotationPending).onClick(() => {
          this.orientation(this.wide ? window.Orientation.PORTRAIT : window.Orientation.LANDSCAPE,
            this.wide ? '已切换为竖屏' : '已切换为横屏全屏')
        })
      Button(this.rotationMode === window.Orientation.AUTO_ROTATION ? '自动旋转 ✓' : '自动旋转')
        .height(36).fontSize(13).padding({ left: 6, right: 6 }).layoutWeight(1)
        .backgroundColor(this.rotationMode === window.Orientation.AUTO_ROTATION ? '#FF9ED2' : '#291E3B')
        .fontColor(this.rotationMode === window.Orientation.AUTO_ROTATION ? '#280A25' : '#D7E0E9')
        .enabled(this.rotationReady && !this.rotationPending)
        .onClick(() => { this.toggleAutoRotation() })
      Button(this.bilingual ? '双语' : '中文').onClick(() => { this.bilingual = !this.bilingual })
        .backgroundColor('#291E3B').fontColor('#D7E0E9').height(36)
        .fontSize(13).padding({ left: 6, right: 6 }).layoutWeight(1)
      Button('字号 ' + this.captionSize).onClick(() => { this.captionSize = this.captionSize >= 32 ? 20 : this.captionSize + 4 })
        .backgroundColor('#291E3B').fontColor('#D7E0E9').height(36)
        .fontSize(13).padding({ left: 6, right: 6 }).layoutWeight(1)
    }.width('100%')
    if (this.rotationHint) {
      Text(this.rotationHint).fontSize(13).fontColor('#F3D9EF').width('100%')
    }
    Text(this.status).fontSize(15).fontColor('#FF9ED2').width('100%')
    if (this.live) {
      if (this.debugInfo) { Text(this.diagnostic).fontSize(12).fontColor('#ACB9CB') }
      if (this.address) { Text(this.address).fontSize(14).fontColor('#ACB9CB') }
      Progress({ value: this.volume, total: 100 }).width('100%').color('#FF9ED2').backgroundColor('#18232C')
    }
    if (this.title) {
      Text(this.title).fontSize(16).fontColor('#A6B6C9').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    }
    if (!this.reviewing && (this.live || this.lines.length === 0)) {
      Scroll() {
        Column({ space: 10 }) {
          if (!this.live) {
            if (!this.wide) {
              Image($r('app.media.app_icon')).width(116).height(116).borderRadius(28).margin({ bottom: 12 })
            }
            Text(this.busy ? '正在准备识别' : '把手机放在音箱旁').fontSize(25).fontColor('#F6F8FC')
            Text(this.busy ? '请稍候' : '开始监听，或导入一段 WAV 录音').fontSize(16).fontColor('#9CAABA')
          }
          ForEach(this.lines, (line: Line) => {
            Text(line.zh || line.en).fontSize(this.captionSize).fontWeight(FontWeight.Medium)
              .fontColor(this.colors ? ['#FAFBFC', '#FFDA89', '#99E9BC', '#87C9FF'][this.kind] : '#FFFFFF').textAlign(TextAlign.Center)
            if (this.bilingual && line.zh && line.en) {
              Text(line.en).fontSize(this.captionSize * 0.72).fontColor('#B3BFCC').textAlign(TextAlign.Center)
            }
          })
        }.width('100%')
      }.layoutWeight(1).width('100%').edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    } else {
      List({ space: 16 }) {
        ForEach(this.reviewing ? this.history : this.lines, (line: Line) => {
          ListItem() {
            Column({ space: 5 }) {
              Text(line.time.toFixed(1) + ' s').fontSize(12).fontColor('#FF9ED2')
              Text(line.zh || line.en).fontSize(this.captionSize).fontColor('#F4F7FB')
              if (this.bilingual && line.zh && line.en) {
                Text(line.en).fontSize(this.captionSize * 0.72).fontColor('#ACB9CB')
              }
            }.alignItems(HorizontalAlign.Start).width('100%')
          }
        })
      }.layoutWeight(1).width('100%').edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    if (this.controls) {
    Row({ space: 8 }) {
      if (!this.live) {
        Button('设置').height(50).backgroundColor('#291E3B').enabled(!this.busy).onClick(() => { this.settings = true })
        Button('导入 WAV').height(50).backgroundColor('#291E3B').fontColor('#E4EAF0')
          .enabled(!this.busy).onClick(() => { this.run() })
      }
      if (this.live && this.history.length > 0) {
        Button(this.reviewing ? '返回实时' : '字幕回看').height(50)
          .backgroundColor('#291E3B').fontColor('#E4EAF0').onClick(() => { this.reviewing = !this.reviewing; this.wake() })
      }
      Button(this.live ? '暂停监听' : (this.busy ? '处理中…' : '开始监听'))
        .height(50).layoutWeight(1).backgroundColor('#FF9ED2').fontColor('#280A25')
        .enabled(!this.busy).onClick(() => {
          if (this.live) this.stop('已暂停，点击继续监听')
          else this.start()
        })
    }.width('100%')
    }
  }
}
