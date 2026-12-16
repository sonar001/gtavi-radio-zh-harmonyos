import { fileIo as fs } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'
import { common } from '@kit.AbilityKit'

export interface Cue { start: number; end: number; zh: string; en: string }
export interface Track { title: string; station: string; cues: Cue[] }
interface Pack { name: string; version: string; parts: number; size: number }
interface PolicePack { version: string; files: Pack[]; waveSize: number }
export interface Options { enabled: boolean[]; sensitivity: number; gain: number; silence: number }

export async function readText(context: common.Context, name: string): Promise<string> {
  const data = await context.resourceManager.getRawFileContent(name)
  return util.TextDecoder.create('utf-8').decodeToString(data)
}

async function install(context: common.Context, pack: Pack, path: string, prefix: string,
  progress: (text: string) => void): Promise<void> {
  if (fs.accessSync(path) && fs.statSync(path).size === pack.size) return
  const temp = path + '.part'
  const file = fs.openSync(temp, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY)
  try {
    for (let i = 0; i < pack.parts; i++) {
      progress('准备' + (prefix.startsWith('police') ? '警用电台' : '指纹库') + ' · ' + Math.floor(i * 100 / pack.parts) + '%')
      const chunk = await context.resourceManager.getRawFileContent(prefix + i + '.bin')
      if (fs.writeSync(file.fd, chunk.buffer) !== chunk.byteLength) throw new Error('存储空间不足')
    }
    if (fs.statSync(file.fd).size !== pack.size) throw new Error('指纹库数据不完整')
  } finally {
    fs.closeSync(file)
  }
  fs.renameSync(temp, path)
}

const waveName = 'police/dct.packets.bin'

export class Library {
  private opened: boolean = false
  private context: common.Context
  constructor(context: common.Context) {
    this.context = context
  }

  async prepare(options: Options, progress: (text: string) => void): Promise<string> {
    const context = this.context
    if (!options.enabled.includes(true)) throw new Error('请至少开启一个识别库')
    const packs = JSON.parse(await readText(context, 'packs.json')) as Pack[]
    const paths: string[] = []
    for (const pack of packs) {
      if (!options.enabled[paths.length]) {
        paths.push('-')
        continue
      }
      const path = context.filesDir + '/' + pack.name + '-' + pack.version + '.bin'
      await install(context, pack, path, pack.name + '/index-', progress)
      if (pack.name === 'npc') {
        const dialog: Pack = { name: 'dialog', version: pack.version, parts: 1, size: 1887584 }
        await install(context, dialog, path + '.dialog', 'npc/dialog-', progress)
      }
      paths.push(path)
    }
    paths.push(options.sensitivity + ' ' + options.gain + ' ' + options.silence)
    if (options.enabled[3]) {
      const police = JSON.parse(await readText(context, 'police/pack.json')) as PolicePack
      const dir = context.filesDir + '/police-' + police.version
      if (!fs.accessSync(dir)) fs.mkdirSync(dir)
      for (const file of police.files) {
        await install(context, file, dir + '/' + file.name, 'police/' + file.name + '-', progress)
      }
      const bank = await context.resourceManager.getRawFd(waveName)
      this.opened = true
      if (bank.length !== police.waveSize) throw new Error('警用波形库大小不符')
      paths.push(dir, bank.fd + ' ' + bank.offset + ' ' + bank.length)
    }
    return paths.join('\n')
  }

  async close(): Promise<void> {
    if (this.opened) {
      this.opened = false
      await this.context.resourceManager.closeRawFd(waveName).catch((err: Error) => console.error(err.message))
    }
  }
}

export async function loadTrack(context: common.Context, lib: number, id: number): Promise<Track> {
  if (lib === 3) {
    const map = await context.resourceManager.getRawFileContent('police/map-' + Math.floor(id / 4096) + '.bin')
    const canon = new DataView(map.buffer).getUint32(map.byteOffset + (id % 4096) * 4, true)
    const text = await readText(context, 'police/cue-' + Math.floor(canon / 512) + '.json')
    const rows = JSON.parse(text) as Record<string, Cue[]>
    return { title: '警用电台', station: '无线电通话', cues: rows[canon.toString()] || [] }
  }
  const folder = ['radio', 'music', 'npc'][lib]
  const text = await readText(context, folder + '/' + Math.floor(id / 100) + '.json')
  const tracks = JSON.parse(text) as Record<string, Track>
  const track = tracks[id.toString()]
  if (!track) throw new Error('没有找到对应字幕')
  return track
}

