import { Lan } from '../Lan'
import { fileIo as fs, picker } from '@kit.CoreFileKit'
import { taskpool } from '@kit.ArkTS'
import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { readText, loadTrack, Library, Track, Options } from '../Library'
import { Microphone, Match } from '../Microphone'
import { scan } from 'libradio.so'

interface Hit { lib: number; id: number; pos: number; time: number }
interface Line { time: number; zh: string; en: string }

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

@Entry
@Component
struct Index {
  @State busy: boolean = false
  @State status: string = '电台 · 音乐 · NPC · 警用电台'
  @State title: string = ''
  @State lines: Line[] = []

  async run(): Promise<void> {
    if (this.busy) return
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
      const first = hits[0]
      const track = await loadTrack(context, first.lib, first.id)
      this.kind = first.lib
      this.title = track.title
      const start = first.pos - first.time
      let end = first.pos
      for (const hit of hits) {
        if (hit.lib !== first.lib || hit.id !== first.id || Math.abs(hit.pos - hit.time - start) > 1) break
        end = hit.pos
      }
      const lines: Line[] = []
      for (const cue of track.cues) {
        if (cue.end > start && cue.start <= end) {
          lines.push({ time: Math.max(0, cue.start - start), zh: cue.zh, en: cue.en })
        }
      }
      this.lines = lines
      this.status = (track.station || '电台') + (lines.length ? '  ·  ' + lines.length + ' 条字幕' : '  ·  此段暂无字幕')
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

  aboutToAppear(): void {
    window.getLastWindow(this.getUIContext().getHostContext()!).then((win: window.Window) => {
      this.display = win
      this.orientation(window.Orientation.AUTO_ROTATION)
    }).catch(() => { this.status = '窗口初始化失败' })
  }

  private async orientation(mode: window.Orientation): Promise<void> {
    try {
      await this.display?.setPreferredOrientation(mode)

    } catch {
      this.status = '当前窗口无法旋转，请退出分屏后重试'
    }
  }

  private async layout(wide: boolean): Promise<void> {
    if (this.wide === wide) return
    this.wide = wide
    this.wake()
    try {
      await this.display?.setWindowLayoutFullScreen(wide)
      if (wide) await this.display?.setWindowSystemBarEnable([])
      else await this.display?.setWindowSystemBarEnable(['status', 'navigation'])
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
    clearTimeout(this.hideTimer)
    this.onPageHide()
  }

  private async start(): Promise<void> {
    if (this.busy || this.mic) return
    this.busy = true
    const epoch = ++this.epoch
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    try {
      const permission = await abilityAccessCtrl.createAtManager()
        .requestPermissionsFromUser(context, ['ohos.permission.MICROPHONE'])
      if (permission.authResults[0] !== 0) {
        this.status = '请在系统设置中允许电台字幕使用麦克风'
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
        ' · ' + hit.votes + ' 票 · ' + hit.pos.toFixed(2) + ' s'
    }
    this.volume = Math.max(0, Math.min(100, (hit.level + 65) * 2))
    this.silent = hit.level < -65 ? this.silent + 1 : 0
    if (Date.now() < this.holdUntil && hit.lib !== 3 && this.lines.length) return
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
    this.renderCues()
  }

  private renderCues(): void {
    if (!this.received || !this.cached || !this.live) return
    const elapsed = (Date.now() - this.received) / 1000
    const pos = this.anchor + elapsed
    const current: Line[] = []
    let id = ''
    if (elapsed < 1.5) {
      for (const cue of this.cached.cues) {
        if (cue.start > pos) break
        if (cue.end >= pos) {
          current.push({ time: cue.start, zh: cue.zh, en: cue.en })
          id += this.trackKey + '/' + cue.start + ';'
        }
      }
    }
    if (!current.length && Date.now() < this.holdUntil) return
    if (id === this.lastCue) return
    if (this.kind === 3 && current.length) this.holdUntil = Date.now() + this.hold * 1000
    this.lastCue = id
    this.lines = current
    if (current.length) {
      this.history = current.concat(this.history).slice(0, 80)
    }
  }

  private async showLicense(title: string, file: string): Promise<void> {
    this.documentTitle = title
    this.documentText = '正在读取…'
    try {
      const content = await readText(this.getUIContext().getHostContext()!, 'licenses/' + file)
      if (this.documentTitle === title) this.documentText = content
    } catch {
      if (this.documentTitle === title) this.documentText = '无法读取许可文件，请返回后重试。'
    }
  }

  @Builder
  pageHeader(title: string) {
    Row({ space: 12 }) {
      Button('返回').backgroundColor('#212932').fontColor('#71E0BF').onClick(() => { this.onBackPress() })
      Text(title).fontSize(19).fontColor(Color.White).layoutWeight(1)
    }.width('100%')
  }

  @Builder
  licensePage() {
    this.pageHeader(this.documentTitle)
    Scroll() {
      Column() {
        ForEach(this.documentText.split('\n\n'), (part: string) => {
          Text(part.trim()).fontSize(15).lineHeight(22).fontColor('#DBE4EE')
            .width('100%').margin({ bottom: 14 }).copyOption(CopyOptions.LocalDevice)
        }, (part: string, index: number) => index.toString() + part.slice(0, 32))
      }.width('100%').padding(10)
    }.layoutWeight(1).width('100%')
  }

  @Builder
  notice(title: string, detail: string, url: string) {
    Column({ space: 6 }) {
      Hyperlink(url, title + ' ↗').color('#71E0BF')
      Text(detail).fontSize(15).lineHeight(22).fontColor('#DBE4EE')
    }.alignItems(HorizontalAlign.Start).width('100%').padding(14)
      .backgroundColor('#151C24').borderRadius(14)
  }

  @Builder
  licenseButton(title: string, file: string) {
    Button(title).width('100%').backgroundColor('#212932').fontColor('#DBE4EE')
      .onClick(() => { this.showLicense(title, file) })
  }

  @Builder
  aboutPage() {
    this.pageHeader('关于电台字幕')
    Scroll() {
      Column({ space: 12 }) {
        Text('HarmonyOS 版 · sonar001 移植与维护').fontSize(16).fontColor(Color.White)
        Text('非官方社区项目，与 Rockstar Games、Take-Two Interactive 无官方关联。')
          .fontSize(14).fontColor('#ACB9CB')
        Text('上游项目与鸣谢').fontSize(19).fontColor(Color.White)
        this.notice('Android 原版 · cuicui-V5',
          '鸿蒙版沿用并修改了原版的 C++ 识别引擎。基于提交 daf9fef，原仓库未明确标注覆盖全部新增代码的许可证。',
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
        Text('开源许可与声明').fontSize(19).fontColor(Color.White)
        Text('分发受 GPLv3 覆盖的修改版时，须按 GPLv3 许可整个受覆盖的作品。分发可执行文件时，还须按第 6 条提供对应源码。此处列出上游许可，不代表所有第三方资源都按 GPL 授权。')
          .fontSize(15).lineHeight(22).fontColor('#DBE4EE')
        this.licenseButton('GNU GPL v3.0', 'LICENSE')
        this.licenseButton('Veyra 版权与附加许可', 'NOTICE.md')
        this.licenseButton('MIT · audfprint', 'LICENSE-audfprint')
        this.licenseButton('Zlib · zlib', 'zlib.txt')
        this.licenseButton('Apache License 2.0', 'Apache-2.0.txt')
      }.alignItems(HorizontalAlign.Start).width('100%').padding(8)
    }.layoutWeight(1).width('100%')
  }

  @Builder
  preferences() {
    Scroll() {
      Column({ space: 14 }) {
        Row() {
          Text('识别设置').fontColor(Color.White).fontSize(22).layoutWeight(1)
          Button('关于').backgroundColor('#212932').fontColor('#71E0BF')
            .onClick(() => { this.about = true })
        }.width('100%')
        Row({ space: 8 }) {
          Button('电台').backgroundColor(this.radio ? '#257861' : '#30343B').onClick(() => { this.radio = !this.radio })
          Button('音乐').backgroundColor(this.music ? '#257861' : '#30343B').onClick(() => { this.music = !this.music })
          Button('NPC').backgroundColor(this.npc ? '#257861' : '#30343B').onClick(() => { this.npc = !this.npc })
          Button('警用').backgroundColor(this.police ? '#257861' : '#30343B').onClick(() => { this.police = !this.police })
        }
        Text('绿色表示已开启，至少选择一项').fontSize(13).fontColor('#ACB9CB')
        Button('灵敏度 · ' + ['标准', '均衡', '高敏'][this.sensitivity])
          .onClick(() => { this.sensitivity = (this.sensitivity + 1) % 3 })
        Text('输入增益 ' + this.gain.toFixed(1) + ' 倍').fontColor(Color.White)
        Slider({ min: 0.5, max: 4, step: 0.5, value: this.gain }).onChange((v: number) => { this.gain = v })
        Text('静音阈值 ' + this.silence + ' dB').fontColor(Color.White)
        Slider({ min: -80, max: -35, step: 5, value: this.silence }).onChange((v: number) => { this.silence = v })
        Text('字幕提前量 ' + this.delay + ' ms').fontColor(Color.White)
        Slider({ min: -2000, max: 2000, step: 100, value: this.delay }).onChange((v: number) => { this.delay = v })
        Text('警用字幕最短停留 ' + this.hold + ' 秒').fontColor(Color.White)
        Slider({ min: 0, max: 8, step: 0.5, value: this.hold }).onChange((v: number) => { this.hold = v })
        Button(this.colors ? '分类配色 · 开' : '分类配色 · 关').onClick(() => { this.colors = !this.colors })
        Button(this.debugInfo ? '识别诊断 · 开' : '识别诊断 · 关').onClick(() => { this.debugInfo = !this.debugInfo })
        Text('局域网字幕').fontColor(Color.White).fontSize(20)
        Text('仅在监听时共享字幕，请在可信网络中使用。').fontSize(13).fontColor('#ACB9CB')
        Button(this.web ? '网页字幕 · 开' : '网页字幕 · 关').onClick(() => { this.web = !this.web })
        TextInput({ text: this.target, placeholder: 'UDP 接收端 IPv4，留空关闭' })
          .onChange((value: string) => { this.target = value })
        Button('完成').width('100%').backgroundColor('#71E0BF').fontColor('#071D19')
          .enabled(this.radio || this.music || this.npc || this.police).onClick(() => { this.settings = false })
      }.width('100%').padding(16)
    }.width('100%').height('100%')
  }

  build() {
    Column({ space: this.wide ? 5 : 10 }) {
      if (this.documentTitle) {
        this.licensePage()
      } else if (this.about) {
        this.aboutPage()
      } else if (this.settings) {
        this.preferences()
      } else {
      if (this.controls) {
      Row({ space: 5 }) {
        Button(this.wide ? '退出全屏' : '横屏全屏')
          .fontSize(14).height(36).backgroundColor('#212932').onClick(() => {
            this.orientation(this.wide ? window.Orientation.PORTRAIT : window.Orientation.AUTO_ROTATION_LANDSCAPE)
          })
        Button('自动').height(36).fontSize(14).backgroundColor('#212932')
          .onClick(() => { this.orientation(window.Orientation.AUTO_ROTATION) })
        Blank()
        Button(this.bilingual ? '双语' : '中文').onClick(() => { this.bilingual = !this.bilingual })
          .backgroundColor('#212932').fontColor('#D7E0E9').height(36)
        Button('字号 ' + this.captionSize).onClick(() => { this.captionSize = this.captionSize >= 32 ? 20 : this.captionSize + 4 })
          .backgroundColor('#212932').fontColor('#D7E0E9').height(36)
      }.width('100%')
      Text(this.status).fontSize(15).fontColor('#71E0BF').width('100%')
      if (this.live) {
        if (this.debugInfo) { Text(this.diagnostic).fontSize(12).fontColor('#ACB9CB') }
        if (this.address) { Text(this.address).fontSize(14).fontColor('#ACB9CB') }
        Progress({ value: this.volume, total: 100 }).width('100%').color('#71E0BF').backgroundColor('#18232C')
      }
      if (this.title) {
        Text(this.title).fontSize(16).fontColor('#A6B6C9').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      }
      if (!this.reviewing && (this.live || this.lines.length === 0)) {
        Scroll() {
          Column({ space: 10 }) {
            if (!this.live) {
              Text('把手机放在音箱旁').fontSize(25).fontColor('#F6F8FC')
              Text('开始监听后，字幕会显示在这里').fontSize(16).fontColor('#9CAABA')
            }
            ForEach(this.lines, (line: Line) => {
              Text(line.zh || line.en).fontSize(this.captionSize).fontWeight(FontWeight.Medium)
                .fontColor(this.colors ? ['#FAFBFC', '#FFDA89', '#99E9BC', '#87C9FF'][this.kind] : '#FFFFFF').textAlign(TextAlign.Center)
              if (this.bilingual && line.zh && line.en) {
                Text(line.en).fontSize(this.captionSize * 0.72).fontColor('#B3BFCC').textAlign(TextAlign.Center)
              }
            })
          }.width('100%')
        }.layoutWeight(1).width('100%')
      } else {
        List({ space: 16 }) {
          ForEach(this.reviewing ? this.history : this.lines, (line: Line) => {
            ListItem() {
              Column({ space: 5 }) {
                Text(line.time.toFixed(1) + ' s').fontSize(12).fontColor('#71E0BF')
                Text(line.zh || line.en).fontSize(this.captionSize).fontColor('#F4F7FB')
                if (this.bilingual && line.zh && line.en) {
                  Text(line.en).fontSize(this.captionSize * 0.72).fontColor('#ACB9CB')
                }
              }.alignItems(HorizontalAlign.Start).width('100%')
            }
          })
        }.layoutWeight(1).width('100%')
      }
      if (this.controls) {
      Row({ space: 8 }) {
        if (!this.live) {
          Button('设置').height(50).backgroundColor('#212932').enabled(!this.busy).onClick(() => { this.settings = true })
          Button('导入 WAV').height(50).backgroundColor('#212932').fontColor('#E4EAF0')
            .enabled(!this.busy).onClick(() => { this.run() })
        }
        if (this.live && this.history.length > 0) {
          Button(this.reviewing ? '返回实时' : '字幕回看').height(50)
            .backgroundColor('#212932').fontColor('#E4EAF0').onClick(() => { this.reviewing = !this.reviewing; this.wake() })
        }
        Button(this.live ? '暂停监听' : (this.busy ? '处理中…' : '开始监听'))
          .height(50).layoutWeight(1).backgroundColor('#71E0BF').fontColor('#071D19')
          .enabled(!this.busy).onClick(() => {
            if (this.live) this.stop('已暂停，点击继续监听')
            else this.start()
          })
      }.width('100%')
      }
      }
    }.width('100%').height('100%').padding({ top: this.wide ? 10 : 24, left: this.wide ? 44 : 14,
      right: this.wide ? 44 : 14, bottom: this.wide ? 10 : 24 })
    .onAreaChange((oldArea: Area, area: Area) => { this.layout(Number(area.width) > Number(area.height)) })
    .onTouch((event: TouchEvent) => { if (event.type === TouchType.Down && this.wide) this.wake() })
    .backgroundColor('#000000')
  }
}




